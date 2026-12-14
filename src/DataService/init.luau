--!strict
--[[
	DataService
	Wraps ProfileStore: one session per player, loaded on join and ended on leave
	or shutdown. Gameplay code goes through Get/Set/Update instead of touching
	profile.Data directly, so every write is validated and fires Changed.

	profile.Data is already the in-memory cache and ProfileStore autosaves it,
	so there is no second cache to keep in sync. Values that should NOT be saved
	(combat state, cooldowns...) go in the session cache: GetSession/SetSession.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ProfileStore = require(script.ProfileStore)
local Template = require(script.ProfileTemplate)
local Signal = require(script.Signal)

export type Data = Template.Data
export type Item = Template.Item

-- In Studio, Mock keeps data in memory only (fresh every play-test).
-- Set to false to really save in Studio, to a separate store so live data stays untouched.
local USE_MOCK_IN_STUDIO = true
local IS_STUDIO = RunService:IsStudio()
local STORE_NAME = if IS_STUDIO then "PlayerData_Studio" else "PlayerData"
local LOAD_TIMEOUT = 10

local RealStore = ProfileStore.New(STORE_NAME, Template)
local PlayerStore = if IS_STUDIO and USE_MOCK_IN_STUDIO then RealStore.Mock else RealStore
type Profile = typeof(assert(RealStore:StartSessionAsync("")))

local profiles: { [Player]: Profile } = {}
local sessionCache: { [Player]: { [string]: any } } = {}

local DataService = {}

DataService.ProfileLoaded = Signal.new() :: Signal.Signal<Player, Data>
-- (player, key, newValue, oldValue). Table values arrive as a copy in oldValue.
DataService.Changed = Signal.new() :: Signal.Signal<Player, string, any, any>

---------------------------------------------------------------- helpers

local function deepCopy<T>(value: T): T
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value :: any do
		copy[k] = deepCopy(v)
	end
	return copy :: any
end

-- Wrong key or wrong type is a bug in the caller, so fail loudly
local function validate(key: string, value: any)
	local default = (Template :: any)[key]
	if default == nil then
		error(`DataService: "{key}" is not in ProfileTemplate`, 3)
	end
	if typeof(value) ~= typeof(default) then
		error(`DataService: "{key}" expects {typeof(default)}, got {typeof(value)}`, 3)
	end
end

local function write(player: Player, data: any, key: string, newValue: any, oldValue: any)
	data[key] = newValue
	DataService.Changed:Fire(player, key, newValue, oldValue)
end

---------------------------------------------------------------- lifecycle

local function onPlayerAdded(player: Player)
	local profile = PlayerStore:StartSessionAsync(`{player.UserId}`, {
		-- Stop retrying if the player leaves while we wait on another server's lock
		Cancel = function()
			return player.Parent ~= Players
		end,
	})

	if profile == nil then
		if player.Parent == Players then
			player:Kick("Your data couldn't be loaded. Please rejoin.")
		end
		return
	end

	profile:AddUserId(player.UserId) -- needed for GDPR data deletion requests
	profile:Reconcile() -- fill in template keys added since this profile was made

	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		sessionCache[player] = nil
		-- Fires on a normal leave too; kicking a leaving player is harmless
		player:Kick("Your data session ended. Please rejoin.")
	end)

	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	profiles[player] = profile
	sessionCache[player] = {}
	DataService.ProfileLoaded:Fire(player, profile.Data)
end

local function endSession(player: Player)
	local profile = profiles[player]
	profiles[player] = nil
	sessionCache[player] = nil
	if profile and profile:IsActive() then
		profile:EndSession()
	end
end

---------------------------------------------------------------- profile access

function DataService.IsLoaded(player: Player): boolean
	return profiles[player] ~= nil
end

-- Returns the live table. Read from it freely, but write through Set/Update
-- or Changed won't fire.
function DataService.GetData(player: Player): Data?
	local profile = profiles[player]
	return if profile then profile.Data else nil
end

-- Yields until the profile loads, the player leaves, or the timeout hits
function DataService.WaitForData(player: Player, timeout: number?): Data?
	local deadline = os.clock() + (timeout or LOAD_TIMEOUT)
	while not profiles[player] and player.Parent == Players and os.clock() < deadline do
		task.wait()
	end
	return DataService.GetData(player)
end

---------------------------------------------------------------- saved values

function DataService.Get(player: Player, key: string): any
	local data = DataService.GetData(player) :: any
	if data == nil then
		return nil
	end
	if (Template :: any)[key] == nil then
		error(`DataService: "{key}" is not in ProfileTemplate`, 2)
	end
	return data[key]
end

-- Returns false if the profile isn't loaded (player joining or leaving)
function DataService.Set(player: Player, key: string, value: any): boolean
	local data = DataService.GetData(player) :: any
	if data == nil then
		return false
	end
	validate(key, value)
	write(player, data, key, value, deepCopy(data[key]))
	return true
end

-- transform gets the current value and returns the new one. For tables it may
-- edit in place and return nothing.
function DataService.Update(player: Player, key: string, transform: (current: any) -> any): any
	local data = DataService.GetData(player) :: any
	if data == nil then
		return nil
	end
	local current = data[key]
	validate(key, current)
	local oldValue = deepCopy(current)

	local result = transform(current)
	if result == nil then
		result = current
	end
	validate(key, result)
	write(player, data, key, result, oldValue)
	return result
end

function DataService.Increment(player: Player, key: string, amount: number): number?
	return DataService.Update(player, key, function(current: number)
		return current + amount
	end)
end

---------------------------------------------------------------- inventory

function DataService.GetItemAmount(player: Player, itemId: string): number
	local data = DataService.GetData(player)
	if data == nil then
		return 0
	end
	for _, item in data.Inventory do
		if item.Id == itemId then
			return item.Amount
		end
	end
	return 0
end

function DataService.AddItem(player: Player, itemId: string, amount: number?): boolean
	local add = amount or 1
	assert(add > 0, "DataService.AddItem: amount must be positive")

	return DataService.Update(player, "Inventory", function(inventory: { Item })
		for _, item in inventory do
			if item.Id == itemId then
				item.Amount += add
				return
			end
		end
		table.insert(inventory, { Id = itemId, Amount = add })
		return
	end) ~= nil
end

-- Removes nothing and returns false if the player doesn't have enough
function DataService.RemoveItem(player: Player, itemId: string, amount: number?): boolean
	local remove = amount or 1
	assert(remove > 0, "DataService.RemoveItem: amount must be positive")
	if DataService.GetItemAmount(player, itemId) < remove then
		return false
	end

	DataService.Update(player, "Inventory", function(inventory: { Item })
		for index, item in inventory do
			if item.Id == itemId then
				item.Amount -= remove
				if item.Amount <= 0 then
					table.remove(inventory, index)
				end
				return
			end
		end
		return
	end)
	return true
end

---------------------------------------------------------------- session cache (not saved)

function DataService.GetSession(player: Player, key: string): any
	local cache = sessionCache[player]
	return if cache then cache[key] else nil
end

function DataService.SetSession(player: Player, key: string, value: any): boolean
	local cache = sessionCache[player]
	if cache == nil then
		return false
	end
	cache[key] = value
	return true
end

---------------------------------------------------------------- start

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(endSession)

-- Players who joined before this module was required
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

-- ProfileStore also saves on shutdown by itself; this just ends our sessions
-- explicitly so nothing is left open.
game:BindToClose(function()
	for player in profiles do
		endSession(player)
	end
end)

return DataService

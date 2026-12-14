--!strict
-- Example: show Coins on the leaderboard and keep it in sync through DataService.Changed

local ServerScriptService = game:GetService("ServerScriptService")

local DataService = require(ServerScriptService.DataService)

DataService.ProfileLoaded:Connect(function(player, data)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"

	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Value = data.Coins
	coins.Parent = leaderstats

	leaderstats.Parent = player
end)

DataService.Changed:Connect(function(player, key, newValue)
	if key ~= "Coins" then
		return
	end
	local leaderstats = player:FindFirstChild("leaderstats")
	local coins = leaderstats and leaderstats:FindFirstChild("Coins")
	if coins and coins:IsA("IntValue") then
		coins.Value = newValue
	end
end)

-- Usage elsewhere:
--   DataService.Increment(player, "Coins", 50)
--   DataService.AddItem(player, "Sword")
--   DataService.SetSession(player, "InCombat", true)

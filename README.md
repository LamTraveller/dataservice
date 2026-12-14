# DataService

A small ProfileStore wrapper for Roblox. It loads one data session per player, gives gameplay code validated `Get` / `Set` / `Update` helpers, and fires a `Changed` signal so UI and leaderstats stay in sync.

## Features

- **Template-driven**: your data shape lives in `ProfileTemplate.luau`, as both the default values and an exported Luau type
- **Safe sessions**: session locking through ProfileStore, ended on leave and on server shutdown
- **Validated writes**: unknown keys or wrong types raise an error instead of saving bad data
- **Change signals**: `ProfileLoaded` and `Changed(player, key, new, old)`
- **Inventory helpers**: stacking `AddItem`, all-or-nothing `RemoveItem`
- **Session cache**: per-player values that are *not* saved (cooldowns, combat state)
- **Safe Studio testing**: uses ProfileStore's Mock store by default, or a separate real store (`USE_MOCK_IN_STUDIO = false`) to test saving and rejoining

## Setup

1. Download `ProfileStore.luau` from the [official repo](https://github.com/MadStudioRoblox/ProfileStore) and put it in `src/DataService/` (it's gitignored).
2. Run `rojo serve` and connect from Studio, or `rojo build -o DataService.rbxlx`.
3. Studio uses the Mock store by default (nothing saves). To test real saving, set `USE_MOCK_IN_STUDIO = false` and turn on **Game Settings → Security → Enable Studio Access to API Services**.
4. Edit `ProfileTemplate.luau` for your game.

## Usage

```lua
local DataService = require(ServerScriptService.DataService)

DataService.ProfileLoaded:Connect(function(player, data)
	print(player.Name, "has", data.Coins, "coins")
end)

DataService.Increment(player, "Coins", 50)
DataService.Set(player, "Coins", 0)
DataService.AddItem(player, "Sword")
DataService.RemoveItem(player, "Potion", 2) -- false if they don't have 2

DataService.Changed:Connect(function(player, key, newValue, oldValue)
	-- update UI, leaderstats, analytics...
end)

-- Not saved, cleared when the player leaves
DataService.SetSession(player, "InCombat", true)
```

See `src/Example/Leaderstats.server.luau` for a full example.

## API

| Function | Returns | Notes |
|---|---|---|
| `IsLoaded(player)` | `boolean` | |
| `GetData(player)` | `Data?` | Live table: read only, write through `Set`/`Update` |
| `WaitForData(player, timeout?)` | `Data?` | Yields up to 10 s by default |
| `Get(player, key)` | `any` | |
| `Set(player, key, value)` | `boolean` | `false` if not loaded |
| `Update(player, key, fn)` | `any` | `fn` returns the new value, or edits a table in place |
| `Increment(player, key, amount)` | `number?` | |
| `GetItemAmount(player, id)` | `number` | |
| `AddItem(player, id, amount?)` | `boolean` | Stacks by id |
| `RemoveItem(player, id, amount?)` | `boolean` | Removes nothing if there aren't enough |
| `GetSession` / `SetSession(player, key, value)` | | Not saved |

## Notes

- Keys added to the template later are filled in for existing players (`Reconcile`). Removed keys stay in old profiles.
- Changing `STORE_NAME` or the profile key format makes existing players start fresh.

## License

MIT

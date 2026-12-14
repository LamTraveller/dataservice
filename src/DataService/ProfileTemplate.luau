--!strict
-- Default data for every new player. Edit this to change what gets saved.
-- Keys you add later are filled in for existing players by profile:Reconcile().
-- Keys you remove are NOT deleted from old profiles, so rename with care.

export type Item = {
	Id: string,
	Amount: number,
}

export type Data = {
	Coins: number,
	Inventory: { Item },
}

local Template: Data = {
	Coins = 0,
	Inventory = {},
}

return Template

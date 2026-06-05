--!strict
-- LootTables.luau (ModuleScript) — DATA ONLY
-- Weighted loot tables by rarity. Each entry is { id, weight, qty? }:
--   id     — placeholder item id (you'll map these to real items later)
--   weight — relative chance within its table (higher = more likely)
--   qty    — optional { min, max } stack size; omitted means a single item
--
-- Convention: an id ending in "_coins" is treated as currency by Rewards, and
-- its rolled quantity is the number of coins awarded.
--
-- To add/retune loot: edit this table only. All values are placeholders.

local LootTables = {}

LootTables.tables = {
	Common = {
		{ id = "copper_coins", weight = 40, qty = { 5, 15 } },
		{ id = "stale_bread", weight = 25 },
		{ id = "tattered_cloth", weight = 20 },
		{ id = "bent_nail", weight = 15 },
	},
	Uncommon = {
		{ id = "silver_coins", weight = 35, qty = { 10, 25 } },
		{ id = "minor_heal_vial", weight = 30 },
		{ id = "iron_trinket", weight = 20 },
		{ id = "worn_lockpick", weight = 15 },
	},
	Rare = {
		{ id = "gold_coins", weight = 30, qty = { 20, 50 } },
		{ id = "greater_heal_vial", weight = 28 },
		{ id = "warding_charm", weight = 22 },
		{ id = "spectral_shard", weight = 20 },
	},
	Epic = {
		{ id = "diamond_coins", weight = 25, qty = { 40, 90 } },
		{ id = "ancient_relic", weight = 28 },
		{ id = "crown_fragment", weight = 25 },
		{ id = "rune_of_power", weight = 22 },
	},
}

return LootTables

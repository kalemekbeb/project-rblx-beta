--!strict
-- LootTables.luau (ModuleScript) — DATA ONLY
-- Weighted loot tables by rarity. Each entry is { id, weight, qty? }:
--   id     — an ItemData item id (real Dark and Darker items; the InventoryConfig
--            bridge resolves icons/stats/footprints), OR a currency id ending in
--            "_coins"
--   weight — relative chance within its table (higher = more likely)
--   qty    — optional { min, max }; for items it's the stack size (respect the
--            item's wiki stackSize), for coins it's the amount of gold awarded
--
-- Convention: an id ending in "_coins" is currency — Rewards/Chest send the
-- rolled quantity straight to the player's gold instead of an inventory slot.
-- Every non-coin id here must exist in ReplicatedStorage/ItemData.
--
-- To add/retune loot: edit this table only.

local LootTables = {}

LootTables.tables = {
	Common = {
		{ id = "copper_coins", weight = 40, qty = { 5, 15 } },
		{ id = "bandage", weight = 22, qty = { 1, 3 } },
		{ id = "torch", weight = 18, qty = { 1, 2 } },
		{ id = "throwing_knife", weight = 12, qty = { 1, 2 } },
		{ id = "lockpick", weight = 8, qty = { 1, 2 } },
	},
	Uncommon = {
		{ id = "silver_coins", weight = 35, qty = { 10, 25 } },
		{ id = "potion_of_healing", weight = 25, qty = { 1, 2 } },
		{ id = "leather_gloves", weight = 12 },
		{ id = "leather_cap", weight = 10 },
		{ id = "cloth_pants", weight = 10 },
		{ id = "hatchet", weight = 8 },
	},
	Rare = {
		{ id = "gold_coins", weight = 30, qty = { 20, 50 } },
		{ id = "potion_of_protection", weight = 16 },
		{ id = "arming_sword", weight = 13 },
		{ id = "kettle_hat", weight = 12 },
		{ id = "adventurer_boots", weight = 11 },
		{ id = "blue_sapphire", weight = 9 },
		{ id = "emerald", weight = 9 },
	},
	Epic = {
		{ id = "gold_coins", weight = 25, qty = { 50, 90 } },
		{ id = "zweihander", weight = 15 },
		{ id = "fine_cuirass", weight = 13 },
		{ id = "visored_barbuta_helm", weight = 13 },
		{ id = "templar_armor", weight = 12 },
		{ id = "diamond", weight = 11 },
		{ id = "ruby", weight = 11 },
	},
}

return LootTables

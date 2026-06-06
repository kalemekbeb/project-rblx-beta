--!strict
-- LootTables.luau (ModuleScript) — DATA ONLY
-- Weighted loot tables by rarity. Each entry is { id, weight, qty? }:
--   id     — an InventoryConfig item id (so the loot lands in your inventory),
--            OR a currency id ending in "_coins"
--   weight — relative chance within its table (higher = more likely)
--   qty    — optional { min, max }; for items it's the stack size, for coins it's
--            the amount of gold awarded
--
-- Convention: an id ending in "_coins" is currency — Rewards/Chest send the
-- rolled quantity straight to the player's gold instead of an inventory slot.
-- Every non-coin id here must exist in LobbyShared/InventoryConfig.ITEMS.
--
-- To add/retune loot: edit this table only. All values are placeholders.

local LootTables = {}

LootTables.tables = {
	Common = {
		{ id = "copper_coins", weight = 40, qty = { 5, 15 } },
		{ id = "bandage", weight = 25, qty = { 1, 3 } },
		{ id = "torch", weight = 20, qty = { 1, 2 } },
		{ id = "throwing_knife", weight = 15, qty = { 2, 5 } },
	},
	Uncommon = {
		{ id = "silver_coins", weight = 35, qty = { 10, 25 } },
		{ id = "health_potion", weight = 30, qty = { 1, 2 } },
		{ id = "leather_gloves", weight = 20 },
		{ id = "silver_ring", weight = 15 },
	},
	Rare = {
		{ id = "gold_coins", weight = 30, qty = { 20, 50 } },
		{ id = "iron_boots", weight = 24 },
		{ id = "ruby_ring", weight = 22 },
		{ id = "iron_sword", weight = 24 },
	},
	Epic = {
		{ id = "gold_coins", weight = 25, qty = { 50, 90 } },
		{ id = "iron_chestplate", weight = 24 },
		{ id = "greatsword", weight = 26 },
		{ id = "knight_helm", weight = 25 },
	},
}

return LootTables

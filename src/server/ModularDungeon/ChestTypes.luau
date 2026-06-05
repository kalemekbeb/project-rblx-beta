--!strict
-- ChestTypes.luau (ModuleScript) — DATA ONLY
-- Chest tiers. Each tier:
--   tables — weighted map of which LootTables rarity to roll from per roll
--   rolls  — how many items the chest yields
--   locked — true → must be lockpicked (held interaction) before it opens
--   color/size — placeholder visuals
--
-- To add a tier or retune: edit this table only.

local ChestTypes = {}

ChestTypes.tiers = {
	Wooden = {
		tables = { Common = 1 },
		rolls = 1,
		locked = false,
		color = Color3.fromRGB(110, 75, 40),
		size = Vector3.new(3, 2, 2),
	},
	Iron = {
		tables = { Uncommon = 3, Rare = 1 },
		rolls = 2,
		locked = false,
		color = Color3.fromRGB(120, 125, 135),
		size = Vector3.new(3.4, 2.2, 2.2),
	},
	Gold = {
		tables = { Rare = 2, Epic = 1 },
		rolls = 3,
		locked = true, -- high-tier chests are locked; lockpick first
		color = Color3.fromRGB(210, 175, 65),
		size = Vector3.new(3.8, 2.4, 2.4),
	},
}

-- Seconds to lockpick a locked chest (held interaction).
ChestTypes.LOCKPICK_TIME = 2.5

return ChestTypes

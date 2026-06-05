--!strict
-- SpawnRules.luau (ModuleScript) — DATA ONLY
-- Per room type, how each SpawnType marker is filled. For each SpawnType:
--   chance — probability (0–1) that an eligible marker actually fills
--   max    — cap on how many of that type fill in one room
--   tiers/types/rarities — weighted map choosing the subtype to spawn:
--       Chest  → ChestTypes tier weights
--       Shrine → ShrineTypes archetype weights
--       Trap   → TrapTypes archetype weights
--       Loot   → LootTables rarity weights
--
-- Design intent: Entrance = safe (no traps); Boss = guaranteed Gold chest;
-- Treasure = dense loot/chests; Normal = mixed with traps.
--
-- To retune spawns: edit this table only.

local SpawnRules = {}

SpawnRules.byRoomType = {
	Entrance = {
		Chest = { chance = 0.3, max = 1, tiers = { Wooden = 1 } },
		Shrine = { chance = 0.5, max = 1, types = { Heal = 1 } },
		Trap = { chance = 0, max = 0, types = {} },
		Loot = { chance = 0.5, max = 2, rarities = { Common = 1 } },
	},
	Normal = {
		Chest = { chance = 0.5, max = 1, tiers = { Wooden = 3, Iron = 1 } },
		Shrine = { chance = 0.15, max = 1, types = { Heal = 2, Might = 1, Swift = 1, Regen = 1 } },
		Trap = { chance = 0.5, max = 2, types = { SpikeFloor = 2, FireJet = 1, DartWall = 1, FallingBlock = 1 } },
		Loot = { chance = 0.6, max = 2, rarities = { Common = 3, Uncommon = 1 } },
	},
	Treasure = {
		Chest = { chance = 0.9, max = 2, tiers = { Iron = 2, Gold = 1 } },
		Shrine = { chance = 0.4, max = 1, types = { Might = 1, Swift = 1, Regen = 1 } },
		Trap = { chance = 0.7, max = 2, types = { DartWall = 1, FireJet = 1, SpikeFloor = 1 } },
		Loot = { chance = 0.9, max = 3, rarities = { Uncommon = 2, Rare = 1 } },
	},
	Boss = {
		Chest = { chance = 1, max = 1, tiers = { Gold = 1 } }, -- guaranteed high-tier
		Shrine = { chance = 0, max = 0, types = {} },
		Trap = { chance = 0, max = 0, types = {} },
		Loot = { chance = 0.8, max = 2, rarities = { Rare = 1, Epic = 1 } },
	},
}

-- Fallback when a room's RoomType isn't in the table above.
SpawnRules.default = SpawnRules.byRoomType.Normal

-- Convenience accessor.
function SpawnRules.forRoomType(roomType: string)
	return SpawnRules.byRoomType[roomType] or SpawnRules.default
end

return SpawnRules

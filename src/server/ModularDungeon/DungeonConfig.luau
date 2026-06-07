--!strict
-- DungeonConfig.luau (ModuleScript)
-- All tunable constants for the modular room-based dungeon generator.
-- Read every value from here instead of hard-coding numbers, so the whole
-- system can be re-balanced in one place.
--
-- This is intentionally SEPARATE from ReplicatedStorage/Shared/Config.lua:
-- that Config drives the older procedural dungeon. Keeping the modular
-- generator self-contained makes it easier to read and to delete/replace.

local DungeonConfig = {}

-- ── Grid ────────────────────────────────────────────────────────────────────
-- The dungeon is a square grid of GRID_SIZE × GRID_SIZE cells.
DungeonConfig.GRID_SIZE = 5

-- The world-space pitch of one cell, in studs. Every room Model must fit inside
-- a square of this size so neighbours line up edge-to-edge with no gaps.
-- Kept fairly tight so the dungeon is quick to cross and never feels like a
-- huge empty box.
DungeonConfig.ROOM_SIZE = 34

-- ── Connectivity ─────────────────────────────────────────────────────────────
-- FULL_CONNECTIVITY: every room opens onto ALL of its in-grid neighbours, so an
-- interior room has 4 doors, an edge room 3, a corner 2. This makes the centre
-- (boss) easy to reach from anywhere. The real "maze" feel comes from the
-- interactable doors between rooms, not from dead ends.
DungeonConfig.FULL_CONNECTIVITY = true

-- ── Seeding ───────────────────────────────────────────────────────────────--
-- If SEED is a number, every generation uses it (same seed → identical map).
-- If SEED is nil, a fresh random seed is chosen each run and printed to output
-- so you can copy it back here to reproduce an interesting layout.
DungeonConfig.SEED = nil :: number?

-- Chance that a plain Normal cell is upgraded to a Treasure room.
DungeonConfig.TREASURE_CHANCE = 0.18

-- ── Behaviour ───────────────────────────────────────────────────────────────
-- NOTE: when the dungeon builds is decided by Config.MODULAR_DUNGEON.MODE in the
-- shared Config ("runs" = GameManager builds per run, "standalone" = on start).

-- When true, rooms are built procedurally (decorated, themed) whenever no
-- matching imported Model exists for a cell's type. This is the default look.
-- Imported Models (see below) always take priority when present.
DungeonConfig.BUILD_PROCEDURAL_WHEN_NO_MODEL = true

-- ── Names / locations ─────────────────────────────────────────────────────--
-- Folder in ServerStorage that holds imported room Models, in per-type
-- subfolders. Drop Blender rooms here to override the procedural ones.
DungeonConfig.ROOM_MODULES_FOLDER = "RoomModules"

-- The room-type subfolders we look for. The first one listed is the fallback
-- "plain" type used for most cells.
DungeonConfig.ROOM_TYPES = { "Normal", "Entrance", "Boss", "Treasure" }

-- Name of the folder created in Workspace to hold the built dungeon.
DungeonConfig.DUNGEON_FOLDER = "Dungeon"

-- Required name of each imported Model's PrimaryPart (the invisible
-- floor-centre anchor).
DungeonConfig.ANCHOR_NAME = "Anchor"

-- Name of the string attribute on each imported Model listing its open doorway
-- edges, e.g. "N,E" — a comma list drawn from N, E, S, W.
DungeonConfig.DOORS_ATTRIBUTE = "Doors"

-- ── Geometry (studs) ─────────────────────────────────────────────────────────
DungeonConfig.DOOR_WIDTH = 9        -- width of a doorway opening
DungeonConfig.DOOR_HEIGHT = 9       -- height of a doorway opening (under the lintel)
DungeonConfig.WALL_THICKNESS = 2
DungeonConfig.FLOOR_THICKNESS = 1

-- Rooms vary in height for visual interest. Each theme picks a base height and
-- jitters it a little; values are clamped to this range.
DungeonConfig.WALL_HEIGHT_MIN = 11
DungeonConfig.WALL_HEIGHT_MAX = 20

-- ── Themes ───────────────────────────────────────────────────────────────────
-- Normal rooms get one of these medieval interiors at random. Boss / Entrance /
-- Treasure rooms use their own fixed themes named after the type.
DungeonConfig.NORMAL_THEMES = {
	"Dining",
	"Library",
	"Prison",
	"Armory",
	"Crypt",
	"Barracks",
	"Storage",
}

-- ── Bone-pile enemies ─────────────────────────────────────────────────────────
-- Enemies spawn as DORMANT bone piles on a room's "Enemy" markers and only wake
-- when a player gets close (see Spawner + BonePileManager + SkeletonTypes). These
-- numbers decide HOW MANY of a room's Enemy markers heap into piles; the per-enemy
-- stats (health, detect radius, wake time, leash, …) live in SkeletonTypes.
--
-- {min, max} piles per room type (clamped to the markers actually in the room).
DungeonConfig.ENEMY_PILES_BY_TYPE = {
	Entrance = { min = 0, max = 0 }, -- safe landing room
	Normal = { min = 1, max = 2 },
	Treasure = { min = 1, max = 3 }, -- loot is guarded
	Boss = { min = 3, max = 4 },     -- guards flanking the lair
}

-- Hard cap on dormant piles per dungeon (placement-time guard).
DungeonConfig.MAX_BONE_PILES = 24

-- Runtime guards for the BonePileManager (perf — pathfinding is the costly part).
DungeonConfig.BONE_PILE_TICK = 0.25       -- seconds between proximity sweeps
DungeonConfig.MAX_ACTIVE_SKELETONS = 12   -- woken skeletons live at once

-- ── Encounters (LEGACY — kept for the data the Grid/Placer still stamp) ───────
-- EncounterTag + MonsterPool are still written onto each room by the Grid/Placer,
-- but the live wave/pack spawner that consumed them has been replaced by the
-- bone-pile system above. The tables below are retained as a monster roster /
-- reference and for the minimap colours; nothing spawns waves from them anymore.
-- Encounter tiers: "Safe" | "Pack" | "Elite" | "Boss".
DungeonConfig.ENCOUNTER_BY_TYPE = {
	Entrance = "Safe",
	Normal = "Pack",
	Treasure = "Elite",
	Boss = "Boss",
}

-- Candidate monsters per theme, drawn from the project's roster. Stored as a
-- comma list on each room's "MonsterPool" attribute for the spawner to use.
DungeonConfig.MONSTER_POOLS = {
	Entrance = {},
	Dining = { "Zombie", "Skeleton Footman", "Mimic" },
	Library = { "Skeleton Mage", "Death Skull", "Giant Dragonfly" },
	Prison = { "Zombie", "Mummy", "Spider Mummy" },
	Armory = { "Skeleton Axeman", "Skeleton Swordman", "Skeleton Guardsman" },
	Crypt = { "Skeleton Spearman", "Mummy", "Death Skull" },
	Barracks = { "Skeleton Footman", "Skeleton Swordman", "Skeleton Archer", "Skeleton Crossbowman" },
	Storage = { "Giant Dragonfly", "Mimic", "Zombie" },
	Treasure = { "Skeleton Champion", "Wraith", "Mimic" }, -- sub-bosses / elites
	Boss = { "Lich", "Skeleton Warlord" },
}

-- ── Monster stats (placeholder skeleton model, tuned per type) ────────────────
-- Until each creature has its own model/AI, every monster is the code-built
-- skeleton, differentiated by name, health, speed, attack damage and tint. The
-- spawner reads these; unknown names fall back to MONSTER_DEFAULT.
local BONE = Color3.fromRGB(212, 202, 180)
local STEEL = Color3.fromRGB(150, 160, 175)
local NECRO = Color3.fromRGB(170, 150, 200)
local ROT = Color3.fromRGB(110, 150, 90)
local DUST = Color3.fromRGB(200, 180, 140)
local GHOST = Color3.fromRGB(150, 185, 205)
local WOOD = Color3.fromRGB(120, 80, 45)

DungeonConfig.MONSTER_DEFAULT = { health = 80, speed = 10, damage = 10, color = BONE }

DungeonConfig.MONSTER_STATS = {
	-- Common skeletons
	["Skeleton Footman"] = { health = 80, speed = 10, damage = 10, color = BONE },
	["Skeleton Swordman"] = { health = 90, speed = 11, damage = 13, color = BONE },
	["Skeleton Axeman"] = { health = 110, speed = 9, damage = 16, color = BONE },
	["Skeleton Spearman"] = { health = 85, speed = 11, damage = 12, color = BONE },
	["Skeleton Guardsman"] = { health = 130, speed = 8, damage = 11, color = STEEL },
	["Skeleton Archer"] = { health = 70, speed = 12, damage = 9, color = BONE },
	["Skeleton Crossbowman"] = { health = 75, speed = 10, damage = 12, color = BONE },
	["Skeleton Mage"] = { health = 70, speed = 10, damage = 18, color = NECRO },
	["Death Skull"] = { health = 50, speed = 14, damage = 8, color = BONE },
	["Giant Dragonfly"] = { health = 45, speed = 16, damage = 7, color = ROT },
	["Zombie"] = { health = 120, speed = 7, damage = 11, color = ROT },
	["Mummy"] = { health = 110, speed = 7, damage = 13, color = DUST },
	["Spider Mummy"] = { health = 90, speed = 13, damage = 12, color = DUST },
	["Mimic"] = { health = 140, speed = 6, damage = 20, color = WOOD },
	-- Sub-bosses / elites
	["Skeleton Champion"] = { health = 320, speed = 11, damage = 22, color = STEEL },
	["Wraith"] = { health = 280, speed = 14, damage = 20, color = GHOST },
	-- Bosses
	["Lich"] = { health = 950, speed = 10, damage = 34, color = NECRO },
	["Skeleton Warlord"] = { health = 1150, speed = 9, damage = 40, color = STEEL },
}

-- How many monsters each encounter tier spawns.
DungeonConfig.SPAWN_COUNTS = {
	Pack = { min = 1, max = 2 }, -- normal rooms
	EliteAdds = { min = 1, max = 2 }, -- treasure rooms: 1 elite + this many adds
	BossGuards = { min = 2, max = 4 }, -- boss room: 1 boss + this many guards
}

-- Hard cap on total monsters per dungeon (perf guard — pathfinding is costly).
DungeonConfig.MAX_MONSTERS = 28

return DungeonConfig

--!strict
-- Config.luau
-- Central tunable constants for Dungeon Sprint.
-- All systems should read values from here rather than hard-coding numbers,
-- so balance changes happen in one place.

local Config = {}

Config.SWORD = {
	BASE_DAMAGE = 45,
	TIP_MULTIPLIER = 2.0,
	MID_MULTIPLIER = 1.0,
	BASE_MULTIPLIER = 0.5,
	SEGMENT_RAY_LENGTH = 5,
	SWING_COOLDOWN = 0.6,
	SWING_DURATION = 0.25,
	FRIENDLY_FIRE = false,
}

Config.DUNGEON = {
	ROOM_COUNT_MIN = 3,
	ROOM_COUNT_MAX = 4,
	TILE_SIZE = 30,
	CORRIDOR_WIDTH = 6,
}

Config.DARKNESS = {
	START_DELAY = 30,          -- grace period before the zone starts closing (was 8) — time to find the centre
	SHRINK_RATE = 0.2,         -- studs/tick the zone contracts (was 0.8) — much slower so the 5×5 is crossable
	KILL_CHECK_INTERVAL = 0.2,
	DOT_DAMAGE = 2,             -- damage per tick; 10 dmg/sec → ~10s TTK at 100hp
	INITIAL_OFFSET = -15,       -- legacy wall value; kept for reference
	WARNING_DISTANCE = 40,
	SHRINK_TOWARD_EXIT = true,  -- circle collapses toward exit tile each tick
	INITIAL_RADIUS_BUFFER = 20, -- studs added beyond exit distance so exit starts inside zone
	MIN_RADIUS = Config.DUNGEON.TILE_SIZE / 2, -- zone stops shrinking at the win room's inscribed radius
}

Config.ZONE = {
	-- Phase-based battle-royale kill zone (server: ZoneController; client overlay: HudGui).
	START_DELAY = 30,        -- grace seconds before the first phase begins
	BROADCAST_HZ = 10,       -- state/damage ticks per second
	INITIAL_RADIUS = 130,    -- studs; covers the ~170-stud dungeon at the start
	MIN_RADIUS = 22,         -- studs; the final zone size (matches the last phase nextRadius)

	-- Mini-map circular cutout. EMPTY by default so nothing errors out of the box —
	-- the 4-rectangle darkness fill still covers the map (square-ish hole). Drop in a
	-- black-square-with-inscribed-transparent-circle asset id (hole touches the edges)
	-- to get a true circular cutout. Anything that isn't an image logs "Failed to load".
	MINIMAP_MASK_IMAGE = "",
	MINIMAP_DARK_TRANSPARENCY = 0.3, -- 70% opaque black darkness fill

	-- PAUSE → SHRINK → … → FINAL. Radii/offsets tuned to the dungeon (not BR-generic).
	-- `nextRadius` on a PAUSE is where the following SHRINK collapses to; the center
	-- offset is randomized at runtime so the next circle always stays inside the current.
	-- `dps` ramps the out-of-zone damage per the spec (5 → 10 → 20 → 50).
	PHASES = {
		{ type = "pause",  duration = 30, nextRadius = 90, dps = 5  },
		{ type = "shrink", duration = 20,                  dps = 5  },
		{ type = "pause",  duration = 25, nextRadius = 55, dps = 10 },
		{ type = "shrink", duration = 18,                  dps = 10 },
		{ type = "pause",  duration = 20, nextRadius = 22, dps = 20 },
		{ type = "shrink", duration = 15,                  dps = 20 },
		{ type = "final",                                  dps = 50 },
	},
}

Config.EXTRACTION = {
	-- Final-zone escape. The pillar rises at the final-zone centre; walking through
	-- the portal triggers this fade/text on the client, then a solo teleport to the
	-- lobby. FADE_TIME + HOLD_TIME is how long the client animation runs before the
	-- server fires the teleport (server reads this so the two stay in sync).
	FADE_TIME = 1.0,  -- seconds: black overlay fades in
	HOLD_TIME = 1.6,  -- seconds: "EXTRACTION SUCCESSFUL" holds before the teleport
	TITLE_TEXT    = "EXTRACTION SUCCESSFUL",
	SUBTITLE_TEXT = "transferring to safe-zone",
}

Config.CONSUMABLES = {
	-- Quick-slot consumable effects (server: ConsumableEffects). Effect values
	-- come from the wiki item text; animation timings and throw physics are
	-- gameplay TUNING constants.
	BANDAGE_HEAL = 15,             -- wiki: "Provides 15 recoverable base healing"
	BANDAGE_TIME = 1.5,            -- tuning: wrap animation length (wiki interacts 4s)
	HEALING_POTION_TOTAL = 20,     -- wiki: "Heals 20 health points over 20 seconds"
	HEALING_POTION_DURATION = 20,
	PROTECTION_SHIELD_HP = 10,     -- wiki: shield blocks 10 physical damage
	PROTECTION_DURATION = 24,      -- wiki: for 24 seconds
	INVIS_DURATION = 11,           -- wiki: invisible for 11 seconds
	INVIS_TRANSPARENCY = 0.85,     -- body part transparency while invisible
	DRINK_TIME = 1.2,              -- tuning: drinking animation length (wiki 3s)
	-- Torch: passive light while HELD; LMB melee bash; RMB charge-throw.
	TORCH_BRIGHTNESS = 1.4,
	TORCH_RANGE = 26,
	TORCH_MELEE_COOLDOWN = 0.7,    -- seconds between bashes
	TORCH_MELEE_RANGE = 7,         -- studs of bash reach in front
	-- Charge-up throwing (knives / axes / torch): hold to charge, release to
	-- throw. Full charge = faster AND straighter (gravity fully compensated).
	CHARGE_TIME = 1.0,             -- seconds of hold for a full charge
	THROW_SPEED_MIN = 40,          -- studs/sec at zero charge
	THROW_SPEED_MAX = 110,         -- studs/sec at full charge
	THROW_LIFETIME = 3,            -- seconds before a missed throw despawns
}

Config.MODULAR_DUNGEON = {
	-- How the modular dungeon participates:
	--   "runs"       — GameManager builds the modular dungeon each run and drives
	--                  the full loop (spawn → monsters → escape → darkness). ← default
	--   "standalone" — auto-build on server start and let players free-roam it
	--                  (no run loop, no darkness) for look-and-feel testing.
	--   "off"        — ignore the modular dungeon; use the legacy 3×3 generator.
	MODE = "runs",
}

Config.GAME = {
	RUN_TIMER_START = 0,
	MAX_PLAYERS = 1, -- set back to 2 for production
	COUNTDOWN_DURATION = 5,
	END_DISPLAY_DURATION = 5,
}

Config.LOOT = {
	COIN_VALUE          = 10,   -- gold added per coin pickup
	COIN_COUNT          = 3,    -- coins dropped per skeleton
	HEALTH_DROP_CHANCE  = 0.4,  -- 40% chance of a health orb
	HEALTH_RESTORE      = 30,   -- HP restored by health orb
	DESPAWN_TIME        = 30,   -- seconds before uncollected loot disappears
}

Config.PLACE_IDS = {
	LOBBY   = 102271647706537,
	DUNGEON = 107330331389526,
}

Config.SKELETON = {
	AGGRO_RANGE = 40,        -- studs; beyond this the skeleton idles
	ATTACK_RANGE = 5,        -- studs; within this it swings instead of chasing
	ATTACK_DAMAGE = 12,      -- HP per hit
	ATTACK_COOLDOWN = 1.8,   -- seconds between swings
	ATTACK_HIT_DELAY = 0.4,  -- seconds into attack anim when damage lands
	WALK_ANIM_ID = "rbxassetid://180426354",  -- Default R6 walk (Roblox-owned, always loadable)
	ATTACK_ANIM_ID = "",     -- fill in your attack animation ID here
}

return Config

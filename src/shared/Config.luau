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
	START_DELAY = 8,
	SHRINK_RATE = 0.8,
	KILL_CHECK_INTERVAL = 0.2,
	DOT_DAMAGE = 2,             -- damage per tick; 10 dmg/sec → ~10s TTK at 100hp
	INITIAL_OFFSET = -15,       -- legacy wall value; kept for reference
	WARNING_DISTANCE = 40,
	SHRINK_TOWARD_EXIT = true,  -- circle collapses toward exit tile each tick
	INITIAL_RADIUS_BUFFER = 20, -- studs added beyond exit distance so exit starts inside zone
	MIN_RADIUS = Config.DUNGEON.TILE_SIZE / 2, -- zone stops shrinking at the win room's inscribed radius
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

-- TODO: fill in your real Place IDs after publishing both places.
Config.PLACE_IDS = {
	LOBBY   = 107330331389526,
	DUNGEON = 102271647706537,
}

Config.SKELETON = {
	AGGRO_RANGE = 40,        -- studs; beyond this the skeleton idles
	ATTACK_RANGE = 5,        -- studs; within this it swings instead of chasing
	ATTACK_DAMAGE = 12,      -- HP per hit
	ATTACK_COOLDOWN = 1.8,   -- seconds between swings
	ATTACK_HIT_DELAY = 0.4,  -- seconds into attack anim when damage lands
	WALK_ANIM_ID = "rbxassetid://83477454998440",
	ATTACK_ANIM_ID = "",     -- fill in your attack animation ID here
}

return Config

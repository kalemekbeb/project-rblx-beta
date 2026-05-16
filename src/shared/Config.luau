--!strict
-- Config.luau
-- Central tunable constants for Dungeon Sprint.
-- All systems should read values from here rather than hard-coding numbers,
-- so balance changes happen in one place.

local Config = {}

Config.SWORD = {
	BASE_DAMAGE = 15,
	TIP_MULTIPLIER = 2.0,
	MID_MULTIPLIER = 1.0,
	BASE_MULTIPLIER = 0.5,
	SEGMENT_RAY_LENGTH = 2.5,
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
	DOT_DAMAGE = 10, -- damage per tick; at 0.2s interval = 50 dmg/sec → ~2s to die at 100hp
	INITIAL_OFFSET = -15, -- wall starts at the spawn room's west wall
	WARNING_DISTANCE = 40,
}

Config.GAME = {
	RUN_TIMER_START = 0,
	MAX_PLAYERS = 1, -- set back to 2 for production
	COUNTDOWN_DURATION = 5,
	END_DISPLAY_DURATION = 5,
}

return Config

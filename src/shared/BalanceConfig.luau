--!strict
-- BalanceConfig.luau
-- Target balance ranges for the autonomous playtest loop.
-- Keep these in sync with the TARGETS dict in playtest_runner.py.

local BalanceConfig = {}

-- Dungeon Sprint target ranges (per run, averaged across all archetypes).
-- Current dungeon: 4-8 rooms × (20-stud tile + 10-stud corridor) = 120-260 studs.
-- At Roblox default walk speed with exploration overhead, realistic completion
-- is 30-120 seconds. Targets reflect that; expand when dungeon grows.
BalanceConfig.TARGETS = {
	COMPLETION_TIME_MIN_SEC = 60,   -- 1 minute
	COMPLETION_TIME_MAX_SEC = 120,  -- 2 minutes
	DEATH_RATE_MIN = 0.20,          -- 20% of simulated runs end in player death
	DEATH_RATE_MAX = 0.40,          -- 40% cap — game should be winnable
	CURRENCY_MIN = 8,               -- average coins/gems collected per run
	CURRENCY_MAX = 40,
	FPS_FLOOR = 45,                 -- below this, reduce room count
	ARCHETYPE_SPREAD_MAX_SEC = 60,  -- max gap between fastest and slowest archetype
}

-- Shared constants for the Python runner (mirrored in playtest_runner.py).
BalanceConfig.RUNNER = {
	MAX_ITERATIONS = 10,
	HTTP_PORT = 8080,
	RESULTS_FILE = "playtest_results.json",
	REPORT_FILE = "playtest_report.md",
	RESULT_TIMEOUT_SEC = 300,
}

-- Per-iteration adjustment magnitudes. Python mirrors these.
BalanceConfig.ADJUSTMENT = {
	SHRINK_RATE_STEP = 0.15,
	START_DELAY_STEP = 2,
	ROOM_COUNT_STEP = 1,
	SHRINK_RATE_MIN = 0.2,
	SHRINK_RATE_MAX = 4.0,
	START_DELAY_MIN = 5,
	START_DELAY_MAX = 30,
	ROOM_COUNT_ABS_MIN = 3,
	ROOM_COUNT_ABS_MAX = 14,
}

return BalanceConfig

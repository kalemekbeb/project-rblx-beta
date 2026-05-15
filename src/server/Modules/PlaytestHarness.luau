--!strict
-- PlaytestHarness.luau (ModuleScript)
-- Monte Carlo simulation engine for Dungeon Sprint balance testing.
-- Simulates 5 player archetypes against a dungeon derived from Config values.
-- No real players, no Studio instances — pure math. Runs entirely server-side.
--
-- Public surface:
--   PlaytestHarness.run(configOverride?) -> PlaytestResult
--
-- configOverride is a flat table of Config field overrides supplied by the Python
-- runner over HTTP. When present it takes precedence over the required Config
-- module so the loop can tune values between iterations without re-requiring.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

-- Simulation constants not exposed in Config.
local CORRIDOR_LENGTH_STUDS = 10
local PARTS_PER_ROOM = 14         -- floor + 4 walls + torches, approximate
local PARTS_PER_CORRIDOR = 5
local BASE_FPS = 60
local FPS_PART_PENALTY = 0.35     -- FPS cost per part in scene
local SIMS_PER_ARCHETYPE = 30     -- Monte Carlo sample count

-- ─── Types ───────────────────────────────────────────────────────────────────

type ConfigValues = {
	SHRINK_RATE: number,
	START_DELAY: number,
	INITIAL_OFFSET: number,
	ROOM_COUNT_MIN: number,
	ROOM_COUNT_MAX: number,
	TILE_SIZE: number,
	BASE_DAMAGE: number,
}

type ArchetypeProfile = {
	name: string,
	walkSpeedStudsPerSec: number,
	explorationRatio: number,   -- fraction of room perimeter explored beyond straight path
	combatStopPerRoom: number,  -- extra seconds per room (simulating encounter pauses)
	idleChancePerRoom: number,  -- probability [0,1] of stopping to idle in a room
	idleDurationSec: number,
	coinsPerRoom: number,
}

export type ArchetypeResult = {
	name: string,
	avgTimeSec: number,
	deathRate: number,
	avgCurrency: number,
	estimatedFPS: number,
	deaths: number,
	completions: number,
}

export type PlaytestResult = {
	archetypes: { ArchetypeResult },
	overallDeathRate: number,
	overallAvgTimeSec: number,
	overallAvgCurrency: number,
	estimatedFPS: number,
	roomCount: number,
	configSnapshot: { [string]: number },
}

-- ─── Archetype definitions ────────────────────────────────────────────────────

local ARCHETYPES: { ArchetypeProfile } = {
	{
		name = "explorer",
		walkSpeedStudsPerSec = 12,
		explorationRatio = 0.85,
		combatStopPerRoom = 1.0,
		idleChancePerRoom = 0.10,
		idleDurationSec = 4,
		coinsPerRoom = 5,
	},
	{
		name = "speedrunner",
		walkSpeedStudsPerSec = 22,
		explorationRatio = 0.0,
		combatStopPerRoom = 0,
		idleChancePerRoom = 0,
		idleDurationSec = 0,
		coinsPerRoom = 1,
	},
	{
		name = "idler",
		walkSpeedStudsPerSec = 8,
		explorationRatio = 0.25,
		combatStopPerRoom = 0,
		idleChancePerRoom = 0.50,
		idleDurationSec = 12,
		coinsPerRoom = 2,
	},
	{
		name = "combat_focused",
		walkSpeedStudsPerSec = 14,
		explorationRatio = 0.40,
		combatStopPerRoom = 7,
		idleChancePerRoom = 0.0,
		idleDurationSec = 0,
		coinsPerRoom = 3,
	},
	{
		name = "economy_focused",
		walkSpeedStudsPerSec = 10,
		explorationRatio = 1.0,
		combatStopPerRoom = 2,
		idleChancePerRoom = 0.20,
		idleDurationSec = 6,
		coinsPerRoom = 9,
	},
}

-- ─── Simulation helpers ───────────────────────────────────────────────────────

-- Darkness wall X at a given elapsed time, given the run's Config snapshot.
-- params: cfg, elapsed
-- returns: wallX in studs (negative = still behind spawn)
local function darknessWallX(cfg: ConfigValues, elapsed: number): number
	if elapsed <= cfg.START_DELAY then
		return cfg.INITIAL_OFFSET
	end
	return cfg.INITIAL_OFFSET + (elapsed - cfg.START_DELAY) * cfg.SHRINK_RATE
end

-- Simulate one player run for a given archetype and room count.
-- Room layout: spawn at X≈0, exit at X ≈ (roomCount-1) * stride.
-- Checks darkness at each corridor crossing and room exit.
-- params: archetype, cfg, roomCount
-- returns: timeSec, died, currency
local function simulateRun(
	archetype: ArchetypeProfile,
	cfg: ConfigValues,
	roomCount: number
): (number, boolean, number)
	local stride = cfg.TILE_SIZE + CORRIDOR_LENGTH_STUDS
	local elapsed = 0.0
	local playerX = 0.0
	local died = false
	local currency = 0

	for roomIdx = 1, roomCount do
		local roomCenterX = (roomIdx - 1) * stride

		-- Cross corridor into this room (not for the spawn room)
		if roomIdx > 1 then
			elapsed += CORRIDOR_LENGTH_STUDS / archetype.walkSpeedStudsPerSec
			playerX = roomCenterX - cfg.TILE_SIZE / 2
			if playerX < darknessWallX(cfg, elapsed) then
				died = true
				break
			end
		end

		-- Traverse the room (straight path + exploration detours)
		local traversalDist = cfg.TILE_SIZE * (1 + archetype.explorationRatio * 2)
		local roomTime = traversalDist / archetype.walkSpeedStudsPerSec
		roomTime += archetype.combatStopPerRoom
		if math.random() < archetype.idleChancePerRoom then
			roomTime += archetype.idleDurationSec
		end

		elapsed += roomTime
		playerX = roomCenterX + cfg.TILE_SIZE / 2
		currency += archetype.coinsPerRoom * (0.5 + archetype.explorationRatio * 0.5)

		if playerX < darknessWallX(cfg, elapsed) then
			died = true
			break
		end
	end

	return elapsed, died, math.floor(currency)
end

-- Aggregate SIMS_PER_ARCHETYPE runs for one archetype.
-- params: archetype, cfg, roomCount, partCount
-- returns: ArchetypeResult
local function simulateArchetype(
	archetype: ArchetypeProfile,
	cfg: ConfigValues,
	roomCount: number,
	partCount: number
): ArchetypeResult
	local totalTime = 0.0
	local deathCount = 0
	local totalCurrency = 0

	for _ = 1, SIMS_PER_ARCHETYPE do
		local t, died, coins = simulateRun(archetype, cfg, roomCount)
		totalTime += t
		deathCount += if died then 1 else 0
		totalCurrency += coins
	end

	local fps = math.max(10, BASE_FPS - partCount * FPS_PART_PENALTY)

	return {
		name = archetype.name,
		avgTimeSec = totalTime / SIMS_PER_ARCHETYPE,
		deathRate = deathCount / SIMS_PER_ARCHETYPE,
		avgCurrency = totalCurrency / SIMS_PER_ARCHETYPE,
		estimatedFPS = fps,
		deaths = deathCount,
		completions = SIMS_PER_ARCHETYPE - deathCount,
	}
end

-- ─── Public API ───────────────────────────────────────────────────────────────

local PlaytestHarness = {}

-- Run the full simulation. configOverride fields shadow Config values for this
-- iteration so Python can retune between runs without re-requiring the module.
-- params: configOverride?
-- returns: PlaytestResult
function PlaytestHarness.run(configOverride: { [string]: number }?): PlaytestResult
	local ov = configOverride or {}

	local cfg: ConfigValues = {
		SHRINK_RATE    = ov.SHRINK_RATE    or Config.DARKNESS.SHRINK_RATE,
		START_DELAY    = ov.START_DELAY    or Config.DARKNESS.START_DELAY,
		INITIAL_OFFSET = ov.INITIAL_OFFSET or Config.DARKNESS.INITIAL_OFFSET,
		ROOM_COUNT_MIN = ov.ROOM_COUNT_MIN or Config.DUNGEON.ROOM_COUNT_MIN,
		ROOM_COUNT_MAX = ov.ROOM_COUNT_MAX or Config.DUNGEON.ROOM_COUNT_MAX,
		TILE_SIZE      = ov.TILE_SIZE      or Config.DUNGEON.TILE_SIZE,
		BASE_DAMAGE    = ov.BASE_DAMAGE    or Config.SWORD.BASE_DAMAGE,
	}

	local roomCount = math.random(cfg.ROOM_COUNT_MIN, cfg.ROOM_COUNT_MAX)
	local partCount = roomCount * PARTS_PER_ROOM + (roomCount - 1) * PARTS_PER_CORRIDOR

	local archetypeResults: { ArchetypeResult } = {}
	for _, archetype in ipairs(ARCHETYPES) do
		table.insert(archetypeResults, simulateArchetype(archetype, cfg, roomCount, partCount))
	end

	-- Aggregate across all archetypes (equal weight per archetype)
	local totalDeaths = 0
	local totalSims = 0
	local totalTime = 0.0
	local totalCurrency = 0.0
	local totalFPS = 0.0

	for _, r in ipairs(archetypeResults) do
		totalDeaths    += r.deaths
		totalSims      += SIMS_PER_ARCHETYPE
		totalTime      += r.avgTimeSec * SIMS_PER_ARCHETYPE
		totalCurrency  += r.avgCurrency * SIMS_PER_ARCHETYPE
		totalFPS       += r.estimatedFPS
	end

	return {
		archetypes        = archetypeResults,
		overallDeathRate  = totalDeaths / totalSims,
		overallAvgTimeSec = totalTime / totalSims,
		overallAvgCurrency = totalCurrency / totalSims,
		estimatedFPS      = totalFPS / #archetypeResults,
		roomCount         = roomCount,
		configSnapshot    = {
			SHRINK_RATE    = cfg.SHRINK_RATE,
			START_DELAY    = cfg.START_DELAY,
			ROOM_COUNT_MIN = cfg.ROOM_COUNT_MIN,
			ROOM_COUNT_MAX = cfg.ROOM_COUNT_MAX,
			BASE_DAMAGE    = cfg.BASE_DAMAGE,
		},
	}
end

return PlaytestHarness

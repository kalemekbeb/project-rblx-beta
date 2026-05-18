--!strict
-- StatsManager.server.luau (lobby place)
-- Loads per-player stats from DataStore on join, exposes leaderboard data
-- to clients via RemoteFunctions, and keeps an in-memory cache.
--
-- DataStore keys (shared with the dungeon place):
--   "DungeonSprintStats_v1"  — per-player table { bestTime, totalRuns, totalKills }
--   OrderedDataStore "BestTimes_v1"  — integer ms, ascending sort (fastest = best)
--   OrderedDataStore "TotalRuns_v1"  — integer,    descending sort (most = best)
--   OrderedDataStore "TotalKills_v1" — integer,    descending sort

local DataStoreService  = game:GetService("DataStoreService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LobbyShared  = ReplicatedStorage:WaitForChild("LobbyShared")
local LobbyConfig  = require(LobbyShared:WaitForChild("LobbyConfig"))
local Shared       = ReplicatedStorage:WaitForChild("Shared")

-- DataStore handles are optional: in Studio without API services they throw at
-- construction, which would kill the entire script. Guard so leaderboard calls
-- gracefully return empty when offline.
local statsStore: DataStore? = nil
local bestTimesODS: OrderedDataStore? = nil
local totalRunsODS: OrderedDataStore? = nil
local totalKillsODS: OrderedDataStore? = nil
do
	local ok1, s = pcall(function() return DataStoreService:GetDataStore(LobbyConfig.STATS_STORE_NAME) end)
	if ok1 then statsStore = s end
	local ok2, b = pcall(function() return DataStoreService:GetOrderedDataStore(LobbyConfig.BEST_TIMES_ODS) end)
	if ok2 then bestTimesODS = b end
	local ok3, r = pcall(function() return DataStoreService:GetOrderedDataStore(LobbyConfig.TOTAL_RUNS_ODS) end)
	if ok3 then totalRunsODS = r end
	local ok4, k = pcall(function() return DataStoreService:GetOrderedDataStore(LobbyConfig.TOTAL_KILLS_ODS) end)
	if ok4 then totalKillsODS = k end
	if not statsStore then
		warn("[StatsManager] DataStores unavailable — stats and leaderboards disabled this session.")
	end
end

export type PlayerStats = {
	bestTime   : number?,
	totalRuns  : number,
	totalKills : number,
}

type LeaderboardEntry = {
	name  : string,
	value : number,
}

-- In-memory cache keyed by userId.
local cache: { [number]: PlayerStats } = {}

-- Leaderboard cache: refreshed every 60 seconds.
type LBCache = { data: { LeaderboardEntry }, expires: number }
local lbCache: { [string]: LBCache } = {}
local LB_TTL = 60

-- ── Helpers ──────────────────────────────────────────────────────────────────

local function defaultStats(): PlayerStats
	return { bestTime = nil, totalRuns = 0, totalKills = 0 }
end

local function loadStats(player: Player)
	if not statsStore then
		cache[player.UserId] = defaultStats()
		return
	end
	local key = "pstats_" .. player.UserId
	local ok, data = pcall(function()
		return (statsStore :: DataStore):GetAsync(key)
	end)
	if ok and type(data) == "table" then
		cache[player.UserId] = {
			bestTime   = data.bestTime,
			totalRuns  = data.totalRuns  or 0,
			totalKills = data.totalKills or 0,
		}
	else
		cache[player.UserId] = defaultStats()
	end
end

local function buildLeaderboard(category: string): { LeaderboardEntry }
	local ods: OrderedDataStore?
	local ascending: boolean
	if category == "bestTime" then
		ods = bestTimesODS
		ascending = true   -- lowest ms = fastest
	elseif category == "totalRuns" then
		ods = totalRunsODS
		ascending = false
	elseif category == "totalKills" then
		ods = totalKillsODS
		ascending = false
	else
		return {}
	end
	if not ods then
		return {}
	end

	local ok, pages = pcall(function()
		return ods:GetSortedAsync(ascending, LobbyConfig.LEADERBOARD_SIZE)
	end)
	if not ok then return {} end

	local entries: { LeaderboardEntry } = {}
	local pageData = pages:GetCurrentPage()
	for _, row in ipairs(pageData) do
		local displayName = row.key  -- userId string; resolve below
		local ok2, name = pcall(function()
			return Players:GetNameFromUserIdAsync(tonumber(row.key) :: number)
		end)
		if ok2 then
			displayName = name
		end

		local value = row.value
		if category == "bestTime" then
			value = value / 1000  -- stored as ms, display as seconds
		end
		table.insert(entries, { name = displayName, value = value })
	end
	return entries
end

local function getLeaderboard(category: string): { LeaderboardEntry }
	local now = os.clock()
	local cached = lbCache[category]
	if cached and now < cached.expires then
		return cached.data
	end
	local data = buildLeaderboard(category)
	lbCache[category] = { data = data, expires = now + LB_TTL }
	return data
end

-- ── Remote setup ─────────────────────────────────────────────────────────────

local GetLeaderboard: RemoteFunction = Instance.new("RemoteFunction")
GetLeaderboard.Name   = "GetLeaderboard"
GetLeaderboard.Parent = Shared

GetLeaderboard.OnServerInvoke = function(_player: Player, category: string)
	return getLeaderboard(category)
end

-- ── Player lifecycle ─────────────────────────────────────────────────────────

Players.PlayerAdded:Connect(function(player)
	task.spawn(loadStats, player)
end)

Players.PlayerRemoving:Connect(function(player)
	cache[player.UserId] = nil
end)

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(loadStats, player)
end

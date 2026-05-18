--!strict
-- LobbyConfig.luau
-- Shared constants for the lobby place. Mirrors Config.PLACE_IDS but kept
-- here so lobby scripts don't need to pull the full dungeon Config.

local LobbyConfig = {}

-- TODO: fill in after publishing both places.
LobbyConfig.DUNGEON_PLACE_ID      = 102271647706537
LobbyConfig.LOBBY_PLACE_ID        = 107330331389526

LobbyConfig.MAX_LOBBY_SIZE        = 2   -- max players per lobby
LobbyConfig.LOBBY_START_COUNTDOWN = 5   -- seconds after full before teleport
LobbyConfig.LEADERBOARD_SIZE      = 10  -- top N per category

-- DataStore key prefix shared by lobby and dungeon places.
LobbyConfig.STATS_STORE_NAME      = "DungeonSprintStats_v1"
LobbyConfig.BEST_TIMES_ODS        = "BestTimes_v1"
LobbyConfig.TOTAL_RUNS_ODS        = "TotalRuns_v1"
LobbyConfig.TOTAL_KILLS_ODS       = "TotalKills_v1"

return LobbyConfig

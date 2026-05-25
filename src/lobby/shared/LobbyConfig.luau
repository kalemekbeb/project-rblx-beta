--!strict
-- LobbyConfig.luau
-- Shared constants for the lobby place. Mirrors Config.PLACE_IDS but kept
-- here so lobby scripts don't need to pull the full dungeon Config.

local LobbyConfig = {}

LobbyConfig.DUNGEON_PLACE_ID      = 107330331389526
LobbyConfig.LOBBY_PLACE_ID        = 102271647706537

LobbyConfig.MAX_LOBBY_SIZE        = 4   -- max players per lobby (1-4 selectable)
LobbyConfig.LOBBY_START_COUNTDOWN = 5   -- seconds after full before teleport
LobbyConfig.LOBBY_CANCEL_TIMEOUT  = 20  -- seconds a lobby waits to fill before auto-canceling
LobbyConfig.LEADERBOARD_SIZE      = 10  -- top N per category

-- DataStore key prefix shared by lobby and dungeon places.
LobbyConfig.STATS_STORE_NAME      = "DungeonSprintStats_v1"
LobbyConfig.BEST_TIMES_ODS        = "BestTimes_v1"
LobbyConfig.TOTAL_RUNS_ODS        = "TotalRuns_v1"
LobbyConfig.TOTAL_KILLS_ODS       = "TotalKills_v1"
-- Shop progress is lobby-only; constant lives here so all DataStore names
-- stay in one registry.
LobbyConfig.SHOP_STORE_NAME       = "DungeonSprintShop_v1"

-- Coin reward formula: kills * COIN_PER_KILL + (won and COIN_WIN_BONUS or COIN_LOSS_BONUS).
-- Tuned so winning is the dominant source of progression and death gives
-- ~nothing — encourages survival over kill-farming.
LobbyConfig.COIN_PER_KILL         = 3
LobbyConfig.COIN_WIN_BONUS        = 75
LobbyConfig.COIN_LOSS_BONUS       = 0

return LobbyConfig

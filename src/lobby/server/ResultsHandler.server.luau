--!strict
-- ResultsHandler.server.luau (lobby place)
-- When a player arrives in the lobby, check GetJoinData().TeleportData. If they
-- just came from the dungeon place:
--   1. Compute coin reward from kills + win flag (LobbyConfig formula).
--   2. Credit the coins via ShopManager.AwardCoins (server-only BindableFunction).
--   3. Forward the enriched payload to their client so LobbyUI can display a
--      results banner without waiting for the DataStore round-trip.
--
-- Remote surface:
--   RunResult  (RemoteEvent)  — server → one client; mirrors TeleportData set
--                               by GameManager.cleanupRun plus the computed
--                               `coinsEarned` field.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")

local Shared       = ReplicatedStorage:WaitForChild("Shared")
local LobbyShared  = ReplicatedStorage:WaitForChild("LobbyShared")
local LobbyConfig  = require(LobbyShared:WaitForChild("LobbyConfig"))

local RunResult: RemoteEvent = Instance.new("RemoteEvent")
RunResult.Name   = "RunResult"
RunResult.Parent = Shared

-- Compute coins earned for a single player based on their kills + win flag.
-- Formula lives in LobbyConfig.
-- params: kills (number), won (boolean)
-- returns: number — coin amount (>= 0)
local function coinsFor(kills: number, won: boolean): number
	local bonus = won and LobbyConfig.COIN_WIN_BONUS or LobbyConfig.COIN_LOSS_BONUS
	return bonus + kills * LobbyConfig.COIN_PER_KILL
end

-- Forward the run result payload (if any) to the arriving player, after
-- crediting their earned coins to ShopManager.
-- params: player
local function forwardResult(player: Player)
	local joinData = player:GetJoinData()
	local td = joinData and joinData.TeleportData
	if type(td) ~= "table" or not td.fromDungeon then
		return
	end

	local kills = 0
	if type(td.kills) == "table" then
		local n = td.kills[tostring(player.UserId)]
		if type(n) == "number" then
			kills = n
		end
	end
	local won = td.won == true
	local coinsEarned = coinsFor(kills, won)

	if coinsEarned > 0 then
		local awarder = ServerStorage:FindFirstChild("AwardCoins") :: BindableFunction?
		if not awarder then
			awarder = ServerStorage:WaitForChild("AwardCoins", 2) :: BindableFunction?
		end
		if awarder then
			awarder:Invoke(player, coinsEarned)
		end
	end

	-- Echo the original payload back to the client, enriched with the kill
	-- count and coin reward for the banner. Cloning instead of mutating because
	-- TeleportData may be a read-only frozen table on some platforms.
	local payload = {
		fromDungeon  = td.fromDungeon,
		won          = won,
		winnerUserId = td.winnerUserId,
		runTimeMs    = td.runTimeMs,
		survivorIds  = td.survivorIds,
		kills        = kills,
		coinsEarned  = coinsEarned,
	}

	-- Fire one frame later so the client's listener has time to bind.
	task.defer(function()
		if player.Parent then
			RunResult:FireClient(player, payload)
		end
	end)
end

Players.PlayerAdded:Connect(forwardResult)

-- Players already present when this script starts (rare in lobby place, but possible).
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(forwardResult, player)
end

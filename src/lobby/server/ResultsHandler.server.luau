--!strict
-- ResultsHandler.server.luau (lobby place)
-- When a player arrives in the lobby, check GetJoinData().TeleportData. If they
-- just came from the dungeon place, forward the run result to their client so
-- LobbyUI can display a results banner without waiting for the StatsManager
-- DataStore round-trip.
--
-- Remote surface:
--   RunResult  (RemoteEvent)  — server → one client; payload mirrors the
--                               TeleportData set by GameManager.cleanupRun.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")

local RunResult: RemoteEvent = Instance.new("RemoteEvent")
RunResult.Name   = "RunResult"
RunResult.Parent = Shared

-- Forward the run result payload (if any) to the arriving player.
-- params: player
local function forwardResult(player: Player)
	local joinData = player:GetJoinData()
	local td = joinData and joinData.TeleportData
	if type(td) ~= "table" or not td.fromDungeon then
		return
	end
	-- Fire one frame later so the client's listener has time to bind.
	task.defer(function()
		if player.Parent then
			RunResult:FireClient(player, td)
		end
	end)
end

Players.PlayerAdded:Connect(forwardResult)

-- Players already present when this script starts (rare in lobby place, but possible).
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(forwardResult, player)
end

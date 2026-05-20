--!strict
-- LobbyManager.server.luau (lobby place)
-- Manages session-scoped lobbies: create, join, leave, and teleport-to-dungeon.
-- State is in-memory; lobbies are lost when the server shuts down.
-- RemoteEvent/Function surface:
--   CreateLobby  (RemoteFunction)  — client passes maxPlayers (1|2); returns lobbyId or error string
--   JoinLobby    (RemoteFunction)  — client passes lobbyId; returns true or error string
--   LeaveLobby   (RemoteEvent)     — client fires with no args
--   LobbyList    (RemoteEvent)     — server → all clients; payload is serialised lobby list

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService   = game:GetService("TeleportService")

local LobbyShared  = ReplicatedStorage:WaitForChild("LobbyShared")
local LobbyConfig  = require(LobbyShared:WaitForChild("LobbyConfig"))
local Shared       = ReplicatedStorage:WaitForChild("Shared")

-- ── Types ────────────────────────────────────────────────────────────────────

type Lobby = {
	id         : string,
	host       : Player,
	maxPlayers : number,
	players    : { Player },
	countdown  : boolean,
}

-- ── State ────────────────────────────────────────────────────────────────────

local lobbies: { [string]: Lobby } = {}
local playerLobby: { [Player]: string } = {}  -- reverse map player → lobbyId
local idCounter = 0

-- ── Remotes ──────────────────────────────────────────────────────────────────

local CreateLobby: RemoteFunction = Instance.new("RemoteFunction")
CreateLobby.Name   = "CreateLobby"
CreateLobby.Parent = Shared

local JoinLobby: RemoteFunction = Instance.new("RemoteFunction")
JoinLobby.Name   = "JoinLobby"
JoinLobby.Parent = Shared

local LeaveLobby: RemoteEvent = Instance.new("RemoteEvent")
LeaveLobby.Name   = "LeaveLobby"
LeaveLobby.Parent = Shared

local LobbyList: RemoteEvent = Instance.new("RemoteEvent")
LobbyList.Name   = "LobbyList"
LobbyList.Parent = Shared

-- Persistent countdown event created at module load so clients can WaitForChild
-- for it without blocking the full 60s timeout before any lobby ever fills.
local CountdownEvent: RemoteEvent = Instance.new("RemoteEvent")
CountdownEvent.Name   = "LobbyCountdown"
CountdownEvent.Parent = Shared

-- Fired to each affected client when a teleport attempt fails so the UI can
-- surface the reason instead of leaving the player staring at the lobby panel.
local TeleportFailedEvent: RemoteEvent = Instance.new("RemoteEvent")
TeleportFailedEvent.Name   = "TeleportFailed"
TeleportFailedEvent.Parent = Shared

-- ── Helpers ──────────────────────────────────────────────────────────────────

-- Serialise lobbies to a plain table safe to send over RemoteEvent.
local function serialise(): { { id: string, hostName: string, count: number, max: number } }
	local out = {}
	for _, lobby in pairs(lobbies) do
		table.insert(out, {
			id       = lobby.id,
			hostName = lobby.host.Name,
			count    = #lobby.players,
			max      = lobby.maxPlayers,
		})
	end
	return out
end

local function broadcast()
	LobbyList:FireAllClients(serialise())
end

local function newId(): string
	idCounter += 1
	return tostring(idCounter)
end

-- Remove a player from whatever lobby they're in. Does not broadcast.
local function removeFromLobby(player: Player)
	local id = playerLobby[player]
	if not id then return end
	playerLobby[player] = nil
	local lobby = lobbies[id]
	if not lobby then return end
	for i, p in ipairs(lobby.players) do
		if p == player then
			table.remove(lobby.players, i)
			break
		end
	end
	-- Destroy empty lobby.
	if #lobby.players == 0 then
		lobbies[id] = nil
	end
end

-- Notify every player in a lobby that their teleport failed, with a human-readable reason.
-- Lets LobbyUI surface the error instead of leaving the panel silent.
local function notifyTeleportFailed(players: { Player }, reason: string)
	for _, p in ipairs(players) do
		if p.Parent then
			TeleportFailedEvent:FireClient(p, reason)
		end
	end
end

-- Teleport everyone in a lobby to the dungeon place, then destroy the lobby.
-- Tries ReserveServer first (private party server); falls back to plain TeleportAsync
-- (public server) if reservation 403s — this is common when the dungeon PlaceId
-- exists in the same experience but has no published content yet.
local function startGame(lobby: Lobby)
	if lobby.countdown then return end
	lobby.countdown = true

	local id          = lobby.id
	local placeId     = LobbyConfig.DUNGEON_PLACE_ID
	local partyCopy   = table.clone(lobby.players)  -- snapshot in case lobby state mutates

	-- Use the persistent module-scope CountdownEvent so clients hooked at script
	-- load time receive every tick. Recreating per-game caused a 60s WaitForChild
	-- block on the client and a race where the connection was made to a stale event.
	for i = LobbyConfig.LOBBY_START_COUNTDOWN, 1, -1 do
		for _, p in ipairs(lobby.players) do
			CountdownEvent:FireClient(p, i)
		end
		task.wait(1)
	end

	if placeId == 0 then
		warn("[LobbyManager] DUNGEON_PLACE_ID not set — cannot teleport. Set it in LobbyConfig.")
		notifyTeleportFailed(partyCopy, "Dungeon place not configured.")
		lobby.countdown = false
		return
	end

	local opts = Instance.new("TeleportOptions")
	opts:SetTeleportData({
		fromLobby   = true,
		lobbyId     = id,
		maxPlayers  = lobby.maxPlayers,
		partyUserIds = (function()
			local ids = {}
			for _, p in ipairs(lobby.players) do
				table.insert(ids, p.UserId)
			end
			return ids
		end)(),
	})

	-- Try to reserve a private dungeon instance first so this party isn't mixed
	-- with strangers. If reservation fails (e.g. 403 because place is empty or
	-- the universe link is missing), fall back to a public teleport so playtesting
	-- isn't blocked. The warning includes the placeId so the failure is self-diagnosing.
	local reserveOk, accessCode, privateServerId = pcall(function()
		return TeleportService:ReserveServer(placeId)
	end)
	if reserveOk and type(accessCode) == "string" then
		opts.ReservedServerAccessCode = accessCode
	else
		warn(string.format(
			"[LobbyManager] ReserveServer failed for placeId=%d: %s — falling back to public teleport.",
			placeId, tostring(accessCode)
		))
	end

	local teleportOk, err = pcall(function()
		TeleportService:TeleportAsync(placeId, lobby.players, opts)
	end)

	if not teleportOk then
		warn(string.format(
			"[LobbyManager] TeleportAsync failed for placeId=%d: %s (privateServerId=%s)",
			placeId, tostring(err), tostring(privateServerId)
		))
		notifyTeleportFailed(partyCopy, "Could not teleport to dungeon: " .. tostring(err))
		lobby.countdown = false
		return
	end

	-- Teleport call accepted; tear down the lobby. Players will be removed from
	-- this server shortly via Players.PlayerRemoving anyway, but clearing here
	-- keeps the lobby list accurate for everyone still in the hub.
	for _, p in ipairs(lobby.players) do
		playerLobby[p] = nil
	end
	lobbies[id] = nil
	broadcast()
end

-- ── Remote handlers ──────────────────────────────────────────────────────────

CreateLobby.OnServerInvoke = function(player: Player, maxPlayers: number): string
	if playerLobby[player] then
		return "already_in_lobby"
	end
	maxPlayers = math.clamp(math.round(maxPlayers), 1, LobbyConfig.MAX_LOBBY_SIZE)
	local id = newId()
	local lobby: Lobby = {
		id         = id,
		host       = player,
		maxPlayers = maxPlayers,
		players    = { player },
		countdown  = false,
	}
	lobbies[id]        = lobby
	playerLobby[player] = id
	broadcast()
	-- If solo lobby (maxPlayers == 1) start immediately.
	if maxPlayers == 1 then
		task.spawn(startGame, lobby)
	end
	return id
end

JoinLobby.OnServerInvoke = function(player: Player, id: string): boolean | string
	if playerLobby[player] then
		return "already_in_lobby"
	end
	local lobby = lobbies[id]
	if not lobby then
		return "lobby_not_found"
	end
	if #lobby.players >= lobby.maxPlayers then
		return "lobby_full"
	end
	if lobby.countdown then
		return "lobby_starting"
	end
	table.insert(lobby.players, player)
	playerLobby[player] = id
	broadcast()
	if #lobby.players >= lobby.maxPlayers then
		task.spawn(startGame, lobby)
	end
	return true
end

LeaveLobby.OnServerEvent:Connect(function(player: Player)
	removeFromLobby(player)
	broadcast()
end)

-- ── Player lifecycle ─────────────────────────────────────────────────────────

Players.PlayerRemoving:Connect(function(player)
	removeFromLobby(player)
	broadcast()
end)

-- Send current list to a player as soon as they join.
Players.PlayerAdded:Connect(function(player)
	task.wait(1)  -- let their client scripts load
	LobbyList:FireClient(player, serialise())
end)

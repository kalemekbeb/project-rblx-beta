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

-- Teleport everyone in a lobby to the dungeon place, then destroy the lobby.
local function startGame(lobby: Lobby)
	if lobby.countdown then return end
	lobby.countdown = true

	local id = lobby.id
	-- Use the persistent module-scope CountdownEvent so clients hooked at script
	-- load time receive every tick. Recreating per-game caused a 60s WaitForChild
	-- block on the client and a race where the connection was made to a stale event.
	for i = LobbyConfig.LOBBY_START_COUNTDOWN, 1, -1 do
		for _, p in ipairs(lobby.players) do
			CountdownEvent:FireClient(p, i)
		end
		task.wait(1)
	end

	-- Remove from active lobbies before teleport.
	for _, p in ipairs(lobby.players) do
		playerLobby[p] = nil
	end
	lobbies[id] = nil
	broadcast()

	if LobbyConfig.DUNGEON_PLACE_ID == 0 then
		warn("[LobbyManager] DUNGEON_PLACE_ID not set — cannot teleport. Set it in LobbyConfig.")
		return
	end

	-- Reserve a private dungeon instance so this party doesn't get mixed with strangers.
	-- ReserveServer yields and may fail under Roblox outages; pcall keeps the loop healthy.
	local reserveOk, accessCode, privateServerId = pcall(function()
		return TeleportService:ReserveServer(LobbyConfig.DUNGEON_PLACE_ID)
	end)
	if not reserveOk or type(accessCode) ~= "string" then
		warn("[LobbyManager] ReserveServer failed:", accessCode)
		return
	end

	local opts = Instance.new("TeleportOptions")
	opts.ReservedServerAccessCode = accessCode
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

	local ok, err = pcall(function()
		TeleportService:TeleportAsync(LobbyConfig.DUNGEON_PLACE_ID, lobby.players, opts)
	end)
	if not ok then
		warn("[LobbyManager] TeleportAsync failed:", err, "privateServerId=", privateServerId)
	end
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

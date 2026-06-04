--!strict
-- LobbyManager.server.luau (lobby place)
-- Party circles on the floor act as persistent Lobby instances. Players auto-join
-- by walking onto a circle and leave by walking off; the manager polls position
-- every POLL_INTERVAL seconds. Each lobby has a max-players value (1-4), a
-- privacy flag (private = ReserveServer, public = TeleportAsync), and a cancel
-- timer that boots everyone if the lobby doesn't fill within LOBBY_CANCEL_TIMEOUT
-- seconds. The BillboardGui above each circle reflects state at a glance; a
-- richer popup is rendered client-side from LobbyState updates.
--
-- RemoteEvent surface:
--   PartyMaxDelta       (client → server) — payload: circleId, delta (+1 / -1)
--   PartyPrivateToggle  (client → server) — payload: circleId; flips private flag
--   PartyStart          (client → server) — payload: circleId; manual countdown trigger
--   LobbyState          (server → client) — payload: nil when not in any lobby,
--                                            otherwise a table describing the lobby
--                                            the player is currently inside
--   LobbyCountdown      (server → client) — countdown ticks before teleport
--   TeleportFailed      (server → client) — teleport error surfaced to UI

local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")
local TeleportService   = game:GetService("TeleportService")

local LobbyShared  = ReplicatedStorage:WaitForChild("LobbyShared")
local LobbyConfig  = require(LobbyShared:WaitForChild("LobbyConfig"))
local Shared       = ReplicatedStorage:WaitForChild("Shared")

local PARTY_CIRCLE_TAG = "PartyCircle"
local CIRCLE_RADIUS    = 6      -- studs; matches the 12-stud-diameter disc
local POLL_INTERVAL    = 0.25   -- seconds between occupancy scans

-- ── Types ────────────────────────────────────────────────────────────────────

type Lobby = {
	id              : number,
	circle          : BasePart,
	maxPlayers      : number,
	players         : { Player },
	private         : boolean,
	countdown       : boolean,
	cancelDeadline  : number?,  -- os.clock() time at which lobby auto-cancels; nil when empty / counting down
	lastCancelSec   : number?,  -- last integer cancelIn we broadcast (throttles periodic refreshes to 1Hz)
}

type LobbyStatePayload = {
	circleId    : number,
	playerNames : { string },
	count       : number,
	max         : number,
	maxLimit    : number,
	private     : boolean,
	state       : string,           -- "waiting" | "starting"
	cancelIn    : number?,           -- seconds remaining before auto-cancel
}

-- ── State ────────────────────────────────────────────────────────────────────

local lobbies: { [number]: Lobby } = {}
local playerLobby: { [Player]: number } = {}

-- After a lobby cancels via timeout, mark each remaining player with the cancelled
-- circle's id so the polling loop won't immediately re-add them to that same circle.
-- Cleared as soon as the player physically leaves the circle.
local playerCancelCooldown: { [Player]: number } = {}

-- ── Remotes ──────────────────────────────────────────────────────────────────

local PartyMaxDelta: RemoteEvent = Instance.new("RemoteEvent")
PartyMaxDelta.Name   = "PartyMaxDelta"
PartyMaxDelta.Parent = Shared

local PartyPrivateToggle: RemoteEvent = Instance.new("RemoteEvent")
PartyPrivateToggle.Name   = "PartyPrivateToggle"
PartyPrivateToggle.Parent = Shared

local PartyStart: RemoteEvent = Instance.new("RemoteEvent")
PartyStart.Name   = "PartyStart"
PartyStart.Parent = Shared

local LobbyState: RemoteEvent = Instance.new("RemoteEvent")
LobbyState.Name   = "LobbyState"
LobbyState.Parent = Shared

local CountdownEvent: RemoteEvent = Instance.new("RemoteEvent")
CountdownEvent.Name   = "LobbyCountdown"
CountdownEvent.Parent = Shared

local TeleportFailedEvent: RemoteEvent = Instance.new("RemoteEvent")
TeleportFailedEvent.Name   = "TeleportFailed"
TeleportFailedEvent.Parent = Shared

-- ── Helpers ──────────────────────────────────────────────────────────────────

-- Update the BillboardGui labels on a circle to reflect lobby state. Server-side
-- writes replicate to all clients automatically. LobbyRoom parents the BillboardGui
-- to a separate floating anchor Part (so it sits high in the air) and leaves an
-- ObjectValue "PartyInfo" on the disc pointing back to the BillboardGui.
local function updateBillboard(lobby: Lobby)
	local link = lobby.circle:FindFirstChild("PartyInfo") :: ObjectValue?
	if not link then return end
	local billboard = link.Value
	if not billboard then return end
	local count  = billboard:FindFirstChild("Count")  :: TextLabel?
	local status = billboard:FindFirstChild("Status") :: TextLabel?
	if count then
		count.Text = #lobby.players .. "/" .. lobby.maxPlayers
	end
	if status then
		status.Text = lobby.countdown and "Starting game..." or "Waiting for players..."
	end
end

-- Build the LobbyState payload for a given lobby at the current moment.
local function buildPayload(lobby: Lobby): LobbyStatePayload
	local names = {}
	for _, p in ipairs(lobby.players) do
		table.insert(names, p.Name)
	end
	local cancelIn: number? = nil
	if lobby.cancelDeadline and not lobby.countdown then
		cancelIn = math.max(0, math.ceil(lobby.cancelDeadline - os.clock()))
	end
	return {
		circleId    = lobby.id,
		playerNames = names,
		count       = #lobby.players,
		max         = lobby.maxPlayers,
		maxLimit    = LobbyConfig.MAX_LOBBY_SIZE,
		private     = lobby.private,
		state       = lobby.countdown and "starting" or "waiting",
		cancelIn    = cancelIn,
	}
end

-- Push current lobby state to every player inside the lobby.
local function broadcastLobby(lobby: Lobby)
	local payload = buildPayload(lobby)
	lobby.lastCancelSec = payload.cancelIn
	for _, p in ipairs(lobby.players) do
		LobbyState:FireClient(p, payload)
	end
end

local function notifyTeleportFailed(players: { Player }, reason: string)
	for _, p in ipairs(players) do
		if p.Parent then
			TeleportFailedEvent:FireClient(p, reason)
		end
	end
end

-- Reset the lobby's transient state and refresh its billboard / popup state.
-- If markCooldown is true, remaining players are tagged so the polling loop
-- won't immediately re-add them to this same circle (used on auto-cancel
-- timeout — without it the player just stands in the disc and the timer
-- restarts forever).
local function resetLobby(lobby: Lobby, markCooldown: boolean?)
	for _, p in ipairs(lobby.players) do
		playerLobby[p] = nil
		if markCooldown then
			playerCancelCooldown[p] = lobby.id
		end
		if p.Parent then
			LobbyState:FireClient(p, nil)  -- dismiss popup
		end
	end
	lobby.players        = {}
	lobby.countdown      = false
	lobby.cancelDeadline = nil
	lobby.lastCancelSec  = nil
	updateBillboard(lobby)
end

-- Run the countdown then teleport the lobby's party. Resets the lobby after.
local function startGame(lobby: Lobby)
	if lobby.countdown then return end
	lobby.countdown      = true
	lobby.cancelDeadline = nil
	updateBillboard(lobby)
	broadcastLobby(lobby)

	local placeId   = LobbyConfig.DUNGEON_PLACE_ID
	local partyCopy = table.clone(lobby.players)

	for i = LobbyConfig.LOBBY_START_COUNTDOWN, 1, -1 do
		for _, p in ipairs(lobby.players) do
			CountdownEvent:FireClient(p, i)
		end
		task.wait(1)
	end

	if placeId == 0 then
		warn("[LobbyManager] DUNGEON_PLACE_ID not set — cannot teleport.")
		notifyTeleportFailed(partyCopy, "Dungeon place not configured.")
		resetLobby(lobby)
		return
	end

	-- Pull each party member's equipped Weapon/Armour from ShopManager so the
	-- dungeon side can spawn the right gear. ShopManager parents a server-only
	-- BindableFunction "GetShopState" in ServerStorage; we wait briefly in case
	-- ShopManager hasn't finished loading yet.
	local getShopState = ServerStorage:FindFirstChild("GetShopState") :: BindableFunction?
	if not getShopState then
		getShopState = ServerStorage:WaitForChild("GetShopState", 2) :: BindableFunction?
	end

	local equippedByUserId: { [string]: { Weapon: string?, Armour: string? } } = {}
	local classByUserId: { [string]: string } = {}
	local userIds: { number } = {}
	for _, p in ipairs(lobby.players) do
		table.insert(userIds, p.UserId)
		if getShopState then
			local s = getShopState:Invoke(p)
			if s and type(s.equipped) == "table" then
				equippedByUserId[tostring(p.UserId)] = {
					Weapon = s.equipped.Weapon,
					Armour = s.equipped.Armour,
				}
			end
			if s and type(s.class) == "string" then
				classByUserId[tostring(p.UserId)] = s.class
			end
		end
	end

	local opts = Instance.new("TeleportOptions")
	opts:SetTeleportData({
		fromLobby    = true,
		lobbyId      = lobby.id,
		maxPlayers   = lobby.maxPlayers,
		private      = lobby.private,
		partyUserIds = userIds,
		-- userId-string keyed so the dungeon can look up loadout per player.
		-- String keys because TeleportData serialises through JSON, which would
		-- coerce integer keys to strings on the receiving side anyway.
		equipped     = equippedByUserId,
		classes      = classByUserId,  -- userId-string -> class name, for the dungeon stat system
	})

	-- Private parties try ReserveServer first. Both modes fall back to a public
	-- teleport if reservation 403s (common during early playtesting before the
	-- universe link is published).
	local reserveOk, accessCode, privateServerId = false, nil, nil
	if lobby.private then
		reserveOk, accessCode, privateServerId = pcall(function()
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
		resetLobby(lobby)
		return
	end

	resetLobby(lobby)
end

local function addPlayerToLobby(player: Player, lobby: Lobby)
	if playerLobby[player] == lobby.id then return end
	-- Walked from one circle to another: drop from the previous one first.
	-- If the previous lobby is in countdown, the player is locked into that party
	-- and can't switch — return without touching either lobby.
	if playerLobby[player] then
		local prev = lobbies[playerLobby[player]]
		if prev and prev.countdown then return end
		if prev then
			for i, p in ipairs(prev.players) do
				if p == player then
					table.remove(prev.players, i)
					break
				end
			end
			updateBillboard(prev)
			-- If the previous lobby is now empty, cancel its timer.
			if #prev.players == 0 then
				prev.cancelDeadline = nil
			end
			broadcastLobby(prev)
		end
		playerLobby[player] = nil
	end
	-- Walking into a lobby mid-countdown shouldn't add you — that party is locked.
	if lobby.countdown then return end
	table.insert(lobby.players, player)
	playerLobby[player] = lobby.id
	-- First arrival starts the cancel timer; subsequent arrivals leave it ticking.
	if not lobby.cancelDeadline then
		lobby.cancelDeadline = os.clock() + LobbyConfig.LOBBY_CANCEL_TIMEOUT
	end
	updateBillboard(lobby)
	broadcastLobby(lobby)
	if #lobby.players >= lobby.maxPlayers then
		task.spawn(startGame, lobby)
	end
end

local function removePlayerFromLobby(player: Player)
	local id = playerLobby[player]
	if not id then return end
	local lobby = lobbies[id]
	-- Hold players in the lobby through countdown — the teleport call needs them.
	if lobby and lobby.countdown then return end
	playerLobby[player] = nil
	if player.Parent then
		LobbyState:FireClient(player, nil)
	end
	if not lobby then return end
	for i, p in ipairs(lobby.players) do
		if p == player then
			table.remove(lobby.players, i)
			break
		end
	end
	if #lobby.players == 0 then
		lobby.cancelDeadline = nil
	end
	updateBillboard(lobby)
	broadcastLobby(lobby)
end

-- Return the lobby ID a player is currently standing inside (closest circle
-- within CIRCLE_RADIUS in the XZ plane), or nil if not in any circle.
local function detectCircleForPlayer(player: Player): number?
	local char = player.Character
	if not char then return nil end
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil end

	local pos = hrp.Position
	local bestId: number? = nil
	local bestDist = CIRCLE_RADIUS
	for id, lobby in pairs(lobbies) do
		local cp = lobby.circle.Position
		local dx = pos.X - cp.X
		local dz = pos.Z - cp.Z
		local d  = math.sqrt(dx * dx + dz * dz)
		if d < bestDist then
			bestDist = d
			bestId   = id
		end
	end
	return bestId
end

-- ── Circle registration ──────────────────────────────────────────────────────
-- LobbyRoom builds the circles in a sibling Script; load order between siblings
-- isn't guaranteed, so listen for tag-added too instead of only scanning once.

local function onCircleAdded(inst: Instance)
	if not inst:IsA("BasePart") then return end
	local id = inst:GetAttribute("CircleId") :: number?
	if not id or lobbies[id] then return end
	lobbies[id] = {
		id             = id,
		circle         = inst,
		maxPlayers     = 2,
		players        = {},
		private        = true,
		countdown      = false,
		cancelDeadline = nil,
		lastCancelSec  = nil,
	}
end

CollectionService:GetInstanceAddedSignal(PARTY_CIRCLE_TAG):Connect(onCircleAdded)
for _, inst in ipairs(CollectionService:GetTagged(PARTY_CIRCLE_TAG)) do
	onCircleAdded(inst)
end

-- ── Polling loop ─────────────────────────────────────────────────────────────
-- One loop handles three concerns: occupancy detection (who entered/left which
-- circle), cancel-timer expiry, and per-player LobbyState refresh so the popup
-- timer ticks down smoothly on the client.

task.spawn(function()
	while true do
		-- Occupancy diff.
		for _, player in ipairs(Players:GetPlayers()) do
			local detected = detectCircleForPlayer(player)
			-- If this player is cooling down on a circle they were just kicked
			-- from, ignore that specific circle until they step off it.
			local cooldownOn = playerCancelCooldown[player]
			if cooldownOn then
				if detected == cooldownOn then
					detected = nil
				else
					playerCancelCooldown[player] = nil
				end
			end
			if detected then
				addPlayerToLobby(player, lobbies[detected])
			elseif playerLobby[player] then
				removePlayerFromLobby(player)
			end
		end

		-- Cancel-timer expiry + 1Hz state refresh (so the popup timer ticks
		-- down smoothly). We only re-broadcast when the integer cancelIn has
		-- changed; everything else broadcasts inline from event handlers.
		local now = os.clock()
		for _, lobby in pairs(lobbies) do
			if lobby.cancelDeadline and not lobby.countdown and now >= lobby.cancelDeadline then
				resetLobby(lobby, true)
			elseif #lobby.players > 0 and lobby.cancelDeadline and not lobby.countdown then
				local cancelIn = math.max(0, math.ceil(lobby.cancelDeadline - now))
				if cancelIn ~= lobby.lastCancelSec then
					broadcastLobby(lobby)
				end
			end
		end

		task.wait(POLL_INTERVAL)
	end
end)

-- ── Remote handlers ──────────────────────────────────────────────────────────

PartyMaxDelta.OnServerEvent:Connect(function(player: Player, circleId: number, delta: number)
	local lobby = lobbies[circleId]
	if not lobby then return end
	if playerLobby[player] ~= circleId then return end
	if lobby.countdown then return end
	if type(delta) ~= "number" then return end
	local step = delta > 0 and 1 or -1
	local nextMax = math.clamp(lobby.maxPlayers + step, 1, LobbyConfig.MAX_LOBBY_SIZE)
	if nextMax == lobby.maxPlayers then return end
	if nextMax < #lobby.players then return end  -- can't shrink below current occupancy
	lobby.maxPlayers = nextMax
	updateBillboard(lobby)
	broadcastLobby(lobby)
	if #lobby.players >= lobby.maxPlayers then
		task.spawn(startGame, lobby)
	end
end)

PartyPrivateToggle.OnServerEvent:Connect(function(player: Player, circleId: number)
	local lobby = lobbies[circleId]
	if not lobby then return end
	if playerLobby[player] ~= circleId then return end
	if lobby.countdown then return end
	lobby.private = not lobby.private
	broadcastLobby(lobby)
end)

-- Manual start: any player in a lobby can press the popup's "Start Now" button
-- to kick off the countdown immediately, even if the lobby isn't full.
PartyStart.OnServerEvent:Connect(function(player: Player, circleId: number)
	local lobby = lobbies[circleId]
	if not lobby then return end
	if playerLobby[player] ~= circleId then return end
	if lobby.countdown then return end
	if #lobby.players == 0 then return end
	task.spawn(startGame, lobby)
end)

-- ── Player lifecycle ─────────────────────────────────────────────────────────

Players.PlayerRemoving:Connect(function(player)
	removePlayerFromLobby(player)
	playerCancelCooldown[player] = nil
end)

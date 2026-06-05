--!strict
-- GameManager.luau (ModuleScript)
-- Server-authoritative run lifecycle for Dungeon Sprint.
-- Public surface: GameManager.init(), GameManager.getState(), GameManager.getBestTime().
--
-- State machine (loops forever):
--   WAITING  — fewer than MAX_PLAYERS connected; idle.
--   STARTING — countdown running; cancels back to WAITING if a player leaves.
--   RUNNING  — dungeon generated, players spawned, timer ticking, win/lose checks live.
--   ENDED    — result announced to all clients; brief display window before CLEANUP.
--   CLEANUP  — destroy dungeon, stop darkness, respawn players in lobby; loops to WAITING.
--
-- Win: a living player Touches a CollectionService-tagged "ExitTile" part.
-- Lose: all living players are dead or have disconnected.
-- One player reaching the exit wins for the team. Disconnect counts as death.
--
-- Phase 4 (DungeonGenerator) and Phase 5 (DarknessManager) are pcall-guarded sibling
-- module requires that no-op when those modules don't exist yet.

local CollectionService = game:GetService("CollectionService")
local DataStoreService  = game:GetService("DataStoreService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService   = game:GetService("TeleportService")
local Workspace         = game:GetService("Workspace")

local Shared  = ReplicatedStorage:WaitForChild("Shared")
local Config  = require(Shared:WaitForChild("Config"))

local SwordHitbox = require(script.Parent:WaitForChild("SwordHitbox"))

-- Modular dungeon bridge. When MODE == "runs", GameManager builds and drives the
-- new ServerScriptService/Server/ModularDungeon instead of the legacy generator.
local ServerScriptService = game:GetService("ServerScriptService")
local USE_MODULAR = Config.MODULAR_DUNGEON ~= nil and Config.MODULAR_DUNGEON.MODE == "runs"

local _modularGen: any = nil
local _modularSpawner: any = nil
local function modularFolder(): Instance
	return ServerScriptService:WaitForChild("Server"):WaitForChild("ModularDungeon")
end
local function modularGen(): any
	if not _modularGen then
		_modularGen = require((modularFolder() :: any):WaitForChild("Generator"))
	end
	return _modularGen
end
local function modularSpawner(): any
	if not _modularSpawner then
		_modularSpawner = require((modularFolder() :: any):WaitForChild("Spawner"))
	end
	return _modularSpawner
end

-- DataStore handles are optional: in Studio without API services they throw at
-- construction, which would kill the entire module. Guard so the run loop still
-- works for offline testing; saveRunStats no-ops when these are nil.
local statsStore: DataStore? = nil
local bestTimesODS: OrderedDataStore? = nil
local totalRunsODS: OrderedDataStore? = nil
local totalKillsODS: OrderedDataStore? = nil
do
	local ok1, s = pcall(function() return DataStoreService:GetDataStore("DungeonSprintStats_v1") end)
	if ok1 then statsStore = s end
	local ok2, b = pcall(function() return DataStoreService:GetOrderedDataStore("BestTimes_v1") end)
	if ok2 then bestTimesODS = b end
	local ok3, t = pcall(function() return DataStoreService:GetOrderedDataStore("TotalRuns_v1") end)
	if ok3 then totalRunsODS = t end
	local ok4, k = pcall(function() return DataStoreService:GetOrderedDataStore("TotalKills_v1") end)
	if ok4 then totalKillsODS = k end
	if not (statsStore and bestTimesODS and totalRunsODS and totalKillsODS) then
		warn("[GameManager] DataStores unavailable — stats persistence disabled this session.")
	end
end

local WIN_HATCH_TAG = "WinHatch"
local WIN_GRATE_TAG = "WinGrate"
local SPECTATOR_CFRAME = CFrame.new(0, -500, 0)
-- TODO Phase 4: lobby CFrame should come from DungeonGenerator or Workspace.SpawnLocation.
local LOBBY_SPAWN_CFRAME = CFrame.new(0, 5, 0)

local STATE = {
	WAITING = "WAITING",
	STARTING = "STARTING",
	RUNNING = "RUNNING",
	ENDED = "ENDED",
}

type RunResult = {
	won: boolean,
	winner: Player?,
	runTime: number,
}

type DungeonGenResult = {
	spawnCFrame: CFrame,
	exitPart: BasePart?,
	wallStartCFrame: CFrame?,
}

local GameManager = {}

-- Module-scope state
local currentState: string = STATE.WAITING
local bestTime: number? = nil
local runStartTime: number? = nil
local winnerPlayer: Player? = nil
local livingPlayers: { [Player]: boolean } = {}
local runConnections: { RBXScriptConnection } = {}
local RunEndedEvent: RemoteEvent? = nil
local RunStateChangedEvent: RemoteEvent? = nil
local initialized = false
-- Pre-generated dungeon held between init and the first doRun. Lets joining
-- players see the dungeon immediately instead of the bare baseplate during the
-- WAITING + STARTING countdown phases. Set back to nil in cleanupRun so the
-- next loop iteration generates a fresh dungeon.
local currentDungeon: DungeonGenResult? = nil

--==========================================================
-- RemoteEvent setup
--==========================================================

-- (Re)use a RemoteEvent under ReplicatedStorage.Shared.
-- params: name
-- returns: the existing or newly-created RemoteEvent
local function getOrCreateSharedRemote(name: string): RemoteEvent
	local existing = Shared:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = Shared
	return event
end

--==========================================================
-- State transitions
--==========================================================

-- Update currentState and broadcast the change via RunStateChangedEvent.
-- startTime is supplied on the RUNNING transition so HUD clients can compute
-- elapsed time locally without per-tick server broadcasts.
-- params: newState, startTime
local function setState(newState: string, startTime: number?)
	currentState = newState
	if RunStateChangedEvent then
		RunStateChangedEvent:FireAllClients(newState, startTime)
	end
end

--==========================================================
-- Phase 4 / 5 stub bridges (pcall-guarded sibling requires)
--==========================================================

-- Try to require a sibling module by name. Returns the module table or nil.
-- Wrapped in pcall so a missing or broken sibling never crashes GameManager.
-- params: name
-- returns: module table, or nil
local function tryRequireSibling(name: string): { [string]: any }?
	local sibling = script.Parent:FindFirstChild(name)
	if not sibling then
		return nil
	end
	local ok, mod = pcall(require, sibling)
	if not ok or type(mod) ~= "table" then
		return nil
	end
	return mod
end

-- Call DungeonGenerator.generate() if it exists; otherwise return a default stub.
-- params: none
-- returns: DungeonGenResult — the entrance CFrame and (optionally) the exit Part
local function generateDungeon(): DungeonGenResult
	if USE_MODULAR then
		local ok, result = pcall(function()
			return modularGen().build()
		end)
		if ok and type(result) == "table" and typeof(result.spawnCFrame) == "CFrame" then
			return {
				spawnCFrame = result.spawnCFrame,
				exitPart = result.exitPart,
				wallStartCFrame = nil,
			}
		end
		warn("[GameManager] Modular dungeon build failed — using a bare spawn.")
		return { spawnCFrame = LOBBY_SPAWN_CFRAME, exitPart = nil }
	end

	local mod = tryRequireSibling("DungeonGenerator")
	if mod and type(mod.generate) == "function" then
		local ok, result = pcall(mod.generate)
		if ok and type(result) == "table" and typeof(result.spawnCFrame) == "CFrame" then
			return result
		end
	end
	return {
		spawnCFrame = LOBBY_SPAWN_CFRAME,
		exitPart = nil,
	}
end

-- Call DungeonGenerator.destroy() and resetLighting() if they exist. No-op otherwise.
-- Both happen in CLEANUP so the lobby returns to default lighting between runs.
local function cleanupDungeon()
	if USE_MODULAR then
		pcall(function()
			modularGen().destroy()
		end)
		pcall(function()
			modularGen().resetLighting()
		end)
		return
	end

	local mod = tryRequireSibling("DungeonGenerator")
	if not mod then
		return
	end
	if type(mod.destroy) == "function" then
		pcall(mod.destroy)
	end
	if type(mod.resetLighting) == "function" then
		pcall(mod.resetLighting)
	end
end

-- Call DungeonGenerator.setDungeonLighting() if it exists. No-op otherwise.
-- Invoked from doRun() right after generation so the dungeon atmosphere applies
-- before players are teleported in.
local function setDungeonLighting()
	if USE_MODULAR then
		pcall(function()
			modularGen().applyLighting()
		end)
		return
	end

	local mod = tryRequireSibling("DungeonGenerator")
	if mod and type(mod.setDungeonLighting) == "function" then
		pcall(mod.setDungeonLighting)
	end
end

-- Call DarknessManager.start(center, exitPosition) if it exists. No-op otherwise.
-- center is the spawn world position; exitPosition is the exit Part's world position.
-- DarknessManager uses both to place the initial circle origin and pick a shrink target.
local function startDarkness(center: Vector3, exitPosition: Vector3)
	local mod = tryRequireSibling("DarknessManager")
	if mod and type(mod.start) == "function" then
		pcall(mod.start, center, exitPosition)
	end
end

-- Call DarknessManager.stop() if it exists. No-op otherwise.
local function stopDarkness()
	local mod = tryRequireSibling("DarknessManager")
	if mod and type(mod.stop) == "function" then
		pcall(mod.stop)
	end
end

-- Generate the dungeon if one isn't already standing. Called once at init so
-- arriving players land in a fully-built dungeon, and again at the top of doRun
-- so a fresh post-cleanup iteration gets a new layout.
local function ensureDungeon()
	if currentDungeon then return end
	currentDungeon = generateDungeon()
	setDungeonLighting()
end

-- Load the player's character (CharacterAutoLoads is off; see init) and pivot
-- them onto the dungeon spawn before they're ever shown. Without this, the
-- player would briefly see the baseplate / world origin while the dungeon waits
-- for the run to start.
local function pivotIntoDungeon(player: Player)
	local dungeon = currentDungeon
	if not dungeon then return end
	if not player.Character then
		player:LoadCharacter()
	end
	local char = player.Character or player.CharacterAdded:Wait()
	if char then
		char:PivotTo(dungeon.spawnCFrame)
	end
end

--==========================================================
-- Helpers
--==========================================================

-- Track a connection so it can be disconnected at run-end. Connections registered here
-- only live for the current run.
local function trackConn(conn: RBXScriptConnection)
	table.insert(runConnections, conn)
end

-- Disconnect every per-run connection. Called at the tail of doRun().
local function clearConnections()
	for _, conn in ipairs(runConnections) do
		conn:Disconnect()
	end
	table.clear(runConnections)
end

-- Return a CFrame for the lobby spawn. Prefers Workspace.SpawnLocation if one exists,
-- otherwise falls back to the LOBBY_SPAWN_CFRAME constant.
local function getLobbyCFrame(): CFrame
	local spawnLoc = Workspace:FindFirstChildOfClass("SpawnLocation")
	if spawnLoc then
		return spawnLoc.CFrame * CFrame.new(0, 5, 0)
	end
	return LOBBY_SPAWN_CFRAME
end

-- Move a dead player's character under the map after a brief delay so the death animation
-- plays first. Guards against firing after RUNNING ends or after cleanup has respawned
-- the player (in which case player.Character no longer matches the dead body).
-- params: player, deadChar
local function makeSpectator(player: Player, deadChar: Model)
	task.wait(0.5)
	if currentState ~= STATE.RUNNING then
		return
	end
	if player.Character ~= deadChar then
		return
	end
	if deadChar.Parent then
		deadChar:PivotTo(SPECTATOR_CFRAME)
	end
end

--==========================================================
-- WAITING
--==========================================================

-- Yield until MAX_PLAYERS players are connected.
local function waitForPlayers()
	while #Players:GetPlayers() < Config.GAME.MAX_PLAYERS do
		task.wait(0.5)
	end
end

--==========================================================
-- STARTING
--==========================================================

-- Countdown that cancels back to WAITING if a player leaves.
-- params: none
-- returns: true if countdown completed with MAX_PLAYERS present, false if cancelled
local function doCountdown(): boolean
	local elapsed = 0
	local tick = 0.25
	while elapsed < Config.GAME.COUNTDOWN_DURATION do
		task.wait(tick)
		elapsed += tick
		if #Players:GetPlayers() < Config.GAME.MAX_PLAYERS then
			return false
		end
	end
	return true
end

--==========================================================
-- RUNNING — death, exit, disconnect hooks
--==========================================================

-- Hook a single player's death. On death, marks the player non-living, moves their
-- corpse to spectator, and fires runDoneSignal if no living players remain.
local function hookPlayerDeath(player: Player, runDoneSignal: BindableEvent)
	local char = player.Character
	if not char then
		return
	end
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local conn: RBXScriptConnection? = nil
	conn = humanoid.Died:Connect(function()
		if conn then
			conn:Disconnect()
		end
		if currentState ~= STATE.RUNNING then
			return
		end
		if not livingPlayers[player] then
			return
		end

		livingPlayers[player] = nil
		local deadChar = player.Character
		if deadChar then
			task.spawn(makeSpectator, player, deadChar)
		end

		if next(livingPlayers) == nil then
			runDoneSignal:Fire()
		end
	end)
	if conn then
		trackConn(conn)
	end
end

-- Wire up the two-step win sequence built by DungeonGenerator.
-- Step 1: player opens the hatch (press E) → hatch swings open, revealing the shaft.
-- Step 2: player climbs down the TrussPart ladder and holds E at the sewer grate → win fires.
-- params: runDoneSignal
local function hookWinSequence(runDoneSignal: BindableEvent)
	-- Step 1 — Hatch open
	for _, inst in ipairs(CollectionService:GetTagged(WIN_HATCH_TAG)) do
		if not inst:IsA("BasePart") then continue end
		local hatch = inst :: BasePart
		local prompt = hatch:FindFirstChildOfClass("ProximityPrompt")
		if not prompt then continue end

		trackConn(prompt.Triggered:Connect(function(_trigPlayer: Player)
			if currentState ~= STATE.RUNNING then return end
			prompt.Enabled   = false
			hatch.CanCollide = false
			-- Pivot from the +Z edge so the free edge swings down into the shaft.
			-- Formula: oldCF * hingeOffset * rotation * hingeOffset:Inverse()
			-- rotates around a local offset point rather than the part's centre.
			local halfDepth = hatch.Size.Z / 2
			local hingeOff  = CFrame.new(0, 0, halfDepth)
			hatch.CFrame    = hatch.CFrame * hingeOff * CFrame.Angles(-math.pi / 2, 0, 0) * hingeOff:Inverse()
		end))
	end

	-- Step 2 — Sewer grate (hold E → win)
	for _, inst in ipairs(CollectionService:GetTagged(WIN_GRATE_TAG)) do
		local prompt = inst:FindFirstChildOfClass("ProximityPrompt")
		if not prompt then continue end

		trackConn(prompt.Triggered:Connect(function(trigPlayer: Player)
			if currentState ~= STATE.RUNNING then return end
			if winnerPlayer then return end
			if not livingPlayers[trigPlayer] then return end
			winnerPlayer = trigPlayer
			runDoneSignal:Fire()
		end))
	end
end

-- Disconnect mid-run counts as elimination. If the disconnecting player was the last
-- living one, the run ends in a wipe.
local function hookDisconnects(runDoneSignal: BindableEvent)
	local conn = Players.PlayerRemoving:Connect(function(player)
		if currentState ~= STATE.RUNNING then
			return
		end
		if not livingPlayers[player] then
			return
		end
		livingPlayers[player] = nil
		if next(livingPlayers) == nil then
			runDoneSignal:Fire()
		end
	end)
	trackConn(conn)
end

-- Drive a single run from dungeon-gen through win/wipe resolution.
-- params: none
-- returns: RunResult — { won, winner, runTime }
local function doRun(): RunResult
	winnerPlayer = nil
	livingPlayers = {}
	runStartTime = os.clock()
	SwordHitbox.resetKills()  -- fresh run; kills don't carry over (Studio loop)
	setState(STATE.RUNNING, runStartTime)

	ensureDungeon()
	local dungeon = currentDungeon
	if not dungeon then
		return { won = false, winner = nil, runTime = 0 }
	end

	-- Spawn every connected player at the dungeon entrance. CharacterAutoLoads is
	-- already false (set in init), and PlayerAdded → pivotIntoDungeon has pre-pivoted
	-- anyone who joined during WAITING/STARTING — this loop is a safety net for races
	-- and the in-place Studio fallback where players cycle through cleanupRun.
	for _, player in ipairs(Players:GetPlayers()) do
		if not player.Character then
			player:LoadCharacter()
			player.CharacterAdded:Wait()
		end
		local char = player.Character
		if char then
			char:PivotTo(dungeon.spawnCFrame)
			livingPlayers[player] = true
		end
	end

	-- Edge case: nobody spawned successfully. Avoid hanging the loop forever.
	if next(livingPlayers) == nil then
		return { won = false, winner = nil, runTime = 0 }
	end

	local runDoneSignal = Instance.new("BindableEvent")

	for player in pairs(livingPlayers) do
		hookPlayerDeath(player, runDoneSignal)
	end

	hookWinSequence(runDoneSignal)

	hookDisconnects(runDoneSignal)

	-- Populate the dungeon with monsters read from the room tags (modular only).
	if USE_MODULAR then
		local dungeonFolder = Workspace:FindFirstChild("Dungeon")
		if dungeonFolder then
			pcall(function()
				modularSpawner().spawnForDungeon(dungeonFolder, Random.new())
			end)
		end
	end

	local exitPos = dungeon.exitPart and dungeon.exitPart.Position or dungeon.spawnCFrame.Position
	startDarkness(dungeon.spawnCFrame.Position, exitPos)

	runDoneSignal.Event:Wait()

	stopDarkness()
	clearConnections()
	runDoneSignal:Destroy()

	local runTime = os.clock() - (runStartTime or os.clock())
	return {
		won = winnerPlayer ~= nil,
		winner = winnerPlayer,
		runTime = runTime,
	}
end

--==========================================================
-- Stats persistence
--==========================================================

-- Write run stats to DataStore for every connected player.
-- Called async via task.spawn so it never blocks the state machine.
-- No-ops if DataStore handles weren't available at module load (Studio without API).
-- params:
--   result      — RunResult from doRun()
--   killsByUser — { [userId]: number } captured synchronously in announceResult
--                 (the next run's resetKills() would otherwise zero them out
--                 before this async writer finishes).
local function saveRunStats(result: RunResult, killsByUser: { [number]: number })
	if not (statsStore and bestTimesODS and totalRunsODS and totalKillsODS) then
		return
	end
	local runMs = math.floor(result.runTime * 1000)

	for _, player in ipairs(Players:GetPlayers()) do
		local userId = player.UserId
		local key    = "pstats_" .. userId
		local kills  = killsByUser[userId] or 0

		pcall(function()
			-- Merge into existing record.
			(statsStore :: DataStore):UpdateAsync(key, function(old)
				local data = (type(old) == "table") and old or { totalRuns = 0, totalKills = 0 }
				data.totalRuns  = (data.totalRuns  or 0) + 1
				data.totalKills = (data.totalKills or 0) + kills

				if result.won and result.winner == player then
					if data.bestTime == nil or runMs < data.bestTime then
						data.bestTime = runMs
					end
				end
				return data
			end)
		end)

		pcall(function()
			(totalRunsODS :: OrderedDataStore):SetAsync(tostring(userId),
				(function()
					local ok, v = pcall(function() return (totalRunsODS :: OrderedDataStore):GetAsync(tostring(userId)) end)
					return (ok and type(v) == "number" and v or 0) + 1
				end)())
		end)

		if kills > 0 then
			pcall(function()
				(totalKillsODS :: OrderedDataStore):SetAsync(tostring(userId),
					(function()
						local ok, v = pcall(function() return (totalKillsODS :: OrderedDataStore):GetAsync(tostring(userId)) end)
						return (ok and type(v) == "number" and v or 0) + kills
					end)())
			end)
		end

		if result.won and result.winner == player then
			pcall(function()
				local ok, cur = pcall(function() return (bestTimesODS :: OrderedDataStore):GetAsync(tostring(userId)) end)
				if not ok or cur == nil or runMs < cur then
					(bestTimesODS :: OrderedDataStore):SetAsync(tostring(userId), runMs)
				end
			end)
		end
	end
end

--==========================================================
-- ENDED
--==========================================================

-- Update best time on a win, then notify clients and print a server-side placeholder
-- (the real HUD lands in Phase 6).
local function announceResult(result: RunResult)
	if result.won and (bestTime == nil or result.runTime < bestTime) then
		bestTime = result.runTime
	end

	print(string.format(
		"[GameManager] Run ended. won=%s winner=%s time=%.2fs best=%s",
		tostring(result.won),
		result.winner and result.winner.Name or "none",
		result.runTime,
		bestTime and string.format("%.2fs", bestTime) or "n/a"
	))

	if RunEndedEvent then
		RunEndedEvent:FireAllClients({
			won = result.won,
			winner = result.winner,
			runTime = result.runTime,
			bestTime = bestTime,
		})
	end

	-- Snapshot kills now (synchronously) because the next run's resetKills()
	-- can fire before the async DataStore writer below finishes.
	local killsByUser: { [number]: number } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		killsByUser[player.UserId] = SwordHitbox.getKills(player)
	end

	task.spawn(saveRunStats, result, killsByUser)
end

--==========================================================
-- CLEANUP
--==========================================================

-- Tear down whatever Phase 4/5 deposited into Workspace, then either teleport
-- players back to the lobby place (if PLACE_IDS.LOBBY is set) or respawn them
-- in-place as a fallback for local testing.
-- TeleportData carries the just-finished run's result so the lobby can show a
-- results banner without waiting for the DataStore round-trip.
local function cleanupRun(result: RunResult)
	cleanupDungeon()
	currentDungeon = nil  -- next ensureDungeon() will build a fresh layout

	-- CharacterAutoLoads stays false (set in init). The fallback path below manually
	-- LoadCharacters dead players; living ones just get pivoted to the lobby spawn.
	local connected = Players:GetPlayers()
	if Config.PLACE_IDS.LOBBY ~= 0 and #connected > 0 then
		local survivorIds: { number } = {}
		for player in pairs(livingPlayers) do
			table.insert(survivorIds, player.UserId)
		end

		-- Per-player kill counts for the lobby to compute coin rewards. String
		-- keys because TeleportData serialises through JSON, which coerces
		-- integer keys to strings on the receiving side anyway.
		local killsByUserId: { [string]: number } = {}
		for _, player in ipairs(connected) do
			killsByUserId[tostring(player.UserId)] = SwordHitbox.getKills(player)
		end

		local opts = Instance.new("TeleportOptions")
		opts:SetTeleportData({
			fromDungeon  = true,
			won          = result.won,
			winnerUserId = result.winner and result.winner.UserId or nil,
			runTimeMs    = math.floor(result.runTime * 1000),
			survivorIds  = survivorIds,
			kills        = killsByUserId,
		})
		pcall(function()
			TeleportService:TeleportAsync(Config.PLACE_IDS.LOBBY, connected, opts)
		end)
	else
		-- Fallback: respawn in place (local Studio testing without real place IDs).
		local lobbyCFrame = getLobbyCFrame()
		for _, player in ipairs(connected) do
			local char = player.Character
			local hum  = char and char:FindFirstChildOfClass("Humanoid")
			if not char or not hum or hum.Health <= 0 then
				player:LoadCharacter()
			else
				char:PivotTo(lobbyCFrame)
			end
		end
	end

	runStartTime  = nil
	winnerPlayer  = nil
	livingPlayers = {}
end

--==========================================================
-- Master loop
--==========================================================

-- Forever-looping state machine. Each iteration is one complete run cycle.
local function gameLoop()
	while true do
		setState(STATE.WAITING)
		waitForPlayers()

		setState(STATE.STARTING)
		local startedOk = doCountdown()
		if not startedOk then
			continue
		end

		-- doRun() calls setState(RUNNING, runStartTime) internally so the
		-- broadcast carries the run's start timestamp for the HUD timer.
		local result = doRun()

		setState(STATE.ENDED)
		announceResult(result)
		task.wait(Config.GAME.END_DISPLAY_DURATION)
		cleanupRun(result)
	end
end

--==========================================================
-- Public API
--==========================================================

-- Wire up the RunEndedEvent and kick off the master state loop.
-- Safe to call multiple times; subsequent calls are no-ops.
-- params: none
-- returns: nothing
function GameManager.init()
	if initialized then
		return
	end
	initialized = true

	RunEndedEvent = getOrCreateSharedRemote("RunEndedEvent")
	RunStateChangedEvent = getOrCreateSharedRemote("RunStateChanged")

	-- Look-and-feel mode: let the new ModularDungeon own Workspace/Dungeon and just
	-- drop players into it. We skip the entire run loop (and therefore the old
	-- dungeon build + darkness), so nothing overwrites the modular layout. Set
	-- Config.MODULAR_DUNGEON.MODE = "runs" for the full game loop instead.
	if Config.MODULAR_DUNGEON and Config.MODULAR_DUNGEON.MODE == "standalone" then
		Players.CharacterAutoLoads = false
		local function freeRoam(player: Player)
			-- Wait briefly for the modular dungeon to publish its entrance spawn.
			local spawnCF: CFrame? = nil
			for _ = 1, 50 do
				local attr = Workspace:GetAttribute("ModularDungeonSpawn")
				if typeof(attr) == "CFrame" then
					spawnCF = attr
					break
				end
				task.wait(0.1)
			end
			player:LoadCharacter()
			local char = player.Character or player.CharacterAdded:Wait()
			if char and spawnCF then
				char:PivotTo(spawnCF)
			end
		end
		Players.PlayerAdded:Connect(freeRoam)
		for _, p in ipairs(Players:GetPlayers()) do
			task.spawn(freeRoam, p)
		end
		setState(STATE.WAITING)
		print("[GameManager] MODE=standalone — modular dungeon look-and-feel mode; run loop disabled.")
		return
	end

	-- Disable auto-load so arriving players don't briefly spawn at the world
	-- origin / on the default baseplate. We manually LoadCharacter + pivot them
	-- onto the dungeon spawn in pivotIntoDungeon, which fires from PlayerAdded.
	Players.CharacterAutoLoads = false

	-- Pre-build the dungeon NOW, before any player arrives, so the geometry is
	-- in place the instant the lobby teleport delivers them. Without this, players
	-- saw the bare baseplate for the full COUNTDOWN_DURATION (~5s).
	ensureDungeon()

	Players.PlayerAdded:Connect(pivotIntoDungeon)
	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(pivotIntoDungeon, p)
	end

	task.spawn(gameLoop)
end

-- Read-only accessor for the current state machine value.
-- returns: one of STATE.* string literals
function GameManager.getState(): string
	return currentState
end

-- Read-only accessor for the in-memory best run time (nil if no win yet this session).
-- returns: best time in seconds, or nil
function GameManager.getBestTime(): number?
	return bestTime
end

return GameManager

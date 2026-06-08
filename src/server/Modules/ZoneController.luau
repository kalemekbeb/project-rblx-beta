--!strict
-- ZoneController.luau (ModuleScript)
-- Server-authoritative, phase-based battle-royale kill zone. Replaces the old
-- DarknessManager's continuous shrink with a PAUSE → SHRINK → … → FINAL lifecycle
-- driven by Config.ZONE.PHASES:
--   • PAUSE  — the circle is stationary; a randomized NEXT circle (fully contained
--              inside the current one) is previewed so players can reposition.
--   • SHRINK — the circle smoothly lerps (center + radius) onto that pending target.
--   • FINAL  — the circle stays put forever at minimum size.
-- Players outside the circle take per-phase DoT (5 → 10 → 20 → 50), routed through
-- PlayerLoadout.applyDamage so armour reduction applies (same as before).
--
-- It broadcasts TWO remotes every tick:
--   • "ZoneUpdated"     — rich payload the mini-map needs (phase, timer, next circle).
--   • "DarknessUpdated" — the legacy (center, radius) the existing in-world
--                         DarknessEffect.client.luau already renders, so the 3D
--                         barrier/fog keeps working UNCHANGED.
--
-- Public surface (drop-in compatible with the old DarknessManager so GameManager's
-- hook is unchanged): ZoneController.start(center, exitPosition) / ZoneController.stop().
-- A `generation` counter guards against a stale task surviving stop()+start().

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared        = ReplicatedStorage:WaitForChild("Shared")
local Config        = require(Shared:WaitForChild("Config"))
local PlayerLoadout    = require(script.Parent:WaitForChild("PlayerLoadout"))
local ZoneMath         = require(script.Parent:WaitForChild("ZoneMath"))
local ExtractionPortal = require(script.Parent:WaitForChild("ExtractionPortal"))

-- Clients read math.huge radius (DarknessUpdated) / phaseType "cleared" (ZoneUpdated)
-- as "zone gone — clear visuals".
local CLEAR_SENTINEL_RADIUS = math.huge

local ZoneController = {}

local ZoneUpdatedEvent: RemoteEvent? = nil
local DarknessUpdatedEvent: RemoteEvent? = nil
local active = false
local generation = 0

-- (Re)use a RemoteEvent under ReplicatedStorage.Shared (same helper as before).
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

-- The dungeon's world-space center, derived from the published Dungeon attributes
-- (GridSize / RoomSize) — the same ones the mini-map reads. The zone starts here so
-- it covers the whole map. Falls back to `fallback` if the dungeon isn't found.
-- params: fallback (Vector3)
-- returns: (number, number) — center X, Z
local function dungeonCenterXZ(fallback: Vector3): (number, number)
	local dungeon = workspace:FindFirstChild("Dungeon")
	if dungeon then
		local grid = dungeon:GetAttribute("GridSize")
		local room = dungeon:GetAttribute("RoomSize")
		if typeof(grid) == "number" and typeof(room) == "number" then
			local c = ((grid - 1) / 2) * room
			return c, c
		end
	end
	return fallback.X, fallback.Z
end

-- Apply DoT to every living player whose root part is outside the circle.
-- params: cx, cz, radius — circle; dps — damage/second for this phase; dt — tick seconds
-- returns: living-player count (for the debug log)
local function damageOutside(cx: number, cz: number, radius: number, dps: number, dt: number): number
	local living = 0
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		if not char then
			continue
		end
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			-- Dead / respawning: never apply zone damage.
			continue
		end
		living += 1
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") and dps > 0 then
			local pos = (hrp :: BasePart).Position
			if ZoneMath.isOutside(pos.X, pos.Z, cx, cz, radius) then
				PlayerLoadout.applyDamage(humanoid, dps * dt)
			end
		end
	end
	return living
end

-- Push the current zone state to all clients on both remotes.
-- nextX/nextZ/nextRadius are nil except during PAUSE (drives the white preview ring).
local function broadcast(
	y: number,
	cx: number, cz: number, radius: number,
	nextX: number?, nextZ: number?, nextRadius: number?,
	phaseType: string, timeRemaining: number, phaseIndex: number
)
	local currentCenter = Vector3.new(cx, y, cz)
	if ZoneUpdatedEvent then
		ZoneUpdatedEvent:FireAllClients({
			currentCenter = currentCenter,
			currentRadius = radius,
			nextCenter = if nextX then Vector3.new(nextX, y, nextZ :: number) else nil,
			nextRadius = nextRadius,
			phaseType = phaseType,
			timeRemaining = timeRemaining,
			phaseIndex = phaseIndex,
		})
	end
	if DarknessUpdatedEvent then
		DarknessUpdatedEvent:FireAllClients(currentCenter, radius)
	end
end

-- Begin the zone lifecycle for a run. Idempotent while active. After START_DELAY the
-- circle starts centered on the dungeon at INITIAL_RADIUS and walks the phase table.
-- params: center       — reference position (spawnCFrame.Position); supplies the Y plane
--                        and the fallback center if the dungeon can't be measured.
--         exitPosition — kept for signature parity with the old DarknessManager (unused
--                        now that the zone collapses on the dungeon center, not the exit).
function ZoneController.start(center: Vector3, exitPosition: Vector3)
	if active then
		return
	end
	active = true
	generation += 1
	local myGen = generation

	ZoneUpdatedEvent = getOrCreateSharedRemote("ZoneUpdated")
	DarknessUpdatedEvent = getOrCreateSharedRemote("DarknessUpdated")

	task.spawn(function()
		task.wait(Config.ZONE.START_DELAY)
		if myGen ~= generation then
			return
		end

		local phases = Config.ZONE.PHASES
		local interval = 1 / math.max(1, Config.ZONE.BROADCAST_HZ)
		local rng = Random.new()
		local y = center.Y

		-- Initial circle: centered on the dungeon, covering most of the map.
		local curX, curZ = dungeonCenterXZ(center)
		local curR = Config.ZONE.INITIAL_RADIUS

		-- Pending target rolled during a PAUSE and consumed by the next SHRINK.
		local pendX, pendZ, pendR = curX, curZ, curR

		local lastPrint = os.clock()
		local function maybeLog(phaseType: string, phaseIndex: number, living: number)
			local now = os.clock()
			if now - lastPrint >= 1 then
				lastPrint = now
				print(string.format(
					"[ZoneController] phase=%d/%s center=(%.1f,%.1f) radius=%.1f living=%d",
					phaseIndex, phaseType, curX, curZ, curR, living
				))
			end
		end

		for phaseIndex, phase in ipairs(phases) do
			if myGen ~= generation then
				return
			end
			local phaseType = phase.type
			local dps = phase.dps or 0

			if phaseType == "final" then
				-- The zone has fully collapsed: raise the extraction pillar at the
				-- final-zone centre so players can escape with their loot.
				ExtractionPortal.spawn(Vector3.new(curX, y, curZ))
				-- Stationary forever (until stop()).
				while myGen == generation do
					broadcast(y, curX, curZ, curR, nil, nil, nil, "final", 0, phaseIndex)
					local living = damageOutside(curX, curZ, curR, dps, interval)
					maybeLog("final", phaseIndex, living)
					task.wait(interval)
				end
				return
			elseif phaseType == "pause" then
				-- Roll the upcoming (contained) target and preview it.
				pendR = phase.nextRadius or curR
				pendX, pendZ = ZoneMath.randomNextCircle(curX, curZ, curR, pendR, rng)
				local elapsed = 0
				while myGen == generation and elapsed < phase.duration do
					broadcast(y, curX, curZ, curR, pendX, pendZ, pendR, "pause", phase.duration - elapsed, phaseIndex)
					local living = damageOutside(curX, curZ, curR, dps, interval)
					maybeLog("pause", phaseIndex, living)
					task.wait(interval)
					elapsed += interval
				end
			elseif phaseType == "shrink" then
				-- Lerp current → pending over the phase; hide the preview ring.
				local sx, sz, sr = curX, curZ, curR
				local elapsed = 0
				while myGen == generation and elapsed < phase.duration do
					local t = elapsed / phase.duration
					curX, curZ, curR = ZoneMath.lerpCircle(sx, sz, sr, pendX, pendZ, pendR, t)
					broadcast(y, curX, curZ, curR, nil, nil, nil, "shrink", phase.duration - elapsed, phaseIndex)
					local living = damageOutside(curX, curZ, curR, dps, interval)
					maybeLog("shrink", phaseIndex, living)
					task.wait(interval)
					elapsed += interval
				end
				curX, curZ, curR = pendX, pendZ, pendR
			end
		end
	end)
end

-- End the zone lifecycle. Stops the loop, resets state, and broadcasts the clear
-- sentinel on both remotes so clients drop all visuals. Idempotent.
function ZoneController.stop()
	if not active then
		return
	end
	active = false
	generation += 1

	-- Remove the extraction pillar/portal if the run ended before/while it was up.
	ExtractionPortal.despawn()

	if ZoneUpdatedEvent then
		ZoneUpdatedEvent:FireAllClients({
			currentCenter = Vector3.zero,
			currentRadius = CLEAR_SENTINEL_RADIUS,
			nextCenter = nil,
			nextRadius = nil,
			phaseType = "cleared",
			timeRemaining = 0,
			phaseIndex = 0,
		})
	end
	if DarknessUpdatedEvent then
		DarknessUpdatedEvent:FireAllClients(Vector3.zero, CLEAR_SENTINEL_RADIUS)
	end
end

return ZoneController

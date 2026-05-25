--!strict
-- DarknessManager.luau (ModuleScript)
-- Server-authoritative shrinking-circle kill zone. A circular safe zone in the
-- XZ plane starts at a random point in the spawn-side 60% of the dungeon, then
-- drifts toward the exit each tick while its radius contracts. Players outside
-- the circle receive DoT damage per tick.
--
-- Public surface:
--   DarknessManager.start(center, exitPosition) — begin a run's darkness lifecycle
--   DarknessManager.stop()                      — end it (broadcasts sentinel to clients)
--
-- A `generation` counter guards against a stale task waking up after stop()
-- has been called and a fresh start() has begun a new run.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared        = ReplicatedStorage:WaitForChild("Shared")
local Config        = require(Shared:WaitForChild("Config"))
local PlayerLoadout = require(script.Parent:WaitForChild("PlayerLoadout"))

-- Sentinel radius broadcast on stop(). Clients interpret math.huge as "zone
-- cleared" — the same convention as the old wallX sentinel.
local CLEAR_SENTINEL_RADIUS = math.huge

local DarknessManager = {}

local DarknessUpdatedEvent: RemoteEvent? = nil
local active = false
local generation = 0
local currentCenter: Vector3? = nil
local currentRadius: number? = nil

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

-- One darkness tick: drift the circle center toward the exit, shrink the radius,
-- broadcast updated state, and deal DoT to any living player outside the circle.
-- params: exitPosition, rate, interval
-- returns: living-player count after this tick
local function tick(exitPosition: Vector3, rate: number, interval: number): number
	local center = currentCenter :: Vector3
	local radius = currentRadius :: number

	local delta = exitPosition - center
	if delta.Magnitude > 0.01 then
		currentCenter = center + delta.Unit * rate * interval
	else
		currentCenter = exitPosition
	end
	currentRadius = math.max(Config.DARKNESS.MIN_RADIUS, radius - rate * interval)

	if DarknessUpdatedEvent then
		DarknessUpdatedEvent:FireAllClients(currentCenter, currentRadius)
	end

	local livingCount = 0
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		if not char then
			continue
		end
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			continue
		end
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if not hrp or not hrp:IsA("BasePart") then
			-- Alive but root part missing — count them but can't check position yet.
			livingCount += 1
			continue
		end
		local hrpPos = (hrp :: BasePart).Position
		if (hrpPos - (currentCenter :: Vector3)).Magnitude > (currentRadius :: number) then
			-- Routed so armour damageMultiplier applies to the darkness DoT too.
			PlayerLoadout.applyDamage(humanoid, Config.DARKNESS.DOT_DAMAGE)
		else
			livingCount += 1
		end
	end

	return livingCount
end

-- Begin the darkness lifecycle for a run. Idempotent: a second call while active
-- is a no-op. The circle's initial origin is picked at t ∈ [0.0, 0.6] lerped
-- from center toward exitPosition, keeping the origin in the spawn-side 60% of
-- the dungeon. Initial radius guarantees the exit tile is inside the safe zone.
-- params: center       — dungeon reference point; pass spawnCFrame.Position
--         exitPosition — world position of the exit Part
function DarknessManager.start(center: Vector3, exitPosition: Vector3)
	if active then
		return
	end
	active = true
	generation += 1
	local myGen = generation

	DarknessUpdatedEvent = getOrCreateSharedRemote("DarknessUpdated")

	task.spawn(function()
		task.wait(Config.DARKNESS.START_DELAY)
		if myGen ~= generation then
			return
		end

		local t = math.random(0, 60) / 100
		local origin = center:Lerp(exitPosition, t)
		currentCenter = origin
		currentRadius = (exitPosition - origin).Magnitude + Config.DARKNESS.INITIAL_RADIUS_BUFFER

		local interval = Config.DARKNESS.KILL_CHECK_INTERVAL
		local rate = Config.DARKNESS.SHRINK_RATE
		local lastPrintTime = os.clock()

		while myGen == generation do
			local livingCount = tick(exitPosition, rate, interval)

			local now = os.clock()
			if now - lastPrintTime >= 1 then
				lastPrintTime = now
				print(string.format(
					"[DarknessManager] center=(%.1f,%.1f,%.1f) radius=%.1f livingPlayers=%d",
					(currentCenter :: Vector3).X,
					(currentCenter :: Vector3).Y,
					(currentCenter :: Vector3).Z,
					currentRadius :: number,
					livingCount
				))
			end

			task.wait(interval)
		end
	end)
end

-- End the darkness lifecycle. Stops the loop, resets state, and broadcasts the
-- sentinel (radius = math.huge) so clients know to clear their visuals.
-- Idempotent.
function DarknessManager.stop()
	if not active then
		return
	end
	active = false
	generation += 1
	currentCenter = nil
	currentRadius = nil

	if DarknessUpdatedEvent then
		DarknessUpdatedEvent:FireAllClients(Vector3.zero, CLEAR_SENTINEL_RADIUS)
	end
end

return DarknessManager

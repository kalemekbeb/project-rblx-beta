--!strict
-- DarknessManager.luau (ModuleScript)
-- Server-authoritative shrinking-kill-zone manager. The "darkness" is a vertical
-- plane that sweeps east along +X. Any living player whose HumanoidRootPart.X
-- is less than the plane's current X is killed instantly.
--
-- Public surface:
--   DarknessManager.start(spawnCFrame) — begin a run's darkness lifecycle
--   DarknessManager.stop()             — end it (broadcasts a sentinel to clients)
--
-- Phase 5 has no visual: the wall is purely a number broadcast over the
-- DarknessUpdated RemoteEvent (under ReplicatedStorage.Shared). Phase 6's HUD
-- owns the client-side rendering.
--
-- A `generation` counter guards against a stale task waking up after stop()
-- has been called and a fresh start() has begun a new run. The current
-- GameManager flow can't trigger this race (run-to-run gap exceeds START_DELAY)
-- but the guard is cheap insurance against future Config tuning.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

-- Sentinel value broadcast on stop(). Trailing nil arguments don't survive
-- RemoteEvent serialization reliably, so we use math.huge instead — a wall
-- "infinitely far away" reads naturally as "no darkness."
local CLEAR_SENTINEL = math.huge

local DarknessManager = {}

local DarknessUpdatedEvent: RemoteEvent? = nil
local active = false
local generation = 0
local wallX: number? = nil
local wallPart: Part? = nil

-- (Re)use a RemoteEvent under ReplicatedStorage.Shared. Same pattern as the
-- other systems' shared events.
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

-- One darkness tick: advance the wall by rate*interval, broadcast the new X,
-- and instakill any living player whose HRP is now behind it. Synchronous (no
-- yields), so stop() cannot preempt mid-tick.
-- params: rate, interval
-- returns: living-player count after this tick (used for the test print)
local function tick(rate: number, interval: number): number
	wallX = (wallX :: number) + rate * interval

	if DarknessUpdatedEvent then
		DarknessUpdatedEvent:FireAllClients(wallX)
	end

	if wallPart then
		wallPart.CFrame = CFrame.new(wallX :: number, 0, 0)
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
			-- Alive but root part missing — count them but can't kill them yet.
			livingCount += 1
			continue
		end
		if hrp.Position.X < (wallX :: number) then
			humanoid:TakeDamage(Config.DARKNESS.DOT_DAMAGE)
		else
			livingCount += 1
		end
	end

	return livingCount
end

-- Begin the darkness lifecycle for a run. Idempotent: a second call while
-- active is a no-op. Spawns a single task that waits START_DELAY, then ticks
-- every KILL_CHECK_INTERVAL until stop() is called.
-- params: spawnCFrame — the dungeon entrance CFrame; the wall's initial X is
--   spawnCFrame.X + Config.DARKNESS.INITIAL_OFFSET
function DarknessManager.start(spawnCFrame: CFrame)
	if active then
		return
	end
	active = true
	generation += 1
	local myGen = generation

	DarknessUpdatedEvent = getOrCreateSharedRemote("DarknessUpdated")

	local part = Instance.new("Part")
	part.Name = "DarknessWall"
	part.Anchored = true
	part.CanCollide = false
	part.CastShadow = false
	part.Size = Vector3.new(20, 4000, 4000)
	part.Color = Color3.fromRGB(3, 0, 6)
	part.Material = Enum.Material.SmoothPlastic
	part.Transparency = 0.45
	part.CFrame = CFrame.new(0, -10000, 0)
	part.Parent = workspace
	wallPart = part

	local spawnX = spawnCFrame.Position.X

	task.spawn(function()
		-- Head-start window before the wall begins moving.
		task.wait(Config.DARKNESS.START_DELAY)
		if myGen ~= generation then
			return
		end

		wallX = spawnX + Config.DARKNESS.INITIAL_OFFSET
		if wallPart then
			wallPart.CFrame = CFrame.new(wallX :: number, 0, 0)
		end

		local interval = Config.DARKNESS.KILL_CHECK_INTERVAL
		local rate = Config.DARKNESS.SHRINK_RATE
		local lastPrintTime = os.clock()

		while myGen == generation do
			local livingCount = tick(rate, interval)

			-- Phase 5 test instrumentation: log once per second so we can
			-- verify the wall is advancing without a visual. Phase 6 will own
			-- the client visual via the DarknessUpdated event.
			local now = os.clock()
			if now - lastPrintTime >= 1 then
				lastPrintTime = now
				print(string.format(
					"[DarknessManager] wallX=%.2f livingPlayers=%d",
					wallX :: number,
					livingCount
				))
			end

			task.wait(interval)
		end
	end)
end

-- End the darkness lifecycle. Stops the loop, resets state, and broadcasts the
-- CLEAR_SENTINEL so any Phase 6 client renderer knows to clear its visual.
-- Idempotent.
function DarknessManager.stop()
	if not active then
		return
	end
	active = false
	generation += 1
	wallX = nil

	if wallPart then
		wallPart:Destroy()
		wallPart = nil
	end

	if DarknessUpdatedEvent then
		DarknessUpdatedEvent:FireAllClients(CLEAR_SENTINEL)
	end
end

return DarknessManager

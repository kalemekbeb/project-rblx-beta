--!strict
-- BonePileManager.luau (ModuleScript)
-- The server-authoritative brain behind the bone-pile enemies. It:
--   1. Finds every "BonePile"-tagged Model (built by the Spawner at generation)
--      and tracks it as a dormant entry.
--   2. On a THROTTLED timer (Config.BONE_PILE_TICK, not every frame) checks player
--      proximity — but only for piles in rooms that currently contain a player, so
--      empty rooms cost nothing.
--   3. When a player enters a pile's DetectRadius, plays a wake telegraph for
--      WakeTime, then assembles a live skeleton and runs its AI.
--   4. AI: pathfind-chase the nearest player, repath on a timer, attack on cooldown
--      — all damage applied on the SERVER via PlayerLoadout.
--   5. Leash: if EVERY player is beyond LeashRadius from the pile's origin, the
--      skeleton walks home and reforms into a dormant pile.
--   6. Death: reform after RespawnCooldown (if the variant allows) or stay dead.
--
-- Nothing here trusts the client. Public surface: BonePileManager.init().

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")

local Config = require(script.Parent.DungeonConfig)
local BonePile = require(script.Parent.BonePile)
local SkeletonTypes = require(script.Parent.SkeletonTypes)
-- Siblings live one folder up under Server/Modules.
local Modules = script.Parent.Parent:WaitForChild("Modules")
local LootManager = require(Modules:WaitForChild("LootManager"))
local PlayerLoadout = require(Modules:WaitForChild("PlayerLoadout"))

local SharedConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))

local BONE_PILE_TAG = BonePile.TAG

local BonePileManager = {}

type Entry = {
	cf: CFrame,             -- spawn CFrame (floor centre) = the origin
	origin: Vector3,        -- cf.Position, cached
	typeName: string,
	def: SkeletonTypes.SkeletonDef,
	room: Instance,         -- owning room Model (teardown / room-active check)
	roomCenter: Vector3,
	roomRadius: number,     -- "is a player in this room?" radius
	pile: Model?,           -- current dormant pile (nil while awake)
	skeleton: Model?,       -- current live skeleton (nil while dormant)
	state: string,          -- "dormant" | "waking" | "awake" | "returning" | "down"
	rearmAt: number,        -- os.clock before which a dormant pile won't re-wake
	respawnAt: number?,     -- os.clock to reform a downed (Reform) enemy
	dropped: boolean,       -- marked for removal from the registry
}

local entries: { Entry } = {}
local entriesByPile: { [Instance]: Entry } = {}
local started = false

--==========================================================
-- Player helpers (server-side; never trust the client)
--==========================================================

-- The live HumanoidRootPart of a player's character, or nil if dead/missing.
local function livingHRP(player: Player): BasePart?
	local char = player.Character
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil
	end
	return char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Nearest living player character to `origin`, plus the distance.
-- params: origin (Vector3)
-- returns: (Model?, number)
local function findNearest(origin: Vector3): (Model?, number)
	local best: Model? = nil
	local bestDist = math.huge
	for _, player in Players:GetPlayers() do
		local hrp = livingHRP(player)
		if hrp then
			local d = (hrp.Position - origin).Magnitude
			if d < bestDist then
				bestDist = d
				best = player.Character
			end
		end
	end
	return best, bestDist
end

-- True if any living player is within `radius` of `origin`.
local function anyPlayerWithin(origin: Vector3, radius: number): boolean
	for _, player in Players:GetPlayers() do
		local hrp = livingHRP(player)
		if hrp and (hrp.Position - origin).Magnitude <= radius then
			return true
		end
	end
	return false
end

-- Walk a Humanoid toward `pos`, returning once it arrives or `timeout` elapses.
-- Guards against MoveTo silently hanging on blocked geometry.
-- params: hum (Humanoid), pos (Vector3), timeout (number)
-- returns: nothing
local function moveToWithTimeout(hum: Humanoid, pos: Vector3, timeout: number)
	local done = false
	local conn = hum.MoveToFinished:Connect(function()
		done = true
	end)
	hum:MoveTo(pos)
	local deadline = os.clock() + timeout
	while not done and os.clock() < deadline do
		task.wait(0.05)
	end
	conn:Disconnect()
end

-- Load a looping animation track onto a humanoid's Animator.
local function loadAnim(hum: Humanoid, animId: string): AnimationTrack?
	if animId == "" then
		return nil
	end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(anim)
	end)
	return if ok then track else nil
end

--==========================================================
-- Registry
--==========================================================

-- Build a tracking entry for a freshly tagged pile Model.
-- params: pile (Model)
-- returns: Entry? (nil if the pile isn't usable)
local function makeEntry(pile: Model): Entry?
	local origin = pile.PrimaryPart
	if not origin then
		return nil
	end
	-- The pile is parented under its room Model (the Spawner guarantees this).
	local room = pile.Parent
	if not room or not room:IsA("Model") then
		return nil
	end

	local typeName = pile:GetAttribute("EnemyType")
	typeName = if typeof(typeName) == "string" then typeName else SkeletonTypes.DEFAULT
	local def = SkeletonTypes.get(typeName)

	local spanC = room:GetAttribute("RoomSpanCols")
	local span = if typeof(spanC) == "number" then spanC else 1
	-- Half-diagonal of the room footprint, padded a little.
	local roomRadius = Config.ROOM_SIZE * span * 0.75

	return {
		cf = origin.CFrame,
		origin = origin.Position,
		typeName = typeName,
		def = def,
		room = room,
		roomCenter = room:GetPivot().Position,
		roomRadius = roomRadius,
		pile = pile,
		skeleton = nil,
		state = "dormant",
		rearmAt = 0,
		respawnAt = nil,
		dropped = false,
	}
end

-- Reform a dormant pile for an entry that leashed or respawned. Reuses the entry.
-- params: entry (Entry)
-- returns: nothing
local function reform(entry: Entry)
	if entry.dropped then
		return
	end
	if not entry.room or not entry.room.Parent then
		entry.dropped = true
		return
	end
	-- Build UNTAGGED, claim it, THEN tag — so onPileAdded sees it's already tracked
	-- and won't create a duplicate entry (robust under Immediate signal behaviour).
	local pile = BonePile.build(entry.room, entry.cf, entry.typeName, false)
	entry.pile = pile
	entriesByPile[pile] = entry
	entry.skeleton = nil
	entry.state = "dormant"
	entry.respawnAt = nil
	entry.rearmAt = os.clock() + 1.0 -- brief grace so standing on it doesn't instawake
	CollectionService:AddTag(pile, BonePile.TAG)
end

--==========================================================
-- AI brain (one per awake skeleton)
--==========================================================

-- True when EVERY player is beyond LeashRadius of the pile's origin.
local function isLeashed(entry: Entry): boolean
	return not anyPlayerWithin(entry.origin, entry.def.LeashRadius)
end

-- Run the chase/attack/leash loop for an awake skeleton until it dies, leashes,
-- or is torn down. On exit it either reforms (leash / Reform death) or stays dead.
-- params: entry (Entry)
-- returns: nothing
local function runBrain(entry: Entry)
	local skel = entry.skeleton
	if not skel then
		return
	end
	local hum = skel:FindFirstChildOfClass("Humanoid")
	local hrp = skel.PrimaryPart
	local def = entry.def
	if not hum or not hrp then
		entry.dropped = true
		return
	end

	local walk = loadAnim(hum, SharedConfig.SKELETON.WALK_ANIM_ID)
	if walk then
		walk.Looped = true
	end

	local dead = false
	local diedConn: RBXScriptConnection
	diedConn = hum.Died:Connect(function()
		dead = true
		if walk then
			walk:Stop()
		end
		pcall(function()
			LootManager.dropLoot(hrp.Position)
		end)
	end)

	local path = PathfindingService:CreatePath({
		AgentRadius = 2,
		AgentHeight = 5,
		AgentCanJump = false,
	})
	local lastRepath = 0

	while not dead and skel.Parent do
		if isLeashed(entry) then
			break
		end

		local target, tdist = findNearest(hrp.Position)
		local targetHRP = target and target:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not target or not targetHRP then
			if walk then
				walk:Stop()
			end
			task.wait(0.3)
			continue
		end

		if tdist <= def.AttackRange then
			-- In range: stop and swing. Damage lands after AttackHitDelay so a
			-- player can still dodge the telegraphed hit.
			if walk then
				walk:Stop()
			end
			hum:MoveTo(hrp.Position)
			task.delay(def.AttackHitDelay, function()
				if dead or not skel.Parent then
					return
				end
				local d = (hrp.Position - targetHRP.Position).Magnitude
				if d > def.AttackRange * 1.4 then
					return -- they got out of reach in time
				end
				local victimHum = target:FindFirstChildOfClass("Humanoid")
				if victimHum and victimHum.Health > 0 then
					PlayerLoadout.applyDamage(victimHum, def.Damage)
				end
			end)
			task.wait(def.AttackCooldown)
		else
			-- Out of range: pathfind toward the target, repathing on a timer.
			local now = os.clock()
			if now - lastRepath >= def.RepathInterval then
				lastRepath = now
				local ok = pcall(function()
					path:ComputeAsync(hrp.Position, targetHRP.Position)
				end)
				if ok and path.Status == Enum.PathStatus.Success then
					if walk and not walk.IsPlaying then
						walk:Play()
					end
					for _, wp in path:GetWaypoints() do
						if dead or not skel.Parent or isLeashed(entry) then
							break
						end
						if (hrp.Position - targetHRP.Position).Magnitude <= def.AttackRange then
							break
						end
						moveToWithTimeout(hum, wp.Position, 2)
					end
				elseif walk then
					walk:Stop()
				end
			end
			task.wait(0.1)
		end
	end

	diedConn:Disconnect()
	if walk then
		walk:Stop()
	end

	if dead then
		-- Fade the corpse, then reform or stay dead per the variant.
		local corpse = entry.skeleton
		entry.skeleton = nil
		task.delay(3, function()
			if corpse and corpse.Parent then
				corpse:Destroy()
			end
		end)
		if def.Reform then
			entry.state = "down"
			entry.respawnAt = os.clock() + def.RespawnCooldown
		else
			entry.dropped = true -- permanent kill for this run
		end
	else
		-- Leashed: walk home, then reform into a dormant pile.
		entry.state = "returning"
		if skel.Parent then
			moveToWithTimeout(hum, entry.origin, 6)
		end
		if skel.Parent then
			skel:Destroy()
		end
		entry.skeleton = nil
		reform(entry)
	end
end

-- Count piles that currently count against the concurrency cap (woken or in the
-- middle of waking / returning). Shared by the sweep gate and the chain-wake gate.
local function countActive(): number
	local active = 0
	for _, entry in entries do
		if entry.state == "awake" or entry.state == "waking" or entry.state == "returning" then
			active += 1
		end
	end
	return active
end

-- Begin waking a dormant pile: telegraph, optional chain-wake, then assemble.
-- params: entry (Entry)
-- returns: nothing
local function wake(entry: Entry)
	entry.state = "waking" -- set immediately so the sweep won't re-trigger
	local def = entry.def
	local pile = entry.pile
	if pile then
		BonePile.playTelegraph(pile)
	end

	-- Optional chain-wake: rouse nearby dormant piles at the same time. Respect the
	-- global cap so a large ChainWakeRadius can't blow past MAX_ACTIVE_SKELETONS
	-- (each wake() flips a pile to "waking", which countActive() counts immediately).
	if def.ChainWakeRadius > 0 then
		for _, other in entries do
			if countActive() >= Config.MAX_ACTIVE_SKELETONS then
				break
			end
			if other ~= entry
				and not other.dropped
				and other.state == "dormant"
				and (other.origin - entry.origin).Magnitude <= def.ChainWakeRadius
			then
				wake(other)
			end
		end
	end

	task.spawn(function()
		task.wait(def.WakeTime)
		if entry.dropped then
			return
		end
		local room = entry.room
		if not room or not room.Parent then
			entry.dropped = true
			return
		end
		-- Remove the dormant pile and stand up the skeleton.
		local oldPile = entry.pile
		if oldPile then
			entriesByPile[oldPile] = nil
			if oldPile.Parent then
				oldPile:Destroy()
			end
		end
		entry.pile = nil
		entry.skeleton = BonePile.assemble(room, entry.cf, entry.typeName)
		entry.state = "awake"
		runBrain(entry)
	end)
end

--==========================================================
-- Proximity sweep (throttled)
--==========================================================

-- One pass over all entries: purge dead ones, reform due respawns, and wake any
-- dormant pile whose room holds a player who's within DetectRadius.
local function sweep()
	-- Compact out dropped entries first.
	local kept: { Entry } = {}
	for _, entry in entries do
		if not entry.dropped and entry.room and entry.room.Parent then
			table.insert(kept, entry)
		elseif entry.pile then
			entriesByPile[entry.pile] = nil
		end
	end
	entries = kept

	local now = os.clock()

	-- Count live skeletons for the concurrency cap (incremented locally below as we
	-- wake more piles in this same pass).
	local active = countActive()

	for _, entry in entries do
		if entry.state == "down" then
			if entry.respawnAt and now >= entry.respawnAt then
				reform(entry)
			end
		elseif entry.state == "dormant" then
			if now >= entry.rearmAt
				and active < Config.MAX_ACTIVE_SKELETONS
				-- cheap room gate first, precise detect second
				and anyPlayerWithin(entry.roomCenter, entry.roomRadius)
				and anyPlayerWithin(entry.origin, entry.def.DetectRadius)
			then
				active += 1
				wake(entry)
			end
		end
	end
end

--==========================================================
-- Public API
--==========================================================

-- Adopt a pile Model (from the tag-added signal or the initial scan).
local function onPileAdded(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	if entriesByPile[inst] then
		return -- already tracked (e.g. a reform we created ourselves)
	end
	local entry = makeEntry(inst)
	if entry then
		entriesByPile[inst] = entry
		table.insert(entries, entry)
	end
end

-- Drop a pile from tracking when it's removed (dungeon teardown, etc.). Reforms
-- swap entry.pile to a new model first, so an old-pile removal won't kill them.
local function onPileRemoved(inst: Instance)
	local entry = entriesByPile[inst]
	entriesByPile[inst] = nil
	if entry and entry.pile == inst then
		entry.dropped = true
	end
end

-- Start the system: hook the BonePile tag and run the proximity sweep loop.
-- Safe to call once; subsequent calls are no-ops.
-- params: none
-- returns: nothing
function BonePileManager.init()
	if started then
		return
	end
	started = true

	CollectionService:GetInstanceAddedSignal(BONE_PILE_TAG):Connect(onPileAdded)
	CollectionService:GetInstanceRemovedSignal(BONE_PILE_TAG):Connect(onPileRemoved)
	for _, inst in CollectionService:GetTagged(BONE_PILE_TAG) do
		onPileAdded(inst)
	end

	task.spawn(function()
		while true do
			local ok, err = pcall(sweep)
			if not ok then
				warn("[BonePileManager] sweep error: " .. tostring(err))
			end
			task.wait(Config.BONE_PILE_TICK)
		end
	end)

	print("[BonePileManager] Online — watching bone piles.")
end

return BonePileManager

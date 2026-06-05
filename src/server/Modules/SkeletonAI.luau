--!strict
-- SkeletonAI.luau (ModuleScript)
-- Server-side AI for skeleton enemies tagged "Skeleton" via CollectionService.
-- Each skeleton chases the nearest player, plays the walk animation while moving,
-- and attacks when in range. Taking damage is handled automatically by SwordHitbox
-- since it finds any Humanoid in workspace — no extra wiring needed here.
-- Public surface: SkeletonAI.init()

local CollectionService  = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")

local Shared         = ReplicatedStorage:WaitForChild("Shared")
local Config         = require(Shared:WaitForChild("Config"))
local LootManager    = require(script.Parent:WaitForChild("LootManager"))
local PlayerLoadout  = require(script.Parent:WaitForChild("PlayerLoadout"))

local SKELETON_TAG = "Skeleton"

local SkeletonAI = {}

-- Returns the nearest living player character within maxRange, and the distance.
-- params: origin (Vector3), maxRange (number)
-- returns: (Model?, number)
local function findNearestPlayer(origin: Vector3, maxRange: number): (Model?, number)
	local closest: Model? = nil
	local closestDist = maxRange
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hrp then
			continue
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			continue
		end
		local dist = (hrp.Position - origin).Magnitude
		if dist < closestDist then
			closestDist = dist
			closest = char
		end
	end
	return closest, closestDist
end

-- Load an AnimationTrack from the skeleton's Animator. Creates Animator if missing.
-- params: humanoid (Humanoid), animId (string)
-- returns: AnimationTrack
local function loadAnim(humanoid: Humanoid, animId: string): AnimationTrack
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	return (animator :: Animator):LoadAnimation(anim)
end

-- Run the full AI loop for one skeleton until it dies or is removed from workspace.
-- params: model (Model)
-- returns: nothing
local function runSkeletonAI(model: Model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		warn("[SkeletonAI] '" .. model.Name .. "' is missing a Humanoid — add one in Studio")
		return
	end
	local hrp = model.PrimaryPart
	if not hrp then
		warn("[SkeletonAI] '" .. model.Name .. "' has no PrimaryPart set — set it in Studio")
		return
	end

	-- Per-instance combat stats (set by the modular MonsterFactory), falling back
	-- to the global Config.SKELETON values for plain skeletons.
	local atkDamage = (model:GetAttribute("AttackDamage") :: number?) or Config.SKELETON.ATTACK_DAMAGE
	local atkCooldown = (model:GetAttribute("AttackCooldown") :: number?) or Config.SKELETON.ATTACK_COOLDOWN
	local aggroRange = (model:GetAttribute("AggroRange") :: number?) or Config.SKELETON.AGGRO_RANGE
	local atkRange = (model:GetAttribute("AttackRange") :: number?) or Config.SKELETON.ATTACK_RANGE

	local walkTrack = loadAnim(humanoid, Config.SKELETON.WALK_ANIM_ID)
	walkTrack.Looped = true

	local attackTrack: AnimationTrack? = nil
	if Config.SKELETON.ATTACK_ANIM_ID ~= "" then
		attackTrack = loadAnim(humanoid, Config.SKELETON.ATTACK_ANIM_ID)
	end

	local isDead = false
	local isAttacking = false

	humanoid.Died:Connect(function()
		isDead = true
		walkTrack:Stop()
		if attackTrack then
			attackTrack:Stop()
		end
		LootManager.dropLoot(hrp.Position)
	end)

	local path = PathfindingService:CreatePath({
		AgentRadius = 2,
		AgentHeight = 5,
		AgentCanJump = false,
	})

	while not isDead and model.Parent do
		local target, dist = findNearestPlayer(hrp.Position, aggroRange)

		if not target then
			walkTrack:Stop()
			task.wait(0.5)
			continue
		end

		local targetHRP = target:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not targetHRP then
			task.wait(0.5)
			continue
		end

		if dist <= atkRange and not isAttacking then
			-- In melee range: stop moving and attack
			humanoid:MoveTo(hrp.Position)
			walkTrack:Stop()
			isAttacking = true

			if attackTrack then
				attackTrack:Play()
			end

			-- Apply damage at the animation's hit frame
			task.delay(Config.SKELETON.ATTACK_HIT_DELAY, function()
				if isDead or not model.Parent then
					return
				end
				local currentDist = (hrp.Position - targetHRP.Position).Magnitude
				-- 30% leniency window so a player backstepping just barely still registers
				if currentDist > atkRange * 1.3 then
					return
				end
				local targetHum = target:FindFirstChildOfClass("Humanoid")
				if targetHum and targetHum.Health > 0 then
					-- Routed through PlayerLoadout so the victim's armour
					-- damageMultiplier applies. For non-player victims this
					-- just falls through to plain TakeDamage.
					PlayerLoadout.applyDamage(targetHum, atkDamage)
				end
			end)

			task.wait(atkCooldown)
			isAttacking = false
		else
			-- Outside attack range: pathfind toward the player
			local success = pcall(function()
				path:ComputeAsync(hrp.Position, targetHRP.Position)
			end)

			if success and path.Status == Enum.PathStatus.Success then
				local waypoints = path:GetWaypoints()
				if not walkTrack.IsPlaying then
					walkTrack:Play()
				end
				for _, wp in ipairs(waypoints) do
					if isDead or not model.Parent then
						break
					end
					-- Re-check range each waypoint so the skeleton switches to attack ASAP
					local currentDist = (hrp.Position - targetHRP.Position).Magnitude
					if currentDist <= atkRange then
						break
					end
					humanoid:MoveTo(wp.Position)
					local moveTimeout = task.delay(3, function()
						-- Unstick if MoveTo hangs (blocked geometry)
					end)
					humanoid.MoveToFinished:Wait()
					task.cancel(moveTimeout)
				end
			else
				walkTrack:Stop()
			end

			task.wait(0.1)
		end
	end
end

-- Initialize: attach an AI loop to every current and future "Skeleton"-tagged model.
-- params: none
-- returns: nothing
function SkeletonAI.init()
	local function onSkeletonAdded(instance: Instance)
		if not instance:IsA("Model") then
			return
		end
		task.spawn(runSkeletonAI, instance)
	end

	CollectionService:GetInstanceAddedSignal(SKELETON_TAG):Connect(onSkeletonAdded)
	for _, instance in ipairs(CollectionService:GetTagged(SKELETON_TAG)) do
		task.spawn(onSkeletonAdded, instance)
	end
end

return SkeletonAI

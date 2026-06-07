--!strict
-- MonsterFactory.luau (ModuleScript)
-- Builds a code-only R6 monster NPC and tags it "Skeleton" so the existing
-- SkeletonAI adopts it automatically. Every monster type currently shares the
-- skeleton rig (no bespoke models yet) and is differentiated by name, health,
-- speed, attack damage and tint. Per-instance stats are written as attributes
-- (AttackDamage etc.) which SkeletonAI reads, with Config.SKELETON as fallback.
--
-- The R6 Motor6D offsets are the exact standard values so the shared walk
-- animation plays without any Studio rig setup (copied from SkeletonSpawner).

local CollectionService = game:GetService("CollectionService")

local MonsterFactory = {}

export type MonsterSpec = {
	name: string,
	health: number,
	speed: number,
	damage: number,
	color: Color3,
}

local MESH_IDS = {
	["Head"] = "http://www.roblox.com/asset/?id=36869983",
	["Torso"] = "http://www.roblox.com/asset/?id=36780113",
	["Right Arm"] = "http://www.roblox.com/asset/?id=36780156",
	["Left Arm"] = "http://www.roblox.com/asset/?id=36780032",
	["Left Leg"] = "http://www.roblox.com/asset/?id=36780079",
	["Right Leg"] = "http://www.roblox.com/asset/?id=36780195",
}
local TEXTURE_ID = "http://www.roblox.com/asset/?id=36780292"

local function makePart(name: string, size: Vector3, canCollide: boolean, transparent: boolean, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CanCollide = canCollide
	p.Transparency = transparent and 1 or 0
	p.Anchored = false
	p.Color = color
	return p
end

local function applyMesh(p: Part)
	local meshId = MESH_IDS[p.Name]
	if not meshId then
		return
	end
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.FileMesh
	m.MeshId = meshId
	m.TextureId = TEXTURE_ID
	m.Parent = p
end

local function makeMotor(name: string, p0: Part, p1: Part, c0: CFrame, c1: CFrame)
	local m = Instance.new("Motor6D")
	m.Name = name
	m.Part0 = p0
	m.Part1 = p1
	m.C0 = c0
	m.C1 = c1
	m.Parent = p0
end

-- Build and parent a monster.
-- params: parent (Instance to hold the NPC), spawnPos (Vector3, floor level), spec,
--         tagName (string?) — CollectionService tag to apply. Defaults to
--         "Skeleton" (adopted by the legacy tag-driven SkeletonAI). Pass "" to
--         apply NO tag — the bone-pile system runs its own AI and must NOT be
--         picked up by the legacy loop as well.
-- returns: the Model
function MonsterFactory.build(parent: Instance, spawnPos: Vector3, spec: MonsterSpec, tagName: string?): Model
	local model = Instance.new("Model")
	model.Name = spec.name

	local c = spec.color
	local hrp = makePart("HumanoidRootPart", Vector3.new(2, 2, 1), false, true, c)
	local torso = makePart("Torso", Vector3.new(2, 2, 1), true, false, c)
	local head = makePart("Head", Vector3.new(2, 1, 1), true, false, c)
	local lArm = makePart("Left Arm", Vector3.new(1, 2, 1), true, false, c)
	local rArm = makePart("Right Arm", Vector3.new(1, 2, 1), true, false, c)
	local lLeg = makePart("Left Leg", Vector3.new(1, 2, 1), true, false, c)
	local rLeg = makePart("Right Leg", Vector3.new(1, 2, 1), true, false, c)

	local base = CFrame.new(spawnPos + Vector3.new(0, 4, 0))
	hrp.CFrame = base
	torso.CFrame = base * CFrame.new(0, 1, 0)
	head.CFrame = base * CFrame.new(0, 2.5, 0)
	lArm.CFrame = base * CFrame.new(-1.5, 1, 0)
	rArm.CFrame = base * CFrame.new(1.5, 1, 0)
	lLeg.CFrame = base * CFrame.new(-0.5, -1, 0)
	rLeg.CFrame = base * CFrame.new(0.5, -1, 0)

	makeMotor("Root", hrp, torso, CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0), CFrame.new(0, -1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0))
	makeMotor("Neck", torso, head, CFrame.new(0, 1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0), CFrame.new(0, -0.5, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0))
	makeMotor("Left Shoulder", torso, lArm, CFrame.new(-1, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0), CFrame.new(0.5, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0))
	makeMotor("Right Shoulder", torso, rArm, CFrame.new(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0), CFrame.new(-0.5, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0))
	makeMotor("Left Hip", torso, lLeg, CFrame.new(-1, -1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0), CFrame.new(-0.5, 1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0))
	makeMotor("Right Hip", torso, rLeg, CFrame.new(1, -1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0), CFrame.new(0.5, 1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0))

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = spec.health
	humanoid.Health = spec.health
	humanoid.WalkSpeed = spec.speed
	humanoid.Parent = model
	local animator = Instance.new("Animator")
	animator.Parent = humanoid

	applyMesh(torso)
	applyMesh(head)
	applyMesh(lArm)
	applyMesh(rArm)
	applyMesh(lLeg)
	applyMesh(rLeg)

	hrp.Parent = model
	torso.Parent = model
	head.Parent = model
	lArm.Parent = model
	rArm.Parent = model
	lLeg.Parent = model
	rLeg.Parent = model
	model.PrimaryPart = hrp

	-- Per-instance combat stats read by SkeletonAI (falls back to Config.SKELETON).
	model:SetAttribute("AttackDamage", spec.damage)

	model.Parent = parent
	-- nil → default "Skeleton"; "" → no tag at all (bone-pile skeletons).
	local tag = if tagName == nil then "Skeleton" else tagName
	if tag ~= "" then
		CollectionService:AddTag(model, tag)
	end
	return model
end

return MonsterFactory

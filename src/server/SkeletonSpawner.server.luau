--!strict
-- SkeletonSpawner.server.luau
-- Builds R6-compatible skeleton NPCs entirely in code and spawns them in waves.
-- Every 2–5 seconds (uniform random), a batch of 1–5 skeletons (equal odds)
-- spawns in random dungeon rooms. Each skeleton is tagged "Skeleton" so
-- SkeletonAI.init() picks it up automatically.
--
-- Uses exact standard R6 Motor6D joint offsets so walk animations created
-- on an R6 dummy play correctly without any Studio rig setup.

local CollectionService  = game:GetService("CollectionService")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")

local Shared  = ReplicatedStorage:WaitForChild("Shared")
local Config  = require(Shared:WaitForChild("Config"))

-- The modular dungeon has its own tag-driven spawner (Spawner.luau). When it's
-- active, this legacy 3×3 wave spawner stands down so the two don't conflict.
if Config.MODULAR_DUNGEON and Config.MODULAR_DUNGEON.MODE ~= "off" then
	return
end

-- Wave-spawn tuning
local WAVE_INTERVAL_MIN = 2   -- seconds between waves (inclusive)
local WAVE_INTERVAL_MAX = 5
local BATCH_SIZE_MIN    = 1   -- skeletons per wave (inclusive, equal odds each value)
local BATCH_SIZE_MAX    = 5

-- Build the list of room centres from the 3×3 grid layout in DungeonGenerator.
-- col → X = col * stride, row → Z = (row - 1) * stride.
local TILE_SIZE = Config.DUNGEON.TILE_SIZE      -- 30
local CORRIDOR  = 10                            -- matches DungeonGenerator.CORRIDOR_LENGTH
local STRIDE    = TILE_SIZE + CORRIDOR          -- 40
local GRID      = 3

local ROOM_CENTERS: { Vector3 } = {}
for row = 0, GRID - 1 do
	for col = 0, GRID - 1 do
		table.insert(ROOM_CENTERS, Vector3.new(col * STRIDE, 0, (row - 1) * STRIDE))
	end
end

local MESH_IDS = {
	["Head"]      = "http://www.roblox.com/asset/?id=36869983",
	["Torso"]     = "http://www.roblox.com/asset/?id=36780113",
	["Right Arm"] = "http://www.roblox.com/asset/?id=36780156",
	["Left Arm"]  = "http://www.roblox.com/asset/?id=36780032",
	["Left Leg"]  = "http://www.roblox.com/asset/?id=36780079",
	["Right Leg"] = "http://www.roblox.com/asset/?id=36780195",
}

-- Paste the TextureId from the Torso's SpecialMesh here
local TEXTURE_ID = "http://www.roblox.com/asset/?id=36780292"

local function makePart(name: string, size: Vector3, canCollide: boolean, transparent: boolean): Part
	local p        = Instance.new("Part")
	p.Name         = name
	p.Size         = size
	p.CanCollide   = canCollide
	p.Transparency = transparent and 1 or 0
	p.Anchored     = false
	return p
end

local function applyMesh(p: Part)
	local meshId = MESH_IDS[p.Name]
	if not meshId then return end
	local m     = Instance.new("SpecialMesh")
	m.MeshType  = Enum.MeshType.FileMesh
	m.MeshId    = meshId
	m.TextureId = TEXTURE_ID
	m.Parent    = p
end

local function makeMotor(
	name: string,
	p0: Part, p1: Part,
	c0: CFrame, c1: CFrame
): Motor6D
	local m  = Instance.new("Motor6D")
	m.Name   = name
	m.Part0  = p0
	m.Part1  = p1
	m.C0     = c0
	m.C1     = c1
	m.Parent = p0
	return m
end

local function buildSkeleton(spawnPos: Vector3): Model
	local model  = Instance.new("Model")
	model.Name   = "Skeleton"

	local hrp   = makePart("HumanoidRootPart", Vector3.new(2, 2, 1), false, true)
	local torso = makePart("Torso",            Vector3.new(2, 2, 1), true,  false)
	local head  = makePart("Head",             Vector3.new(2, 1, 1), true,  false)
	local lArm  = makePart("Left Arm",         Vector3.new(1, 2, 1), true,  false)
	local rArm  = makePart("Right Arm",        Vector3.new(1, 2, 1), true,  false)
	local lLeg  = makePart("Left Leg",         Vector3.new(1, 2, 1), true,  false)
	local rLeg  = makePart("Right Leg",        Vector3.new(1, 2, 1), true,  false)

	local base = CFrame.new(spawnPos + Vector3.new(0, 4, 0))
	hrp.CFrame   = base
	torso.CFrame = base * CFrame.new(0, 1, 0)
	head.CFrame  = base * CFrame.new(0, 2.5, 0)
	lArm.CFrame  = base * CFrame.new(-1.5, 1, 0)
	rArm.CFrame  = base * CFrame.new(1.5,  1, 0)
	lLeg.CFrame  = base * CFrame.new(-0.5, -1, 0)
	rLeg.CFrame  = base * CFrame.new(0.5,  -1, 0)

	makeMotor("Root", hrp, torso,
		CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
		CFrame.new(0, -1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0))

	makeMotor("Neck", torso, head,
		CFrame.new(0, 1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
		CFrame.new(0, -0.5, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0))

	makeMotor("Left Shoulder", torso, lArm,
		CFrame.new(-1, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
		CFrame.new(0.5, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0))

	makeMotor("Right Shoulder", torso, rArm,
		CFrame.new(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
		CFrame.new(-0.5, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0))

	makeMotor("Left Hip", torso, lLeg,
		CFrame.new(-1, -1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
		CFrame.new(-0.5, 1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0))

	makeMotor("Right Hip", torso, rLeg,
		CFrame.new(1, -1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
		CFrame.new(0.5, 1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0))

	local humanoid     = Instance.new("Humanoid")
	humanoid.MaxHealth = 100
	humanoid.Health    = 100
	humanoid.WalkSpeed = 10
	humanoid.Parent    = model

	local animator  = Instance.new("Animator")
	animator.Parent = humanoid

	applyMesh(torso)
	applyMesh(head)
	applyMesh(lArm)
	applyMesh(rArm)
	applyMesh(lLeg)
	applyMesh(rLeg)

	hrp.Parent   = model
	torso.Parent = model
	head.Parent  = model
	lArm.Parent  = model
	rArm.Parent  = model
	lLeg.Parent  = model
	rLeg.Parent  = model

	model.PrimaryPart = hrp
	model.Parent      = workspace

	CollectionService:AddTag(model, "Skeleton")

	return model
end

-- Pick a random position inside a random dungeon room. Jitters within the room
-- so skeletons in the same batch don't stack on one spot.
-- returns: Vector3
local function randomRoomSpawn(): Vector3
	local center = ROOM_CENTERS[math.random(1, #ROOM_CENTERS)]
	local half   = TILE_SIZE / 2 - 2  -- stay 2 studs from walls
	local offsetX = (math.random() * 2 - 1) * half
	local offsetZ = (math.random() * 2 - 1) * half
	return Vector3.new(center.X + offsetX, center.Y, center.Z + offsetZ)
end

-- Continuous wave spawner. Runs forever; GameManager's dungeon teardown
-- (destroying workspace.Dungeon) kills the skeletons; this loop just keeps
-- producing more until the server shuts down or the script is destroyed.
task.spawn(function()
	-- Brief delay so the dungeon geometry is built before skeletons drop in.
	task.wait(3)

	while true do
		local batchSize = math.random(BATCH_SIZE_MIN, BATCH_SIZE_MAX)
		for _ = 1, batchSize do
			local pos = randomRoomSpawn()
			buildSkeleton(pos)
		end

		local interval = WAVE_INTERVAL_MIN
			+ math.random() * (WAVE_INTERVAL_MAX - WAVE_INTERVAL_MIN)
		task.wait(interval)
	end
end)

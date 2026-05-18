--!strict
-- SwordGiver.server.luau
-- Builds a sword Tool and gives it to every player on each spawn.
-- Visual: Sword.fbx mesh (rbxassetid://85189930607665) on an invisible Handle.
-- Three invisible HitSegment parts are welded along the blade and tagged for SwordHitbox raycasts.
-- The sword is re-given on CharacterAdded so respawns always start armed.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local HIT_SEGMENT_TAG = "HitSegment"
local SEGMENT_TYPE_ATTR = "SegmentType"

-- Build and return a fresh sword Tool (not yet parented).
local function createSword(): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Sword"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	-- Blade pointing straight up, handle gripped near the bottom — longsword at rest.
	-- GripForward = (0,1,0) makes the blade (-Z axis) point up (+Y).
	tool.GripPos     = Vector3.new(0, -0.3, 0)
	tool.GripForward = Vector3.new(0, 1, 0)
	tool.GripRight   = Vector3.new(1, 0, 0)
	tool.GripUp      = Vector3.new(0, 0, -1)

	-- Grip (invisible — visual comes from the SpecialMesh below).
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, 0.3, 1)
	handle.Transparency = 1
	handle.CanCollide = false
	handle.Material = Enum.Material.SmoothPlastic
	handle.Parent = tool

	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.FileMesh
	mesh.MeshId   = "rbxassetid://85189930607665"
	mesh.Scale    = Vector3.new(0.1, 0.1, 0.1)
	mesh.Parent   = handle

	-- Three invisible hit-segment Parts welded along the blade length.
	-- base → mid → tip from handle outward, evenly spaced across 4 studs (centres of thirds).
	local segDefs = {
		{ name = "BaseSegment", segType = "base", zOffset = -1.5 },
		{ name = "MidSegment",  segType = "mid",  zOffset = -2.8 },
		{ name = "TipSegment",  segType = "tip",  zOffset = -4.1 },
	}

	for _, def in ipairs(segDefs) do
		local seg = Instance.new("Part")
		seg.Name = def.name
		seg.Size = Vector3.new(0.2, 0.2, 0.2)
		seg.Transparency = 1
		seg.CanCollide = false
		seg:SetAttribute(SEGMENT_TYPE_ATTR, def.segType)
		CollectionService:AddTag(seg, HIT_SEGMENT_TAG)
		seg.Parent = tool

		local weld = Instance.new("Weld")
		weld.Part0 = handle
		weld.Part1 = seg
		weld.C0 = CFrame.new(0, 0, def.zOffset)
		weld.Parent = handle
	end

	return tool
end

local function giveSword(player: Player)
	-- Brief wait so the character model is fully loaded before we access Backpack.
	task.wait(0.1)
	if not player or not player.Parent then
		return
	end
	local sword = createSword()

	local leftGrip: Weld? = nil
	sword.Equipped:Connect(function()
		local char = player.Character
		if not char then return end
		local handle  = sword:FindFirstChild("Handle") :: BasePart?
		local leftArm = char:FindFirstChild("Left Arm") :: BasePart?
		if not handle or not leftArm then return end
		local weld = Instance.new("Weld")
		weld.Name   = "LeftGrip"
		weld.Part0  = handle   -- handle is the anchor (already positioned by RightGrip)
		weld.Part1  = leftArm  -- left arm is pulled to follow
		weld.C0 = CFrame.new(0, 0, 0.3)
		weld.C1 = CFrame.new(0, -1, 0) * CFrame.Angles(0, 0, math.rad(-30))
		weld.Parent = handle
		leftGrip = weld
	end)
	sword.Unequipped:Connect(function()
		if leftGrip then
			leftGrip:Destroy()
			leftGrip = nil
		end
	end)

	sword.Parent = player.Backpack
end

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(_char)
		giveSword(player)
	end)
	-- Handle the case where the character is already loaded when this script runs.
	if player.Character then
		giveSword(player)
	end
end)

-- Handle players who were already in-game when the script loaded.
for _, player in ipairs(Players:GetPlayers()) do
	player.CharacterAdded:Connect(function(_char)
		giveSword(player)
	end)
	if player.Character then
		giveSword(player)
	end
end

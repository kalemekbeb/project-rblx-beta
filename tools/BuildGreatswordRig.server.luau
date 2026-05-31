--!strict
-- BuildGreatswordRig.server.luau
-- TEMPORARY TOOL: Run this in Studio (Play Solo or Command Bar) to create the
-- greatsword viewmodel rig in Workspace. Once it's there, open Moon Animator
-- and animate it. Delete this script before publishing.
--
-- The rig is a Model with:
--   Root (invisible anchor) ─ Motor6D ─► Blade (the greatsword mesh)
-- Moon Animator keyframes the Motor6D, which controls where the blade sits
-- relative to the root. At runtime SwordClient parents Root to the camera
-- and lets the Animator drive the blade.

local function buildRig()
	-- Don't duplicate if it already exists
	if workspace:FindFirstChild("GreatswordRig") then
		warn("[BuildRig] GreatswordRig already exists in Workspace — delete it first if you want to rebuild.")
		return
	end

	local rig = Instance.new("Model")
	rig.Name = "GreatswordRig"

	-- Root: invisible anchor part. This will be locked to the camera at runtime.
	-- Make it small but visible enough to select in Moon Animator.
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(1, 1, 1)
	root.Transparency = 0.8
	root.Anchored = true
	root.CanCollide = false
	root.CFrame = CFrame.new(0, 5, -5)  -- placed in front of camera for easy selection
	root.Parent = rig

	rig.PrimaryPart = root

	-- Blade: the greatsword mesh, connected to Root via Motor6D.
	local blade = Instance.new("Part")
	blade.Name = "Blade"
	blade.Size = Vector3.new(0.3, 0.3, 0.3)
	blade.Transparency = 0
	blade.CanCollide = false
	blade.Anchored = false
	blade.Color = Color3.fromRGB(110, 115, 125)
	blade.Material = Enum.Material.Metal
	blade.Parent = rig

	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.FileMesh
	mesh.MeshId = "rbxassetid://79718010570479"
	mesh.Scale = Vector3.new(1.20, 1.20, 1.20)
	mesh.Parent = blade

	-- Motor6D: Root → Blade. Moon Animator keyframes this joint's Transform.
	local motor = Instance.new("Motor6D")
	motor.Name = "Weapon"
	motor.Part0 = root
	motor.Part1 = blade
	-- C0 places the blade in front of and below the root (a reasonable starting
	-- position that matches roughly where the sword sits in first person).
	motor.C0 = CFrame.new(1.0, -0.5, -2.0)
	motor.C1 = CFrame.new()
	motor.Parent = root

	-- AnimationController + Animator: required for playing keyframe animations.
	local animController = Instance.new("AnimationController")
	animController.Parent = rig

	local animator = Instance.new("Animator")
	animator.Parent = animController

	rig.Parent = workspace

	print("[BuildRig] GreatswordRig created in Workspace. Open Moon Animator and select it to start animating!")
	print("[BuildRig] Rig structure: HumanoidRootPart ──Motor6D──► Blade")
	print("[BuildRig] Animate the 'Blade' part relative to HumanoidRootPart.")
end

buildRig()

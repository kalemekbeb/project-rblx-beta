--!strict
-- SwordClient.client.luau
-- First-person viewmodel: arm + sword rendered in camera space, local-only.
-- Left-click fires SwordSwingEvent to server and plays a procedural swing.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
print("[SwordClient] script started")

local Shared = ReplicatedStorage:WaitForChild("Shared")

-- ── Server event ─────────────────────────────────────────────────────────────

local SwordSwingEvent: RemoteEvent? = nil
task.spawn(function()
	local event = Shared:WaitForChild("SwordSwingEvent", 30)
	if not event then
		warn("[SwordClient] SwordSwingEvent not found — SwordHitbox may have errored")
		return
	end
	SwordSwingEvent = event :: RemoteEvent
	print("[SwordClient] SwordSwingEvent ready")
end)

-- ── Viewmodel geometry ───────────────────────────────────────────────────────
-- All parts are Anchored, parented to the camera, and invisible to other clients.
-- CFrames are set directly every RenderStepped; no physics or Motor6D needed.

local SKIN_COLOR   = Color3.fromRGB(205, 155, 115)
local HANDLE_COLOR = Color3.fromRGB(100, 55, 20)
local GUARD_COLOR  = Color3.fromRGB(80, 80, 80)
local BLADE_COLOR  = Color3.fromRGB(180, 185, 190)

local function vmPart(size: Vector3, color: Color3): Part
	local p      = Instance.new("Part")
	p.Size       = size
	p.Color      = color
	p.Material   = Enum.Material.SmoothPlastic
	p.Anchored   = true
	p.CanCollide = false
	p.CastShadow = false
	p.Transparency = 1   -- hidden until sword equipped
	p.Parent     = camera
	return p
end

local upperArm = vmPart(Vector3.new(0.35, 0.90, 0.35), SKIN_COLOR)
local lowerArm = vmPart(Vector3.new(0.32, 0.85, 0.32), SKIN_COLOR)
local vmHandle = vmPart(Vector3.new(0.22, 0.70, 0.22), HANDLE_COLOR)
local vmGuard  = vmPart(Vector3.new(0.70, 0.12, 0.15), GUARD_COLOR)
local vmBlade  = vmPart(Vector3.new(0.12, 3.00, 0.12), BLADE_COLOR)

local vmParts = { upperArm, lowerArm, vmHandle, vmGuard, vmBlade }

local function setVisible(on: boolean)
	local t = on and 0 or 1
	for _, p in ipairs(vmParts) do
		p.Transparency = t
	end
end

-- ── Layout (arm-local CFrames, Y-axis is along arm direction) ────────────────
-- Shoulder is the origin. Parts hang in the -Y direction from there.
-- Guard is rotated 90° around Z so its length goes across the arm (crossguard).

local SHOULDER_OFFSET = CFrame.new(0.85, -0.35, -1.0)
local BASE_TILT       = math.rad(30)   -- arm hangs mostly downward; blade extends upward

-- Arm hangs down in -Y arm-space. Sword is held at the wrist with blade pointing
-- UP (positive Y arm-space), matching the third-person longsword-at-rest grip.
local UPPER_LOCAL  = CFrame.new(0.00, -0.45, 0)
local LOWER_LOCAL  = CFrame.new(0.00, -1.33, 0)
local HANDLE_LOCAL = CFrame.new(0.05, -1.40, 0)                                      -- handle gripped at wrist
local GUARD_LOCAL  = CFrame.new(0.05, -0.99, 0) * CFrame.Angles(0, 0, math.rad(90)) -- guard above handle
local BLADE_LOCAL  = CFrame.new(0.05,  0.57, 0)                                      -- blade extends upward from guard

-- ── Swing state ──────────────────────────────────────────────────────────────
-- swingDelta offsets BASE_TILT each frame.
-- Negative = arm pulls back. Positive = arm sweeps forward.

local swingDelta = 0

RunService.RenderStepped:Connect(function()
	local shoulder = camera.CFrame * SHOULDER_OFFSET * CFrame.Angles(BASE_TILT + swingDelta, 0, 0)
	upperArm.CFrame = shoulder * UPPER_LOCAL
	lowerArm.CFrame = shoulder * LOWER_LOCAL
	vmHandle.CFrame = shoulder * HANDLE_LOCAL
	vmGuard.CFrame  = shoulder * GUARD_LOCAL
	vmBlade.CFrame  = shoulder * BLADE_LOCAL
end)

-- ── Procedural swing animation ───────────────────────────────────────────────

local isSwinging = false

local WINDUP_TIME  = 0.20
local SWING_TIME   = 0.30
local RECOVER_TIME = 0.18
local WINDUP_DELTA = math.rad(-70)   -- blade tilts further back over the shoulder
local SWING_DELTA  = math.rad(85)    -- blade sweeps down and forward (overhead slash)

local function smoothstep(t: number): number
	return t * t * (3 - 2 * t)
end

local function playSwing()
	if isSwinging then return end
	isSwinging = true

	local elapsed = 0
	-- Windup: pull arm back
	while elapsed < WINDUP_TIME do
		elapsed += RunService.RenderStepped:Wait()
		swingDelta = WINDUP_DELTA * smoothstep(math.clamp(elapsed / WINDUP_TIME, 0, 1))
	end

	-- Swing: sweep forward
	elapsed = 0
	local fromDelta = swingDelta
	while elapsed < SWING_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local p = smoothstep(math.clamp(elapsed / SWING_TIME, 0, 1))
		swingDelta = fromDelta + (SWING_DELTA - fromDelta) * p
	end

	-- Recover: return to rest
	elapsed = 0
	local peakDelta = swingDelta
	while elapsed < RECOVER_TIME do
		elapsed += RunService.RenderStepped:Wait()
		swingDelta = peakDelta * (1 - smoothstep(math.clamp(elapsed / RECOVER_TIME, 0, 1)))
	end

	swingDelta = 0
	isSwinging = false
end

-- ── Equip / unequip ──────────────────────────────────────────────────────────

local function hasSwordEquipped(): boolean
	local char = player.Character
	if not char then return false end
	for _, child in ipairs(char:GetChildren()) do
		if child:IsA("Tool") and child.Name == "Sword" then return true end
	end
	return false
end

local function setToolVisible(tool: Tool, on: boolean)
	for _, child in ipairs(tool:GetDescendants()) do
		if child:IsA("BasePart") then
			(child :: BasePart).LocalTransparencyModifier = on and 0 or 1
		end
	end
end

local function hookSword(tool: Tool)
	tool.Equipped:Connect(function()
		setVisible(true)
		setToolVisible(tool, false)   -- hide the world-space sword
	end)
	tool.Unequipped:Connect(function()
		setVisible(false)
		setToolVisible(tool, true)    -- restore world-space sword (e.g. dropped/visible to others)
	end)
end

local function onCharacterAdded(char: Model)
	for _, child in ipairs(char:GetChildren()) do
		if child:IsA("Tool") and child.Name == "Sword" then hookSword(child) end
	end
	char.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Tool") and child.Name == "Sword" then hookSword(child :: Tool) end
	end)
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character then
	onCharacterAdded(player.Character)
	setVisible(hasSwordEquipped())
end

-- ── Input ─────────────────────────────────────────────────────────────────────

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then return end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
	if not hasSwordEquipped() then return end
	task.spawn(playSwing)
	if SwordSwingEvent then
		SwordSwingEvent:FireServer()
	end
end)

print("[SwordClient] setup complete")

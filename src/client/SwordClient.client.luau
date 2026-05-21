--!strict
-- SwordClient.client.luau
-- First-person viewmodel: arm + sword rendered in camera space, local-only.
-- Left-click fires SwordSwingEvent to server and plays a procedural swing.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")

local player = Players.LocalPlayer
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

local function vmPart(size: Vector3, color: Color3): Part
	local p      = Instance.new("Part")
	p.Size       = size
	p.Color      = color
	p.Material   = Enum.Material.SmoothPlastic
	p.Anchored   = true
	p.CanCollide = false
	p.CastShadow = false
	p.Transparency = 1   -- hidden until sword equipped
	p.Parent     = workspace.CurrentCamera
	return p
end

-- Re-parent all viewmodel parts when Roblox replaces the CurrentCamera instance.
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	local cam = workspace.CurrentCamera
	if not cam then return end
	for _, p in ipairs(vmParts) do
		p.Parent = cam
	end
end)

local vmSword = vmPart(Vector3.new(0.15, 0.15, 0.15), Color3.fromRGB(170, 175, 185))
vmSword.Material    = Enum.Material.Metal
vmSword.Reflectance = 0.1
local vmSwordMesh = Instance.new("SpecialMesh")
vmSwordMesh.MeshType = Enum.MeshType.FileMesh
vmSwordMesh.MeshId   = "rbxassetid://85189930607665"
vmSwordMesh.Scale    = Vector3.new(0.1, 0.1, 0.1)
vmSwordMesh.Parent   = vmSword

local vmParts = { vmSword }

local function setVisible(on: boolean)
	local t = on and 0 or 1
	for _, p in ipairs(vmParts) do
		p.Transparency = t
	end
end

-- ── Layout (arm-local CFrames, Y-axis is along arm direction) ────────────────
-- Shoulder is the origin. Parts hang in the -Y direction from there.
-- Guard is rotated 90° around Z so its length goes across the arm (crossguard).

-- Right arm (sword hand)
local SHOULDER_OFFSET = CFrame.new(0.85, -0.35, -1.0)
local BASE_TILT       = math.rad(30)

local SWORD_LOCAL = CFrame.new(0.05, 0.20, -1.5) * CFrame.Angles(math.rad(-20), math.rad(90), 0)

-- ── Swing state ──────────────────────────────────────────────────────────────
-- pitchDelta: forward tilt offset from BASE_TILT (positive = blade sweeps down)
-- rollDelta:  lateral tilt (negative = left, positive = right)

local pitchDelta = 0
local rollDelta  = 0

RunService.RenderStepped:Connect(function()
	local shoulder = workspace.CurrentCamera.CFrame * SHOULDER_OFFSET * CFrame.Angles(BASE_TILT + pitchDelta, 0, rollDelta)
	vmSword.CFrame = shoulder * SWORD_LOCAL
end)

-- ── Procedural swing animation ───────────────────────────────────────────────

local isSwinging = false

local WINDUP_TIME  = 0.28   -- blade lifts back over head, out of view
local SLASH_TIME   = 0.25   -- fast downward sweep
local RETURN_TIME  = 0.60   -- slow return to holster

local WINDUP_PITCH = math.rad(65)    -- positive = blade swings back behind the shoulder
local WINDUP_ROLL  = math.rad(-15)   -- slight inward angle as it lifts
local SLASH_PITCH  = math.rad(-140)
local SLASH_ROLL   = math.rad(75)

local function smoothstep(t: number): number
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function playSwing()
	if isSwinging then return end
	isSwinging = true

	local elapsed = 0

	-- Phase 1: windup — blade lifts back over the shoulder, disappears above view
	while elapsed < WINDUP_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / WINDUP_TIME, 0, 1))
		pitchDelta = lerp(0, WINDUP_PITCH, t)
		rollDelta  = lerp(0, WINDUP_ROLL,  t)
	end
	pitchDelta = WINDUP_PITCH
	rollDelta  = WINDUP_ROLL

	-- Phase 2: slash — snappy diagonal sweep from windup position down to foot level
	elapsed = 0
	while elapsed < SLASH_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / SLASH_TIME, 0, 1))
		pitchDelta = lerp(WINDUP_PITCH, SLASH_PITCH, t)
		rollDelta  = lerp(WINDUP_ROLL,  SLASH_ROLL,  t)
	end
	pitchDelta = SLASH_PITCH
	rollDelta  = SLASH_ROLL

	-- Phase 2: slow smooth return to holster — no bounce
	elapsed = 0
	while elapsed < RETURN_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / RETURN_TIME, 0, 1))
		pitchDelta = lerp(SLASH_PITCH, 0, t)
		rollDelta  = lerp(SLASH_ROLL,  0, t)
	end

	pitchDelta = 0
	rollDelta  = 0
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

local hookedTools: { [Tool]: boolean } = {}

local function hookSword(tool: Tool)
	if hookedTools[tool] then return end
	hookedTools[tool] = true

	tool.Equipped:Connect(function()
		setVisible(true)
		setToolVisible(tool, false)
	end)
	tool.Unequipped:Connect(function()
		setVisible(false)
		setToolVisible(tool, true)
	end)
	tool.Destroying:Connect(function()
		hookedTools[tool] = nil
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
	task.spawn(function()
		task.wait(WINDUP_TIME)  -- fire server-side hitbox when the visual slash begins
		if SwordSwingEvent then
			SwordSwingEvent:FireServer()
		else
			warn("[SwordClient] swing ignored — SwordSwingEvent not ready yet")
		end
	end)
end)

-- ── Crosshair ─────────────────────────────────────────────────────────────────
-- Hide the default cursor and draw a small dot at screen centre. First-person
-- camera keeps the cursor locked centrally, so the dot is always over the
-- player's aim point.

UserInputService.MouseIconEnabled = false

local crosshairGui          = Instance.new("ScreenGui")
crosshairGui.Name           = "Crosshair"
crosshairGui.ResetOnSpawn   = false
crosshairGui.IgnoreGuiInset = true
crosshairGui.DisplayOrder   = 50
crosshairGui.Parent         = player:WaitForChild("PlayerGui")

local dot                   = Instance.new("Frame")
dot.Name                    = "Dot"
dot.AnchorPoint             = Vector2.new(0.5, 0.5)
dot.Position                = UDim2.fromScale(0.5, 0.5)
dot.Size                    = UDim2.fromOffset(6, 6)
dot.BackgroundColor3        = Color3.fromRGB(255, 255, 255)
dot.BorderSizePixel         = 0
dot.Parent                  = crosshairGui

local dotCorner             = Instance.new("UICorner")
dotCorner.CornerRadius      = UDim.new(1, 0)  -- fully round
dotCorner.Parent            = dot

local dotStroke             = Instance.new("UIStroke")
dotStroke.Color             = Color3.fromRGB(0, 0, 0)
dotStroke.Thickness         = 1
dotStroke.Transparency      = 0.4
dotStroke.Parent            = dot

print("[SwordClient] setup complete")

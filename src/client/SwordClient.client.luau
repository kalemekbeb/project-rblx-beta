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

-- Declared up-front so the CurrentCamera change handler below closes over a
-- real upvalue. (Previous version referenced vmParts before the local existed,
-- which silently resolved to a nil global and left the viewmodel parented to
-- the defunct camera after Roblox swapped CurrentCamera on character spawn.)
local vmParts: { Part } = {}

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
	table.insert(vmParts, p)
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
-- Default mesh; replaced at equip time with whatever mesh the Tool's Handle carries.
vmSwordMesh.MeshId   = "rbxassetid://85189930607665"
vmSwordMesh.Scale    = Vector3.new(0.1, 0.1, 0.1)
vmSwordMesh.Parent   = vmSword

-- Copy the Tool's actual mesh into the viewmodel so per-weapon meshes show up.
local function syncViewmodelMesh(tool: Tool)
	local handle = tool:FindFirstChild("Handle") :: BasePart?
	if not handle then return end
	local toolMesh = handle:FindFirstChildWhichIsA("SpecialMesh")
	if not toolMesh then return end
	vmSwordMesh.MeshId = toolMesh.MeshId
	vmSwordMesh.Scale  = toolMesh.Scale
	vmSword.Color      = handle.Color
end

local function setVisible(on: boolean)
	local t = on and 0 or 1
	for _, p in ipairs(vmParts) do
		p.Transparency = t
	end
end

-- ── Per-weapon layout ────────────────────────────────────────────────────────
-- Each attack style has its own idle stance, shoulder position, and weapon
-- orientation. The render loop reads the active layout each frame so the
-- weapon sits correctly when not attacking.
--
-- Camera-space coordinate reminder:
--   +X = right,  +Y = up,  -Z = forward (look direction)
--   Positive pitch = tilt down,  Positive yaw = turn right

-- Sword: held upright at mid-screen right, blade pointing up. Classic overhead
-- swing stance — blade up, crossguard visible, hilt at waist level.
local SWORD_SHOULDER   = CFrame.new(0.85, -0.35, -1.0)
local SWORD_BASE_TILT  = math.rad(30)
local SWORD_LOCAL      = CFrame.new(0.05, 0.20, -1.5)
	* CFrame.Angles(math.rad(-20), math.rad(90), 0)

-- Dagger: icepick / reverse grip. Blade points down toward the floor like "\",
-- pommel visible at the top of the fist. Held in the lower-right of the screen.
-- The overhead stab raise sweeps up from this low position for maximum drama.
local DAGGER_SHOULDER  = CFrame.new(1.30, -1.15, -1.40)  -- far lower-right, pushed away from camera
local DAGGER_BASE_TILT = math.rad(5)                      -- nearly level wrist
local DAGGER_LOCAL     = CFrame.new(0.05, 0.15, -0.85)
	* CFrame.Angles(math.rad(-155), math.rad(105), math.rad(12))
	-- -155° pitch: blade from +Y rotated past forward to point down ("\")
	-- 125° yaw: rotated right so blade faces outward, not flat toward camera
	-- 12° roll: natural inward wrist cant for icepick grip

-- Active layout — swapped on equip
local activeShoulder  = SWORD_SHOULDER
local activeBaseTilt  = SWORD_BASE_TILT
local activeWeaponLocal = SWORD_LOCAL

-- ── Animation state ──────────────────────────────────────────────────────────
-- All deltas are offsets from the weapon's idle stance. Zero = idle position.
--   pitchDelta:  rotation around X (positive = tilt down / blade dips)
--   yawDelta:    rotation around Y (positive = turn right)
--   rollDelta:   rotation around Z (positive = clockwise from player POV)
--   xDelta:      lateral translation (positive = right)
--   yDelta:      vertical translation (positive = up)
--   thrustDelta: depth translation (positive = toward camera, negative = forward)

local pitchDelta  = 0
local yawDelta    = 0
local rollDelta   = 0
local xDelta      = 0
local yDelta      = 0
local thrustDelta = 0

-- Current attack style — updated on equip from the Tool's AttackStyle attribute.
local currentAttackStyle: string = "swing"

RunService.RenderStepped:Connect(function()
	local cam = workspace.CurrentCamera
	if not cam then return end
	local shoulder = cam.CFrame
		* activeShoulder
		* CFrame.new(xDelta, yDelta, thrustDelta)
		* CFrame.Angles(activeBaseTilt + pitchDelta, yawDelta, rollDelta)
	vmSword.CFrame = shoulder * activeWeaponLocal
end)

-- Helper: reset all animation deltas to zero (idle pose).
local function resetDeltas()
	pitchDelta  = 0
	yawDelta    = 0
	rollDelta   = 0
	xDelta      = 0
	yDelta      = 0
	thrustDelta = 0
end

-- ── Procedural attack animations ─────────────────────────────────────────────

local isSwinging = false

local function smoothstep(t: number): number
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- ── Swing (swords / slashing weapons) ────────────────────────────────────────

local WINDUP_TIME  = 0.28
local SLASH_TIME   = 0.25
local RETURN_TIME  = 0.60

local WINDUP_PITCH = math.rad(65)
local WINDUP_ROLL  = math.rad(-15)
local SLASH_PITCH  = math.rad(-140)
local SLASH_ROLL   = math.rad(75)

local function playSwing()
	if isSwinging then return end
	isSwinging = true

	local elapsed = 0

	-- Phase 1: windup — blade lifts back over the shoulder
	while elapsed < WINDUP_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / WINDUP_TIME, 0, 1))
		pitchDelta = lerp(0, WINDUP_PITCH, t)
		rollDelta  = lerp(0, WINDUP_ROLL,  t)
	end
	pitchDelta = WINDUP_PITCH
	rollDelta  = WINDUP_ROLL

	-- Phase 2: slash — snappy diagonal sweep
	elapsed = 0
	while elapsed < SLASH_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / SLASH_TIME, 0, 1))
		pitchDelta = lerp(WINDUP_PITCH, SLASH_PITCH, t)
		rollDelta  = lerp(WINDUP_ROLL,  SLASH_ROLL,  t)
	end
	pitchDelta = SLASH_PITCH
	rollDelta  = SLASH_ROLL

	-- Phase 3: slow smooth return to ready
	elapsed = 0
	while elapsed < RETURN_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / RETURN_TIME, 0, 1))
		pitchDelta = lerp(SLASH_PITCH, 0, t)
		rollDelta  = lerp(SLASH_ROLL,  0, t)
	end

	resetDeltas()
	isSwinging = false
end

-- ── Overhead stab (stiletto / thrusting weapons) ─────────────────────────────
-- TF2 Spy backstab-inspired: arm raises the blade high overhead, then plunges
-- it downward toward the crosshair in a vicious arc.
--
-- 1. Raise: arm sweeps up and back, blade goes above the head / out of view.
--    Slight backward lean sells the windup.
-- 2. Plunge: fast, brutal downward stab. Blade arcs down toward where the
--    player is looking. The hand overshoots slightly past center for weight.
-- 3. Hold: brief impact freeze at full extension — blade buried.
-- 4. Recovery: smooth pull back up to the guard idle stance.

local STAB_RAISE_TIME   = 0.18   -- arm sweeps up overhead
local STAB_PLUNGE_TIME  = 0.10   -- fast downward stab
local STAB_HOLD_TIME    = 0.08   -- impact freeze
local STAB_RECOVER_TIME = 0.35   -- smooth return to guard

-- Raise: blade goes high above the head, arm reaches back
local STAB_RAISE_Y     =  1.20   -- way up above the head
local STAB_RAISE_Z     =  0.50   -- pull back toward camera
local STAB_RAISE_X     = -0.15   -- slight inward as arm lifts
local STAB_RAISE_PITCH = math.rad(120)   -- blade rotates back overhead (big windup)
local STAB_RAISE_YAW   = math.rad(-8)    -- slight inward twist at top
local STAB_RAISE_ROLL  = math.rad(-10)   -- wrist cants inward during raise

-- Plunge: blade comes crashing down toward crosshair
local STAB_PLUNGE_Y     = -0.30  -- overshoot below idle (blade buried)
local STAB_PLUNGE_Z     = -1.20  -- lunge forward past idle
local STAB_PLUNGE_X     =  0.05  -- center up on the stab
local STAB_PLUNGE_PITCH = math.rad(-45)  -- blade angled down into target
local STAB_PLUNGE_YAW   = math.rad(3)    -- slight outward on impact
local STAB_PLUNGE_ROLL  = math.rad(5)    -- wrist straightens out

local function playJab()
	if isSwinging then return end
	isSwinging = true

	local elapsed = 0

	-- Phase 1: raise — arm sweeps blade up overhead
	while elapsed < STAB_RAISE_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / STAB_RAISE_TIME, 0, 1))
		yDelta      = lerp(0, STAB_RAISE_Y, t)
		thrustDelta = lerp(0, STAB_RAISE_Z, t)
		xDelta      = lerp(0, STAB_RAISE_X, t)
		pitchDelta  = lerp(0, STAB_RAISE_PITCH, t)
		yawDelta    = lerp(0, STAB_RAISE_YAW,   t)
		rollDelta   = lerp(0, STAB_RAISE_ROLL,  t)
	end
	yDelta      = STAB_RAISE_Y
	thrustDelta = STAB_RAISE_Z
	xDelta      = STAB_RAISE_X
	pitchDelta  = STAB_RAISE_PITCH
	yawDelta    = STAB_RAISE_YAW
	rollDelta   = STAB_RAISE_ROLL

	-- Phase 2: plunge — vicious downward stab toward crosshair
	elapsed = 0
	while elapsed < STAB_PLUNGE_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / STAB_PLUNGE_TIME, 0, 1))
		yDelta      = lerp(STAB_RAISE_Y,     STAB_PLUNGE_Y, t)
		thrustDelta = lerp(STAB_RAISE_Z,     STAB_PLUNGE_Z, t)
		xDelta      = lerp(STAB_RAISE_X,     STAB_PLUNGE_X, t)
		pitchDelta  = lerp(STAB_RAISE_PITCH, STAB_PLUNGE_PITCH, t)
		yawDelta    = lerp(STAB_RAISE_YAW,   STAB_PLUNGE_YAW,   t)
		rollDelta   = lerp(STAB_RAISE_ROLL,  STAB_PLUNGE_ROLL,  t)
	end
	yDelta      = STAB_PLUNGE_Y
	thrustDelta = STAB_PLUNGE_Z
	xDelta      = STAB_PLUNGE_X
	pitchDelta  = STAB_PLUNGE_PITCH
	yawDelta    = STAB_PLUNGE_YAW
	rollDelta   = STAB_PLUNGE_ROLL

	-- Phase 3: hold — blade buried, impact freeze
	elapsed = 0
	while elapsed < STAB_HOLD_TIME do
		elapsed += RunService.RenderStepped:Wait()
	end

	-- Phase 4: recover — smooth pull back to guard stance
	elapsed = 0
	while elapsed < STAB_RECOVER_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / STAB_RECOVER_TIME, 0, 1))
		yDelta      = lerp(STAB_PLUNGE_Y, 0, t)
		thrustDelta = lerp(STAB_PLUNGE_Z, 0, t)
		xDelta      = lerp(STAB_PLUNGE_X, 0, t)
		pitchDelta  = lerp(STAB_PLUNGE_PITCH, 0, t)
		yawDelta    = lerp(STAB_PLUNGE_YAW,   0, t)
		rollDelta   = lerp(STAB_PLUNGE_ROLL,  0, t)
	end

	resetDeltas()
	isSwinging = false
end

-- Pick the right animation based on current weapon's attack style.
local function playAttack()
	if currentAttackStyle == "jab" then
		playJab()
	else
		playSwing()
	end
end

-- Hitbox timing per attack style: delay from input to server hitbox fire.
-- Swing fires after windup completes; jab fires after chamber + thrust.
local function getHitDelay(): number
	if currentAttackStyle == "jab" then
		return STAB_RAISE_TIME + STAB_PLUNGE_TIME  -- damage lands when blade hits bottom
	end
	return WINDUP_TIME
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
		syncViewmodelMesh(tool)
		currentAttackStyle = tool:GetAttribute("AttackStyle") or "swing"

		-- Swap idle stance to match the weapon type.
		if currentAttackStyle == "jab" then
			activeShoulder    = DAGGER_SHOULDER
			activeBaseTilt    = DAGGER_BASE_TILT
			activeWeaponLocal = DAGGER_LOCAL
		else
			activeShoulder    = SWORD_SHOULDER
			activeBaseTilt    = SWORD_BASE_TILT
			activeWeaponLocal = SWORD_LOCAL
		end
		resetDeltas()

		setVisible(true)
		setToolVisible(tool, false)
	end)
	tool.Unequipped:Connect(function()
		-- Reset to sword layout as default when nothing is equipped.
		activeShoulder    = SWORD_SHOULDER
		activeBaseTilt    = SWORD_BASE_TILT
		activeWeaponLocal = SWORD_LOCAL
		resetDeltas()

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
	local hitDelay = getHitDelay()
	task.spawn(playAttack)
	task.spawn(function()
		task.wait(hitDelay)  -- fire server-side hitbox when the strike lands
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

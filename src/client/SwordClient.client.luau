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
local GameConfig = require(Shared:WaitForChild("Config"))
-- Base melee reach (studs) used by the wall-collision raycast; mirrors the
-- server hitbox length so a swing cancels at the same distance it would land.
local SWORD_REACH = GameConfig.SWORD.SEGMENT_RAY_LENGTH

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

-- ── First-person blade trail (greatsword) ────────────────────────────────────
-- A Trail spanning the upper blade so the streak lives toward the TIP and tapers
-- to nothing at the handle. The blade runs along the viewmodel part's local +Y,
-- so both attachments sit at +Y; the tip end is higher than the mid end.
-- Enabled only while a greatsword is equipped (toggled in the equip handler).
-- WidthScale gives the comet taper over the streak's age; Lifetime is short so
-- it only shows during fast motion (a swing), then is boosted on the slam.
-- Offsets are in viewmodel-local studs — tune in Studio if the blade length of
-- the uploaded mesh differs from the stand-in.
local TRAIL_TIP_OFFSET = Vector3.new(0, 1.30, 0)
local TRAIL_MID_OFFSET = Vector3.new(0, 0.70, 0)
local TRAIL_LIFETIME_IDLE = 0.12   -- normal swing streak
local TRAIL_LIFETIME_SLAM = 0.30   -- dramatic streak on the downward slam

local vmTrailTip = Instance.new("Attachment")
vmTrailTip.Name = "TrailTip"
vmTrailTip.Position = TRAIL_TIP_OFFSET
vmTrailTip.Parent = vmSword

local vmTrailMid = Instance.new("Attachment")
vmTrailMid.Name = "TrailMid"
vmTrailMid.Position = TRAIL_MID_OFFSET
vmTrailMid.Parent = vmSword

local vmTrail = Instance.new("Trail")
vmTrail.Name          = "BladeTrail"
vmTrail.Attachment0   = vmTrailTip
vmTrail.Attachment1   = vmTrailMid
vmTrail.Lifetime      = TRAIL_LIFETIME_IDLE
vmTrail.MinLength     = 0.05
vmTrail.FaceCamera    = true
vmTrail.LightEmission = 0.7
vmTrail.LightInfluence = 0
vmTrail.Enabled       = false
vmTrail.Color = ColorSequence.new(Color3.fromRGB(225, 235, 255), Color3.fromRGB(150, 170, 215))
vmTrail.WidthScale = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1.0),
	NumberSequenceKeypoint.new(0.4, 0.55),
	NumberSequenceKeypoint.new(1, 0.0),
})
vmTrail.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.2),
	NumberSequenceKeypoint.new(1, 1.0),
})
vmTrail.Parent = vmSword

-- Copy the Tool's actual mesh into the viewmodel so per-weapon meshes show up.
-- Also copies TextureId when present (baked color textures from Blender).
local function syncViewmodelMesh(tool: Tool)
	local handle = tool:FindFirstChild("Handle") :: BasePart?
	if not handle then return end
	local toolMesh = handle:FindFirstChildWhichIsA("SpecialMesh")
	if not toolMesh then return end
	vmSwordMesh.MeshId    = toolMesh.MeshId
	vmSwordMesh.TextureId = toolMesh.TextureId or ""
	vmSwordMesh.Scale     = toolMesh.Scale
	vmSword.Color         = handle.Color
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

-- Greatsword: huge two-hander rested point-DOWN, as if the tip is dragging near
-- the floor. The handle sits high/centre and the long blade hangs down-forward
-- into view. Heavy, deliberate stance. (~195° about X flips the blade from up to
-- down-and-slightly-toward-camera; 90° yaw presents the broad face like the
-- one-hander.) Tunable in Studio.
-- First-person idle: greatsword rests in the BOTTOM-RIGHT as a "\" — grip up
-- toward centre, blade angled down to the bottom-right corner. The 45° Z-roll in
-- LOCAL tips the point-down blade over into that diagonal; SHOULDER positions it.
--   SHOULDER.x  — right/left  (higher = further right)
--   SHOULDER.y  — up/down     (higher = higher on screen; raise to reveal the grip)
--   SHOULDER.z  — distance from camera (more negative = further)
--   the Z-roll in LOCAL — clock-face tilt of the blade (+30° ≈ tip down-right)
--   the middle angle (yaw) in the inner Angles — spins the blade about its own
--     length to choose which side faces camera: 0° shows the sharp EDGE, 90°
--     shows the flat face. Doesn't affect the swing paths.
local GREATSWORD_SHOULDER  = CFrame.new(1.95, -1.20, -2.01)
local GREATSWORD_BASE_TILT = math.rad(0)
local GREATSWORD_LOCAL     = CFrame.Angles(0, 0, math.rad(10))
	* CFrame.new(0.05, -0.20, 0.05)
	* CFrame.Angles(math.rad(195), math.rad(-75), 0)
-- First-person viewmodel size, independent of the third-person meshScale.
local GREATSWORD_VM_SCALE  = Vector3.new(1.20, 1.20, 1.20)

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

-- Per-weapon reach multiplier, read from the Tool's ReachMultiplier on equip.
-- Scales the wall-collision raycast so a short dagger cancels nearer to a wall
-- than a long sword.
local currentReachMult: number = 1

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

-- ── Wall-collision cancel ─────────────────────────────────────────────────────
-- True when collidable world geometry (a wall / floor / ceiling / door — anything
-- that is NOT a character) sits within the equipped weapon's reach along the aim
-- line. Used to cancel a swing that would just bury the blade in a wall.
local function wallInReach(): boolean
	local char = player.Character
	if not char then
		return false
	end
	local head = char:FindFirstChild("Head")
	local cam  = workspace.CurrentCamera
	if not head or not head:IsA("BasePart") or not cam then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	params.IgnoreWater = true
	params.RespectCanCollide = true -- decorative / trigger parts don't block a swing
	local reach = SWORD_REACH * currentReachMult
	local result = workspace:Raycast(head.Position, cam.CFrame.LookVector * reach, params)
	if not result or not result.Instance then
		return false
	end
	-- A character in the path is a valid target, not a wall — let the hit land.
	local model = result.Instance:FindFirstAncestorOfClass("Model")
	if model and model:FindFirstChildOfClass("Humanoid") then
		return false
	end
	return true
end

-- Smoothly pull every animation delta from its CURRENT value back to the idle
-- pose. Called when a swing is interrupted by a wall, so the recoil eases out
-- from wherever the blade was rather than snapping.
local RECOIL_TIME = 0.20
local function recoilToIdle()
	local p0, y0, r0, x0, yy0, t0 = pitchDelta, yawDelta, rollDelta, xDelta, yDelta, thrustDelta
	local elapsed = 0
	while elapsed < RECOIL_TIME do
		elapsed += RunService.RenderStepped:Wait()
		local t = smoothstep(math.clamp(elapsed / RECOIL_TIME, 0, 1))
		pitchDelta  = lerp(p0,  0, t)
		yawDelta    = lerp(y0,  0, t)
		rollDelta   = lerp(r0,  0, t)
		xDelta      = lerp(x0,  0, t)
		yDelta      = lerp(yy0, 0, t)
		thrustDelta = lerp(t0,  0, t)
	end
	resetDeltas()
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

	-- Phase 2: slash — snappy diagonal sweep. A wall in the blade's path cancels
	-- the strike and recoils to idle (you can't slash through a wall).
	elapsed = 0
	while elapsed < SLASH_TIME do
		if wallInReach() then
			recoilToIdle()
			isSwinging = false
			return
		end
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

	-- Phase 2: plunge — vicious downward stab toward crosshair. Cancels to idle
	-- if the point would drive into a wall.
	elapsed = 0
	while elapsed < STAB_PLUNGE_TIME do
		if wallInReach() then
			recoilToIdle()
			isSwinging = false
			return
		end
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

-- ── Greatsword (keyframe animations via Moon Animator rig) ───────────────────
-- The greatsword uses a separate viewmodel rig with Motor6D + AnimationController
-- so animations are authored visually in Moon Animator instead of procedural math.
-- The rig is a Model parented to the camera:
--   HumanoidRootPart (anchored, tracks camera) ──Motor6D──► Blade (the mesh)
-- Three uploaded animations drive it: Idle (looped), Attack1, Attack2.
-- The procedural RenderStepped loop still runs for sword/jab weapons — the
-- greatsword hides vmSword and uses gsRig instead.

local function fireSwing()
	if SwordSwingEvent then
		SwordSwingEvent:FireServer()
	else
		warn("[SwordClient] swing ignored — SwordSwingEvent not ready yet")
	end
end

-- Animation IDs (uploaded from Moon Animator)
local GS_ANIM_IDS = {
	idle    = "rbxassetid://139738981755402",
	attack1 = "rbxassetid://107927239962021",
	attack2 = "rbxassetid://120770477799005",
}

-- Timing: when during each animation the server hitbox should fire (seconds
-- from the start of that animation track). Tune these to match the frame where
-- the blade is at the impact point in your Moon Animator timeline.
-- Formula: impact_frame / 30 (Moon Animator defaults to 30 FPS).
local GS_HIT_TIME = {
	attack1 = 10 / 30,  -- frame 10 = crossing screen centre
	attack2 = 8 / 30,   -- frame 8 = slam hits the floor
}

-- ── Build the greatsword rig ─────────────────────────────────────────────────
-- Created once, reused across equip/unequip cycles. Hidden when not active.

local gsRig = Instance.new("Model")
gsRig.Name  = "GreatswordVM"

local gsRoot         = Instance.new("Part")
gsRoot.Name          = "HumanoidRootPart"
gsRoot.Size          = Vector3.new(1, 1, 1)
gsRoot.Transparency  = 1
gsRoot.Anchored      = true
gsRoot.CanCollide     = false
gsRoot.CastShadow    = false
gsRoot.Parent        = gsRig
gsRig.PrimaryPart    = gsRoot

local gsBlade        = Instance.new("Part")
gsBlade.Name         = "Blade"
gsBlade.Size         = Vector3.new(0.3, 0.3, 0.3)
gsBlade.Transparency = 0
gsBlade.CanCollide   = false
gsBlade.Anchored     = false
gsBlade.CastShadow   = false
gsBlade.Color        = Color3.fromRGB(110, 115, 125)
gsBlade.Material     = Enum.Material.Metal
gsBlade.Parent       = gsRig

local gsMesh         = Instance.new("SpecialMesh")
gsMesh.MeshType      = Enum.MeshType.FileMesh
gsMesh.MeshId        = "rbxassetid://79718010570479"
gsMesh.Scale         = Vector3.new(1.20, 1.20, 1.20)
gsMesh.Parent        = gsBlade

local gsMotor        = Instance.new("Motor6D")
gsMotor.Name         = "Weapon"
gsMotor.Part0        = gsRoot
gsMotor.Part1        = gsBlade
gsMotor.C0           = CFrame.new(1, -0.5, -2)
gsMotor.Parent       = gsRoot

local gsAnimController = Instance.new("AnimationController")
gsAnimController.Parent = gsRig

local gsAnimator     = Instance.new("Animator")
gsAnimator.Parent    = gsAnimController

-- Trail on the rig blade (tip-weighted, same as before)
local gsTrailTip     = Instance.new("Attachment")
gsTrailTip.Name      = "TrailTip"
gsTrailTip.Position  = Vector3.new(0, 1.30, 0)
gsTrailTip.Parent    = gsBlade

local gsTrailMid     = Instance.new("Attachment")
gsTrailMid.Name      = "TrailMid"
gsTrailMid.Position  = Vector3.new(0, 0.70, 0)
gsTrailMid.Parent    = gsBlade

local gsTrail        = Instance.new("Trail")
gsTrail.Name         = "BladeTrail"
gsTrail.Attachment0  = gsTrailTip
gsTrail.Attachment1  = gsTrailMid
gsTrail.Lifetime     = TRAIL_LIFETIME_IDLE
gsTrail.MinLength    = 0.05
gsTrail.FaceCamera   = true
gsTrail.LightEmission = 0.7
gsTrail.LightInfluence = 0
gsTrail.Enabled      = false
gsTrail.Color        = ColorSequence.new(Color3.fromRGB(225, 235, 255), Color3.fromRGB(150, 170, 215))
gsTrail.WidthScale   = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1.0),
	NumberSequenceKeypoint.new(0.4, 0.55),
	NumberSequenceKeypoint.new(1, 0.0),
})
gsTrail.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.2),
	NumberSequenceKeypoint.new(1, 1.0),
})
gsTrail.Parent       = gsBlade

-- Parent to camera (hidden by default — shown on greatsword equip)
gsRig.Parent = workspace.CurrentCamera
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	local cam = workspace.CurrentCamera
	if cam then gsRig.Parent = cam end
end)

-- Pre-load the Animation objects
local gsAnims: { [string]: Animation } = {}
local gsAnimTracks: { [string]: AnimationTrack } = {}

for name, id in pairs(GS_ANIM_IDS) do
	local anim = Instance.new("Animation")
	anim.AnimationId = id
	anim.Name = "GS_" .. name
	anim.Parent = gsRig
	gsAnims[name] = anim
end

local gsAnimsLoaded = false

local function ensureAnimTracks()
	if gsAnimsLoaded then return end
	for name, anim in pairs(gsAnims) do
		local ok, track = pcall(function()
			return gsAnimator:LoadAnimation(anim)
		end)
		if ok and track then
			gsAnimTracks[name] = track
			if name == "idle" then
				track.Looped = true
				track.Priority = Enum.AnimationPriority.Idle
			else
				track.Looped = false
				track.Priority = Enum.AnimationPriority.Action
			end
		else
			warn("[SwordClient] Failed to load greatsword animation: " .. name)
		end
	end
	gsAnimsLoaded = true
end

-- ── Rig visibility ──────────────────────────────────────────────────────────

local gsRigActive = false

local function showGsRig(on: boolean)
	gsRigActive = on
	gsRoot.Transparency  = 1  -- always invisible
	gsBlade.Transparency = on and 0 or 1
	gsTrail.Enabled      = on
	if on then
		ensureAnimTracks()
		local idleTrack = gsAnimTracks["idle"]
		if idleTrack and not idleTrack.IsPlaying then
			idleTrack:Play()
		end
	else
		for _, track in pairs(gsAnimTracks) do
			if track.IsPlaying then track:Stop(0.1) end
		end
	end
end
showGsRig(false)

-- Position the rig root to the camera each frame (only when active)
RunService.RenderStepped:Connect(function()
	if not gsRigActive then return end
	local cam = workspace.CurrentCamera
	if not cam then return end
	gsRoot.CFrame = cam.CFrame
end)

-- ── Combo state ─────────────────────────────────────────────────────────────

local gsComboWindow    = 2.0
local gsComboArmed     = false
local gsComboTime      = 0
local gsChainRequested = false

local function playGreatsword2()
	isSwinging       = true
	gsComboArmed     = false
	gsChainRequested = false
	gsTrail.Lifetime = TRAIL_LIFETIME_SLAM

	local track = gsAnimTracks["attack2"]
	if track then
		track:Play(0.1)
		-- Fire server hitbox at the impact frame
		task.delay(GS_HIT_TIME.attack2, fireSwing)
		track.Stopped:Wait()
	end

	gsTrail.Lifetime = TRAIL_LIFETIME_IDLE
	-- Return to idle
	local idleTrack = gsAnimTracks["idle"]
	if idleTrack and not idleTrack.IsPlaying then
		idleTrack:Play(0.15)
	end
	isSwinging = false
end

local function playGreatsword1()
	isSwinging       = true
	gsChainRequested = false
	gsTrail.Lifetime = TRAIL_LIFETIME_IDLE

	local track = gsAnimTracks["attack1"]
	if not track then isSwinging = false; return end

	track:Play(0.1)
	-- Fire server hitbox at the impact frame
	task.delay(GS_HIT_TIME.attack1, fireSwing)

	-- Combo opens partway through Attack 1 (after the impact frame).
	-- Arm it slightly after the hit so an early chain doesn't fire before damage.
	task.delay(GS_HIT_TIME.attack1 + 0.05, function()
		gsComboArmed = true
		gsComboTime  = os.clock()
	end)

	-- Wait for Attack 1 to finish (or be interrupted by a combo chain)
	local finished = false
	local stoppedConn: RBXScriptConnection? = nil
	stoppedConn = track.Stopped:Connect(function()
		finished = true
		if stoppedConn then stoppedConn:Disconnect() end
	end)

	-- Poll for chain request while attack1 is playing
	while not finished and not gsChainRequested do
		task.wait(0.03)
	end

	if gsChainRequested then
		track:Stop(0.1)
		playGreatsword2()
		return
	end

	-- Attack 1 ended naturally — return to idle
	local idleTrack = gsAnimTracks["idle"]
	if idleTrack and not idleTrack.IsPlaying then
		idleTrack:Play(0.15)
	end
	isSwinging = false
end

local function handleGreatswordClick()
	local now = os.clock()
	if gsComboArmed and (now - gsComboTime) <= gsComboWindow then
		if isSwinging then
			gsChainRequested = true
		else
			task.spawn(playGreatsword2)
		end
		return
	end
	if isSwinging then return end
	gsComboArmed = false
	task.spawn(playGreatsword1)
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
		currentReachMult   = tool:GetAttribute("ReachMultiplier") or 1

		-- Swap idle stance to match the weapon type.
		if currentAttackStyle == "jab" then
			activeShoulder    = DAGGER_SHOULDER
			activeBaseTilt    = DAGGER_BASE_TILT
			activeWeaponLocal = DAGGER_LOCAL
			vmTrail.Enabled   = false
		elseif currentAttackStyle == "greatsword" then
			-- Greatsword uses its own keyframe rig — hide the procedural viewmodel
			-- and show the rig instead.
			setVisible(false)
			showGsRig(true)
			gsComboWindow     = tool:GetAttribute("ComboWindow") or 2.0
			gsComboArmed      = false
			gsChainRequested  = false
		else
			activeShoulder    = SWORD_SHOULDER
			activeBaseTilt    = SWORD_BASE_TILT
			activeWeaponLocal = SWORD_LOCAL
			vmTrail.Enabled   = false
		end
		resetDeltas()

		-- Show the procedural viewmodel for non-greatsword weapons only.
		-- Greatsword uses its own rig and already called setVisible(false) above.
		if currentAttackStyle ~= "greatsword" then
			setVisible(true)
		end
		setToolVisible(tool, false)
	end)
	tool.Unequipped:Connect(function()
		-- Reset to sword layout as default when nothing is equipped.
		activeShoulder    = SWORD_SHOULDER
		activeBaseTilt    = SWORD_BASE_TILT
		activeWeaponLocal = SWORD_LOCAL
		vmTrail.Enabled   = false
		gsComboArmed      = false
		gsChainRequested  = false
		showGsRig(false)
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

	-- Greatsword runs its own combo state machine and fires the hitbox at each
	-- impact internally, so it bypasses the generic windup-then-fire path.
	if currentAttackStyle == "greatsword" then
		task.spawn(handleGreatswordClick)
		return
	end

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

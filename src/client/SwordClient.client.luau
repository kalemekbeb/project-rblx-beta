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
local GREATSWORD_SHOULDER  = CFrame.new(0.85, -0.45, -1.10)
local GREATSWORD_BASE_TILT = math.rad(0)
local GREATSWORD_LOCAL     = CFrame.Angles(0, 0, math.rad(30))
	* CFrame.new(0.05, -0.20, 0.05)
	* CFrame.Angles(math.rad(195), math.rad(0), 0)
-- First-person viewmodel size, independent of the third-person meshScale.
local GREATSWORD_VM_SCALE  = Vector3.new(0.7, 0.7, 0.7)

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

-- ── Greatsword (heavy 2-hit combo) ───────────────────────────────────────────
-- Attack 1: a sweeping spin that hauls the blade up and over to above the head.
-- Attack 2 (chain within the combo window): a crushing downward slam from the
-- apex. Both have follow-through — the blade overshoots the impact point and
-- settles back rather than stopping dead. The combo is mirrored on the server,
-- which applies the heavy Attack2Damage to the slam.

local function fireSwing()
	if SwordSwingEvent then
		SwordSwingEvent:FireServer()
	else
		warn("[SwordClient] swing ignored — SwordSwingEvent not ready yet")
	end
end

-- Lerp every viewmodel delta from its current value to `target` over `dur`
-- seconds (smoothstepped); any field absent from `target` eases to 0. If
-- `shouldCancel` is supplied and returns true mid-tween, the tween stops early
-- and returns false — used to hand Attack 1's tail straight into the slam.
type DeltaTarget = { pitch: number?, yaw: number?, roll: number?, x: number?, y: number?, thrust: number? }
local function animateDeltas(target: DeltaTarget, dur: number, shouldCancel: (() -> boolean)?): boolean
	local sp, sy, sr   = pitchDelta, yawDelta, rollDelta
	local sx, syy, sth = xDelta, yDelta, thrustDelta
	local tp  = target.pitch  or 0
	local ty  = target.yaw    or 0
	local tr  = target.roll   or 0
	local tx  = target.x      or 0
	local tyy = target.y      or 0
	local tth = target.thrust or 0
	local elapsed = 0
	while elapsed < dur do
		elapsed += RunService.RenderStepped:Wait()
		if shouldCancel and shouldCancel() then return false end
		local t = smoothstep(math.clamp(elapsed / dur, 0, 1))
		pitchDelta  = lerp(sp,  tp,  t)
		yawDelta    = lerp(sy,  ty,  t)
		rollDelta   = lerp(sr,  tr,  t)
		xDelta      = lerp(sx,  tx,  t)
		yDelta      = lerp(syy, tyy, t)
		thrustDelta = lerp(sth, tth, t)
	end
	pitchDelta, yawDelta, rollDelta = tp, ty, tr
	xDelta, yDelta, thrustDelta     = tx, tyy, tth
	return true
end

-- Phase durations — weighty, sweeping.
local GS1_WINDUP  = 0.16  -- small load toward the bottom-right corner
local GS1_SWEEP1  = 0.20  -- bottom-right up across to screen centre (impact)
local GS1_SWEEP2  = 0.18  -- centre carried up to the top-left, off the screen
local GS1_HOLD    = 0.08  -- brief beat off-screen (combo arms here)
local GS1_RECOVER = 0.42  -- smoothly back down to the bottom-right idle
local GS2_RAISE   = 0.14  -- bring the blade up overhead, centred
local GS2_SLAM    = 0.16  -- crushing slam straight down to the feet (impact)
local GS2_OVER    = 0.10  -- inertia past the bottom
local GS2_RECOVER = 0.50  -- settle back to idle

-- Poses are delta offsets from the bottom-right idle. x+ = right, y+ = up;
-- positive pitch throws the blade up/back, negative drives it down/forward;
-- roll spins it through the cut. Tunable in Studio.
--
-- Attack 1: big diagonal slash from the bottom-right idle, up across the screen
-- and OFF the top-left corner, then back to idle.
local GS1_WIND    = { x = 0.25,  y = -0.20, roll = math.rad(20) }
local GS1_CENTER  = { x = -1.10, y = 1.00,  roll = math.rad(-35) }  -- crossing screen centre (fire)
local GS1_TOPLEFT = { x = -3.20, y = 2.60,  roll = math.rad(-110) } -- carried off the top-left edge
local GS1_SETTLE  = { x = -3.50, y = 2.90,  roll = math.rad(-120) } -- drifts just off-screen

-- Attack 2: raise the blade overhead and centred, then slam it straight down to
-- the feet. Big vertical centre chop — the combo payoff.
local GS2_OVERHEAD  = { x = -0.45, y = 1.40,  pitch = math.rad(150),  roll = math.rad(40), thrust = 0.10 }
local GS2_FEET      = { x = -0.30, y = -0.70, pitch = math.rad(-150), roll = math.rad(10), thrust = -0.70 }
local GS2_OVERSHOOT = { x = -0.30, y = -0.88, pitch = math.rad(-165), thrust = -0.80 }

-- Combo state (client mirror of the server).
local gsComboWindow    = 2.0    -- overwritten on equip from the Tool's ComboWindow attribute
local gsComboArmed     = false  -- Attack 1 has struck; a click within the window chains Attack 2
local gsComboTime      = 0      -- os.clock() when the combo armed
local gsChainRequested = false  -- Attack 2 queued during Attack 1's tail

-- Attack 2: raise to overhead (from wherever Attack 1 left the blade), then slam
-- straight down to the feet, fire at the bottom, overshoot, and settle to idle.
local function playGreatsword2()
	isSwinging       = true
	gsComboArmed     = false
	gsChainRequested = false
	vmTrail.Lifetime = TRAIL_LIFETIME_SLAM  -- most dramatic streak on the slam

	animateDeltas(GS2_OVERHEAD, GS2_RAISE)     -- up overhead, centred
	animateDeltas(GS2_FEET, GS2_SLAM)          -- crushing slam down to the feet
	fireSwing()                                -- impact at the bottom
	animateDeltas(GS2_OVERSHOOT, GS2_OVER)     -- inertia past it
	animateDeltas({}, GS2_RECOVER)             -- settle back to the bottom-right idle

	vmTrail.Lifetime = TRAIL_LIFETIME_IDLE
	resetDeltas()
	isSwinging = false
end

-- Attack 1: load toward the corner, then a big diagonal slash from the
-- bottom-right up across the whole screen and off the top-left, firing as the
-- blade crosses centre. Then smoothly back to idle — unless a chain is queued,
-- in which case it hands straight off to Attack 2.
local function playGreatsword1()
	isSwinging       = true
	gsChainRequested = false
	vmTrail.Lifetime = TRAIL_LIFETIME_IDLE

	animateDeltas(GS1_WIND, GS1_WINDUP)        -- load toward the corner
	animateDeltas(GS1_CENTER, GS1_SWEEP1)      -- sweep up across to centre
	fireSwing()                                -- impact crossing centre
	animateDeltas(GS1_TOPLEFT, GS1_SWEEP2)     -- carry up and off the top-left

	-- Combo opens here: a click from now until the window closes chains Attack 2.
	gsComboArmed = true
	gsComboTime  = os.clock()

	local settled = animateDeltas(GS1_SETTLE, GS1_HOLD, function() return gsChainRequested end)
	local recovered = settled and animateDeltas({}, GS1_RECOVER, function() return gsChainRequested end)
	if (not recovered) or gsChainRequested then
		playGreatsword2()  -- keeps isSwinging held through Attack 2
		return
	end
	resetDeltas()
	isSwinging = false
end

-- Click router for the greatsword: chain the slam when the combo is armed and
-- inside the window, otherwise begin a fresh Attack 1.
local function handleGreatswordClick()
	local now = os.clock()
	if gsComboArmed and (now - gsComboTime) <= gsComboWindow then
		if isSwinging then
			gsChainRequested = true   -- Attack 1 tail will hand off to the slam
		else
			playGreatsword2()         -- recovered but still in window — slam now
		end
		return
	end
	if isSwinging then return end
	gsComboArmed = false
	playGreatsword1()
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
			vmTrail.Enabled   = false
		elseif currentAttackStyle == "greatsword" then
			activeShoulder    = GREATSWORD_SHOULDER
			activeBaseTilt    = GREATSWORD_BASE_TILT
			activeWeaponLocal = GREATSWORD_LOCAL
			-- Override the scale syncViewmodelMesh just copied from the Tool so the
			-- first-person size is decoupled from the (larger) third-person meshScale.
			vmSwordMesh.Scale = GREATSWORD_VM_SCALE
			gsComboWindow     = tool:GetAttribute("ComboWindow") or 2.0
			gsComboArmed      = false
			gsChainRequested  = false
			vmTrail.Lifetime  = TRAIL_LIFETIME_IDLE
			vmTrail.Enabled   = true
		else
			activeShoulder    = SWORD_SHOULDER
			activeBaseTilt    = SWORD_BASE_TILT
			activeWeaponLocal = SWORD_LOCAL
			vmTrail.Enabled   = false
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
		vmTrail.Enabled   = false
		gsComboArmed      = false
		gsChainRequested  = false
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

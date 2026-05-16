--!strict
-- DarknessEffect.client.luau
-- Handles all client-side darkness effects for the shrinking circle zone:
--   • Single cylinder barrier visualising the circle boundary (seamless, no gaps)
--   • Warning banner when the player is within WARNING_DISTANCE of the circle edge
--   • Ceiling light dimming as the circle boundary contracts through each room
--   • Ambient sounds that swell as the player nears the circle edge

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
print("[DarknessEffect] script started")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local WARNING_DISTANCE: number = Config.DARKNESS.WARNING_DISTANCE
local CEILING_LIGHT_TAG = "CeilingLight"
local CEILING_LIGHT_MAX = 0.08  -- must match DungeonGenerator's CEILING_LIGHT_BRIGHTNESS
-- Studs from the circle edge at which sounds begin to swell toward full volume.
local AUDIO_FADE_START  = 40

-- ── Ambient sounds ─────────────────────────────────────────────────────────
-- Parented to workspace (not a Part) so they play flat; volume is ramped
-- manually each frame based on how close the player is to the circle boundary.
-- The circle has no single edge-point to hang 3D audio on, so flat + manual
-- ramp is more expressive than a fixed rolloff origin.

local function makeAmbientSound(name: string, id: string, speed: number): Sound
	local snd = Instance.new("Sound")
	snd.Name = name
	snd.SoundId = id
	snd.Looped = true
	snd.Volume = 0
	snd.PlaybackSpeed = speed
	snd.Parent = workspace
	snd:Play()
	return snd
end

local soundWind   = makeAmbientSound("DarknessWind",   "rbxassetid://8355232958", 0.7)
local soundRumble = makeAmbientSound("DarknessRumble", "rbxassetid://9125351901", 0.85)

-- ── Cylinder barrier ───────────────────────────────────────────────────────
-- A single Neon cylinder centered on the zone origin. Roblox cylinders have
-- their axis along local X by default; rotating 90° on Z (BARRIER_UPRIGHT)
-- stands it upright so the circular cross-section is horizontal and the curved
-- wall faces inward. Diameter = zone radius × 2, so players inside the zone
-- see the curved inner surface as a seamless blue force-field wall — no
-- segments, no gaps.
--
-- TweenService smoothly interpolates the cylinder's diameter between server
-- ticks (KILL_CHECK_INTERVAL) so the barrier never visibly jumps as the zone
-- shrinks. CFrame (center position) is snapped directly on each server update
-- because center drift per tick is too small to perceive.

local BARRIER_HEIGHT      = 60      -- extended so bottom cap sits underground (-27 studs)
local BARRIER_Y           = 3       -- center Y; top stays at 33, bottom at -27 (below floor)
local BARRIER_COLOR       = Color3.fromRGB(0, 120, 255)
local BARRIER_TRANSPARENCY = 0.5
local BARRIER_UPRIGHT     = CFrame.Angles(0, 0, math.pi / 2)

local barrier = Instance.new("Part")
barrier.Name         = "DarknessBarrier"
barrier.Shape        = Enum.PartType.Cylinder
barrier.Anchored     = true
barrier.CanCollide   = false
barrier.CastShadow   = false
barrier.Color        = BARRIER_COLOR
barrier.Material     = Enum.Material.ForceField
barrier.Transparency = BARRIER_TRANSPARENCY
barrier.Size         = Vector3.new(BARRIER_HEIGHT, 2, 2)
barrier.CFrame       = CFrame.new(0, -10000, 0) * BARRIER_UPRIGHT
barrier.Parent       = workspace

-- Tween duration matches the server tick interval so each update's animation
-- completes just as the next one arrives, giving uninterrupted smooth shrinking.
local sizeTweenInfo = TweenInfo.new(Config.DARKNESS.KILL_CHECK_INTERVAL, Enum.EasingStyle.Linear)
local activeSizeTween: Tween? = nil

-- ── Warning banner ─────────────────────────────────────────────────────────

local warningGui = Instance.new("ScreenGui")
warningGui.Name = "DarknessWarning"
warningGui.ResetOnSpawn = false
warningGui.IgnoreGuiInset = true
warningGui.DisplayOrder = 100
warningGui.Parent = player.PlayerGui

local banner = Instance.new("Frame")
banner.Size = UDim2.new(1, 0, 0, 90)
banner.Position = UDim2.new(0, 0, 0, 0)
banner.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
banner.BackgroundTransparency = 0.45
banner.BorderSizePixel = 0
banner.Visible = false
banner.Parent = warningGui

local bannerLabel = Instance.new("TextLabel")
bannerLabel.Size = UDim2.fromScale(1, 1)
bannerLabel.BackgroundTransparency = 1
bannerLabel.Text = "⚠  THE DARKNESS IS CLOSING IN — CONTACT DEALS DAMAGE  ⚠"
bannerLabel.TextColor3 = Color3.fromRGB(255, 30, 30)
bannerLabel.Font = Enum.Font.GothamBold
bannerLabel.TextScaled = true
bannerLabel.TextStrokeTransparency = 0.2
bannerLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
bannerLabel.Parent = banner

-- ── State ──────────────────────────────────────────────────────────────────

local currentCenter: Vector3? = nil
local currentRadius: number? = nil

local function clearAll()
	currentCenter = nil
	currentRadius = nil
	banner.Visible = false
	soundWind.Volume   = 0
	soundRumble.Volume = 0
	if activeSizeTween then
		activeSizeTween:Cancel()
		activeSizeTween = nil
	end
	barrier.CFrame = CFrame.new(0, -10000, 0) * BARRIER_UPRIGHT
end

-- ── Server event ───────────────────────────────────────────────────────────

task.spawn(function()
	print("[DarknessEffect] waiting for DarknessUpdated...")
	local event: RemoteEvent? = Shared:WaitForChild("DarknessUpdated", 300) :: RemoteEvent?
	if not event then
		warn("[DarknessEffect] DarknessUpdated never appeared")
		return
	end
	print("[DarknessEffect] connected to DarknessUpdated")

	event.OnClientEvent:Connect(function(center: Vector3, radius: number)
		if radius == math.huge then
			clearAll()
			return
		end
		currentCenter = center
		currentRadius = radius

		-- Snap barrier to the updated center, then tween its diameter to match
		-- the new radius. Cancelling any in-progress tween first avoids stacking.
		barrier.CFrame = CFrame.new(center.X, BARRIER_Y, center.Z) * BARRIER_UPRIGHT
		local diameter = radius * 2
		if activeSizeTween then
			activeSizeTween:Cancel()
		end
		activeSizeTween = TweenService:Create(barrier, sizeTweenInfo, {
			Size = Vector3.new(BARRIER_HEIGHT, diameter, diameter),
		})
		activeSizeTween:Play()
	end)
end)

-- ── Heartbeat ──────────────────────────────────────────────────────────────

RunService.Heartbeat:Connect(function()
	local center = currentCenter
	local radius = currentRadius
	if not center or not radius then return end

	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")

	-- Signed distance to the circle edge: positive = inside, negative = outside.
	local distToEdge: number
	if hrp and hrp:IsA("BasePart") then
		distToEdge = radius - ((hrp :: BasePart).Position - center).Magnitude
	else
		distToEdge = math.huge
	end

	-- Warning banner: visible when player is within WARNING_DISTANCE of the edge
	-- (inside or already outside). Pulses while visible.
	if distToEdge < WARNING_DISTANCE then
		banner.Visible = true
		banner.BackgroundTransparency = 0.05 + math.abs(math.sin(os.clock() * 5)) * 0.25
	else
		banner.Visible = false
	end

	-- Ambient audio: silent when far inside, swells to full at the edge and beyond.
	local audioT = math.clamp(1 - distToEdge / AUDIO_FADE_START, 0, 1)
	soundWind.Volume   = 0.9  * audioT
	soundRumble.Volume = 0.75 * audioT

	-- Ceiling light dimming: each light fades from full → off as the circle boundary
	-- contracts through it. edgeDist is how far inside the circle the light sits;
	-- dimming starts at roomHalf studs from the edge, finishes when the edge passes it.
	local roomHalf = Config.DUNGEON.TILE_SIZE / 2
	for _, lightPart in ipairs(CollectionService:GetTagged(CEILING_LIGHT_TAG)) do
		if not lightPart:IsA("BasePart") then continue end
		local lightPos = (lightPart :: BasePart).Position
		local edgeDist = radius - (lightPos - center).Magnitude
		local progress = math.clamp(1 - edgeDist / roomHalf, 0, 1)
		local pl = lightPart:FindFirstChildOfClass("PointLight")
		if pl then
			pl.Brightness = CEILING_LIGHT_MAX * (1 - progress)
		end
	end
end)

print("[DarknessEffect] setup complete")

--!strict
-- DarknessEffect.client.luau
-- Handles all client-side darkness effects for the shrinking circle zone:
--   • Single cylinder barrier visualising the circle boundary (seamless, no gaps)
--   • Warm PointLight at the zone centre bathing the safe area in candlelight tones
--   • Dark fog + dimmed global lighting to make the death zone feel oppressive
--   • Warning banner when the player is within WARNING_DISTANCE of the circle edge
--   • Ceiling light dimming as the circle boundary contracts through each room
--   • Ambient sounds that swell as the player nears the circle edge

local CollectionService = game:GetService("CollectionService")
local Lighting          = game:GetService("Lighting")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")

local player = Players.LocalPlayer
print("[DarknessEffect] script started")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local WARNING_DISTANCE: number = Config.DARKNESS.WARNING_DISTANCE
local CEILING_LIGHT_TAG = "CeilingLight"
local CEILING_LIGHT_MAX = 0.08  -- must match DungeonGenerator's CEILING_LIGHT_BRIGHTNESS
local AUDIO_FADE_START  = 40

-- ── Ambient sounds ─────────────────────────────────────────────────────────
-- Parented to workspace (not a Part) so they play flat; volume is ramped
-- manually each frame based on how close the player is to the circle boundary.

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
-- stands it upright. Bottom cap is buried underground so no edge is visible
-- at floor level. TweenService interpolates diameter between server ticks.

local BARRIER_HEIGHT      = 60      -- extended; bottom cap sits at Y=-27 (underground)
local BARRIER_Y           = 3       -- centre Y; top at 33, bottom at -27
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

local sizeTweenInfo = TweenInfo.new(Config.DARKNESS.KILL_CHECK_INTERVAL, Enum.EasingStyle.Linear)
local activeSizeTween: Tween? = nil

-- ── Zone warm light ────────────────────────────────────────────────────────
-- Invisible anchor Part at the zone centre with a warm PointLight. Range is
-- set to currentRadius each tick so the falloff edge coincides with the barrier
-- wall — inside feels bathed in candlelight, outside is naturally dark.

local ZONE_LIGHT_COLOR      = Color3.fromRGB(255, 200, 120)
local ZONE_LIGHT_BRIGHTNESS = 5
local ZONE_LIGHT_Y          = 5   -- a few studs above the floor

local zoneLightAnchor = Instance.new("Part")
zoneLightAnchor.Name         = "ZoneLightAnchor"
zoneLightAnchor.Anchored     = true
zoneLightAnchor.CanCollide   = false
zoneLightAnchor.CastShadow   = false
zoneLightAnchor.Transparency = 1
zoneLightAnchor.Size         = Vector3.new(1, 1, 1)
zoneLightAnchor.CFrame       = CFrame.new(0, -10000, 0)
zoneLightAnchor.Parent       = workspace

local zonePointLight = Instance.new("PointLight")
zonePointLight.Color      = ZONE_LIGHT_COLOR
zonePointLight.Brightness = ZONE_LIGHT_BRIGHTNESS
zonePointLight.Range      = 10   -- overwritten on first DarknessUpdated event
zonePointLight.Parent     = zoneLightAnchor

-- ── Zone atmosphere ────────────────────────────────────────────────────────
-- When the zone activates, global lighting shifts to make the death zone feel
-- oppressive. DungeonGenerator uses Lighting.Fog* (not Atmosphere), so we
-- match that system. Originals are saved on first activation and restored in
-- clearAll(); the server's resetLighting() will also restore on run end.

local DARK_AMBIENT    = Color3.fromRGB(0, 0, 0)
local DARK_BRIGHTNESS = 0
local DARK_FOG_COLOR  = Color3.fromRGB(0, 0, 0)
local DARK_FOG_START  = 0
-- Tight fog so areas with no PointLight go pitch black.
-- Torch PointLights (Brightness=8, Range=18) still illuminate their immediate area.
local DARK_FOG_END    = 8

type SavedLighting = {
	ambient: Color3,
	outdoorAmbient: Color3,
	brightness: number,
	fogColor: Color3,
	fogStart: number,
	fogEnd: number,
}
local savedLighting: SavedLighting? = nil

local function applyDangerLighting()
	if savedLighting then return end
	savedLighting = {
		ambient         = Lighting.Ambient,
		outdoorAmbient  = Lighting.OutdoorAmbient,
		brightness      = Lighting.Brightness,
		fogColor        = Lighting.FogColor,
		fogStart        = Lighting.FogStart,
		fogEnd          = Lighting.FogEnd,
	}
	Lighting.Ambient        = DARK_AMBIENT
	Lighting.OutdoorAmbient = DARK_AMBIENT
	Lighting.Brightness     = DARK_BRIGHTNESS
	Lighting.FogColor       = DARK_FOG_COLOR
	Lighting.FogStart       = DARK_FOG_START
	Lighting.FogEnd         = DARK_FOG_END
end

local function restoreLighting()
	if not savedLighting then return end
	Lighting.Ambient        = savedLighting.ambient
	Lighting.OutdoorAmbient = savedLighting.outdoorAmbient
	Lighting.Brightness     = savedLighting.brightness
	Lighting.FogColor       = savedLighting.fogColor
	Lighting.FogStart       = savedLighting.fogStart
	Lighting.FogEnd         = savedLighting.fogEnd
	savedLighting = nil
end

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

-- "Inside darkness" banner — shown whenever the player is outside the safe zone.
local dangerBanner = Instance.new("Frame")
dangerBanner.Size = UDim2.new(1, 0, 0, 70)
dangerBanner.Position = UDim2.new(0, 0, 0.5, -35)
dangerBanner.BackgroundColor3 = Color3.fromRGB(80, 0, 0)
dangerBanner.BackgroundTransparency = 0.2
dangerBanner.BorderSizePixel = 0
dangerBanner.Visible = false
dangerBanner.Parent = warningGui

local dangerLabel = Instance.new("TextLabel")
dangerLabel.Size = UDim2.fromScale(1, 1)
dangerLabel.BackgroundTransparency = 1
dangerLabel.Text = "GET BACK TO THE LIGHT — DARKNESS IS CONSUMING YOU"
dangerLabel.TextColor3 = Color3.fromRGB(255, 60, 60)
dangerLabel.Font = Enum.Font.GothamBold
dangerLabel.TextScaled = true
dangerLabel.TextStrokeTransparency = 0.1
dangerLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
dangerLabel.Parent = dangerBanner

-- ── State ──────────────────────────────────────────────────────────────────

local currentCenter: Vector3? = nil
local currentRadius: number? = nil
local initialWarningShown = false

local function clearAll()
	currentCenter = nil
	currentRadius = nil
	initialWarningShown = false
	banner.Visible = false
	dangerBanner.Visible = false
	soundWind.Volume   = 0
	soundRumble.Volume = 0
	if activeSizeTween then
		activeSizeTween:Cancel()
		activeSizeTween = nil
	end
	barrier.CFrame         = CFrame.new(0, -10000, 0) * BARRIER_UPRIGHT
	zoneLightAnchor.CFrame = CFrame.new(0, -10000, 0)
	restoreLighting()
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

		-- Show "closing in" banner once when darkness first starts moving, then auto-hide.
		if not initialWarningShown then
			initialWarningShown = true
			banner.Visible = true
			task.delay(4, function()
				banner.Visible = false
			end)
		end

		-- Keep the dungeon's baseline lighting (set by DungeonGenerator.setDungeonLighting):
		-- torches remain visibly lit until the zone passes them and the torch-despawn
		-- loop below destroys them. The warm zone-following PointLight still tracks
		-- the safe-zone centre so it feels distinct from the dark beyond.
		zoneLightAnchor.CFrame = CFrame.new(center.X, ZONE_LIGHT_Y, center.Z)
		zonePointLight.Range   = radius

		-- Snap barrier to updated centre, tween diameter to new radius.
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

	-- Inside-darkness warning: shown while player is outside the safe zone.
	if distToEdge < 0 then
		dangerBanner.Visible = true
		dangerBanner.BackgroundTransparency = 0.1 + math.abs(math.sin(os.clock() * 4)) * 0.25
	else
		dangerBanner.Visible = false
	end

	-- Ambient audio: silent when far inside, swells to full at the edge and beyond.
	local audioT = math.clamp(1 - distToEdge / AUDIO_FADE_START, 0, 1)
	soundWind.Volume   = 0.9  * audioT
	soundRumble.Volume = 0.75 * audioT

	-- Ceiling light dimming: fades as the zone contracts past each light.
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

	-- Torch despawn: destroy the torch model the moment the zone passes it.
	for _, torchModel in ipairs(CollectionService:GetTagged("DungeonTorch")) do
		if not torchModel:IsA("Model") then continue end
		local root = torchModel:FindFirstChildWhichIsA("BasePart")
		if not root then continue end
		local edgeDist = radius - ((root :: BasePart).Position - center).Magnitude
		if edgeDist < 0 then
			torchModel:Destroy()
		end
	end
end)

print("[DarknessEffect] setup complete")

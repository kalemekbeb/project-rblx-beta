--!strict
-- DarknessEffect.client.luau
-- Handles all client-side darkness effects for the shrinking circle zone:
--   • Ring of Neon segments visualising the circle boundary
--   • Warning banner when the player is within WARNING_DISTANCE of the circle edge
--   • Ceiling light dimming as the circle boundary contracts through each room
--   • Ambient sounds that swell as the player nears the circle edge

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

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

-- ── Ring boundary visual ───────────────────────────────────────────────────
-- 64 inward-facing Neon slabs arranged around the circle boundary. Each slab's
-- wide face points toward the circle centre so players inside the safe zone see
-- the front face clearly. Width scales with circumference each frame so the ring
-- is seamless at any radius. Parked underground when inactive.

local RING_SEGMENTS     = 180   -- enough to appear smooth at any dungeon radius
local RING_HEIGHT       = 30    -- taller than walls so the barrier reads as sky-high
local RING_Y            = 15.5  -- FLOOR_LIFT(0.5) + RING_HEIGHT/2
local RING_DEPTH        = 0.05  -- paper-thin; eliminates the "rectangle wall" look
local RING_COLOR        = Color3.fromRGB(0, 160, 255)   -- battle-royale blue
local RING_TRANSPARENCY = 0.45  -- semi-transparent force-field feel

local ringFolder = Instance.new("Folder")
ringFolder.Name   = "DarknessRing"
ringFolder.Parent = workspace

local ringParts: { Part } = {}
for _ = 1, RING_SEGMENTS do
	local seg = Instance.new("Part")
	seg.Anchored     = true
	seg.CanCollide   = false
	seg.CastShadow   = false
	seg.Color        = RING_COLOR
	seg.Material     = Enum.Material.Neon
	seg.Transparency = RING_TRANSPARENCY
	seg.Size         = Vector3.new(1, RING_HEIGHT, RING_DEPTH)
	seg.CFrame       = CFrame.new(0, -10000, 0)
	seg.Parent       = ringFolder
	table.insert(ringParts, seg)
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

-- ── State ──────────────────────────────────────────────────────────────────

local currentCenter: Vector3? = nil
local currentRadius: number? = nil

local function clearAll()
	currentCenter = nil
	currentRadius = nil
	banner.Visible = false
	soundWind.Volume   = 0
	soundRumble.Volume = 0
	for _, seg in ipairs(ringParts) do
		seg.CFrame = CFrame.new(0, -10000, 0)
	end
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

	-- Ring boundary: each slab is placed at angle θ and rotated so its face (Z axis)
	-- points inward toward the centre — front face visible to players inside the zone.
	local segAngle = (2 * math.pi) / RING_SEGMENTS
	local segWidth = (2 * math.pi * radius) / RING_SEGMENTS + 0.1
	for i, seg in ipairs(ringParts) do
		local angle = (i - 1) * segAngle
		local px = center.X + math.cos(angle) * radius
		local pz = center.Z + math.sin(angle) * radius
		seg.Size   = Vector3.new(segWidth, RING_HEIGHT, RING_DEPTH)
		-- angle points outward; add π so the face normal points inward (toward centre)
		seg.CFrame = CFrame.new(px, RING_Y, pz)
			* CFrame.fromEulerAnglesYXZ(0, angle + math.pi, 0)
	end
end)

print("[DarknessEffect] setup complete")

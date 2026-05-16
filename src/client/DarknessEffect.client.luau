--!strict
-- DarknessEffect.client.luau
-- Proximity-based darkness: fog, colour correction, sound, and a warning banner.
-- The physical wall Part is a bonus — the primary effects are Lighting-based so
-- they work through solid dungeon walls and ceilings.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer
print("[DarknessEffect] script started")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local WARNING_DISTANCE: number = Config.DARKNESS.WARNING_DISTANCE

-- ── Save original Lighting state so we can restore it when the run ends ───

local origFogEnd = Lighting.FogEnd
local origFogStart = Lighting.FogStart
local origFogColor = Lighting.FogColor

-- ── Colour correction ──────────────────────────────────────────────────────

local colorCorrection = Instance.new("ColorCorrectionEffect")
colorCorrection.Name = "DarknessCC"
colorCorrection.Enabled = false
colorCorrection.Parent = Lighting

-- ── Wall wind sound ────────────────────────────────────────────────────────
-- Sound is parented to the DarknessWall Part so Roblox's 3D rolloff makes it
-- louder the closer the player is to the wall. No manual volume ramping needed.
-- SoundId: spooky wind loop — swap if the asset is unavailable in your region.

local activeWindSound: Sound? = nil

local function attachWindSound(wallPart: BasePart)
	local snd = Instance.new("Sound")
	snd.Name = "DarknessWind"
	snd.SoundId = "rbxassetid://8355232958"  -- Wind Ambient loop (Creator Store)
	snd.Looped = true
	snd.Volume = 1
	snd.PlaybackSpeed = 0.7  -- slowed down so it feels heavy and eerie
	snd.RollOffMinDistance = 8
	snd.RollOffMaxDistance = WARNING_DISTANCE * 3
	snd.RollOffMode = Enum.RollOffMode.InverseTapered
	snd.Parent = wallPart
	snd:Play()
	activeWindSound = snd
end

workspace.ChildAdded:Connect(function(child)
	if child.Name == "DarknessWall" and child:IsA("BasePart") then
		attachWindSound(child :: BasePart)
	end
end)

local existingWall = workspace:FindFirstChild("DarknessWall")
if existingWall and existingWall:IsA("BasePart") then
	attachWindSound(existingWall :: BasePart)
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
bannerLabel.Text = "⚠  THE DARKNESS IS CLOSING IN — CONTACT KILLS  ⚠"
bannerLabel.TextColor3 = Color3.fromRGB(255, 30, 30)
bannerLabel.Font = Enum.Font.GothamBold
bannerLabel.TextScaled = true
bannerLabel.TextStrokeTransparency = 0.2
bannerLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
bannerLabel.Parent = banner

-- ── State ──────────────────────────────────────────────────────────────────

local currentWallX: number? = nil

local function clearAll()
	currentWallX = nil
	banner.Visible = false
	colorCorrection.Enabled = false
	colorCorrection.Brightness = 0
	colorCorrection.TintColor = Color3.new(1, 1, 1)
	Lighting.FogEnd = origFogEnd
	Lighting.FogStart = origFogStart
	Lighting.FogColor = origFogColor
	if activeWindSound then
		activeWindSound:Stop()
		activeWindSound = nil
	end
end

-- ── Connect to server event in background ──────────────────────────────────

task.spawn(function()
	print("[DarknessEffect] waiting for DarknessUpdated...")
	local event: RemoteEvent? = Shared:WaitForChild("DarknessUpdated", 300) :: RemoteEvent?
	if not event then
		warn("[DarknessEffect] DarknessUpdated never appeared")
		return
	end
	print("[DarknessEffect] connected to DarknessUpdated")

	event.OnClientEvent:Connect(function(wallX: number)
		print("[DarknessEffect] received wallX =", wallX)
		if wallX == math.huge then
			clearAll()
			return
		end
		currentWallX = wallX
	end)
end)

-- ── Heartbeat: update all proximity effects every frame ───────────────────

RunService.Heartbeat:Connect(function()
	local wallX = currentWallX
	if not wallX then
		return
	end

	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local dist: number
	if hrp and hrp:IsA("BasePart") then
		dist = math.max(0, (hrp :: BasePart).Position.X - wallX)
	else
		dist = math.huge
	end

	-- Fade range: effects start at 2× WARNING_DISTANCE (~80 studs), peak at wall.
	local fadeRange = WARNING_DISTANCE * 2
	local ratio = math.clamp(1 - dist / fadeRange, 0, 1)

	-- Lighting fog: thickens from 150 to 12 studs as wall closes in — very visible.
	Lighting.FogColor = Color3.fromRGB(12, 0, 0)
	Lighting.FogStart = 0
	Lighting.FogEnd = math.max(12, 150 - ratio * 138)

	-- Colour correction: red tint + screen darkening.
	if ratio > 0.01 then
		colorCorrection.Enabled = true
		colorCorrection.Brightness = -0.75 * ratio
		colorCorrection.TintColor =
			Color3.fromRGB(255, math.round(255 * (1 - ratio * 0.8)), math.round(255 * (1 - ratio * 0.95)))
	else
		colorCorrection.Enabled = false
	end

	-- Warning banner: solid red bar at top of screen, pulses when close.
	if dist < WARNING_DISTANCE then
		banner.Visible = true
		banner.BackgroundTransparency = 0.05 + math.abs(math.sin(os.clock() * 5)) * 0.25
	else
		banner.Visible = false
	end

	-- Wind sound is handled by 3D rolloff on the wall Part — no manual control needed.
end)

print("[DarknessEffect] setup complete")

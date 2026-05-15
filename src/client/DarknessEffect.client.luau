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

-- ── Sound ─────────────────────────────────────────────────────────────────
-- Uses a free Roblox library sound. If nothing plays, open the Toolbox in
-- Studio → Audio → search "horror ambient" and replace the SoundId below.

local eerieSound = Instance.new("Sound")
eerieSound.Name = "DarknessAmbient"
eerieSound.SoundId = "rbxassetid://1843644781"
eerieSound.Looped = true
eerieSound.Volume = 0
eerieSound.RollOffMaxDistance = 10000
eerieSound.Parent = workspace

-- ── Warning banner ─────────────────────────────────────────────────────────

local warningGui = Instance.new("ScreenGui")
warningGui.Name = "DarknessWarning"
warningGui.ResetOnSpawn = false
warningGui.IgnoreGuiInset = true
warningGui.DisplayOrder = 100
warningGui.Parent = player.PlayerGui

local banner = Instance.new("Frame")
banner.Size = UDim2.new(1, 0, 0, 60)
banner.Position = UDim2.new(0, 0, 0, 0)
banner.BackgroundColor3 = Color3.fromRGB(140, 0, 0)
banner.BackgroundTransparency = 0
banner.BorderSizePixel = 0
banner.Visible = false
banner.Parent = warningGui

local bannerLabel = Instance.new("TextLabel")
bannerLabel.Size = UDim2.fromScale(1, 1)
bannerLabel.BackgroundTransparency = 1
bannerLabel.Text = "!! DARKNESS IS CLOSING IN !!"
bannerLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
bannerLabel.Font = Enum.Font.GothamBold
bannerLabel.TextScaled = true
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
	eerieSound:Stop()
	eerieSound.Volume = 0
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

	-- Sound: fades in as ratio increases.
	local targetVol = ratio * 0.9
	if targetVol > 0.02 then
		if not eerieSound.IsPlaying then
			eerieSound:Play()
		end
		eerieSound.Volume = targetVol
	else
		if eerieSound.IsPlaying then
			eerieSound:Stop()
		end
	end
end)

print("[DarknessEffect] setup complete")

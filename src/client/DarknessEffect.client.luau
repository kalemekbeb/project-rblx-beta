--!strict
-- DarknessEffect.client.luau
-- Handles all client-side darkness visuals:
--   • Per-room ceiling light dimming as the wall sweeps through each room
--   • Warning banner when the wall is within WARNING_DISTANCE
--   • 3D wind sound attached to the wall Part

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
print("[DarknessEffect] script started")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local WARNING_DISTANCE: number = Config.DARKNESS.WARNING_DISTANCE
local CEILING_LIGHT_TAG        = "CeilingLight"
local CEILING_LIGHT_MAX        = 1.5   -- must match DungeonGenerator's CEILING_LIGHT_BRIGHTNESS

-- ── Wall wind sound ────────────────────────────────────────────────────────

local activeWindSound: Sound? = nil

local function attachWindSound(wallPart: BasePart)
	local snd = Instance.new("Sound")
	snd.Name = "DarknessWind"
	snd.SoundId = "rbxassetid://8355232958"
	snd.Looped = true
	snd.Volume = 1
	snd.PlaybackSpeed = 0.7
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
	if activeWindSound then
		activeWindSound:Stop()
		activeWindSound = nil
	end
	-- Ceiling lights are destroyed with the Dungeon folder server-side;
	-- no explicit reset needed here.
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

	event.OnClientEvent:Connect(function(wallX: number)
		if wallX == math.huge then
			clearAll()
			return
		end
		currentWallX = wallX
	end)
end)

-- ── Heartbeat ──────────────────────────────────────────────────────────────

RunService.Heartbeat:Connect(function()
	local wallX = currentWallX
	if not wallX then return end

	-- Warning banner: pulses when player is within WARNING_DISTANCE of the wall.
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local dist = if hrp and hrp:IsA("BasePart")
		then math.max(0, (hrp :: BasePart).Position.X - wallX)
		else math.huge

	if dist < WARNING_DISTANCE then
		banner.Visible = true
		banner.BackgroundTransparency = 0.05 + math.abs(math.sin(os.clock() * 5)) * 0.25
	else
		banner.Visible = false
	end

	-- Ceiling light dimming: each light fades from full to off as the wall
	-- sweeps from the west edge of its room to the room's centre (50% through).
	local roomHalf = Config.DUNGEON.TILE_SIZE / 2
	for _, lightPart in ipairs(CollectionService:GetTagged(CEILING_LIGHT_TAG)) do
		if not lightPart:IsA("BasePart") then continue end
		local roomX = (lightPart :: BasePart).Position.X
		-- progress: 0 when wall enters room, 1 when wall reaches room centre
		local progress = math.clamp((wallX - (roomX - roomHalf)) / roomHalf, 0, 1)
		local pl = lightPart:FindFirstChildOfClass("PointLight")
		if pl then
			pl.Brightness = CEILING_LIGHT_MAX * (1 - progress)
		end
	end

	-- Wind sound is handled by 3D rolloff on the wall Part — no manual control needed.
end)

print("[DarknessEffect] setup complete")

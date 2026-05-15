--!strict
-- init.client.luau
-- Locks the camera to first-person and renders a + shaped crosshair.
-- Cursor is hidden; crosshair replaces it for all in-game aiming.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer

-- Hide the default OS cursor.
UserInputService.MouseIconEnabled = false

-- Build the crosshair ScreenGui once. ResetOnSpawn=false keeps it alive across respawns.
local function buildCrosshair(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "Crosshair"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.IgnoreGuiInset = true

	-- Dark shadow dot for contrast on bright surfaces.
	local shadow = Instance.new("Frame")
	shadow.AnchorPoint           = Vector2.new(0.5, 0.5)
	shadow.Position              = UDim2.new(0.5, 1, 0.5, 1)
	shadow.Size                  = UDim2.fromOffset(6, 6)
	shadow.BackgroundColor3      = Color3.fromRGB(0, 0, 0)
	shadow.BackgroundTransparency = 0.4
	shadow.BorderSizePixel       = 0
	shadow.Parent                = gui

	local dot = Instance.new("Frame")
	dot.AnchorPoint           = Vector2.new(0.5, 0.5)
	dot.Position              = UDim2.new(0.5, 0, 0.5, 0)
	dot.Size                  = UDim2.fromOffset(6, 6)
	dot.BackgroundColor3      = Color3.fromRGB(255, 255, 255)
	dot.BackgroundTransparency = 0
	dot.BorderSizePixel       = 0
	dot.Parent                = gui

	-- Round the dot with a UICorner.
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot

	local shadowCorner = Instance.new("UICorner")
	shadowCorner.CornerRadius = UDim.new(1, 0)
	shadowCorner.Parent = shadow

	return gui
end

local crosshair = buildCrosshair()
crosshair.Parent = localPlayer.PlayerGui

-- Lock camera to first-person. Re-applied on CharacterAdded so respawns don't revert it.
local function lockFirstPerson()
	localPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
end

localPlayer.CharacterAdded:Connect(lockFirstPerson)

-- Apply immediately if the character already exists when this script runs.
if localPlayer.Character then
	lockFirstPerson()
end

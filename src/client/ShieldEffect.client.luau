--!strict
-- ShieldEffect.client.luau
-- First-person feedback for the Potion of Protection shield. The 3D forcefield
-- oval (ConsumableEffects, server) reads great in third person and to teammates,
-- but a sphere is back-face culled — from INSIDE it the owner sees nothing. So
-- for the local player we paint a full-screen blue tint while their shield is up.
-- Driven by the replicated ShieldHP character attribute (set/cleared server-side
-- by ConsumableEffects on drink/expire and PlayerLoadout on depletion).

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

local TINT_COLOR = Color3.fromRGB(70, 140, 255)
local TINT_BASE  = 0.72  -- transparency at full intensity (lower = more blue)
local TINT_PULSE = 0.05  -- gentle breathing pulse amplitude
local FADE_SPEED = 6     -- how fast the tint eases in/out

-- ── Overlay GUI (behind other HUDs so the bag/crosshair stay clear on top) ────
local gui = Instance.new("ScreenGui")
gui.Name = "ShieldTint"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

local tint = Instance.new("Frame")
tint.Size = UDim2.fromScale(1, 1)
tint.BackgroundColor3 = TINT_COLOR
tint.BackgroundTransparency = 1
tint.BorderSizePixel = 0
tint.Visible = false
tint.Parent = gui

-- ── Active state (smoothly eased) ─────────────────────────────────────────────
local target = 0    -- 1 while the shield is up, 0 otherwise
local intensity = 0 -- eased toward target

local function setActive(on: boolean)
	target = on and 1 or 0
end

RunService.RenderStepped:Connect(function(dt: number)
	intensity += (target - intensity) * math.min(dt * FADE_SPEED, 1)
	if intensity < 0.01 then
		tint.Visible = false
		return
	end
	tint.Visible = true
	local pulse = math.sin(os.clock() * 3) * TINT_PULSE
	-- intensity 1 → TINT_BASE(+pulse) transparency; intensity 0 → fully clear.
	tint.BackgroundTransparency = 1 - intensity * (1 - (TINT_BASE + pulse))
end)

-- ── Watch the local character's shield attribute ─────────────────────────────
local function hookCharacter(char: Model)
	local function refresh()
		local hp = char:GetAttribute("ShieldHP")
		setActive(typeof(hp) == "number" and hp > 0)
	end
	char:GetAttributeChangedSignal("ShieldHP"):Connect(refresh)
	refresh()
end

player.CharacterAdded:Connect(function(char: Model)
	setActive(false)
	hookCharacter(char)
end)
if player.Character then
	hookCharacter(player.Character)
end

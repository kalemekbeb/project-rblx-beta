--!strict
-- CoinsHud.client.luau (lobby place)
-- A small always-on readout pinned to the top-middle of the screen showing the
-- player's spendable carried coins (top, larger) and their Stash coin balance
-- (underneath, smaller) — both in gold. It just mirrors the two existing server
-- broadcasts; no authority lives here.
--   • ShopState  (ShopManager)  → carried coins
--   • StashState (StashManager) → stash coins
-- Both managers push on join and re-push on every change, so this stays live.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")

local GOLD      = Color3.fromRGB(255, 215, 0)
local GOLD_DIM  = Color3.fromRGB(232, 198, 90)

-- ── GUI ──────────────────────────────────────────────────────────────────────
local gui = Instance.new("ScreenGui")
gui.Name = "CoinsHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

local container = Instance.new("Frame")
container.AnchorPoint = Vector2.new(0.5, 0)
container.Position = UDim2.new(0.5, 0, 0, 8)
container.Size = UDim2.fromOffset(320, 64)
container.BackgroundTransparency = 1
container.Parent = gui

local function makeLabel(name: string, yOffset: number, height: number, size: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Position = UDim2.new(0, 0, 0, yOffset)
	l.Size = UDim2.new(1, 0, 0, height)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = color
	l.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	l.TextStrokeTransparency = 0.4
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.Parent = container
	return l
end

local carriedLabel = makeLabel("Carried", 0, 34, 26, GOLD)
local stashLabel   = makeLabel("Stash", 34, 24, 18, GOLD_DIM)

-- ── State + render ────────────────────────────────────────────────────────────
local carried = 0
local stash = 0

local function render()
	carriedLabel.Text = "Coins: " .. tostring(carried)
	stashLabel.Text = "Stash: " .. tostring(stash)
end
render()

-- ── Remote wiring ─────────────────────────────────────────────────────────────
task.spawn(function()
	local ev = Shared:WaitForChild("ShopState", 30) :: RemoteEvent?
	if not ev then return end
	ev.OnClientEvent:Connect(function(payload: any)
		if type(payload) == "table" and type(payload.coins) == "number" then
			carried = payload.coins
			render()
		end
	end)
end)

task.spawn(function()
	local ev = Shared:WaitForChild("StashState", 30) :: RemoteEvent?
	if not ev then return end
	ev.OnClientEvent:Connect(function(payload: any)
		if type(payload) == "table" and type(payload.coins) == "number" then
			stash = payload.coins
			render()
		end
	end)
end)

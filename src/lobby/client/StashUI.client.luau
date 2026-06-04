--!strict
-- StashUI.client.luau (lobby place)
-- Renders the STASH vault panel when the server fires OpenStash (from the
-- ProximityPrompt on the stash counter). Shows the vault grid + coins X/CAP, and
-- lets the player rearrange stored loot by dragging. Authority lives in
-- StashManager; the client only renders and forwards move intents.
--
-- Uses the same flat style and simple-silhouette item rendering as the dungeon
-- inventory (silhouettes inlined here so the lobby UI has no dungeon dependency).

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")

local LobbyShared     = ReplicatedStorage:WaitForChild("LobbyShared")
local InventoryConfig = require(LobbyShared:WaitForChild("InventoryConfig"))

local OpenStash    = Shared:WaitForChild("OpenStash",  30) :: RemoteEvent
local StashStateEv = Shared:WaitForChild("StashState", 30) :: RemoteEvent
local StashAction  = Shared:WaitForChild("StashAction", 30) :: RemoteFunction

type ItemStack = InventoryConfig.ItemStack

local COL = {
	panel      = Color3.fromRGB(26, 26, 30),
	header     = Color3.fromRGB(34, 34, 40),
	slot       = Color3.fromRGB(18, 18, 22),
	slotBorder = Color3.fromRGB(70, 70, 80),
	silEmpty   = Color3.fromRGB(60, 62, 72),
	silFill    = Color3.fromRGB(205, 208, 218),
	text       = Color3.fromRGB(235, 235, 240),
	textDim    = Color3.fromRGB(120, 120, 135),
	gold       = Color3.fromRGB(230, 200, 110),
	over       = Color3.fromRGB(220, 110, 110),
}

-- ── Silhouettes (same set as the inventory) ──────────────────────────────────
local SIL: { [string]: { { any } } } = {
	Helmet     = { {0.22,0.16,0.56,0.50,"circle"}, {0.22,0.54,0.56,0.18} },
	Chestplate = { {0.30,0.22,0.40,0.58}, {0.12,0.22,0.18,0.18}, {0.70,0.22,0.18,0.18} },
	Pants      = { {0.30,0.16,0.16,0.68}, {0.54,0.16,0.16,0.68} },
	Boots      = { {0.34,0.14,0.18,0.50}, {0.34,0.58,0.42,0.24} },
	Gloves     = { {0.30,0.38,0.40,0.42}, {0.33,0.16,0.08,0.26}, {0.46,0.13,0.08,0.30}, {0.59,0.16,0.08,0.26}, {0.22,0.42,0.08,0.20} },
	Pendant    = { {0.47,0.12,0.06,0.36}, {0.37,0.44,0.26,0.26,"circle"} },
	Ring       = { {0.28,0.28,0.44,0.44,"ring"} },
	Weapon     = { {0.45,0.10,0.10,0.56}, {0.33,0.64,0.34,0.08}, {0.46,0.70,0.08,0.20} },
	Consumable = { {0.40,0.16,0.20,0.14}, {0.34,0.28,0.32,0.54} },
}

local function drawSilhouette(container: Frame, category: string?, color: Color3)
	for _, c in ipairs(container:GetChildren()) do c:Destroy() end
	local spec = category and SIL[category]
	if not spec then return end
	for _, r in ipairs(spec) do
		local f = Instance.new("Frame")
		f.BackgroundColor3 = color; f.BorderSizePixel = 0
		f.Position = UDim2.fromScale(r[1], r[2]); f.Size = UDim2.fromScale(r[3], r[4])
		f.Parent = container
		local shape = r[5]
		if shape == "circle" then
			Instance.new("UICorner", f).CornerRadius = UDim.new(0.5, 0)
		elseif shape == "ring" then
			f.BackgroundTransparency = 1
			Instance.new("UICorner", f).CornerRadius = UDim.new(0.5, 0)
			local st = Instance.new("UIStroke"); st.Thickness = 3; st.Color = color; st.Parent = f
		else
			Instance.new("UICorner", f).CornerRadius = UDim.new(0, 2)
		end
	end
end

-- ── State ────────────────────────────────────────────────────────────────────
local payload: any = nil

-- ── GUI ──────────────────────────────────────────────────────────────────────
local gui          = Instance.new("ScreenGui")
gui.Name           = "StashUI"
gui.ResetOnSpawn   = false
gui.IgnoreGuiInset = false
gui.DisplayOrder   = 18
gui.Enabled        = false
gui.Parent         = player:WaitForChild("PlayerGui")

local dim                  = Instance.new("Frame")
dim.Size                   = UDim2.new(1, 0, 1, 0)
dim.BackgroundColor3       = Color3.new(0, 0, 0)
dim.BackgroundTransparency = 0.45
dim.BorderSizePixel        = 0
dim.Parent                 = gui

local PANEL_W, PANEL_H = 590, 470
local panel            = Instance.new("Frame")
panel.AnchorPoint      = Vector2.new(0.5, 0.5)
panel.Position         = UDim2.new(0.5, 0, 0.5, 0)
panel.Size             = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.BackgroundColor3 = COL.panel
panel.BorderSizePixel  = 0
panel.Parent           = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)
do
	local s = Instance.new("UIStroke"); s.Thickness = 2; s.Color = COL.slotBorder; s.Transparency = 0.4; s.Parent = panel
end

local header             = Instance.new("Frame")
header.Size              = UDim2.new(1, 0, 0, 60)
header.BackgroundColor3  = COL.header
header.BorderSizePixel   = 0
header.Parent            = panel
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 10)

local title              = Instance.new("TextLabel")
title.Position           = UDim2.fromOffset(20, 0)
title.Size               = UDim2.new(0, 200, 1, 0)
title.BackgroundTransparency = 1
title.Text               = "STASH"
title.Font               = Enum.Font.GothamBold
title.TextSize           = 26
title.TextColor3         = COL.text
title.TextXAlignment     = Enum.TextXAlignment.Left
title.Parent             = header

local coinsLabel             = Instance.new("TextLabel")
coinsLabel.AnchorPoint       = Vector2.new(1, 0.5)
coinsLabel.Position          = UDim2.new(1, -70, 0.5, 0)
coinsLabel.Size              = UDim2.new(0, 220, 0, 28)
coinsLabel.BackgroundTransparency = 1
coinsLabel.Text              = "0 / 1000"
coinsLabel.Font              = Enum.Font.GothamBold
coinsLabel.TextSize          = 20
coinsLabel.TextColor3        = COL.gold
coinsLabel.TextXAlignment    = Enum.TextXAlignment.Right
coinsLabel.Parent            = header

local closeBtn           = Instance.new("TextButton")
closeBtn.AnchorPoint     = Vector2.new(1, 0.5)
closeBtn.Position        = UDim2.new(1, -16, 0.5, 0)
closeBtn.Size            = UDim2.fromOffset(40, 40)
closeBtn.BackgroundColor3= Color3.fromRGB(160, 50, 50)
closeBtn.BorderSizePixel = 0
closeBtn.Text            = "\u{2715}"
closeBtn.Font            = Enum.Font.GothamBold
closeBtn.TextSize        = 22
closeBtn.TextColor3      = COL.text
closeBtn.Parent          = header
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 8)

-- Grid container (filled once we know width/height from the first payload).
local gridFrame             = Instance.new("Frame")
gridFrame.Position          = UDim2.fromOffset(0, 72)
gridFrame.Size              = UDim2.new(1, 0, 1, -84)
gridFrame.BackgroundTransparency = 1
gridFrame.Parent            = panel

-- Drag ghost
local ghost                  = Instance.new("Frame")
ghost.Size                   = UDim2.fromOffset(46, 46)
ghost.BackgroundColor3       = COL.header
ghost.BackgroundTransparency = 0.1
ghost.Visible                = false
ghost.ZIndex                 = 50
ghost.Parent                 = gui
Instance.new("UICorner", ghost).CornerRadius = UDim.new(0, 5)
local ghostSil               = Instance.new("Frame")
ghostSil.AnchorPoint         = Vector2.new(0.5, 0.5)
ghostSil.Position            = UDim2.fromScale(0.5, 0.5)
ghostSil.Size                = UDim2.new(1, -10, 1, -10)
ghostSil.BackgroundTransparency = 1
ghostSil.ZIndex              = 51
ghostSil.Parent              = ghost

-- ── Slots ────────────────────────────────────────────────────────────────────
type Slot = { index: number, button: TextButton, sil: Frame, count: TextLabel }
local slots: { [number]: Slot } = {}
local hoverIndex: number? = nil
local built = false

-- Drag state + starter, defined before buildGrid so slot buttons can call it.
local drag = { active = false, from = 0 }
local function startDrag(i: number)
	if not gui.Enabled then return end
	local st = payload and payload.grid[i]
	if not st then return end
	drag.active = true; drag.from = i
	local def = InventoryConfig.byId[st.defId]
	drawSilhouette(ghostSil, def and def.category, COL.silFill)
	ghost.BackgroundColor3 = def and def.color:Lerp(COL.header, 0.55) or COL.header
	ghost.Visible = true
end

local function buildGrid(w: number, h: number)
	if built then return end
	built = true
	local n = w * h
	local cell, gap = 48, 5
	local gw = w * cell + (w - 1) * gap
	local gh = h * cell + (h - 1) * gap
	local ox = math.floor((PANEL_W - gw) / 2)
	local oy = math.floor(((PANEL_H - 84) - gh) / 2)  -- gridFrame height is PANEL_H-84; fixed so it works before first render
	if oy < 0 then oy = 6 end
	for i = 1, n do
		local col = (i - 1) % w
		local row = math.floor((i - 1) / w)
		local b = Instance.new("TextButton")
		b.Name = "Slot" .. i
		b.Position = UDim2.fromOffset(ox + col * (cell + gap), oy + row * (cell + gap))
		b.Size = UDim2.fromOffset(cell, cell)
		b.BackgroundColor3 = COL.slot
		b.AutoButtonColor = false
		b.Text = ""
		b.BorderSizePixel = 0
		b.Parent = gridFrame
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
		local st = Instance.new("UIStroke"); st.Thickness = 1; st.Color = COL.slotBorder; st.Transparency = 0.35; st.Parent = b
		local sil = Instance.new("Frame")
		sil.AnchorPoint = Vector2.new(0.5, 0.5); sil.Position = UDim2.fromScale(0.5, 0.5)
		sil.Size = UDim2.new(1, -14, 1, -14); sil.BackgroundTransparency = 1; sil.Parent = b
		local count = Instance.new("TextLabel")
		count.AnchorPoint = Vector2.new(1, 1); count.Position = UDim2.new(1, -3, 1, -1)
		count.Size = UDim2.new(1, -4, 0, 16); count.BackgroundTransparency = 1
		count.Font = Enum.Font.GothamBold; count.TextSize = 13; count.Text = ""
		count.TextColor3 = COL.text; count.TextXAlignment = Enum.TextXAlignment.Right
		count.TextYAlignment = Enum.TextYAlignment.Bottom; count.ZIndex = 3; count.Parent = b
		local slot: Slot = { index = i, button = b, sil = sil, count = count }
		slots[i] = slot
		b.MouseEnter:Connect(function() hoverIndex = i end)
		b.MouseLeave:Connect(function() if hoverIndex == i then hoverIndex = nil end end)
		b.MouseButton1Down:Connect(function() startDrag(i) end)
	end
end

-- ── Rendering ────────────────────────────────────────────────────────────────
local function setSlot(slot: Slot, st: ItemStack?)
	if st then
		local def = InventoryConfig.byId[st.defId]
		drawSilhouette(slot.sil, def and def.category, COL.silFill)
		slot.button.BackgroundColor3 = def and def.color:Lerp(COL.slot, 0.8) or COL.slot
		slot.count.Text = (def and def.stackable and st.count > 0) and tostring(st.count) or ""
	else
		drawSilhouette(slot.sil, nil, COL.silEmpty)
		slot.button.BackgroundColor3 = COL.slot
		slot.count.Text = ""
	end
end

local function render()
	if not payload then return end
	buildGrid(payload.width, payload.height)
	for i, slot in pairs(slots) do
		setSlot(slot, payload.grid[i])
	end
	local coins, cap = payload.coins or 0, payload.coinCap or 1000
	coinsLabel.Text = tostring(coins) .. " / " .. tostring(cap)
	coinsLabel.TextColor3 = (coins > cap) and COL.over or COL.gold
end

-- ── Drag-drop ────────────────────────────────────────────────────────────────
local UserInputService = game:GetService("UserInputService")
local RunService       = game:GetService("RunService")

local function endDrag()
	if not drag.active then return end
	drag.active = false
	ghost.Visible = false
	local from, to = drag.from, hoverIndex
	-- Only commit to a real, different slot. Dropped off-screen / on no slot →
	-- the item simply stays where it was picked up (it never left its slot in
	-- state; render() just makes sure the visuals are consistent).
	if to and slots[to] and to ~= from then
		task.spawn(function() StashAction:InvokeServer({ type = "move", from = from, to = to }) end)
	else
		render()
	end
end

-- Releasing the mouse outside the game window doesn't fire InputEnded, so cancel
-- any in-progress drag when focus is lost — the item snaps back to its slot.
UserInputService.WindowFocusReleased:Connect(function()
	if drag.active then
		drag.active = false
		ghost.Visible = false
		render()
	end
end)

RunService.RenderStepped:Connect(function()
	if drag.active then
		local m = UserInputService:GetMouseLocation()
		ghost.Position = UDim2.fromOffset(m.X - 23, m.Y - 23)
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then endDrag() end
end)

-- ── Open / close ─────────────────────────────────────────────────────────────
local function setOpen(open: boolean)
	gui.Enabled = open
	if not open and drag.active then endDrag() end
end

closeBtn.MouseButton1Click:Connect(function() setOpen(false) end)
UserInputService.InputBegan:Connect(function(input: InputObject, gp: boolean)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.Escape and gui.Enabled then setOpen(false) end
end)

-- ── Remote wiring ────────────────────────────────────────────────────────────
OpenStash.OnClientEvent:Connect(function(p: any)
	if type(p) ~= "table" or type(p.state) ~= "table" then return end
	payload = p.state
	render()
	setOpen(true)
end)

StashStateEv.OnClientEvent:Connect(function(p: any)
	if type(p) ~= "table" then return end
	payload = p
	if gui.Enabled then render() end
end)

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

-- Render an item's visual into `container`: the real uploaded icon (def.imageId,
-- from the ItemData bridge) when present, category silhouette as the fallback.
local function drawItemIcon(container: Frame, def: any, fillColor: Color3)
	if def and def.imageId then
		for _, c in ipairs(container:GetChildren()) do
			c:Destroy()
		end
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(1, 1)
		img.ScaleType = Enum.ScaleType.Fit
		img.Image = def.imageId
		img.ZIndex = container.ZIndex + 1
		img.Parent = container
		return
	end
	drawSilhouette(container, def and def.category, fillColor)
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
coinsLabel.AnchorPoint       = Vector2.new(1, 0)
coinsLabel.Position          = UDim2.new(1, -70, 0, 6)
coinsLabel.Size              = UDim2.new(0, 220, 0, 24)
coinsLabel.BackgroundTransparency = 1
coinsLabel.Text              = "0 / 1000"
coinsLabel.Font              = Enum.Font.GothamBold
coinsLabel.TextSize          = 20
coinsLabel.TextColor3        = COL.gold
coinsLabel.TextXAlignment    = Enum.TextXAlignment.Right
coinsLabel.Parent            = header

-- ── Deposit / Withdraw coin buttons (beside the coin readout) ────────────────
-- Move coins between the player's carried wallet (ShopManager) and this stash
-- pool. No amount sent = "all that fits"; the server clamps to both caps.
local function coinBtn(text: string, xOffset: number, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.AnchorPoint = Vector2.new(1, 1)
	b.Position = UDim2.new(1, xOffset, 1, -6)
	b.Size = UDim2.fromOffset(86, 22)
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Font = Enum.Font.GothamBold
	b.TextSize = 13
	b.Text = text
	b.TextColor3 = COL.text
	b.Parent = header
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
	return b
end
local depositBtn  = coinBtn("Deposit",  -162, Color3.fromRGB(54, 96, 60))
local withdrawBtn = coinBtn("Withdraw", -70,  Color3.fromRGB(96, 78, 44))

-- ── Amount-entry overlay (classic Roblox style) ──────────────────────────────
-- Clicking Deposit/Withdraw pops a modal over the stash: a grey input box with
-- white text, a row of green +N quick buttons, and a green confirm. The chosen
-- amount is clamped server-side to both the wallet and stash caps.
local CLASSIC_GREEN    = Color3.fromRGB(46, 174, 80)
local CLASSIC_GREEN_DK = Color3.fromRGB(28, 120, 54)
local CLASSIC_RED      = Color3.fromRGB(196, 60, 60)
local CLASSIC_RED_DK   = Color3.fromRGB(130, 32, 32)
local BOX_GREY         = Color3.fromRGB(115, 117, 122)
local INCREMENTS       = { 50, 100, 500, 1000, 5000 }

local amountMode = "depositCoins"

-- Full-screen blocker so clicks don't fall through to the stash behind it.
local amountModal = Instance.new("Frame")
amountModal.Name = "AmountModal"
amountModal.Size = UDim2.fromScale(1, 1)
amountModal.BackgroundColor3 = Color3.new(0, 0, 0)
amountModal.BackgroundTransparency = 0.5
amountModal.BorderSizePixel = 0
amountModal.Visible = false
amountModal.Active = true
amountModal.ZIndex = 60
amountModal.Parent = gui

local mPanel = Instance.new("Frame")
mPanel.AnchorPoint = Vector2.new(0.5, 0.5)
mPanel.Position = UDim2.fromScale(0.5, 0.5)
mPanel.Size = UDim2.fromOffset(384, 248)
mPanel.BackgroundColor3 = COL.panel
mPanel.BorderSizePixel = 0
mPanel.ZIndex = 61
mPanel.Parent = amountModal
Instance.new("UICorner", mPanel).CornerRadius = UDim.new(0, 10)
do local s = Instance.new("UIStroke"); s.Thickness = 2; s.Color = COL.slotBorder; s.Transparency = 0.4; s.Parent = mPanel end

local mTitle = Instance.new("TextLabel")
mTitle.Position = UDim2.fromOffset(0, 14)
mTitle.Size = UDim2.new(1, 0, 0, 28)
mTitle.BackgroundTransparency = 1
mTitle.Font = Enum.Font.GothamBold
mTitle.TextSize = 22
mTitle.Text = "Deposit Coins"
mTitle.TextColor3 = COL.text
mTitle.ZIndex = 62
mTitle.Parent = mPanel

local amountBox = Instance.new("TextBox")
amountBox.AnchorPoint = Vector2.new(0.5, 0)
amountBox.Position = UDim2.new(0.5, 0, 0, 54)
amountBox.Size = UDim2.fromOffset(300, 52)
amountBox.BackgroundColor3 = BOX_GREY
amountBox.BorderSizePixel = 0
amountBox.Font = Enum.Font.GothamBold
amountBox.TextSize = 26
amountBox.TextColor3 = Color3.new(1, 1, 1)
amountBox.PlaceholderText = "0"
amountBox.PlaceholderColor3 = Color3.fromRGB(220, 220, 220)
amountBox.Text = "0"
amountBox.ClearTextOnFocus = false
amountBox.ZIndex = 62
amountBox.Parent = mPanel
Instance.new("UICorner", amountBox).CornerRadius = UDim.new(0, 6)
do local s = Instance.new("UIStroke"); s.Thickness = 2; s.Color = Color3.fromRGB(70, 72, 78); s.Parent = amountBox end

local function currentAmount(): number
	return tonumber(amountBox.Text) or 0
end
local function setAmount(n: number)
	amountBox.Text = tostring(math.max(0, math.floor(n)))
end
-- Keep the box digits-only.
amountBox:GetPropertyChangedSignal("Text"):Connect(function()
	local cleaned = (string.gsub(amountBox.Text, "%D", ""))
	if cleaned ~= amountBox.Text then amountBox.Text = cleaned end
end)

-- Shared green-button factory (classic look: green fill, darker stroke, white text).
local function greenButton(parent: Instance, text: string, w: number, h: number): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(w, h)
	b.BackgroundColor3 = CLASSIC_GREEN
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
	b.Text = text
	b.TextColor3 = Color3.new(1, 1, 1)
	b.ZIndex = 62
	b.Parent = parent
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
	do local s = Instance.new("UIStroke"); s.Thickness = 1.5; s.Color = CLASSIC_GREEN_DK; s.Parent = b end
	return b
end

-- Quick +N buttons row.
local incRow = Instance.new("Frame")
incRow.AnchorPoint = Vector2.new(0.5, 0)
incRow.Position = UDim2.new(0.5, 0, 0, 120)
incRow.Size = UDim2.fromOffset(348, 32)
incRow.BackgroundTransparency = 1
incRow.ZIndex = 62
incRow.Parent = mPanel
do
	local lay = Instance.new("UIListLayout")
	lay.FillDirection = Enum.FillDirection.Horizontal
	lay.HorizontalAlignment = Enum.HorizontalAlignment.Center
	lay.VerticalAlignment = Enum.VerticalAlignment.Center
	lay.Padding = UDim.new(0, 6)
	lay.Parent = incRow
end
-- Stored so openAmountMenu can re-sign (+/-) and recolor (green/red) per mode.
local incButtons: { { btn: TextButton, inc: number } } = {}
for _, inc in ipairs(INCREMENTS) do
	local b = greenButton(incRow, "+" .. tostring(inc), 62, 30)
	b.MouseButton1Click:Connect(function() setAmount(currentAmount() + inc) end)
	table.insert(incButtons, { btn = b, inc = inc })
end

-- Confirm (green) + Cancel (grey).
local confirmBtn = greenButton(mPanel, "Deposit", 154, 40)
confirmBtn.AnchorPoint = Vector2.new(1, 1)
confirmBtn.Position = UDim2.new(1, -20, 1, -18)

local cancelBtn = Instance.new("TextButton")
cancelBtn.AnchorPoint = Vector2.new(0, 1)
cancelBtn.Position = UDim2.new(0, 20, 1, -18)
cancelBtn.Size = UDim2.fromOffset(120, 40)
cancelBtn.BackgroundColor3 = Color3.fromRGB(90, 92, 98)
cancelBtn.BorderSizePixel = 0
cancelBtn.Font = Enum.Font.GothamBold
cancelBtn.TextSize = 15
cancelBtn.Text = "Cancel"
cancelBtn.TextColor3 = COL.text
cancelBtn.ZIndex = 62
cancelBtn.Parent = mPanel
Instance.new("UICorner", cancelBtn).CornerRadius = UDim.new(0, 6)

local function closeAmount()
	amountModal.Visible = false
end
local function openAmountMenu(mode: string)
	amountMode = mode
	local isWithdraw = mode == "withdrawCoins"
	local fill   = isWithdraw and CLASSIC_RED or CLASSIC_GREEN
	local stroke = isWithdraw and CLASSIC_RED_DK or CLASSIC_GREEN_DK
	local sign   = isWithdraw and "-" or "+"

	-- Re-sign + recolor the quick buttons for this mode (they still raise the
	-- amount; the sign is just deposit-into vs withdraw-out-of the stash).
	for _, e in incButtons do
		e.btn.Text = sign .. tostring(e.inc)
		e.btn.BackgroundColor3 = fill
		local st = e.btn:FindFirstChildOfClass("UIStroke")
		if st then st.Color = stroke end
	end
	confirmBtn.BackgroundColor3 = fill
	local cst = confirmBtn:FindFirstChildOfClass("UIStroke")
	if cst then cst.Color = stroke end

	mTitle.Text = isWithdraw and "Withdraw Coins" or "Deposit Coins"
	confirmBtn.Text = isWithdraw and "Withdraw" or "Deposit"
	setAmount(0)
	amountModal.Visible = true
end
cancelBtn.MouseButton1Click:Connect(closeAmount)
confirmBtn.MouseButton1Click:Connect(function()
	local n = currentAmount()
	closeAmount()
	if n > 0 then
		task.spawn(function() StashAction:InvokeServer({ type = amountMode, amount = n }) end)
	end
end)
depositBtn.MouseButton1Click:Connect(function() openAmountMenu("depositCoins") end)
withdrawBtn.MouseButton1Click:Connect(function() openAmountMenu("withdrawCoins") end)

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
	drawItemIcon(ghostSil, def, COL.silFill)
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
		drawItemIcon(slot.sil, def, COL.silFill)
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
	if not open then
		closeAmount()  -- never leave the amount modal up when the stash closes
		if drag.active then endDrag() end
	end
end

closeBtn.MouseButton1Click:Connect(function() setOpen(false) end)
UserInputService.InputBegan:Connect(function(input: InputObject, gp: boolean)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.Escape and gui.Enabled then
		-- Escape backs out of the amount modal first, then the stash.
		if amountModal.Visible then
			closeAmount()
		else
			setOpen(false)
		end
	end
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

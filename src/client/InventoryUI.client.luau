--!strict
-- InventoryUI.client.luau (lobby place)
-- Renders the Armour / Weapons / Inventory overlay and forwards player intents to
-- the server (InventoryManager). The client never decides outcomes — it asks, the
-- server validates and syncs back the authoritative state, which we then render.
--
-- Slots are real TextButtons that track hover (MouseEnter/Leave), so drag-drop and
-- right-click always target the exact slot under the cursor — no pixel hit-testing.
-- Empty slots show a simple silhouette of what they hold (drawn from UI primitives,
-- no emoji / no image assets). Filled slots show the item's category silhouette
-- tinted by the item, plus a stack count.
--
-- Interactions: drag between any two slots; right-click toggles equip/unequip; TAB
-- opens/closes (frees the cursor while open). Keys 1/2 select a weapon slot. Keys
-- 3/4 cycle the active slot of bank A/B — but only while the overlay is CLOSED, so
-- it behaves like the in-world quick-swap it's meant to be. Mouse1 (overlay closed,
-- a consumable held) uses the active consumable.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")

local LobbyShared     = ReplicatedStorage:WaitForChild("LobbyShared")
local InventoryConfig = require(LobbyShared:WaitForChild("InventoryConfig"))

local InventorySync   = Shared:WaitForChild("InventorySync",   30) :: RemoteEvent
local InventoryAction = Shared:WaitForChild("InventoryAction", 30) :: RemoteFunction

type ItemStack = InventoryConfig.ItemStack

-- ── Palette (flat, minimal — solid greys/blacks) ─────────────────────────────
local COL = {
	panel      = Color3.fromRGB(26, 26, 30),
	header     = Color3.fromRGB(34, 34, 40),
	slot       = Color3.fromRGB(18, 18, 22),
	slotBorder = Color3.fromRGB(70, 70, 80),
	active     = Color3.fromRGB(230, 230, 240),
	silEmpty   = Color3.fromRGB(70, 72, 82),   -- faint silhouette in empty slots
	silFill    = Color3.fromRGB(205, 208, 218), -- silhouette in filled slots
	text       = Color3.fromRGB(235, 235, 240),
	textDim    = Color3.fromRGB(120, 120, 135),
	gold       = Color3.fromRGB(230, 200, 110),
}

-- ── Panel geometry ───────────────────────────────────────────────────────────
local PANEL_W, PANEL_H = 600, 640

local EQUIP_LAYOUT: { [string]: { number } } = {
	Weapon1    = { 116,  16, 64, 100 },
	Weapon2    = { 420,  16, 64, 100 },
	Helmet     = { 268,  20, 64,  64 },
	Pendant    = { 344,  26, 52,  52 },
	Gloves     = { 180, 116, 60,  60 },
	Chestplate = { 266, 104, 68,  76 },
	RingRight  = { 352, 118, 48,  48 },
	RingLeft   = { 180, 190, 48,  48 },
	Pants      = { 266, 192, 68,  76 },
	Boots      = { 346, 196, 56,  56 },
}

local QUICK_LAYOUT: { { number } } = {
	{ 12, 116, 60, 60 }, { 12, 196, 60, 60 }, { 12, 276, 60, 60 },   -- Bank A (1-3, left)
	{ 528, 116, 60, 60 }, { 528, 196, 60, 60 }, { 528, 276, 60, 60 }, -- Bank B (4-6, right)
}

local GRID_CELL, GRID_GAP = 44, 4
local GRID_W = InventoryConfig.GRID_WIDTH * GRID_CELL + (InventoryConfig.GRID_WIDTH - 1) * GRID_GAP
local GRID_X = math.floor((PANEL_W - GRID_W) / 2)
local GRID_Y = 336

-- ── Silhouettes ──────────────────────────────────────────────────────────────
-- Each category is a small set of rectangles/shapes in normalised (0..1) space.
-- Shape tags: nil = rounded rect, "circle" = full-round, "ring" = hollow circle.
local SIL: { [string]: { { any } } } = {
	Helmet     = { {0.22,0.16,0.56,0.50,"circle"}, {0.22,0.54,0.56,0.18} },
	Chestplate = { {0.30,0.22,0.40,0.58}, {0.12,0.22,0.18,0.18}, {0.70,0.22,0.18,0.18} },
	Pants      = { {0.30,0.16,0.16,0.68}, {0.54,0.16,0.16,0.68} },
	Boots      = { {0.34,0.14,0.18,0.50}, {0.34,0.58,0.42,0.24} },
	Gloves     = { {0.30,0.38,0.40,0.42}, {0.33,0.16,0.08,0.26}, {0.46,0.13,0.08,0.30}, {0.59,0.16,0.08,0.26}, {0.22,0.42,0.08,0.20} },
	Pendant    = { {0.47,0.12,0.06,0.36}, {0.37,0.44,0.26,0.26,"circle"} },
	Ring       = { {0.28,0.28,0.44,0.44,"ring"} },
	Weapon     = { {0.45,0.10,0.10,0.56}, {0.33,0.64,0.34,0.08}, {0.46,0.70,0.08,0.20} },
	Consumable = { {0.40,0.16,0.20,0.14}, {0.34,0.28,0.32,0.54} }, -- flask: neck + body
}

local function drawSilhouette(container: Frame, category: string?, color: Color3)
	for _, c in ipairs(container:GetChildren()) do c:Destroy() end
	local spec = category and SIL[category]
	if not spec then return end
	for _, r in ipairs(spec) do
		local f = Instance.new("Frame")
		f.BackgroundColor3   = color
		f.BorderSizePixel    = 0
		f.Position           = UDim2.fromScale(r[1], r[2])
		f.Size               = UDim2.fromScale(r[3], r[4])
		f.Parent             = container
		local shape = r[5]
		if shape == "circle" then
			Instance.new("UICorner", f).CornerRadius = UDim.new(0.5, 0)
		elseif shape == "ring" then
			f.BackgroundTransparency = 1
			Instance.new("UICorner", f).CornerRadius = UDim.new(0.5, 0)
			local st = Instance.new("UIStroke")
			st.Thickness = 3
			st.Color = color
			st.Parent = f
		else
			Instance.new("UICorner", f).CornerRadius = UDim.new(0, 2)
		end
	end
end

-- ── Client-only state ────────────────────────────────────────────────────────
local payload: any = nil
local isOpen = false
local activeWeapon = "Weapon1"
local lastBank = "A"
local holdingConsumable = false

-- ── GUI root ─────────────────────────────────────────────────────────────────
local gui           = Instance.new("ScreenGui")
gui.Name            = "InventoryUI"
gui.ResetOnSpawn    = false
gui.IgnoreGuiInset  = false
gui.DisplayOrder    = 20
gui.Enabled         = false
gui.Parent          = player:WaitForChild("PlayerGui")

local dim                  = Instance.new("Frame")
dim.Size                   = UDim2.new(1, 0, 1, 0)
dim.BackgroundColor3       = Color3.new(0, 0, 0)
dim.BackgroundTransparency = 0.5
dim.BorderSizePixel        = 0
dim.Parent                 = gui

local panel             = Instance.new("Frame")
panel.AnchorPoint       = Vector2.new(0.5, 0.5)
panel.Position          = UDim2.new(0.5, 0, 0.5, 0)
panel.Size              = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.BackgroundColor3  = COL.panel
panel.BorderSizePixel   = 0
panel.Parent            = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 8)
do
	local s = Instance.new("UIStroke")
	s.Thickness = 1; s.Color = COL.slotBorder; s.Transparency = 0.5; s.Parent = panel
end

-- ── Slots ────────────────────────────────────────────────────────────────────
type Target = {
	ref          : { zone: string, index: any },
	key          : string,
	button       : TextButton,
	sil          : Frame,
	count        : TextLabel,
	stroke       : UIStroke,
	hintCategory : string?,
}

local slotsByKey: { [string]: Target } = {}
local hoverTarget: Target? = nil

local function refKey(zone: string, index: any): string
	return zone .. ":" .. tostring(index)
end

local function makeSlot(parent: Instance, zone: string, index: any, x, y, w, h, hintCategory: string?): Target
	local button               = Instance.new("TextButton")
	button.Name                = refKey(zone, index)
	button.Position            = UDim2.fromOffset(x, y)
	button.Size                = UDim2.fromOffset(w, h)
	button.BackgroundColor3    = COL.slot
	button.BorderSizePixel     = 0
	button.AutoButtonColor     = false
	button.Text                = ""
	button.Parent              = parent
	Instance.new("UICorner", button).CornerRadius = UDim.new(0, 5)

	local stroke        = Instance.new("UIStroke")
	stroke.Thickness    = 1; stroke.Color = COL.slotBorder; stroke.Transparency = 0.35
	stroke.Parent       = button

	local sil                  = Instance.new("Frame")
	sil.AnchorPoint            = Vector2.new(0.5, 0.5)
	sil.Position               = UDim2.fromScale(0.5, 0.5)
	sil.Size                   = UDim2.new(1, -14, 1, -14)
	sil.BackgroundTransparency = 1
	sil.Parent                 = button

	local count                  = Instance.new("TextLabel")
	count.AnchorPoint            = Vector2.new(1, 1)
	count.Position               = UDim2.new(1, -3, 1, -1)
	count.Size                   = UDim2.new(1, -4, 0, 16)
	count.BackgroundTransparency = 1
	count.Font                   = Enum.Font.GothamBold
	count.TextSize               = 13
	count.Text                   = ""
	count.TextColor3             = COL.text
	count.TextXAlignment         = Enum.TextXAlignment.Right
	count.TextYAlignment         = Enum.TextYAlignment.Bottom
	count.ZIndex                 = 3
	count.Parent                 = button

	local target: Target = {
		ref = { zone = zone, index = index }, key = refKey(zone, index),
		button = button, sil = sil, count = count, stroke = stroke, hintCategory = hintCategory,
	}
	slotsByKey[target.key] = target
	return target
end

-- Equipment slots — empty hint = the category the slot accepts.
for slotId, lay in pairs(EQUIP_LAYOUT) do
	makeSlot(panel, "equip", slotId, lay[1], lay[2], lay[3], lay[4], InventoryConfig.SLOT_ACCEPTS[slotId])
end
-- Quick slots — empty hint = a flask (consumable).
for i = 1, InventoryConfig.QUICK_SLOTS do
	local lay = QUICK_LAYOUT[i]
	makeSlot(panel, "quick", i, lay[1], lay[2], lay[3], lay[4], "Consumable")
end
-- Grid — no hint (generic storage).
for i = 1, InventoryConfig.GRID_SLOTS do
	local col = (i - 1) % InventoryConfig.GRID_WIDTH
	local row = math.floor((i - 1) / InventoryConfig.GRID_WIDTH)
	makeSlot(panel, "grid", i,
		GRID_X + col * (GRID_CELL + GRID_GAP),
		GRID_Y + row * (GRID_CELL + GRID_GAP),
		GRID_CELL, GRID_CELL, nil)
end

local function bankLabel(text: string, x: number)
	local l = Instance.new("TextLabel")
	l.Position = UDim2.fromOffset(x, 96); l.Size = UDim2.fromOffset(60, 16)
	l.BackgroundTransparency = 1; l.Font = Enum.Font.Gotham; l.TextSize = 12
	l.Text = text; l.TextColor3 = COL.textDim; l.Parent = panel
end
bankLabel("BANK A", 12)
bankLabel("BANK B", 528)

local goldLabel              = Instance.new("TextLabel")
goldLabel.AnchorPoint        = Vector2.new(0, 1)
goldLabel.Position           = UDim2.new(0, 16, 1, -12)
goldLabel.Size               = UDim2.new(1, -32, 0, 24)
goldLabel.BackgroundTransparency = 1
goldLabel.Font               = Enum.Font.GothamBold
goldLabel.TextSize           = 18
goldLabel.Text               = "Gold:  0"
goldLabel.TextColor3         = COL.gold
goldLabel.TextXAlignment     = Enum.TextXAlignment.Left
goldLabel.Parent             = panel

-- Drag ghost — a small tile with the dragged item's silhouette.
local ghost                  = Instance.new("Frame")
ghost.Size                   = UDim2.fromOffset(44, 44)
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

-- ── Rendering ────────────────────────────────────────────────────────────────
local function stackAt(zone: string, index: any): ItemStack?
	if not payload then return nil end
	if zone == "grid"  then return payload.grid[index] end
	if zone == "quick" then return payload.quick[index] end
	if zone == "equip" then return payload.equip[index] end
	return nil
end

local function setSlotVisual(t: Target, st: ItemStack?, highlighted: boolean)
	if st then
		local def = InventoryConfig.byId[st.defId]
		local cat = def and def.category
		drawSilhouette(t.sil, cat, COL.silFill)
		t.button.BackgroundColor3 = def and def.color:Lerp(COL.slot, 0.8) or COL.slot
		t.count.Text = (def and def.stackable and st.count > 0) and tostring(st.count) or ""
	else
		drawSilhouette(t.sil, t.hintCategory, COL.silEmpty)
		t.button.BackgroundColor3 = COL.slot
		t.count.Text = ""
	end
	if highlighted then
		t.stroke.Color = COL.active; t.stroke.Transparency = 0; t.stroke.Thickness = 2
	else
		t.stroke.Color = COL.slotBorder; t.stroke.Transparency = 0.35; t.stroke.Thickness = 1
	end
end

local function render()
	if not payload then return end
	for slotId in pairs(EQUIP_LAYOUT) do
		local t = slotsByKey[refKey("equip", slotId)]
		if t then setSlotVisual(t, payload.equip[slotId], slotId == activeWeapon) end
	end
	for i = 1, InventoryConfig.QUICK_SLOTS do
		local t = slotsByKey[refKey("quick", i)]
		if t then setSlotVisual(t, payload.quick[i], (i == payload.activeA) or (i == payload.activeB)) end
	end
	for i = 1, InventoryConfig.GRID_SLOTS do
		local t = slotsByKey[refKey("grid", i)]
		if t then setSlotVisual(t, payload.grid[i], false) end
	end
	goldLabel.Text = "Gold:  " .. tostring(payload.gold or 0)
end

-- ── Server intents ───────────────────────────────────────────────────────────
local function invoke(action: any)
	task.spawn(function()
		InventoryAction:InvokeServer(action)  -- soft-fail: unchanged state speaks for itself
	end)
end

-- ── Drag-drop (hover-target based, no pixel hit-testing) ─────────────────────
local drag = { active = false, from = nil :: Target? }

local function startDrag(t: Target)
	local st = stackAt(t.ref.zone, t.ref.index)
	if not st then return end
	drag.active = true
	drag.from = t
	local def = InventoryConfig.byId[st.defId]
	drawSilhouette(ghostSil, def and def.category, COL.silFill)
	ghost.BackgroundColor3 = def and def.color:Lerp(COL.header, 0.55) or COL.header
	ghost.Visible = true
end

local function endDrag()
	if not drag.active then return end
	drag.active = false
	ghost.Visible = false
	local from = drag.from
	local dest = hoverTarget
	drag.from = nil
	if not from or not dest or dest.key == from.key then return end
	invoke({ type = "move", from = from.ref, to = dest.ref })
end

-- Wire each slot button: hover tracking + press handlers.
for _, t in pairs(slotsByKey) do
	t.button.MouseEnter:Connect(function() hoverTarget = t end)
	t.button.MouseLeave:Connect(function() if hoverTarget == t then hoverTarget = nil end end)
	t.button.MouseButton1Down:Connect(function()
		if isOpen then startDrag(t) end
	end)
	t.button.MouseButton2Click:Connect(function()
		if isOpen and stackAt(t.ref.zone, t.ref.index) then
			invoke({ type = "rightClick", ref = t.ref })
		end
	end)
end

-- ── Open / close + cursor ────────────────────────────────────────────────────
local function setOpen(open: boolean)
	isOpen = open
	gui.Enabled = open
	if open then
		UserInputService.MouseIconEnabled = true
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	else
		if drag.active then endDrag() end
	end
end

RunService.RenderStepped:Connect(function()
	if isOpen then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		if drag.active then
			local m = UserInputService:GetMouseLocation()
			ghost.Position = UDim2.fromOffset(m.X - 22, m.Y - 22)
		end
	end
end)

-- ── Input ────────────────────────────────────────────────────────────────────
local K = InventoryConfig.KEYS

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	local kc = input.KeyCode

	if kc == K.ToggleInv then
		if not UserInputService:GetFocusedTextBox() then setOpen(not isOpen) end
		return
	end

	if gameProcessed then return end

	if kc == K.Weapon1 then
		activeWeapon = "Weapon1"; holdingConsumable = false; render()
		invoke({ type = "setWeapon", slot = "Weapon1" })  -- server: only the held weapon's stats apply
	elseif kc == K.Weapon2 then
		activeWeapon = "Weapon2"; holdingConsumable = false; render()
		invoke({ type = "setWeapon", slot = "Weapon2" })
	elseif kc == K.CycleBankA then
		-- Quick-swap is an in-world action: only cycle when the overlay is closed.
		if not isOpen then
			lastBank = "A"; holdingConsumable = true
			invoke({ type = "cycleBank", bank = "A" })
		end
	elseif kc == K.CycleBankB then
		if not isOpen then
			lastBank = "B"; holdingConsumable = true
			invoke({ type = "cycleBank", bank = "B" })
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 and not isOpen and holdingConsumable then
		invoke({ type = "useActive", bank = lastBank })
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		endDrag()
	end
end)

-- ── Sync ─────────────────────────────────────────────────────────────────────
InventorySync.OnClientEvent:Connect(function(p: any)
	if type(p) ~= "table" then return end
	payload = p
	render()
end)

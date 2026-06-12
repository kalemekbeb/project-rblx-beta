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
local StarterGui        = game:GetService("StarterGui")
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")

-- This inventory REPLACES the default Roblox backpack: hide the CoreGui hotbar
-- so the number keys reach our handlers (the hotbar consumed 1-9 as
-- gameProcessed, which is why weapon select and bank cycling went dead).
-- Retry until the CoreGui call is accepted (it can reject very early in load).
task.spawn(function()
	for _ = 1, 20 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		end)
		if ok then
			return
		end
		task.wait(0.5)
	end
end)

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
		f.ZIndex             = container.ZIndex + 1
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
		-- Explicit ZIndex above the container: grid tiles use elevated ZIndexes
		-- (tile 5 / sil 6), and a default-ZIndex image sorts behind the tile fill.
		img.ZIndex = container.ZIndex + 1
		img.Parent = container
		return
	end
	drawSilhouette(container, def and def.category, fillColor)
end

-- ── Client-only state ────────────────────────────────────────────────────────
local payload: any = nil
local isOpen = false
local activeWeapon = "Weapon1"
local lastBank = "A"
local holdingConsumable = false

-- Chest-loot mode: opening a chest slides the bag left and shows the chest in the
-- middle (no character/equipment view). Forward hooks so the TAB handler (defined
-- below) can close it; the implementation is appended at the end of the file.
local chestMode = false
local exitChestMode: (() -> ())? = nil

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
local sizeOf = InventoryConfig.sizeOf
local footprintCells = InventoryConfig.footprintCells

local function stackAt(zone: string, index: any): ItemStack?
	if not payload then return nil end
	if zone == "grid"  then local it = payload.grid[index]; return it or nil end
	if zone == "quick" then local it = payload.quick[index]; return it or nil end
	if zone == "equip" then return payload.equip[index] end
	return nil
end

-- cell index → anchor of the grid item covering it (nil if that cell is empty).
local function gridOccupancy(): { [number]: number }
	local occ: { [number]: number } = {}
	if not payload then return occ end
	for anchor = 1, InventoryConfig.GRID_SLOTS do
		local it = payload.grid[anchor]
		if it then
			local w, h = sizeOf(it.defId)
			local cells = footprintCells(anchor, w, h)
			if cells then
				for _, c in cells do occ[c] = anchor end
			end
		end
	end
	return occ
end
local function anchorAtCell(cell: number): number?
	return gridOccupancy()[cell]
end

local function setSlotVisual(t: Target, st: ItemStack?, highlighted: boolean)
	if st then
		local def = InventoryConfig.byId[st.defId]
		drawItemIcon(t.sil, def, COL.silFill)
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

-- Grid origin in panel-local pixels (changes between normal and chest layouts).
local gridOriginX, gridOriginY = GRID_X, GRID_Y

-- Item overlay: multi-cell item tiles drawn ABOVE the grid cells. The tiles are
-- non-interactive (Active = false) so the cell buttons below still drive hover
-- and drag.
local itemLayer = Instance.new("Frame")
itemLayer.BackgroundTransparency = 1
itemLayer.Size = UDim2.fromScale(1, 1)
itemLayer.ZIndex = 4
itemLayer.Parent = panel
local itemTiles: { Frame } = {}

local function renderGridItems()
	for _, f in itemTiles do f:Destroy() end
	table.clear(itemTiles)
	if not payload then return end
	local pitch = GRID_CELL + GRID_GAP
	for anchor = 1, InventoryConfig.GRID_SLOTS do
		local it = payload.grid[anchor]
		if it then
			local def = InventoryConfig.byId[it.defId]
			local w, h = sizeOf(it.defId)
			local col, row = InventoryConfig.gridColRow(anchor)
			local tile = Instance.new("Frame")
			tile.Active = false
			tile.Position = UDim2.fromOffset(gridOriginX + col * pitch, gridOriginY + row * pitch)
			tile.Size = UDim2.fromOffset(w * GRID_CELL + (w - 1) * GRID_GAP, h * GRID_CELL + (h - 1) * GRID_GAP)
			tile.BackgroundColor3 = def and def.color:Lerp(COL.slot, 0.7) or COL.slot
			tile.BorderSizePixel = 0
			tile.ZIndex = 5
			tile.Parent = itemLayer
			Instance.new("UICorner", tile).CornerRadius = UDim.new(0, 5)
			local st = Instance.new("UIStroke"); st.Thickness = 1; st.Color = COL.slotBorder; st.Transparency = 0.2; st.Parent = tile
			local sil = Instance.new("Frame")
			sil.AnchorPoint = Vector2.new(0.5, 0.5)
			sil.Position = UDim2.fromScale(0.5, 0.5)
			sil.Size = UDim2.new(1, -16, 1, -16)
			sil.BackgroundTransparency = 1
			sil.ZIndex = 6
			sil.Parent = tile
			drawItemIcon(sil, def, COL.silFill)
			if def and def.stackable and it.count > 1 then
				local c = Instance.new("TextLabel")
				c.AnchorPoint = Vector2.new(1, 1)
				c.Position = UDim2.new(1, -3, 1, -1)
				c.Size = UDim2.fromOffset(40, 16)
				c.BackgroundTransparency = 1
				c.Font = Enum.Font.GothamBold; c.TextSize = 13; c.TextColor3 = COL.text
				c.TextXAlignment = Enum.TextXAlignment.Right; c.TextYAlignment = Enum.TextYAlignment.Bottom
				c.ZIndex = 7; c.Text = tostring(it.count); c.Parent = tile
			end
			table.insert(itemTiles, tile)
		end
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
	-- Grid cells stay empty; items are the overlay tiles.
	for i = 1, InventoryConfig.GRID_SLOTS do
		local t = slotsByKey[refKey("grid", i)]
		if t then setSlotVisual(t, nil, false) end
	end
	renderGridItems()
	goldLabel.Text = "Gold:  " .. tostring(payload.gold or 0)
end

-- ── Tooltip (item name + stats) ──────────────────────────────────────────────
local tooltip = Instance.new("Frame")
tooltip.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
tooltip.BackgroundTransparency = 0.05
tooltip.BorderSizePixel = 0
tooltip.Size = UDim2.fromOffset(230, 40)
tooltip.AutomaticSize = Enum.AutomaticSize.Y
tooltip.Visible = false
tooltip.ZIndex = 60
tooltip.Parent = gui
Instance.new("UICorner", tooltip).CornerRadius = UDim.new(0, 6)
do local s = Instance.new("UIStroke"); s.Thickness = 1; s.Color = COL.slotBorder; s.Transparency = 0.3; s.Parent = tooltip end
do
	local lay = Instance.new("UIListLayout"); lay.Padding = UDim.new(0, 2); lay.SortOrder = Enum.SortOrder.LayoutOrder; lay.Parent = tooltip
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8); pad.PaddingBottom = UDim.new(0, 8); pad.PaddingLeft = UDim.new(0, 10); pad.PaddingRight = UDim.new(0, 10); pad.Parent = tooltip
end

local function showTooltipFor(defId: string)
	local def = InventoryConfig.byId[defId]
	if not def then return end
	for _, c in tooltip:GetChildren() do
		if c:IsA("TextLabel") then c:Destroy() end
	end
	local order = 0
	local function add(text: string, color: Color3, size: number)
		order += 1
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.new(1, 0, 0, size + 4)
		l.AutomaticSize = Enum.AutomaticSize.Y
		l.Font = Enum.Font.GothamBold
		l.TextSize = size
		l.TextColor3 = color
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextWrapped = true
		l.Text = text
		l.LayoutOrder = order
		l.ZIndex = 61
		l.Parent = tooltip
	end
	local w, h = sizeOf(defId)
	add(def.name, COL.text, 16)
	add(def.category .. "   " .. w .. "x" .. h, COL.textDim, 12)
	if def.damage and def.damage > 0 then
		add("Damage  " .. tostring(def.damage), Color3.fromRGB(225, 130, 110), 13)
	end
	if def.armorRating and def.armorRating > 0 then
		add("Armor Rating  +" .. tostring(def.armorRating), COL.gold, 13)
	end
	if def.description then
		add(def.description, COL.textDim, 12)
	end
	if def.attributeMods then
		for a, v in def.attributeMods do
			add(a .. "  +" .. tostring(v), COL.silFill, 13)
		end
	end
	if def.attributeBonus then
		for a, v in def.attributeBonus do
			add(a .. "  +" .. tostring(math.floor(v * 100 + 0.5)) .. "%", COL.silFill, 13)
		end
	end
	if def.stackable then
		add("Stackable", COL.textDim, 12)
	end
	tooltip.Visible = true
end
local function hideTooltip()
	tooltip.Visible = false
end

-- ── Server intents ───────────────────────────────────────────────────────────
local function invoke(action: any)
	task.spawn(function()
		InventoryAction:InvokeServer(action)  -- soft-fail: unchanged state speaks for itself
	end)
end

-- ── Drag-drop ────────────────────────────────────────────────────────────────
-- `from` is the item's ref (a grid ANCHOR or an equip/quick slot). For grid items
-- we record the grabbed cell offset so the drop re-anchors correctly.
local drag = { active = false, from = nil :: { zone: string, index: any }?, gw = 1, gh = 1, gdx = 0, gdy = 0 }

local function startDrag(itemRef: { zone: string, index: any }, clickCell: number?)
	local st = stackAt(itemRef.zone, itemRef.index)
	if not st then return end
	local def = InventoryConfig.byId[st.defId]
	local w, h = sizeOf(st.defId)
	drag.active = true
	drag.from = itemRef
	drag.gw, drag.gh = w, h
	drag.gdx, drag.gdy = 0, 0
	if itemRef.zone == "grid" and clickCell then
		local ac, ar = InventoryConfig.gridColRow(itemRef.index)
		local cc, cr = InventoryConfig.gridColRow(clickCell)
		drag.gdx, drag.gdy = cc - ac, cr - ar
	end
	ghost.Size = UDim2.fromOffset(w * GRID_CELL + (w - 1) * GRID_GAP, h * GRID_CELL + (h - 1) * GRID_GAP)
	drawItemIcon(ghostSil, def, COL.silFill)
	ghost.BackgroundColor3 = def and def.color:Lerp(COL.header, 0.55) or COL.header
	ghost.Visible = true
	hideTooltip()
end

local function endDrag()
	if not drag.active then return end
	drag.active = false
	ghost.Visible = false
	ghost.Size = UDim2.fromOffset(GRID_CELL, GRID_CELL)
	local from = drag.from
	local dest = hoverTarget
	drag.from = nil
	if from and dest then
		if dest.ref.zone == "grid" then
			-- re-anchor: hovered cell minus the grab offset
			local dc, dr = InventoryConfig.gridColRow(dest.ref.index)
			local ac, ar = dc - drag.gdx, dr - drag.gdy
			if ac >= 0 and ar >= 0 then
				invoke({ type = "move", from = from, to = { zone = "grid", index = InventoryConfig.gridIndex(ac, ar) } })
			end
		else
			invoke({ type = "move", from = from, to = dest.ref })
		end
	end
	render()
end

-- The item ref under a hovered slot: for a grid cell, the anchor of the item
-- covering it (multi-cell aware); for equip/quick, the slot itself if filled.
local function itemRefAt(t: Target): ({ zone: string, index: any }?)
	if t.ref.zone == "grid" then
		local anchor = anchorAtCell(t.ref.index)
		return anchor and { zone = "grid", index = anchor } or nil
	end
	return stackAt(t.ref.zone, t.ref.index) and t.ref or nil
end

-- Wire each slot/cell button: hover (target + tooltip) + press handlers.
for _, t in pairs(slotsByKey) do
	t.button.MouseEnter:Connect(function()
		hoverTarget = t
		if not drag.active then
			local ir = itemRefAt(t)
			local st = ir and stackAt(ir.zone, ir.index)
			if st then showTooltipFor(st.defId) else hideTooltip() end
		end
	end)
	t.button.MouseLeave:Connect(function()
		if hoverTarget == t then hoverTarget = nil end
		hideTooltip()
	end)
	t.button.MouseButton1Down:Connect(function()
		if not isOpen then return end
		local ir = itemRefAt(t)
		if ir then
			startDrag(ir, t.ref.zone == "grid" and t.ref.index or nil)
		end
	end)
	t.button.MouseButton2Click:Connect(function()
		if not isOpen then return end
		local ir = itemRefAt(t)
		if not ir then return end
		-- Shift+RMB drops the stack on the dungeon floor; plain RMB equips/unequips.
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift) then
			invoke({ type = "drop", ref = ir })
		else
			invoke({ type = "rightClick", ref = ir })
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
		hideTooltip()
		-- Hand the cursor back to first-person play: hide the icon and re-lock
		-- it to centre (same restore exitChestMode performs).
		UserInputService.MouseIconEnabled = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
	end
end

RunService.RenderStepped:Connect(function()
	if isOpen then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		if drag.active then
			-- Keep the grabbed cell of the footprint under the cursor.
			local m = UserInputService:GetMouseLocation()
			local pitch = GRID_CELL + GRID_GAP
			ghost.Position = UDim2.fromOffset(m.X - (drag.gdx + 0.5) * pitch, m.Y - (drag.gdy + 0.5) * pitch)
		end
	end
	if tooltip.Visible then
		local m = UserInputService:GetMouseLocation()
		tooltip.Position = UDim2.fromOffset(m.X + 16, m.Y + 12)
	end
end)

-- ── Charge-up throwing (knives/axes on LMB, torch on RMB) ────────────────────
-- Hold to charge, release to throw: the server scales speed AND gravity
-- compensation with the charge, so a full charge flies fast and straight.
local GameConfig = require(Shared:WaitForChild("Config"))
local CHARGE_TIME = GameConfig.CONSUMABLES.CHARGE_TIME
local THROWABLE: { [string]: boolean } = { throwing_knife = true, francisca_axe = true }

local chargeGui = Instance.new("ScreenGui") -- own gui: the inventory gui is disabled when closed
chargeGui.Name = "ChargeBar"
chargeGui.ResetOnSpawn = false
chargeGui.DisplayOrder = 30
chargeGui.Parent = player:WaitForChild("PlayerGui")

local chargeBack = Instance.new("Frame")
chargeBack.AnchorPoint = Vector2.new(0.5, 1)
chargeBack.Position = UDim2.new(0.5, 0, 1, -110)
chargeBack.Size = UDim2.fromOffset(180, 10)
chargeBack.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
chargeBack.BorderSizePixel = 0
chargeBack.Visible = false
chargeBack.Parent = chargeGui
Instance.new("UICorner", chargeBack).CornerRadius = UDim.new(0, 4)
do
	local s = Instance.new("UIStroke")
	s.Thickness = 1; s.Color = COL.slotBorder; s.Transparency = 0.3; s.Parent = chargeBack
end
local chargeFill = Instance.new("Frame")
chargeFill.Size = UDim2.fromScale(0, 1)
chargeFill.BackgroundColor3 = Color3.fromRGB(225, 200, 120)
chargeFill.BorderSizePixel = 0
chargeFill.Parent = chargeBack
Instance.new("UICorner", chargeFill).CornerRadius = UDim.new(0, 4)

local charging: { bank: string, button: number, t0: number, tool: Tool?, baseGrip: CFrame? }? = nil

-- The item def in the active slot of `bank` (what 3/4 currently has drawn).
local function activeQuickDef(bank: string): any
	if not payload then
		return nil
	end
	local idx = if bank == "B" then payload.activeB else payload.activeA
	local st = payload.quick[idx]
	return st and InventoryConfig.byId[st.defId] or nil
end

local function beginCharge(bank: string, button: number)
	local char = player.Character
	local tool = char and char:FindFirstChild("HeldItem")
	local isTool = tool and tool:IsA("Tool")
	charging = {
		bank = bank,
		button = button,
		t0 = os.clock(),
		tool = if isTool then tool :: Tool else nil,
		baseGrip = if isTool then (tool :: Tool).Grip else nil,
	}
	chargeFill.Size = UDim2.fromScale(0, 1)
	chargeBack.Visible = true
end

local function releaseCharge(send: boolean)
	local cs = charging
	charging = nil
	chargeBack.Visible = false
	if not cs then
		return
	end
	if cs.tool and cs.tool.Parent and cs.baseGrip then
		cs.tool.Grip = cs.baseGrip :: CFrame -- undo the local wind-up tilt
	end
	if send then
		local c = math.clamp((os.clock() - cs.t0) / CHARGE_TIME, 0, 1)
		-- Send the crosshair direction (camera look, with pitch) so the throw
		-- travels where the player is aiming, not flat along the body's facing.
		local cam = workspace.CurrentCamera
		invoke({ type = "useActive", bank = cs.bank, charge = c, aim = cam and cam.CFrame.LookVector or nil })
	end
end

RunService.RenderStepped:Connect(function()
	if charging then
		local c = math.clamp((os.clock() - charging.t0) / CHARGE_TIME, 0, 1)
		chargeFill.Size = UDim2.fromScale(c, 1)
		-- Local-only wind-up: pull the held item up and back as the charge grows.
		if charging.tool and charging.tool.Parent and charging.baseGrip then
			charging.tool.Grip = (charging.baseGrip :: CFrame)
				* CFrame.Angles(math.rad(-40 * c), 0, 0)
				* CFrame.new(0, 0, 0.3 * c)
		end
	end
end)

-- ── Input ────────────────────────────────────────────────────────────────────
local K = InventoryConfig.KEYS

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	local kc = input.KeyCode

	if kc == K.ToggleInv then
		-- While a chest is open, TAB does nothing (the chest uses ESC / Close /
		-- walk-away). This keeps it from fighting the stat panel's TAB toggle and
		-- leaves the normal TAB menu completely unchanged.
		if chestMode then return end
		if not UserInputService:GetFocusedTextBox() then
			releaseCharge(false) -- opening the bag cancels a wind-up
			setOpen(not isOpen)
		end
		return
	end

	if kc == Enum.KeyCode.Escape and chestMode and exitChestMode then
		exitChestMode()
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
	elseif kc == K.Holster then
		-- X: put away whatever is in hand (weapon or consumable).
		holdingConsumable = false
		releaseCharge(false)
		invoke({ type = "holster" })
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 and not isOpen and holdingConsumable then
		-- LMB routes by what's drawn: throwables wind up a charge, the torch
		-- bashes, everything else uses immediately.
		local def = activeQuickDef(lastBank)
		if def and THROWABLE[def.id] then
			beginCharge(lastBank, 1)
		elseif def and def.id == "torch" then
			invoke({ type = "torchMelee" })
		elseif def then
			invoke({ type = "useActive", bank = lastBank })
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 and not isOpen and holdingConsumable then
		-- RMB: torch throw (same charge-up as the knives).
		local def = activeQuickDef(lastBank)
		if def and def.id == "torch" then
			beginCharge(lastBank, 2)
		end
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		endDrag()
		if charging and charging.button == 1 then
			releaseCharge(true)
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		if charging and charging.button == 2 then
			releaseCharge(true)
		end
	end
end)

-- Releasing the mouse outside the window doesn't fire InputEnded, so cancel any
-- in-progress drag or wind-up on focus loss — nothing fires accidentally.
UserInputService.WindowFocusReleased:Connect(function()
	releaseCharge(false)
	if drag.active then
		drag.active = false
		ghost.Visible = false
		render()
	end
end)

-- ── Sync ─────────────────────────────────────────────────────────────────────
InventorySync.OnClientEvent:Connect(function(p: any)
	if type(p) ~= "table" then return end
	payload = p
	render()
end)

-- ══════════════════════════════════════════════════════════════════════════════
-- CHEST LOOT MODE
-- Opening a chest slides the bag to the left (equipment hidden) and shows the
-- chest contents in the middle. Take items by clicking them, dragging them onto
-- the bag, or hitting Take All. Coins were already auto-collected server-side.
-- ══════════════════════════════════════════════════════════════════════════════

-- Elements only shown in the normal (full) bag view — hidden in chest mode.
local normalOnly: { GuiObject } = {}
for _, t in pairs(slotsByKey) do
	if t.ref.zone == "equip" or t.ref.zone == "quick" then
		table.insert(normalOnly, t.button)
	end
end
for _, ch in ipairs(panel:GetChildren()) do
	if ch:IsA("TextLabel") and (ch.Text == "BANK A" or ch.Text == "BANK B") then
		table.insert(normalOnly, ch)
	end
end

-- "BAG" header shown above the grid only in chest mode.
local bagTitle = Instance.new("TextLabel")
bagTitle.Position = UDim2.fromOffset(22, 12)
bagTitle.Size = UDim2.fromOffset(200, 24)
bagTitle.BackgroundTransparency = 1
bagTitle.Font = Enum.Font.GothamBold
bagTitle.TextSize = 18
bagTitle.Text = "BAG"
bagTitle.TextColor3 = COL.text
bagTitle.TextXAlignment = Enum.TextXAlignment.Left
bagTitle.Visible = false
bagTitle.Parent = panel

-- Reposition the grid cells to a new origin and re-place the item overlay tiles.
local function layoutGrid(ox: number, oy: number)
	gridOriginX, gridOriginY = ox, oy
	for i = 1, InventoryConfig.GRID_SLOTS do
		local t = slotsByKey[refKey("grid", i)]
		if t then
			local col = (i - 1) % InventoryConfig.GRID_WIDTH
			local row = math.floor((i - 1) / InventoryConfig.GRID_WIDTH)
			t.button.Position = UDim2.fromOffset(ox + col * (GRID_CELL + GRID_GAP), oy + row * (GRID_CELL + GRID_GAP))
		end
	end
	renderGridItems()
end

-- ── Chest panel (centre) ─────────────────────────────────────────────────────
-- 6×4 cells so multi-cell footprints (2×3 cuirasses, 1×4 two-handers) fit whole.
local CHEST_COLS, CHEST_ROWS = 6, 4
local CHEST_CELL, CHEST_GAP = 44, 4

local chestPanel = Instance.new("Frame")
chestPanel.AnchorPoint = Vector2.new(0.5, 0.5)
chestPanel.Position = UDim2.new(0.5, 140, 0.5, 0)
chestPanel.Size = UDim2.fromOffset(340, 430)
chestPanel.BackgroundColor3 = COL.panel
chestPanel.BorderSizePixel = 0
chestPanel.Visible = false
chestPanel.Parent = gui
Instance.new("UICorner", chestPanel).CornerRadius = UDim.new(0, 8)
do
	local s = Instance.new("UIStroke")
	s.Thickness = 1; s.Color = COL.slotBorder; s.Transparency = 0.5; s.Parent = chestPanel
end

local chestTitle = Instance.new("TextLabel")
chestTitle.Position = UDim2.fromOffset(16, 12)
chestTitle.Size = UDim2.new(1, -32, 0, 26)
chestTitle.BackgroundTransparency = 1
chestTitle.Font = Enum.Font.GothamBold
chestTitle.TextSize = 18
chestTitle.Text = "Chest"
chestTitle.TextColor3 = COL.text
chestTitle.TextXAlignment = Enum.TextXAlignment.Left
chestTitle.Parent = chestPanel

-- Chest interaction state. Items render as footprint-sized tiles packed into a
-- backdrop grid; every tile is keyed by its index in the chestItems ARRAY (the
-- server's take protocol is index-based and unchanged by the visual footprint).
local chestTiles: { TextButton } = {}
local chestKey: string? = nil
local chestItems: { { defId: string, count: number } } = {}
local chestPosition: Vector3? = nil
local chestDragIndex: number? = nil
local chestHoverIndex: number? = nil
local ChestActionRemote: RemoteFunction? = nil

local function chestInvoke(action: any)
	if not ChestActionRemote then return end
	task.spawn(function()
		(ChestActionRemote :: RemoteFunction):InvokeServer(action)
	end)
end

-- Static backdrop of empty cells; footprint-sized item tiles render on top
-- (renderChest). Cells are purely visual — interaction lives on the tiles.
local CHEST_GRID_X = math.floor((340 - (CHEST_COLS * CHEST_CELL + (CHEST_COLS - 1) * CHEST_GAP)) / 2)
local CHEST_GRID_Y = 48
do
	for i = 1, CHEST_COLS * CHEST_ROWS do
		local col = (i - 1) % CHEST_COLS
		local row = math.floor((i - 1) / CHEST_COLS)
		local cell = Instance.new("Frame")
		cell.Position = UDim2.fromOffset(CHEST_GRID_X + col * (CHEST_CELL + CHEST_GAP), CHEST_GRID_Y + row * (CHEST_CELL + CHEST_GAP))
		cell.Size = UDim2.fromOffset(CHEST_CELL, CHEST_CELL)
		cell.BackgroundColor3 = COL.slot
		cell.BorderSizePixel = 0
		cell.ZIndex = 2
		cell.Parent = chestPanel
		Instance.new("UICorner", cell).CornerRadius = UDim.new(0, 5)
		local st = Instance.new("UIStroke")
		st.Thickness = 1; st.Color = COL.slotBorder; st.Transparency = 0.35; st.Parent = cell
	end
end

-- Take All / Close buttons.
local function chestButton(text: string, x: number, w: number): TextButton
	local b = Instance.new("TextButton")
	b.Position = UDim2.fromOffset(x, 372)
	b.Size = UDim2.fromOffset(w, 40)
	b.BackgroundColor3 = COL.header
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Font = Enum.Font.GothamBold
	b.TextSize = 15
	b.Text = text
	b.TextColor3 = COL.text
	b.Parent = chestPanel
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
	return b
end
local takeAllBtn = chestButton("Take All", 16, 188)
local closeBtn = chestButton("Close", 216, 108)

-- ── Render chest contents (footprint-sized tiles, first-fit packed) ──────────
local function renderChest()
	for _, t in chestTiles do
		t:Destroy()
	end
	table.clear(chestTiles)

	-- First-fit packer over the backdrop grid. Items keep their inventory
	-- footprint; a crowded chest shrinks the offender to 1×1 rather than hiding it.
	local occ: { [number]: boolean } = {}
	local function tryPlace(w: number, h: number): (number?, number?)
		for anchor = 0, CHEST_COLS * CHEST_ROWS - 1 do
			local col, row = anchor % CHEST_COLS, math.floor(anchor / CHEST_COLS)
			if col + w <= CHEST_COLS and row + h <= CHEST_ROWS then
				local free = true
				for dr = 0, h - 1 do
					for dc = 0, w - 1 do
						if occ[(row + dr) * CHEST_COLS + (col + dc) + 1] then
							free = false
						end
					end
				end
				if free then
					for dr = 0, h - 1 do
						for dc = 0, w - 1 do
							occ[(row + dr) * CHEST_COLS + (col + dc) + 1] = true
						end
					end
					return col, row
				end
			end
		end
		return nil, nil
	end

	for index, item in ipairs(chestItems) do
		local def = InventoryConfig.byId[item.defId]
		local w, h = sizeOf(item.defId)
		w, h = math.min(w, CHEST_COLS), math.min(h, CHEST_ROWS)
		local col, row = tryPlace(w, h)
		if not col then
			w, h = 1, 1
			col, row = tryPlace(1, 1)
		end
		col, row = col or 0, row or 0

		local tile = Instance.new("TextButton")
		tile.Position = UDim2.fromOffset(CHEST_GRID_X + col * (CHEST_CELL + CHEST_GAP), CHEST_GRID_Y + row * (CHEST_CELL + CHEST_GAP))
		tile.Size = UDim2.fromOffset(w * CHEST_CELL + (w - 1) * CHEST_GAP, h * CHEST_CELL + (h - 1) * CHEST_GAP)
		tile.BackgroundColor3 = def and def.color:Lerp(COL.slot, 0.8) or COL.slot
		tile.BorderSizePixel = 0
		tile.AutoButtonColor = false
		tile.Text = ""
		tile.ZIndex = 3
		tile.Parent = chestPanel
		Instance.new("UICorner", tile).CornerRadius = UDim.new(0, 5)
		local st = Instance.new("UIStroke")
		st.Thickness = 1; st.Color = COL.slotBorder; st.Transparency = 0.2; st.Parent = tile

		local sil = Instance.new("Frame")
		sil.AnchorPoint = Vector2.new(0.5, 0.5)
		sil.Position = UDim2.fromScale(0.5, 0.5)
		sil.Size = UDim2.new(1, -16, 1, -16)
		sil.BackgroundTransparency = 1
		sil.ZIndex = 4
		sil.Parent = tile
		drawItemIcon(sil, def, COL.silFill)

		if item.count > 1 then
			local c = Instance.new("TextLabel")
			c.AnchorPoint = Vector2.new(1, 1)
			c.Position = UDim2.new(1, -3, 1, -1)
			c.Size = UDim2.fromOffset(40, 16)
			c.BackgroundTransparency = 1
			c.Font = Enum.Font.GothamBold
			c.TextSize = 13
			c.TextColor3 = COL.text
			c.TextXAlignment = Enum.TextXAlignment.Right
			c.TextYAlignment = Enum.TextYAlignment.Bottom
			c.ZIndex = 6
			c.Text = tostring(item.count)
			c.Parent = tile
		end

		tile.MouseEnter:Connect(function()
			chestHoverIndex = index
			if not chestDragIndex then
				showTooltipFor(item.defId)
			else
				hideTooltip()
			end
		end)
		tile.MouseLeave:Connect(function()
			if chestHoverIndex == index then
				chestHoverIndex = nil
			end
			hideTooltip()
		end)
		-- LMB starts a drag (drop onto the bag to take); RMB takes immediately.
		tile.MouseButton1Down:Connect(function()
			chestDragIndex = index
			ghost.Size = tile.Size
			drawItemIcon(ghostSil, def, COL.silFill)
			ghost.BackgroundColor3 = def and def.color:Lerp(COL.header, 0.55) or COL.header
			ghost.Visible = true
		end)
		tile.MouseButton2Click:Connect(function()
			if chestKey then
				hideTooltip()
				chestInvoke({ type = "take", key = chestKey, index = index, targetIndex = nil })
			end
		end)

		table.insert(chestTiles, tile)
	end
end

-- ── Layout switch ────────────────────────────────────────────────────────────
local function applyLayout(mode: string)
	if mode == "chest" then
		panel.AnchorPoint = Vector2.new(0, 0.5)
		panel.Position = UDim2.new(0, 24, 0.5, 0)
		panel.Size = UDim2.fromOffset(520, 330)
		for _, el in normalOnly do el.Visible = false end
		bagTitle.Visible = true
		layoutGrid(22, 44)
		chestPanel.Visible = true
	else
		panel.AnchorPoint = Vector2.new(0.5, 0.5)
		panel.Position = UDim2.new(0.5, 0, 0.5, 0)
		panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
		for _, el in normalOnly do el.Visible = true end
		bagTitle.Visible = false
		layoutGrid(GRID_X, GRID_Y)
		chestPanel.Visible = false
	end
end

local function enterChestMode()
	chestMode = true
	isOpen = true
	gui.Enabled = true
	UserInputService.MouseIconEnabled = true
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	-- Tell the stat panel to hide (no character details in the chest screen).
	player:SetAttribute("ChestMenuOpen", true)
	applyLayout("chest")
	render()
	renderChest()
end

-- Assign the forward-declared hook used by the TAB / ESC handlers.
exitChestMode = function()
	if not chestMode then return end
	chestMode = false
	isOpen = false
	gui.Enabled = false
	applyLayout("normal")
	if chestKey then chestInvoke({ type = "close", key = chestKey }) end
	chestKey = nil
	chestItems = {}
	-- Everything back to normal: free the stat panel and lock the cursor away.
	player:SetAttribute("ChestMenuOpen", false)
	UserInputService.MouseIconEnabled = false
	UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
end

takeAllBtn.MouseButton1Click:Connect(function()
	if chestKey then chestInvoke({ type = "takeAll", key = chestKey }) end
end)
closeBtn.MouseButton1Click:Connect(function()
	if exitChestMode then exitChestMode() end
end)

-- Release a chest drag: take only if dropped on the bag (into that exact slot when
-- it's a grid cell). Dropped on nothing → stays in the chest (nothing vanishes).
UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 and chestDragIndex then
		local idx = chestDragIndex
		chestDragIndex = nil
		ghost.Visible = false
		ghost.Size = UDim2.fromOffset(GRID_CELL, GRID_CELL) -- chest drags resize it
		-- Take only when DRAGGED onto the bag. A click-in-place no longer takes
		-- (use RMB for an instant take) so LMB is drag-only.
		if hoverTarget ~= nil and chestKey then
			local target: number? = nil
			if hoverTarget.ref.zone == "grid" then
				target = hoverTarget.ref.index
			end
			chestInvoke({ type = "take", key = chestKey, index = idx, targetIndex = target })
		end
	end
end)

-- Cancel a chest drag if the window loses focus.
UserInputService.WindowFocusReleased:Connect(function()
	if chestDragIndex then
		chestDragIndex = nil
		ghost.Visible = false
		ghost.Size = UDim2.fromOffset(GRID_CELL, GRID_CELL)
	end
end)

-- Move the drag ghost + auto-close when you walk away from the chest.
RunService.RenderStepped:Connect(function()
	if chestDragIndex then
		local m = UserInputService:GetMouseLocation()
		ghost.Position = UDim2.fromOffset(m.X - 22, m.Y - 22)
	end
	if chestMode and chestPosition then
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hrp and (hrp.Position - chestPosition).Magnitude > 22 and exitChestMode then
			exitChestMode()
		end
	end
end)

-- ── Wire chest remotes (created by the dungeon's ChestService) ───────────────
task.spawn(function()
	local opened = Shared:WaitForChild("ChestOpened", 120)
	local updated = Shared:WaitForChild("ChestUpdated", 120)
	local action = Shared:WaitForChild("ChestAction", 120)
	if not (opened and updated and action) then return end
	ChestActionRemote = action :: RemoteFunction

	;(opened :: RemoteEvent).OnClientEvent:Connect(function(key: any, tier: any, items: any, position: any)
		if type(key) ~= "string" then return end
		chestKey = key
		chestItems = (type(items) == "table") and items or {}
		chestPosition = (typeof(position) == "Vector3") and position or nil
		chestTitle.Text = (type(tier) == "string" and tier or "") .. " Chest"
		enterChestMode()
	end)

	;(updated :: RemoteEvent).OnClientEvent:Connect(function(key: any, items: any)
		if key ~= chestKey then return end
		chestItems = (type(items) == "table") and items or {}
		renderChest()
	end)
end)

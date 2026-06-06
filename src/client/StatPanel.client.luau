--!strict
-- StatPanel.client.luau (dungeon place)
-- The inventory's stat panel: a SUMMARY CARD (class header, character viewport,
-- two skill slots, attribute rows, derived summary) with an "Open Details" button
-- that flips to a scrollable DETAILS view grouping every derived stat. Sits beside
-- the inventory overlay and toggles with the same TAB key.
--
-- Reads ONLY the server-replicated stat block (StatSync). Never recomputes for
-- authority — the client baseline (class base, for green/red colouring) is a
-- display-only convenience computed from the shared engine.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local StatConfig = require(Shared:WaitForChild("StatConfig"))
local StatEngine = require(Shared:WaitForChild("StatEngine"))
local StatSync   = Shared:WaitForChild("StatSync", 30) :: RemoteEvent

local COL = {
	panel   = Color3.fromRGB(26, 26, 30),
	header  = Color3.fromRGB(34, 34, 40),
	row     = Color3.fromRGB(20, 20, 24),
	text    = Color3.fromRGB(230, 230, 238),
	dim     = Color3.fromRGB(140, 140, 155),
	gold    = Color3.fromRGB(225, 200, 120),
	up      = Color3.fromRGB(120, 210, 130),  -- above class base
	down    = Color3.fromRGB(225, 110, 110),  -- below class base
	border  = Color3.fromRGB(70, 70, 80),
}

local block: any = nil
local baseline: any = nil

-- ── Formatting ───────────────────────────────────────────────────────────────
local function isPercent(stat: string): boolean
	return StatConfig.PERCENT_STATS[stat] == true
end
local function fmt(stat: string, v: number?): string
	if v == nil then return "-" end
	if isPercent(stat) then
		return string.format("%+d%%", math.floor(v + (v >= 0 and 0.5 or -0.5)))
	end
	-- raw values: integer unless fractional
	if math.abs(v - math.floor(v + 0.5)) < 0.05 then
		return tostring(math.floor(v + 0.5))
	end
	return string.format("%.1f", v)
end
-- colour vs class-base baseline
local function colourFor(stat: string, v: number?): Color3
	if v == nil or not baseline or baseline[stat] == nil then return COL.text end
	local d = v - baseline[stat]
	if math.abs(d) < 0.001 then return COL.text end
	-- DebuffDuration: lower is better, so invert.
	if stat == "DebuffDuration" then d = -d end
	return d > 0 and COL.up or COL.down
end

-- ── GUI root (side panel, right of centre) ───────────────────────────────────
local gui           = Instance.new("ScreenGui")
gui.Name            = "StatPanel"
gui.ResetOnSpawn    = false
gui.IgnoreGuiInset  = false
gui.DisplayOrder    = 21
gui.Enabled         = false
gui.Parent          = player:WaitForChild("PlayerGui")

local panel             = Instance.new("Frame")
panel.AnchorPoint       = Vector2.new(0, 0.5)
panel.Position          = UDim2.new(0, 24, 0.5, 0)  -- left side of the screen
panel.Size              = UDim2.fromOffset(300, 560)
panel.BackgroundColor3  = COL.panel
panel.BorderSizePixel   = 0
panel.Parent            = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)
do local s = Instance.new("UIStroke"); s.Thickness = 2; s.Color = COL.border; s.Transparency = 0.4; s.Parent = panel end

-- Header: "• Class •"
local title             = Instance.new("TextLabel")
title.Size              = UDim2.new(1, 0, 0, 40)
title.BackgroundTransparency = 1
title.Font              = Enum.Font.GothamBold
title.TextSize          = 22
title.TextColor3        = COL.gold
title.Text              = "• Fighter •"
title.Parent            = panel

-- Character viewport + flanking skill slots
local vpHolder          = Instance.new("Frame")
vpHolder.Position       = UDim2.fromOffset(0, 44)
vpHolder.Size           = UDim2.new(1, 0, 0, 150)
vpHolder.BackgroundTransparency = 1
vpHolder.Parent         = panel

local viewport          = Instance.new("ViewportFrame")
viewport.AnchorPoint    = Vector2.new(0.5, 0.5)
viewport.Position       = UDim2.fromScale(0.5, 0.5)
viewport.Size           = UDim2.fromOffset(120, 140)
viewport.BackgroundColor3 = COL.row
viewport.BorderSizePixel = 0
viewport.Parent         = vpHolder
Instance.new("UICorner", viewport).CornerRadius = UDim.new(0, 8)

local function skillSlot(xScale: number, anchorX: number)
	local s = Instance.new("Frame")
	s.AnchorPoint = Vector2.new(anchorX, 0.5)
	s.Position = UDim2.new(xScale, 0, 0.5, 0)
	s.Size = UDim2.fromOffset(48, 48)
	s.BackgroundColor3 = COL.row
	s.BorderSizePixel = 0
	s.Parent = vpHolder
	Instance.new("UICorner", s).CornerRadius = UDim.new(0, 8)
	local st = Instance.new("UIStroke"); st.Color = COL.border; st.Transparency = 0.3; st.Parent = s
	return s
end
skillSlot(0.06, 0)   -- left ability
skillSlot(0.94, 1)   -- right ability

-- Scrolling body holds either the summary rows or the details rows.
local body              = Instance.new("ScrollingFrame")
body.Position           = UDim2.fromOffset(10, 200)
body.Size               = UDim2.new(1, -20, 1, -250)
body.BackgroundTransparency = 1
body.BorderSizePixel    = 0
body.CanvasSize         = UDim2.new(0, 0, 0, 0)
body.AutomaticCanvasSize = Enum.AutomaticSize.Y
body.ScrollBarThickness = 5
body.Parent             = panel
local bodyLayout        = Instance.new("UIListLayout")
bodyLayout.Padding      = UDim.new(0, 3)
bodyLayout.SortOrder    = Enum.SortOrder.LayoutOrder
bodyLayout.Parent       = body

-- Toggle button (Open Details / Back)
local toggleBtn         = Instance.new("TextButton")
toggleBtn.AnchorPoint   = Vector2.new(1, 1)
toggleBtn.Position      = UDim2.new(1, -10, 1, -10)
toggleBtn.Size          = UDim2.fromOffset(130, 32)
toggleBtn.BackgroundColor3 = COL.header
toggleBtn.BorderSizePixel = 0
toggleBtn.Font          = Enum.Font.GothamBold
toggleBtn.TextSize      = 14
toggleBtn.TextColor3    = COL.text
toggleBtn.Text          = "Open Details"
toggleBtn.Parent        = panel
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

-- ── Row builders ─────────────────────────────────────────────────────────────
local order = 0
local function clearBody()
	order = 0
	for _, c in ipairs(body:GetChildren()) do
		if not c:IsA("UIListLayout") then c:Destroy() end
	end
end
local function addRow(label: string, value: string, valueColor: Color3?)
	order += 1
	local r = Instance.new("Frame")
	r.Size = UDim2.new(1, 0, 0, 22)
	r.BackgroundTransparency = 1
	r.LayoutOrder = order
	r.Parent = body
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(0.62, 0, 1, 0); l.BackgroundTransparency = 1
	l.Font = Enum.Font.Gotham; l.TextSize = 14; l.TextColor3 = COL.dim
	l.TextXAlignment = Enum.TextXAlignment.Left; l.Text = label; l.Parent = r
	local v = Instance.new("TextLabel")
	v.AnchorPoint = Vector2.new(1, 0); v.Position = UDim2.new(1, 0, 0, 0)
	v.Size = UDim2.new(0.38, 0, 1, 0); v.BackgroundTransparency = 1
	v.Font = Enum.Font.GothamBold; v.TextSize = 14; v.TextColor3 = valueColor or COL.text
	v.TextXAlignment = Enum.TextXAlignment.Right; v.Text = value; v.Parent = r
end
local function addStatRow(label: string, stat: string)
	addRow(label, fmt(stat, block and block[stat]), colourFor(stat, block and block[stat]))
end
local function addHeader(text: string)
	order += 1
	local h = Instance.new("TextLabel")
	h.Size = UDim2.new(1, 0, 0, 22); h.BackgroundTransparency = 1; h.LayoutOrder = order
	h.Font = Enum.Font.GothamBold; h.TextSize = 13; h.TextColor3 = COL.gold
	h.TextXAlignment = Enum.TextXAlignment.Left; h.Text = string.upper(text); h.Parent = body
end

-- ── Views ────────────────────────────────────────────────────────────────────
local detailsMode = false

local function renderSummary()
	clearBody()
	for _, a in ipairs(StatConfig.ATTRIBUTES) do
		addStatRow(a, a)
	end
	addHeader("")
	local hp = block and block.MaxHealth
	addRow("Health", hp and (fmt("MaxHealth", hp) .. " / " .. fmt("MaxHealth", hp)) or "-")
	addRow("Memory Capacity", block and ("0 / " .. tostring(block.MemoryCapacity or 0)) or "-")
	addRow("Utility Effectiveness", "0")
end

local function renderDetails()
	clearBody()
	addHeader("Attributes")
	for _, a in ipairs(StatConfig.ATTRIBUTES) do addStatRow(a, a) end
	addHeader("Damage")
	addStatRow("Physical Power", "PhysicalPower")
	addStatRow("Physical Power Bonus", "PhysicalPowerBonus")
	addStatRow("Magical Power", "MagicalPower")
	addStatRow("Magic Power Bonus", "MagicPowerBonus")
	addHeader("Defense")
	addStatRow("Armor Rating", "ArmorRating")
	addStatRow("Physical Damage Reduction", "PhysicalDamageReduction")
	addStatRow("Magic Resistance", "MagicResistance")
	addStatRow("Magical Damage Reduction", "MagicalDamageReduction")
	addHeader("Speed")
	addStatRow("Move Speed", "MoveSpeed")
	addStatRow("Action Speed", "ActionSpeed")
	addStatRow("Spell Casting Speed", "SpellCastingSpeed")
	addStatRow("Interaction Speed", "RegularInteractionSpeed")
	addStatRow("Item Equip Speed", "ItemEquipSpeed")
	addStatRow("Magical Interaction Speed", "MagicalInteractionSpeed")
	addHeader("Duration")
	addStatRow("Buff Duration", "BuffDuration")
	addStatRow("Debuff Duration", "DebuffDuration")
	addStatRow("Cooldown Reduction", "CooldownReduction")
	addHeader("Spell")
	addRow("Memory Capacity", tostring((block and block.MemoryCapacity) or 0))
	addStatRow("Memory Recovery", "MemoryRecovery")
	addRow("Max Spell Count", "-")
	addHeader("Utility")
	addStatRow("Health Recovery", "HealthRecovery")
	addRow("Luck", "0")
	addRow("Oxygen", "0")
end

local function render()
	if not block then return end
	title.Text = "•  " .. tostring(block.Class or "Fighter") .. "  •"
	if detailsMode then renderDetails() else renderSummary() end
end

toggleBtn.MouseButton1Click:Connect(function()
	detailsMode = not detailsMode
	toggleBtn.Text = detailsMode and "Back" or "Open Details"
	render()
end)

-- ── Character viewport population ────────────────────────────────────────────
-- Show a live clone of the player's character — whatever it's actually wearing
-- and holding in-hand (the equipped tool). Framed from the front.
local function populateViewport()
	for _, c in ipairs(viewport:GetChildren()) do
		if not c:IsA("Camera") then c:Destroy() end
	end
	local char = player.Character
	if not char then return end
	local ok, clone = pcall(function() return char:Clone() end)
	if not ok or not clone then return end
	-- Strip scripts so Animate/etc. don't run or error inside the viewport.
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BaseScript") then d:Destroy() end
	end
	local hum = clone:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	clone.Parent = viewport
	local cam = Instance.new("Camera")
	cam.Parent = viewport
	viewport.CurrentCamera = cam
	local hrp = clone:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		-- Look at the FRONT of the character (along its facing direction).
		local focus = hrp.Position + Vector3.new(0, 0.4, 0)
		local eye   = focus + hrp.CFrame.LookVector * 8
		cam.CFrame  = CFrame.lookAt(eye, focus)
	end
end

-- ── Toggle with TAB (mirrors the inventory) ──────────────────────────────────
-- The chest screen shows no character details, so this panel hides while a chest
-- menu is open and ignores TAB until it closes.
player:GetAttributeChangedSignal("ChestMenuOpen"):Connect(function()
	if player:GetAttribute("ChestMenuOpen") then
		gui.Enabled = false
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, gp: boolean)
	if input.KeyCode == Enum.KeyCode.Tab and not UserInputService:GetFocusedTextBox() then
		if player:GetAttribute("ChestMenuOpen") then return end
		gui.Enabled = not gui.Enabled
		if gui.Enabled then
			populateViewport()
			render()
		end
	end
end)

-- ── Sync ─────────────────────────────────────────────────────────────────────
StatSync.OnClientEvent:Connect(function(b: any)
	if type(b) ~= "table" then return end
	block = b
	-- baseline = class base (no gear), display-only colouring reference
	local ok, base = pcall(function()
		return StatEngine.computeForClass(tostring(b.Class or "Fighter"))
	end)
	baseline = ok and base or nil
	if gui.Enabled then
		render()
		populateViewport()  -- reflect current weapon/armour
	end
end)

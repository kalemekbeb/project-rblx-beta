--!strict
-- ItemGallery.client.luau  ★ TEMPORARY DEBUG TOOL — delete when done testing ★
-- Press K to toggle a grid of EVERY item in ReplicatedStorage.ItemData, showing
-- its real icon (resolved asset id), name, category/subtype and a key stat.
-- Confirms two things at once: the data layer loads, and the uploaded decal
-- icons actually render in an ImageLabel.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local ItemData = require(ReplicatedStorage:WaitForChild("ItemData"))

local COL = {
	dim = Color3.fromRGB(0, 0, 0),
	panel = Color3.fromRGB(22, 22, 26),
	cell = Color3.fromRGB(32, 32, 38),
	border = Color3.fromRGB(70, 70, 80),
	text = Color3.fromRGB(235, 235, 240),
	sub = Color3.fromRGB(150, 150, 165),
	gold = Color3.fromRGB(255, 215, 0),
}

local gui = Instance.new("ScreenGui")
gui.Name = "ItemGalleryDebug"
gui.ResetOnSpawn = false
gui.DisplayOrder = 999
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local dim = Instance.new("Frame")
dim.Size = UDim2.fromScale(1, 1)
dim.BackgroundColor3 = COL.dim
dim.BackgroundTransparency = 0.35
dim.Parent = gui

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromScale(0.8, 0.85)
panel.BackgroundColor3 = COL.panel
panel.BorderSizePixel = 0
panel.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -20, 0, 36)
title.Position = UDim2.fromOffset(14, 8)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextColor3 = COL.gold
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "ItemData gallery"
title.Parent = panel

local scroll = Instance.new("ScrollingFrame")
scroll.Position = UDim2.fromOffset(10, 48)
scroll.Size = UDim2.new(1, -20, 1, -58)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 8
scroll.CanvasSize = UDim2.new()
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.Parent = panel

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(150, 180)
grid.CellPadding = UDim2.fromOffset(10, 10)
grid.SortOrder = Enum.SortOrder.Name
grid.Parent = scroll

local function cell(def: any)
	local f = Instance.new("Frame")
	f.Name = string.format("%s_%s", def.category, def.id) -- sorts grouped by category
	f.BackgroundColor3 = COL.cell
	f.BorderSizePixel = 0
	local s = Instance.new("UIStroke"); s.Color = COL.border; s.Transparency = 0.4; s.Parent = f
	Instance.new("UICorner", f).CornerRadius = UDim.new(0, 6)

	local icon = Instance.new("ImageLabel")
	icon.Size = UDim2.fromOffset(96, 96)
	icon.Position = UDim2.new(0.5, -48, 0, 10)
	icon.BackgroundColor3 = Color3.fromRGB(14, 14, 16)
	icon.BorderSizePixel = 0
	icon.Image = def.icon
	icon.Parent = f

	local name = Instance.new("TextLabel")
	name.Position = UDim2.fromOffset(6, 112)
	name.Size = UDim2.new(1, -12, 0, 34)
	name.BackgroundTransparency = 1
	name.Font = Enum.Font.GothamBold
	name.TextSize = 13
	name.TextColor3 = COL.text
	name.TextWrapped = true
	name.Text = def.displayName
	name.Parent = f

	local meta = Instance.new("TextLabel")
	meta.Position = UDim2.fromOffset(6, 146)
	meta.Size = UDim2.new(1, -12, 0, 28)
	meta.BackgroundTransparency = 1
	meta.Font = Enum.Font.Gotham
	meta.TextSize = 11
	meta.TextColor3 = COL.sub
	meta.TextWrapped = true
	local stat = ""
	if def.weapon and def.weapon.physicalBaseDamage then
		stat = " · " .. tostring(def.weapon.physicalBaseDamage) .. " dmg"
	elseif def.armorRating then
		stat = " · " .. tostring(def.armorRating) .. " armor"
	elseif def.sellPrice then
		stat = " · " .. tostring(def.sellPrice) .. "g"
	end
	meta.Text = (def.subtype or def.category) .. stat
	meta.Parent = f

	f.Parent = scroll
end

local built = false
local function build()
	if built then return end
	built = true
	local count = 0
	for _, def in ItemData.all() do
		cell(def)
		count += 1
	end
	title.Text = string.format("ItemData gallery — %d items  (press K to close)", count)
end

UserInputService.InputBegan:Connect(function(input: InputObject, gp: boolean)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.K then
		build()
		gui.Enabled = not gui.Enabled
	elseif input.KeyCode == Enum.KeyCode.Escape and gui.Enabled then
		gui.Enabled = false
	end
end)

--!strict
-- ShopUI.client.luau (lobby place)
-- Renders the Armour / Weapons shop panel when the server fires OpenShop.
-- Listens to ShopState for incremental updates after Buy/Equip round-trips.
-- All state lives server-side in ShopManager; the client only renders and
-- forwards Buy/Equip RemoteFunction calls.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")

local LobbyShared = ReplicatedStorage:WaitForChild("LobbyShared")
local ShopCatalog = require(LobbyShared:WaitForChild("ShopCatalog"))

local OpenShop    = Shared:WaitForChild("OpenShop",  30) :: RemoteEvent
local ShopStateEv = Shared:WaitForChild("ShopState", 30) :: RemoteEvent
local BuyItem     = Shared:WaitForChild("BuyItem",   30) :: RemoteFunction
local EquipItem   = Shared:WaitForChild("EquipItem", 30) :: RemoteFunction

-- ── Types ────────────────────────────────────────────────────────────────────

type ShopStatePayload = {
	coins    : number,
	owned    : { [string]: boolean },
	equipped : { Weapon: string?, Armour: string? },
	class    : string,
}

type OpenShopPayload = {
	shopType : string,        -- "Armour" | "Weapons"
	state    : ShopStatePayload,
}

-- ── Cached state ─────────────────────────────────────────────────────────────

local currentState: ShopStatePayload? = nil
local currentShop: string? = nil

-- ── GUI construction ─────────────────────────────────────────────────────────

local screenGui            = Instance.new("ScreenGui")
screenGui.Name             = "ShopUI"
screenGui.ResetOnSpawn     = false
screenGui.IgnoreGuiInset   = true
screenGui.Enabled          = false
screenGui.Parent           = player:WaitForChild("PlayerGui")

-- Dim background covering the whole screen. Captures input so clicks behind
-- the panel don't reach the world.
local overlay                  = Instance.new("Frame")
overlay.Name                   = "Overlay"
overlay.Size                   = UDim2.new(1, 0, 1, 0)
overlay.BackgroundColor3       = Color3.new(0, 0, 0)
overlay.BackgroundTransparency = 0.45
overlay.BorderSizePixel        = 0
overlay.Parent                 = screenGui

-- Main panel.
local panel                  = Instance.new("Frame")
panel.Name                   = "Panel"
panel.AnchorPoint            = Vector2.new(0.5, 0.5)
panel.Position               = UDim2.new(0.5, 0, 0.5, 0)
panel.Size                   = UDim2.new(0, 720, 0, 560)
panel.BackgroundColor3       = Color3.fromRGB(22, 22, 28)
panel.BackgroundTransparency = 0.1
panel.BorderSizePixel        = 0
panel.Parent                 = screenGui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 12)

local stroke           = Instance.new("UIStroke")
stroke.Thickness       = 2
stroke.Color           = Color3.fromRGB(80, 80, 95)
stroke.Transparency    = 0.4
stroke.Parent          = panel

-- Header bar.
local header                  = Instance.new("Frame")
header.Name                   = "Header"
header.Size                   = UDim2.new(1, 0, 0, 64)
header.Position               = UDim2.new(0, 0, 0, 0)
header.BackgroundColor3       = Color3.fromRGB(30, 30, 40)
header.BorderSizePixel        = 0
header.Parent                 = panel
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 12)

local titleLabel              = Instance.new("TextLabel")
titleLabel.Name               = "Title"
titleLabel.Size               = UDim2.new(0, 280, 1, 0)
titleLabel.Position           = UDim2.new(0, 20, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text               = "SHOP"
titleLabel.Font               = Enum.Font.GothamBold
titleLabel.TextSize           = 28
titleLabel.TextColor3         = Color3.new(1, 1, 1)
titleLabel.TextXAlignment     = Enum.TextXAlignment.Left
titleLabel.Parent             = header

local classLabel              = Instance.new("TextLabel")
classLabel.Name               = "Class"
classLabel.Size               = UDim2.new(0, 160, 0, 22)
classLabel.Position           = UDim2.new(0, 20, 1, -28)
classLabel.BackgroundTransparency = 1
classLabel.Text               = "Class: Fighter"
classLabel.Font               = Enum.Font.Gotham
classLabel.TextSize           = 14
classLabel.TextColor3         = Color3.fromRGB(170, 170, 190)
classLabel.TextXAlignment     = Enum.TextXAlignment.Left
classLabel.Parent             = header

local coinsLabel              = Instance.new("TextLabel")
coinsLabel.Name               = "Coins"
coinsLabel.AnchorPoint        = Vector2.new(1, 0.5)
coinsLabel.Position           = UDim2.new(1, -70, 0.5, 0)
coinsLabel.Size               = UDim2.new(0, 220, 0, 28)
coinsLabel.BackgroundTransparency = 1
coinsLabel.Text               = "0 c"
coinsLabel.Font               = Enum.Font.GothamBold
coinsLabel.TextSize           = 22
coinsLabel.TextColor3         = Color3.fromRGB(240, 220, 130)
coinsLabel.TextXAlignment     = Enum.TextXAlignment.Right
coinsLabel.Parent             = header

local closeBtn               = Instance.new("TextButton")
closeBtn.Name                = "Close"
closeBtn.AnchorPoint         = Vector2.new(1, 0.5)
closeBtn.Position            = UDim2.new(1, -16, 0.5, 0)
closeBtn.Size                = UDim2.new(0, 40, 0, 40)
closeBtn.BackgroundColor3    = Color3.fromRGB(160, 50, 50)
closeBtn.BorderSizePixel     = 0
closeBtn.Text                = "✕"
closeBtn.Font                = Enum.Font.GothamBold
closeBtn.TextSize            = 22
closeBtn.TextColor3          = Color3.new(1, 1, 1)
closeBtn.AutoButtonColor     = true
closeBtn.Parent              = header
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 8)

-- Item list (scrolling so the list can grow past the panel height).
local itemList                  = Instance.new("ScrollingFrame")
itemList.Name                   = "ItemList"
itemList.Size                   = UDim2.new(1, -24, 1, -84)
itemList.Position               = UDim2.new(0, 12, 0, 76)
itemList.BackgroundTransparency = 1
itemList.BorderSizePixel        = 0
itemList.CanvasSize             = UDim2.new(0, 0, 0, 0)
itemList.AutomaticCanvasSize    = Enum.AutomaticSize.Y
itemList.ScrollBarThickness     = 6
itemList.ScrollBarImageColor3   = Color3.fromRGB(110, 110, 130)
itemList.Parent                 = panel

local listLayout              = Instance.new("UIListLayout")
listLayout.Padding            = UDim.new(0, 8)
listLayout.SortOrder          = Enum.SortOrder.LayoutOrder
listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
listLayout.Parent             = itemList

-- ── Row builder ──────────────────────────────────────────────────────────────

local THUMB_SIZE  = 56
local THUMB_PAD   = 8
local TEXT_LEFT   = THUMB_PAD + THUMB_SIZE + 10

local function makeItemRow(item: ShopCatalog.ShopItem, st: ShopStatePayload, order: number)
	local row                  = Instance.new("Frame")
	row.Name                   = "Row_" .. item.id
	row.Size                   = UDim2.new(1, -8, 0, 72)
	row.BackgroundColor3       = Color3.fromRGB(32, 32, 42)
	row.BorderSizePixel        = 0
	row.LayoutOrder            = order
	row.Parent                 = itemList
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 8)

	-- Thumbnail / placeholder icon
	local thumbFrame                  = Instance.new("Frame")
	thumbFrame.Name                   = "Thumb"
	thumbFrame.Size                   = UDim2.new(0, THUMB_SIZE, 0, THUMB_SIZE)
	thumbFrame.Position               = UDim2.new(0, THUMB_PAD, 0.5, -THUMB_SIZE / 2)
	thumbFrame.BackgroundColor3       = Color3.fromRGB(24, 24, 32)
	thumbFrame.BorderSizePixel        = 0
	thumbFrame.Parent                 = row
	Instance.new("UICorner", thumbFrame).CornerRadius = UDim.new(0, 6)

	if item.thumbnailId and item.thumbnailId ~= "" then
		local img                  = Instance.new("ImageLabel")
		img.Size                   = UDim2.new(1, -4, 1, -4)
		img.Position               = UDim2.new(0, 2, 0, 2)
		img.BackgroundTransparency = 1
		img.Image                  = item.thumbnailId
		img.ScaleType              = Enum.ScaleType.Fit
		img.Parent                 = thumbFrame
	else
		local placeholder              = Instance.new("TextLabel")
		placeholder.Size               = UDim2.new(1, 0, 1, 0)
		placeholder.BackgroundTransparency = 1
		placeholder.Text               = item.slot == "Weapon" and "\u{2694}" or "\u{1F6E1}"
		placeholder.Font               = Enum.Font.GothamBold
		placeholder.TextSize           = 24
		placeholder.TextColor3         = Color3.fromRGB(90, 90, 110)
		placeholder.Parent             = thumbFrame
	end

	local nameLabel              = Instance.new("TextLabel")
	nameLabel.Size               = UDim2.new(0.45, 0, 0, 28)
	nameLabel.Position           = UDim2.new(0, TEXT_LEFT, 0, 8)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text               = item.name
	nameLabel.Font               = Enum.Font.GothamBold
	nameLabel.TextSize           = 20
	nameLabel.TextColor3         = Color3.new(1, 1, 1)
	nameLabel.TextXAlignment     = Enum.TextXAlignment.Left
	nameLabel.Parent             = row

	local descLabel              = Instance.new("TextLabel")
	descLabel.Size               = UDim2.new(0.45, 0, 0, 22)
	descLabel.Position           = UDim2.new(0, TEXT_LEFT, 0, 38)
	descLabel.BackgroundTransparency = 1
	descLabel.Text               = item.description
	descLabel.Font               = Enum.Font.Gotham
	descLabel.TextSize           = 14
	descLabel.TextColor3         = Color3.fromRGB(170, 170, 180)
	descLabel.TextXAlignment     = Enum.TextXAlignment.Left
	descLabel.Parent             = row

	local priceLabel              = Instance.new("TextLabel")
	priceLabel.AnchorPoint        = Vector2.new(1, 0.5)
	priceLabel.Position           = UDim2.new(1, -148, 0.5, 0)
	priceLabel.Size               = UDim2.new(0, 100, 0, 28)
	priceLabel.BackgroundTransparency = 1
	priceLabel.Text               = item.price > 0 and (tostring(item.price) .. " c") or "Free"
	priceLabel.Font               = Enum.Font.GothamBold
	priceLabel.TextSize           = 18
	priceLabel.TextColor3         = Color3.fromRGB(230, 215, 130)
	priceLabel.TextXAlignment     = Enum.TextXAlignment.Right
	priceLabel.Parent             = row

	local actionBtn               = Instance.new("TextButton")
	actionBtn.AnchorPoint         = Vector2.new(1, 0.5)
	actionBtn.Position            = UDim2.new(1, -14, 0.5, 0)
	actionBtn.Size                = UDim2.new(0, 120, 0, 40)
	actionBtn.BorderSizePixel     = 0
	actionBtn.Font                = Enum.Font.GothamBold
	actionBtn.TextSize            = 16
	actionBtn.TextColor3          = Color3.new(1, 1, 1)
	actionBtn.Parent              = row
	Instance.new("UICorner", actionBtn).CornerRadius = UDim.new(0, 8)

	local owned     = st.owned[item.id] == true
	local equipped  = st.equipped[item.slot] == item.id
	local canAfford = st.coins >= item.price

	if equipped then
		actionBtn.Text             = "EQUIPPED"
		actionBtn.BackgroundColor3 = Color3.fromRGB(60, 130, 80)
		actionBtn.AutoButtonColor  = false
		actionBtn.Active           = false
	elseif owned then
		actionBtn.Text             = "EQUIP"
		actionBtn.BackgroundColor3 = Color3.fromRGB(50, 110, 165)
		actionBtn.AutoButtonColor  = true
		actionBtn.MouseButton1Click:Connect(function()
			EquipItem:InvokeServer(item.id)
		end)
	elseif canAfford then
		actionBtn.Text             = "BUY"
		actionBtn.BackgroundColor3 = Color3.fromRGB(70, 150, 90)
		actionBtn.AutoButtonColor  = true
		actionBtn.MouseButton1Click:Connect(function()
			BuyItem:InvokeServer(item.id)
		end)
	else
		actionBtn.Text             = "BUY"
		actionBtn.BackgroundColor3 = Color3.fromRGB(60, 60, 72)
		actionBtn.AutoButtonColor  = false
		actionBtn.Active           = false
		actionBtn.TextColor3       = Color3.fromRGB(150, 150, 160)
	end
end

-- ── Render ───────────────────────────────────────────────────────────────────

local function render()
	-- Clear existing rows (everything that isn't the list layout).
	for _, child in ipairs(itemList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local shop = currentShop
	local st   = currentState
	if not shop or not st then return end

	titleLabel.Text  = string.upper(shop)
	coinsLabel.Text  = tostring(st.coins) .. " c"
	classLabel.Text  = "Class: " .. st.class

	local list = ShopCatalog.byShop[shop]
	if not list then return end

	local order = 0
	for _, item in ipairs(list) do
		-- Class filter: nil item.class shows to everyone; otherwise must match.
		if item.class == nil or item.class == st.class then
			order += 1
			makeItemRow(item, st, order)
		end
	end
end

-- ── Event wiring ─────────────────────────────────────────────────────────────

OpenShop.OnClientEvent:Connect(function(payload: OpenShopPayload)
	if type(payload) ~= "table" then return end
	currentShop  = payload.shopType
	currentState = payload.state
	render()
	screenGui.Enabled = true
end)

ShopStateEv.OnClientEvent:Connect(function(payload: ShopStatePayload)
	if type(payload) ~= "table" then return end
	currentState = payload
	if screenGui.Enabled then
		render()
	end
end)

closeBtn.MouseButton1Click:Connect(function()
	screenGui.Enabled = false
	currentShop = nil
end)

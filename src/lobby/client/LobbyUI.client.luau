--!strict
-- LobbyUI.client.luau (lobby place)
-- Two distinct UI surfaces:
--   1) Party popup — opens when the player steps into a circle, closes when they
--      step out. Shows the dungeon name + image, player count with +/- controls,
--      a Private checkbox, and a cancel-in-N-seconds timer.
--   2) Banners — countdown / teleport-failed toast, and post-run results.
-- All popup state is driven by the LobbyState remote; client never asks for state.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")

local PartyMaxDelta      = Shared:WaitForChild("PartyMaxDelta",      30) :: RemoteEvent
local PartyPrivateToggle = Shared:WaitForChild("PartyPrivateToggle", 30) :: RemoteEvent
local PartyStart         = Shared:WaitForChild("PartyStart",         30) :: RemoteEvent
local LobbyState         = Shared:WaitForChild("LobbyState",         30) :: RemoteEvent
local RequestShop        = Shared:WaitForChild("RequestShop",        30) :: RemoteEvent

-- Dungeon name shown at the top of the popup. Image left blank intentionally —
-- swap in a rbxassetid:// when an asset is ready.
local DUNGEON_NAME    = "DUNGEON SPRINT"
local DUNGEON_IMAGE   = ""  -- e.g. "rbxassetid://1234567890"

-- ── Types ────────────────────────────────────────────────────────────────────

type LobbyStatePayload = {
	circleId    : number,
	playerNames : { string },
	count       : number,
	max         : number,
	maxLimit    : number,
	private     : boolean,
	state       : string,
	cancelIn    : number?,
}

-- ── Party popup ──────────────────────────────────────────────────────────────

local popupGui              = Instance.new("ScreenGui")
popupGui.Name               = "PartyPopup"
popupGui.ResetOnSpawn       = false
popupGui.IgnoreGuiInset     = true
popupGui.Enabled            = false
popupGui.Parent             = player:WaitForChild("PlayerGui")

local panel                 = Instance.new("Frame")
panel.Name                  = "Panel"
panel.AnchorPoint           = Vector2.new(0.5, 0.5)
panel.Position              = UDim2.new(0.5, 0, 0.5, 0)
panel.Size                  = UDim2.new(0, 460, 0, 600)
panel.BackgroundColor3      = Color3.fromRGB(20, 20, 22)
panel.BackgroundTransparency = 0.25
panel.BorderSizePixel       = 0
panel.Parent                = popupGui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 12)

local stroke                = Instance.new("UIStroke")
stroke.Thickness            = 2
stroke.Color                = Color3.fromRGB(80, 80, 90)
stroke.Transparency         = 0.4
stroke.Parent               = panel

-- Header: image + dungeon name
local image                 = Instance.new("ImageLabel")
image.Name                  = "DungeonImage"
image.Size                  = UDim2.new(0, 220, 0, 140)
image.Position              = UDim2.new(0.5, -110, 0, 24)
image.BackgroundColor3      = Color3.fromRGB(35, 35, 40)
image.BackgroundTransparency = 0.2
image.BorderSizePixel       = 0
image.Image                 = DUNGEON_IMAGE
image.ScaleType             = Enum.ScaleType.Fit
image.Parent                = panel
Instance.new("UICorner", image).CornerRadius = UDim.new(0, 8)

local nameLabel             = Instance.new("TextLabel")
nameLabel.Name              = "DungeonName"
nameLabel.Size              = UDim2.new(1, -40, 0, 40)
nameLabel.Position          = UDim2.new(0, 20, 0, 174)
nameLabel.BackgroundTransparency = 1
nameLabel.Text              = DUNGEON_NAME
nameLabel.Font              = Enum.Font.GothamBold
nameLabel.TextScaled        = true
nameLabel.TextColor3        = Color3.new(1, 1, 1)
nameLabel.TextXAlignment    = Enum.TextXAlignment.Center
nameLabel.Parent            = panel

-- Players section: "Players" header stacked over a [-] N [+] control row.
local playersSection        = Instance.new("Frame")
playersSection.Name         = "PlayersSection"
playersSection.Size         = UDim2.new(1, -40, 0, 140)
playersSection.Position     = UDim2.new(0, 20, 0, 226)
playersSection.BackgroundTransparency = 1
playersSection.Parent       = panel

local playersHeader         = Instance.new("TextLabel")
playersHeader.Name          = "PlayersHeader"
playersHeader.Size          = UDim2.new(1, 0, 0, 40)
playersHeader.Position      = UDim2.new(0, 0, 0, 0)
playersHeader.BackgroundTransparency = 1
playersHeader.Text          = "Players"
playersHeader.Font          = Enum.Font.GothamBold
playersHeader.TextSize      = 28
playersHeader.TextColor3    = Color3.fromRGB(220, 220, 220)
playersHeader.TextXAlignment = Enum.TextXAlignment.Center
playersHeader.Parent        = playersSection

local controlsRow           = Instance.new("Frame")
controlsRow.Name            = "ControlsRow"
controlsRow.Size            = UDim2.new(1, 0, 0, 80)
controlsRow.Position        = UDim2.new(0, 0, 0, 50)
controlsRow.BackgroundTransparency = 1
controlsRow.Parent          = playersSection

local function makeStepBtn(name: string, text: string, xAnchor: number): TextButton
	local btn               = Instance.new("TextButton")
	btn.Name                = name
	btn.AnchorPoint         = Vector2.new(xAnchor, 0.5)
	btn.Position            = UDim2.new(xAnchor, 0, 0.5, 0)
	btn.Size                = UDim2.new(0, 70, 0, 70)
	btn.BackgroundColor3    = Color3.fromRGB(45, 45, 55)
	btn.BorderSizePixel     = 0
	btn.Text                = text
	btn.Font                = Enum.Font.GothamBold
	btn.TextScaled          = true
	btn.TextColor3          = Color3.new(1, 1, 1)
	btn.AutoButtonColor     = true
	btn.Parent              = controlsRow
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 10)
	return btn
end

local minusBtn = makeStepBtn("Minus", "−", 0)
local plusBtn  = makeStepBtn("Plus",  "+", 1)

local countLabel            = Instance.new("TextLabel")
countLabel.Name             = "PlayersCount"
countLabel.AnchorPoint      = Vector2.new(0.5, 0.5)
countLabel.Position         = UDim2.new(0.5, 0, 0.5, 0)
countLabel.Size             = UDim2.new(0, 140, 0, 70)
countLabel.BackgroundTransparency = 1
countLabel.Text             = "2"
countLabel.Font             = Enum.Font.GothamBold
countLabel.TextScaled       = true
countLabel.TextColor3       = Color3.new(1, 1, 1)
countLabel.Parent           = controlsRow

-- Private checkbox
local privateRow            = Instance.new("Frame")
privateRow.Name             = "PrivateRow"
privateRow.Size             = UDim2.new(1, -40, 0, 40)
privateRow.Position         = UDim2.new(0, 20, 0, 380)
privateRow.BackgroundTransparency = 1
privateRow.Parent           = panel

local checkboxBtn           = Instance.new("TextButton")
checkboxBtn.Name            = "Checkbox"
checkboxBtn.AnchorPoint     = Vector2.new(0, 0.5)
checkboxBtn.Position        = UDim2.new(0, 0, 0.5, 0)
checkboxBtn.Size            = UDim2.new(0, 32, 0, 32)
checkboxBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
checkboxBtn.BorderSizePixel = 0
checkboxBtn.Text            = "✓"
checkboxBtn.TextColor3      = Color3.fromRGB(120, 230, 130)
checkboxBtn.Font            = Enum.Font.GothamBold
checkboxBtn.TextScaled      = true
checkboxBtn.AutoButtonColor = true
checkboxBtn.Parent          = privateRow
Instance.new("UICorner", checkboxBtn).CornerRadius = UDim.new(0, 6)

local privateLabel          = Instance.new("TextLabel")
privateLabel.Size           = UDim2.new(1, -50, 1, 0)
privateLabel.Position       = UDim2.new(0, 44, 0, 0)
privateLabel.BackgroundTransparency = 1
privateLabel.Text           = "Private"
privateLabel.Font           = Enum.Font.GothamSemibold
privateLabel.TextSize       = 22
privateLabel.TextColor3     = Color3.fromRGB(220, 220, 220)
privateLabel.TextXAlignment = Enum.TextXAlignment.Left
privateLabel.Parent         = privateRow

-- Start Now button — manual start, bypasses the wait-for-full path.
local createBtn             = Instance.new("TextButton")
createBtn.Name              = "StartNow"
createBtn.Size              = UDim2.new(1, -40, 0, 56)
createBtn.Position          = UDim2.new(0, 20, 0, 442)
createBtn.BackgroundColor3  = Color3.fromRGB(60, 150, 80)
createBtn.BorderSizePixel   = 0
createBtn.Text              = "START NOW"
createBtn.Font              = Enum.Font.GothamBold
createBtn.TextSize          = 22
createBtn.TextColor3        = Color3.new(1, 1, 1)
createBtn.AutoButtonColor   = true
createBtn.Parent            = panel
Instance.new("UICorner", createBtn).CornerRadius = UDim.new(0, 8)

-- Cancel timer
local cancelLabel           = Instance.new("TextLabel")
cancelLabel.Name            = "CancelTimer"
cancelLabel.Size            = UDim2.new(1, -40, 0, 36)
cancelLabel.Position        = UDim2.new(0, 20, 1, -50)
cancelLabel.BackgroundTransparency = 1
cancelLabel.Text            = "Cancels in 20s"
cancelLabel.Font            = Enum.Font.Gotham
cancelLabel.TextSize        = 18
cancelLabel.TextColor3      = Color3.fromRGB(180, 180, 180)
cancelLabel.TextXAlignment  = Enum.TextXAlignment.Center
cancelLabel.Parent          = panel

-- ── Popup state binding ──────────────────────────────────────────────────────

local currentCircleId: number? = nil

local function applyPayload(payload: LobbyStatePayload?)
	if not payload then
		currentCircleId = nil
		popupGui.Enabled = false
		return
	end
	currentCircleId = payload.circleId
	popupGui.Enabled = true

	countLabel.Text = tostring(payload.max)

	-- Disable +/- when out of range or below current occupancy / during countdown.
	local atMin       = payload.max <= 1 or payload.max <= payload.count
	local atMax       = payload.max >= payload.maxLimit
	local locked      = payload.state == "starting"
	minusBtn.AutoButtonColor = not (atMin or locked)
	plusBtn.AutoButtonColor  = not (atMax or locked)
	minusBtn.TextTransparency = (atMin or locked) and 0.5 or 0
	plusBtn.TextTransparency  = (atMax or locked) and 0.5 or 0

	-- Checkbox visual
	checkboxBtn.Text = payload.private and "✓" or ""

	-- Create Lobby button: greyed out during countdown (no double-fire).
	createBtn.AutoButtonColor   = not locked
	createBtn.BackgroundColor3  = locked
		and Color3.fromRGB(45, 75, 50)
		or  Color3.fromRGB(60, 150, 80)
	createBtn.TextTransparency  = locked and 0.4 or 0

	-- Cancel timer
	if payload.state == "starting" then
		cancelLabel.Text       = "Starting..."
		cancelLabel.TextColor3 = Color3.fromRGB(120, 230, 130)
	elseif payload.cancelIn then
		cancelLabel.Text       = "Cancels in " .. payload.cancelIn .. "s"
		cancelLabel.TextColor3 = payload.cancelIn <= 5
			and Color3.fromRGB(240, 110, 110)
			or Color3.fromRGB(180, 180, 180)
	else
		cancelLabel.Text       = ""
	end
end

LobbyState.OnClientEvent:Connect(function(payload: LobbyStatePayload?)
	applyPayload(payload)
end)

minusBtn.MouseButton1Click:Connect(function()
	if not currentCircleId then return end
	PartyMaxDelta:FireServer(currentCircleId, -1)
end)

plusBtn.MouseButton1Click:Connect(function()
	if not currentCircleId then return end
	PartyMaxDelta:FireServer(currentCircleId, 1)
end)

checkboxBtn.MouseButton1Click:Connect(function()
	if not currentCircleId then return end
	PartyPrivateToggle:FireServer(currentCircleId)
end)

createBtn.MouseButton1Click:Connect(function()
	if not currentCircleId then return end
	PartyStart:FireServer(currentCircleId)
end)

-- ── Banner (countdown + transient error toast) ───────────────────────────────

local banner               = Instance.new("TextLabel")
banner.Name                = "LobbyBanner"
banner.Size                = UDim2.new(0, 360, 0, 64)
banner.Position            = UDim2.new(0.5, -180, 0.85, -32)
banner.BackgroundColor3    = Color3.fromRGB(0, 0, 0)
banner.BackgroundTransparency = 0.4
banner.BorderSizePixel     = 0
banner.Text                = ""
banner.Font                = Enum.Font.GothamBold
banner.TextColor3          = Color3.new(1, 1, 1)
banner.TextScaled          = true
banner.Visible             = false
banner.Parent              = player.PlayerGui
Instance.new("UICorner", banner).CornerRadius = UDim.new(0, 8)

local bannerToken = 0

local function showBanner(text: string, color: Color3, autoHideAfter: number?)
	banner.Text       = text
	banner.TextColor3 = color
	banner.Visible    = true
	if autoHideAfter then
		bannerToken += 1
		local myToken = bannerToken
		task.delay(autoHideAfter, function()
			if bannerToken == myToken then
				banner.Visible = false
			end
		end)
	end
end

task.spawn(function()
	local ev = Shared:WaitForChild("LobbyCountdown", 60) :: RemoteEvent?
	if not ev then return end
	ev.OnClientEvent:Connect(function(seconds: number)
		showBanner("Entering dungeon in " .. seconds .. "...", Color3.new(1, 1, 1), nil)
	end)
end)

task.spawn(function()
	local ev = Shared:WaitForChild("TeleportFailed", 60) :: RemoteEvent?
	if not ev then return end
	ev.OnClientEvent:Connect(function(reason: string)
		showBanner(tostring(reason), Color3.fromRGB(240, 110, 110), 6)
	end)
end)

-- General lobby notices (e.g. extraction coin overflow → "stored in your Stash").
task.spawn(function()
	local ev = Shared:WaitForChild("LobbyNotice", 60) :: RemoteEvent?
	if not ev then return end
	ev.OnClientEvent:Connect(function(text: string, kind: string?)
		local color = (kind == "warn") and Color3.fromRGB(240, 200, 110) or Color3.new(1, 1, 1)
		showBanner(tostring(text), color, 8)
	end)
end)

-- ── Run results banner ───────────────────────────────────────────────────────
-- Fired by ResultsHandler on the lobby server when a player arrives carrying
-- TeleportData from a just-finished dungeon run.

type RunResultPayload = {
	fromDungeon  : boolean,
	won          : boolean,
	winnerUserId : number?,
	runTimeMs    : number,
	survivorIds  : { number },
	kills        : number?,
	coinsEarned  : number?,
}

local resultBanner          = Instance.new("Frame")
resultBanner.Name           = "ResultBanner"
resultBanner.Size           = UDim2.new(0, 460, 0, 96)
resultBanner.Position       = UDim2.new(0.5, -230, 0, 40)
resultBanner.BackgroundColor3 = Color3.fromRGB(18, 18, 18)
resultBanner.BackgroundTransparency = 0.1
resultBanner.BorderSizePixel = 0
resultBanner.Visible        = false
resultBanner.Parent         = player.PlayerGui
Instance.new("UICorner", resultBanner).CornerRadius = UDim.new(0, 8)

local resultHeader          = Instance.new("TextLabel")
resultHeader.Size           = UDim2.new(1, -16, 0, 40)
resultHeader.Position       = UDim2.new(0, 8, 0, 8)
resultHeader.BackgroundTransparency = 1
resultHeader.Font           = Enum.Font.GothamBold
resultHeader.TextScaled     = true
resultHeader.TextXAlignment = Enum.TextXAlignment.Center
resultHeader.Text           = ""
resultHeader.Parent         = resultBanner

local resultDetail          = Instance.new("TextLabel")
resultDetail.Size           = UDim2.new(1, -16, 0, 36)
resultDetail.Position       = UDim2.new(0, 8, 0, 52)
resultDetail.BackgroundTransparency = 1
resultDetail.Font           = Enum.Font.Gotham
resultDetail.TextSize       = 16
resultDetail.TextColor3     = Color3.fromRGB(220, 220, 220)
resultDetail.TextXAlignment = Enum.TextXAlignment.Center
resultDetail.Text           = ""
resultDetail.Parent         = resultBanner

local function resolveName(userId: number): string
	if userId == player.UserId then
		return "You"
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and type(name) == "string" then
		return name
	end
	return "Player " .. userId
end

local resultToken = 0

local function showResult(payload: RunResultPayload)
	local seconds = payload.runTimeMs / 1000
	local kills   = payload.kills or 0
	local coins   = payload.coinsEarned or 0
	-- Suffix appended to the detail line so wins and wipes both show the
	-- coin reward without restructuring the banner layout.
	local rewardSuffix = string.format("  •  %d kill%s  •  +%d coins",
		kills, kills == 1 and "" or "s", coins)
	if payload.won then
		resultBanner.BackgroundColor3 = Color3.fromRGB(30, 60, 30)
		resultHeader.TextColor3       = Color3.fromRGB(120, 230, 130)
		resultHeader.Text             = "VICTORY"
		local winnerName              = payload.winnerUserId
			and resolveName(payload.winnerUserId)
			or  "Someone"
		resultDetail.Text             = string.format("%s reached the exit in %.2fs%s", winnerName, seconds, rewardSuffix)
	else
		resultBanner.BackgroundColor3 = Color3.fromRGB(70, 25, 25)
		resultHeader.TextColor3       = Color3.fromRGB(240, 110, 110)
		resultHeader.Text             = "WIPE"
		resultDetail.Text             = string.format("Run lasted %.2fs%s", seconds, rewardSuffix)
	end
	resultBanner.Visible = true

	resultToken += 1
	local myToken = resultToken
	task.delay(8, function()
		if resultToken == myToken then
			resultBanner.Visible = false
		end
	end)
end

local RunResultEv = Shared:WaitForChild("RunResult", 30) :: RemoteEvent?
if RunResultEv then
	RunResultEv.OnClientEvent:Connect(function(payload: RunResultPayload)
		if type(payload) == "table" and payload.fromDungeon then
			showResult(payload)
		end
	end)
end

-- ── Lobby sidebar ───────────────────────────────────────────────────────────
-- Vertical stack of buttons on the left edge. Clicking a shop button fires
-- RequestShop — the server teleports the character and opens the shop UI.

local sidebarGui            = Instance.new("ScreenGui")
sidebarGui.Name             = "LobbySidebar"
sidebarGui.ResetOnSpawn     = false
sidebarGui.IgnoreGuiInset   = true
sidebarGui.Parent           = player:WaitForChild("PlayerGui")

local sidebar               = Instance.new("Frame")
sidebar.Name                = "Sidebar"
sidebar.AnchorPoint         = Vector2.new(0, 0.5)
sidebar.Position            = UDim2.new(0, 12, 0.5, 0)
sidebar.Size                = UDim2.new(0, 64, 0, 148)
sidebar.BackgroundTransparency = 1
sidebar.Parent              = sidebarGui

local sidebarLayout         = Instance.new("UIListLayout")
sidebarLayout.Padding       = UDim.new(0, 12)
sidebarLayout.SortOrder     = Enum.SortOrder.LayoutOrder
sidebarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
sidebarLayout.Parent        = sidebar

type SidebarEntry = { label: string, icon: string, shopType: string }

type SidebarEntry = { label: string, icon: string, shopType: string, accent: Color3 }

local sidebarButtons: { SidebarEntry } = {
	{ label = "Weapons", icon = "\u{2694}", shopType = "Weapons", accent = Color3.fromRGB(200, 160, 60)  },
	{ label = "Armour",  icon = "\u{1F6E1}", shopType = "Armour",  accent = Color3.fromRGB(185, 145, 55) },
}

for i, entry in ipairs(sidebarButtons) do
	local btn               = Instance.new("TextButton")
	btn.Name                = entry.label
	btn.Size                = UDim2.new(0, 64, 0, 64)
	btn.LayoutOrder         = i
	btn.BackgroundColor3    = Color3.fromRGB(45, 35, 18)
	btn.BackgroundTransparency = 0.05
	btn.BorderSizePixel     = 0
	btn.AutoButtonColor     = true
	btn.Parent              = sidebar
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 12)

	local btnStroke         = Instance.new("UIStroke")
	btnStroke.Thickness     = 2
	btnStroke.Color         = entry.accent
	btnStroke.Transparency  = 0.25
	btnStroke.Parent        = btn

	local grad              = Instance.new("UIGradient")
	grad.Color              = ColorSequence.new(
		Color3.fromRGB(55, 42, 20),
		Color3.fromRGB(35, 28, 14)
	)
	grad.Rotation           = 90
	grad.Parent             = btn

	local iconLabel         = Instance.new("TextLabel")
	iconLabel.Size          = UDim2.new(1, 0, 0, 34)
	iconLabel.Position      = UDim2.new(0, 0, 0, 4)
	iconLabel.BackgroundTransparency = 1
	iconLabel.Text          = entry.icon
	iconLabel.Font          = Enum.Font.GothamBold
	iconLabel.TextSize      = 26
	iconLabel.TextColor3    = entry.accent
	iconLabel.Parent        = btn

	local textLabel         = Instance.new("TextLabel")
	textLabel.Size          = UDim2.new(1, 0, 0, 18)
	textLabel.Position      = UDim2.new(0, 0, 1, -22)
	textLabel.BackgroundTransparency = 1
	textLabel.Text          = entry.label
	textLabel.Font          = Enum.Font.GothamBold
	textLabel.TextSize      = 10
	textLabel.TextColor3    = Color3.fromRGB(230, 210, 160)
	textLabel.Parent        = btn

	btn.MouseButton1Click:Connect(function()
		RequestShop:FireServer(entry.shopType)
	end)
end


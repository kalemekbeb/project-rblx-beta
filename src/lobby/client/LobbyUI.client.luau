--!strict
-- LobbyUI.client.luau (lobby place)
-- Shows a lobby panel when the player triggers the kiosk ProximityPrompt.
-- Lets the player create a lobby (1 or 2 players) or join an open one.
-- Receives LobbyList broadcasts to keep the join list current.

local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")

local CreateLobby  = Shared:WaitForChild("CreateLobby",  30) :: RemoteFunction
local JoinLobby    = Shared:WaitForChild("JoinLobby",    30) :: RemoteFunction
local LeaveLobbyEv = Shared:WaitForChild("LeaveLobby",   30) :: RemoteEvent
local LobbyListEv  = Shared:WaitForChild("LobbyList",    30) :: RemoteEvent
-- LobbyCountdown is bound asynchronously below so we don't block the kiosk hookup
-- on a RemoteEvent that may not be created yet (it lives under Shared).

-- ── GUI construction ─────────────────────────────────────────────────────────

local screenGui             = Instance.new("ScreenGui")
screenGui.Name              = "LobbyUI"
screenGui.ResetOnSpawn      = false
screenGui.Enabled           = false
screenGui.Parent            = player.PlayerGui

local panel                 = Instance.new("Frame")
panel.Name                  = "Panel"
panel.Size                  = UDim2.new(0, 520, 0, 540)
panel.Position              = UDim2.new(0.5, -260, 0.5, -270)
panel.BackgroundColor3      = Color3.fromRGB(18, 18, 18)
panel.BorderSizePixel       = 0
panel.Parent                = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = panel

local title                 = Instance.new("TextLabel")
title.Size                  = UDim2.new(1, 0, 0, 48)
title.Position              = UDim2.new(0, 0, 0, 0)
title.BackgroundColor3      = Color3.fromRGB(180, 40, 30)
title.BorderSizePixel       = 0
title.Text                  = "DUNGEON SPRINT"
title.Font                  = Enum.Font.GothamBold
title.TextScaled            = true
title.TextColor3            = Color3.new(1, 1, 1)
title.Parent                = panel

local titleCorner = Instance.new("UICorner")
titleCorner.CornerRadius = UDim.new(0, 8)
titleCorner.Parent = title

local closeBtn              = Instance.new("TextButton")
closeBtn.Size               = UDim2.new(0, 36, 0, 36)
closeBtn.Position           = UDim2.new(1, -42, 0, 6)
closeBtn.BackgroundColor3   = Color3.fromRGB(60, 60, 60)
closeBtn.BorderSizePixel    = 0
closeBtn.Text               = "✕"
closeBtn.Font               = Enum.Font.GothamBold
closeBtn.TextColor3         = Color3.new(1, 1, 1)
closeBtn.TextSize           = 18
closeBtn.Parent             = panel
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 4)

-- ── Create section ───────────────────────────────────────────────────────────

local createSection         = Instance.new("Frame")
createSection.Size          = UDim2.new(1, -24, 0, 130)
createSection.Position      = UDim2.new(0, 12, 0, 60)
createSection.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
createSection.BorderSizePixel = 0
createSection.Parent        = panel
Instance.new("UICorner", createSection).CornerRadius = UDim.new(0, 6)

local createLabel           = Instance.new("TextLabel")
createLabel.Size            = UDim2.new(1, -12, 0, 28)
createLabel.Position        = UDim2.new(0, 12, 0, 8)
createLabel.BackgroundTransparency = 1
createLabel.Text            = "CREATE LOBBY"
createLabel.Font            = Enum.Font.GothamBold
createLabel.TextColor3      = Color3.fromRGB(200, 200, 200)
createLabel.TextXAlignment  = Enum.TextXAlignment.Left
createLabel.TextSize        = 16
createLabel.Parent          = createSection

local selectedMax = 2  -- default

local function makePlayerBtn(n: number, xOff: number): TextButton
	local btn               = Instance.new("TextButton")
	btn.Size                = UDim2.new(0, 70, 0, 36)
	btn.Position            = UDim2.new(0, xOff, 0, 44)
	btn.BackgroundColor3    = n == selectedMax
		and Color3.fromRGB(180, 40, 30)
		or  Color3.fromRGB(50, 50, 50)
	btn.BorderSizePixel     = 0
	btn.Text                = n .. (n == 1 and " Player" or " Players")
	btn.Font                = Enum.Font.Gotham
	btn.TextColor3          = Color3.new(1, 1, 1)
	btn.TextSize            = 14
	btn.Parent              = createSection
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 4)
	return btn
end

local btn1 = makePlayerBtn(1, 12)
local btn2 = makePlayerBtn(2, 94)

local function selectMax(n: number)
	selectedMax = n
	btn1.BackgroundColor3 = n == 1 and Color3.fromRGB(180, 40, 30) or Color3.fromRGB(50, 50, 50)
	btn2.BackgroundColor3 = n == 2 and Color3.fromRGB(180, 40, 30) or Color3.fromRGB(50, 50, 50)
end

btn1.MouseButton1Click:Connect(function() selectMax(1) end)
btn2.MouseButton1Click:Connect(function() selectMax(2) end)

local createBtn             = Instance.new("TextButton")
createBtn.Size              = UDim2.new(0, 140, 0, 36)
createBtn.Position          = UDim2.new(1, -152, 0, 44)
createBtn.BackgroundColor3  = Color3.fromRGB(50, 130, 60)
createBtn.BorderSizePixel   = 0
createBtn.Text              = "CREATE"
createBtn.Font              = Enum.Font.GothamBold
createBtn.TextColor3        = Color3.new(1, 1, 1)
createBtn.TextSize          = 16
createBtn.Parent            = createSection
Instance.new("UICorner", createBtn).CornerRadius = UDim.new(0, 4)

local statusLabel           = Instance.new("TextLabel")
statusLabel.Size            = UDim2.new(1, -24, 0, 24)
statusLabel.Position        = UDim2.new(0, 12, 0, 94)
statusLabel.BackgroundTransparency = 1
statusLabel.Text            = ""
statusLabel.Font            = Enum.Font.Gotham
statusLabel.TextColor3      = Color3.fromRGB(180, 180, 180)
statusLabel.TextXAlignment  = Enum.TextXAlignment.Left
statusLabel.TextSize        = 13
statusLabel.Parent          = createSection

-- ── Open lobbies section ─────────────────────────────────────────────────────

local joinLabel             = Instance.new("TextLabel")
joinLabel.Size              = UDim2.new(1, -24, 0, 28)
joinLabel.Position          = UDim2.new(0, 12, 0, 202)
joinLabel.BackgroundTransparency = 1
joinLabel.Text              = "OPEN LOBBIES"
joinLabel.Font              = Enum.Font.GothamBold
joinLabel.TextColor3        = Color3.fromRGB(200, 200, 200)
joinLabel.TextXAlignment    = Enum.TextXAlignment.Left
joinLabel.TextSize          = 16
joinLabel.Parent            = panel

local scrollFrame           = Instance.new("ScrollingFrame")
scrollFrame.Size            = UDim2.new(1, -24, 0, 240)
scrollFrame.Position        = UDim2.new(0, 12, 0, 234)
scrollFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
scrollFrame.BorderSizePixel = 0
scrollFrame.ScrollBarThickness = 6
scrollFrame.CanvasSize      = UDim2.new(1, 0, 0, 0)
scrollFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
scrollFrame.Parent          = panel
Instance.new("UICorner", scrollFrame).CornerRadius = UDim.new(0, 6)

local listLayout            = Instance.new("UIListLayout")
listLayout.Padding          = UDim.new(0, 4)
listLayout.Parent           = scrollFrame

local emptyLabel            = Instance.new("TextLabel")
emptyLabel.Size             = UDim2.new(1, -16, 0, 40)
emptyLabel.BackgroundTransparency = 1
emptyLabel.Text             = "No open lobbies. Create one above!"
emptyLabel.Font             = Enum.Font.Gotham
emptyLabel.TextColor3       = Color3.fromRGB(120, 120, 120)
emptyLabel.TextSize         = 14
emptyLabel.Parent           = scrollFrame

-- ── Lobby list rendering ─────────────────────────────────────────────────────

type LobbyData = { id: string, hostName: string, count: number, max: number }

local function clearList()
	for _, child in ipairs(scrollFrame:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
end

local function renderList(list: { LobbyData })
	clearList()
	emptyLabel.Visible = #list == 0
	for _, entry in ipairs(list) do
		local row               = Instance.new("Frame")
		row.Size                = UDim2.new(1, -8, 0, 48)
		row.BackgroundColor3    = Color3.fromRGB(42, 42, 42)
		row.BorderSizePixel     = 0
		row.Parent              = scrollFrame
		Instance.new("UICorner", row).CornerRadius = UDim.new(0, 4)

		local hostTxt           = Instance.new("TextLabel")
		hostTxt.Size            = UDim2.new(0, 260, 1, 0)
		hostTxt.Position        = UDim2.new(0, 12, 0, 0)
		hostTxt.BackgroundTransparency = 1
		hostTxt.Text            = entry.hostName .. "'s Lobby"
		hostTxt.Font            = Enum.Font.GothamBold
		hostTxt.TextColor3      = Color3.new(1, 1, 1)
		hostTxt.TextXAlignment  = Enum.TextXAlignment.Left
		hostTxt.TextSize        = 14
		hostTxt.Parent          = row

		local countTxt          = Instance.new("TextLabel")
		countTxt.Size           = UDim2.new(0, 60, 1, 0)
		countTxt.Position       = UDim2.new(0, 270, 0, 0)
		countTxt.BackgroundTransparency = 1
		countTxt.Text           = entry.count .. "/" .. entry.max
		countTxt.Font           = Enum.Font.Gotham
		countTxt.TextColor3     = Color3.fromRGB(160, 160, 160)
		countTxt.TextSize       = 14
		countTxt.Parent         = row

		local joinBtn           = Instance.new("TextButton")
		joinBtn.Size            = UDim2.new(0, 80, 0, 30)
		joinBtn.Position        = UDim2.new(1, -90, 0.5, -15)
		joinBtn.BackgroundColor3= Color3.fromRGB(50, 120, 200)
		joinBtn.BorderSizePixel = 0
		joinBtn.Text            = "JOIN"
		joinBtn.Font            = Enum.Font.GothamBold
		joinBtn.TextColor3      = Color3.new(1, 1, 1)
		joinBtn.TextSize        = 14
		joinBtn.Parent          = row
		Instance.new("UICorner", joinBtn).CornerRadius = UDim.new(0, 4)

		local lobbyId = entry.id
		joinBtn.MouseButton1Click:Connect(function()
			local result = JoinLobby:InvokeServer(lobbyId)
			if result == true then
				statusLabel.Text = "Joined! Waiting for players..."
				joinBtn.BackgroundColor3 = Color3.fromRGB(80, 80, 80)
				joinBtn.Text = "Joined"
			elseif type(result) == "string" then
				statusLabel.Text = "Could not join: " .. result
			end
		end)
	end
end

LobbyListEv.OnClientEvent:Connect(function(list: { LobbyData })
	renderList(list)
end)

-- ── Countdown display ─────────────────────────────────────────────────────────

local countLabel            = Instance.new("TextLabel")
countLabel.Size             = UDim2.new(0, 300, 0, 60)
countLabel.Position         = UDim2.new(0.5, -150, 0.5, -30)
countLabel.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
countLabel.BackgroundTransparency = 0.4
countLabel.BorderSizePixel  = 0
countLabel.Text             = ""
countLabel.Font             = Enum.Font.GothamBold
countLabel.TextColor3       = Color3.new(1, 1, 1)
countLabel.TextScaled       = true
countLabel.Visible          = false
countLabel.Parent           = player.PlayerGui
Instance.new("UICorner", countLabel).CornerRadius = UDim.new(0, 8)

-- Lobby countdown remote may arrive after this script starts; poll briefly.
task.spawn(function()
	local ev = Shared:WaitForChild("LobbyCountdown", 60) :: RemoteEvent?
	if not ev then return end
	ev.OnClientEvent:Connect(function(seconds: number)
		countLabel.Text    = "Entering dungeon in " .. seconds .. "..."
		countLabel.Visible = true
	end)
end)

-- Surfaces server-side teleport failures (ReserveServer 403, TeleportAsync error)
-- so the player sees a reason instead of the panel sitting silently after countdown.
task.spawn(function()
	local ev = Shared:WaitForChild("TeleportFailed", 60) :: RemoteEvent?
	if not ev then return end
	ev.OnClientEvent:Connect(function(reason: string)
		countLabel.Visible = false
		screenGui.Enabled  = true
		statusLabel.Text   = tostring(reason)
		statusLabel.TextColor3 = Color3.fromRGB(240, 110, 110)
	end)
end)

-- ── Create button handler ────────────────────────────────────────────────────

createBtn.MouseButton1Click:Connect(function()
	statusLabel.Text = "Creating..."
	local result = CreateLobby:InvokeServer(selectedMax)
	if type(result) == "string" and result ~= "already_in_lobby" then
		statusLabel.Text = "Lobby created! Waiting for players..."
	elseif result == "already_in_lobby" then
		statusLabel.Text = "You are already in a lobby."
	end
end)

closeBtn.MouseButton1Click:Connect(function()
	screenGui.Enabled = false
end)

-- ── Kiosk ProximityPrompt hook ───────────────────────────────────────────────

local function hookKiosk(kiosk: BasePart)
	local prompt = kiosk:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then return end
	prompt.Triggered:Connect(function()
		screenGui.Enabled = not screenGui.Enabled
		if screenGui.Enabled then
			statusLabel.Text = ""
		end
	end)
end

for _, tagged in ipairs(CollectionService:GetTagged("LobbyKiosk")) do
	if tagged:IsA("BasePart") then
		hookKiosk(tagged)
	end
end
CollectionService:GetInstanceAddedSignal("LobbyKiosk"):Connect(function(inst)
	if inst:IsA("BasePart") then
		hookKiosk(inst)
	end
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

-- Resolve a UserId to a display name. Yields. Falls back to "Player <id>" on failure.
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

local bannerToken = 0  -- guards auto-hide against rapid re-fires

local function showResult(payload: RunResultPayload)
	local seconds = payload.runTimeMs / 1000
	if payload.won then
		resultBanner.BackgroundColor3 = Color3.fromRGB(30, 60, 30)
		resultHeader.TextColor3       = Color3.fromRGB(120, 230, 130)
		resultHeader.Text             = "VICTORY"
		local winnerName              = payload.winnerUserId
			and resolveName(payload.winnerUserId)
			or  "Someone"
		resultDetail.Text             = string.format("%s reached the exit in %.2fs", winnerName, seconds)
	else
		resultBanner.BackgroundColor3 = Color3.fromRGB(70, 25, 25)
		resultHeader.TextColor3       = Color3.fromRGB(240, 110, 110)
		resultHeader.Text             = "WIPE"
		resultDetail.Text             = string.format("Run lasted %.2fs", seconds)
	end
	resultBanner.Visible = true

	bannerToken += 1
	local myToken = bannerToken
	task.delay(8, function()
		if bannerToken == myToken then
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

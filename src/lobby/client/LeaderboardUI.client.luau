--!strict
-- LeaderboardUI.client.luau (lobby place)
-- Finds the LeaderboardBoard Part (tagged "LeaderboardBoard") built by LobbyRoom,
-- creates a SurfaceGui on it, and populates three columns of stats fetched from
-- the server's GetLeaderboard RemoteFunction.

local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared         = ReplicatedStorage:WaitForChild("Shared")
local GetLeaderboard = Shared:WaitForChild("GetLeaderboard", 30) :: RemoteFunction

-- ── Formatting helpers ───────────────────────────────────────────────────────

local function fmtTime(seconds: number): string
	local m  = math.floor(seconds / 60)
	local s  = math.floor(seconds % 60)
	local ms = math.floor((seconds % 1) * 10)
	return string.format("%d:%02d.%d", m, s, ms)
end

local function fmtNum(n: number): string
	return tostring(math.floor(n))
end

type Entry = { name: string, value: number }

-- ── GUI builder ──────────────────────────────────────────────────────────────

local CANVAS_W = 1400
local CANVAS_H = 380

local BG_COL     = Color3.fromRGB(10, 10, 10)
local HEADER_COL = Color3.fromRGB(180, 40, 30)
local TEXT_COL   = Color3.new(1, 1, 1)
local DIM_COL    = Color3.fromRGB(160, 160, 160)
local GOLD_COL   = Color3.fromRGB(255, 210, 50)

local function makeLabel(parent: Instance, text: string, size: UDim2, pos: UDim2,
	font: Enum.Font, textSize: number, color: Color3, align: Enum.TextXAlignment?): TextLabel
	local l                  = Instance.new("TextLabel")
	l.Size                   = size
	l.Position               = pos
	l.BackgroundTransparency = 1
	l.Text                   = text
	l.Font                   = font
	l.TextSize               = textSize
	l.TextColor3             = color
	l.TextXAlignment         = align or Enum.TextXAlignment.Left
	l.TextTruncate           = Enum.TextTruncate.AtEnd
	l.Parent                 = parent
	return l
end

local function buildColumn(parent: Frame, title: string, xFrac: number, entries: { Entry }, fmt: (number) -> string)
	local COL_W = math.floor(CANVAS_W / 3) - 20
	local xPx   = math.floor(xFrac * CANVAS_W) + 10

	-- Column header
	local headerFrame            = Instance.new("Frame")
	headerFrame.Size             = UDim2.new(0, COL_W, 0, 44)
	headerFrame.Position         = UDim2.new(0, xPx, 0, 56)
	headerFrame.BackgroundColor3 = HEADER_COL
	headerFrame.BorderSizePixel  = 0
	headerFrame.Parent           = parent
	Instance.new("UICorner", headerFrame).CornerRadius = UDim.new(0, 4)

	makeLabel(headerFrame, title,
		UDim2.new(1, -8, 1, 0), UDim2.new(0, 8, 0, 0),
		Enum.Font.GothamBold, 20, TEXT_COL, Enum.TextXAlignment.Center)

	-- Rows
	for i, entry in ipairs(entries) do
		local rowY   = 56 + 44 + (i - 1) * 28 + 6
		local rankCo = i == 1 and GOLD_COL or DIM_COL

		makeLabel(parent, tostring(i) .. ".",
			UDim2.new(0, 28, 0, 24),
			UDim2.new(0, xPx, 0, rowY),
			Enum.Font.GothamBold, 16, rankCo)

		makeLabel(parent, entry.name,
			UDim2.new(0, COL_W - 100, 0, 24),
			UDim2.new(0, xPx + 32, 0, rowY),
			Enum.Font.Gotham, 16, TEXT_COL)

		makeLabel(parent, fmt(entry.value),
			UDim2.new(0, 90, 0, 24),
			UDim2.new(0, xPx + COL_W - 92, 0, rowY),
			Enum.Font.GothamBold, 16, rankCo, Enum.TextXAlignment.Right)
	end
end

local function buildGui(board: BasePart)
	-- Remove any existing gui from a previous build.
	local existing = board:FindFirstChildOfClass("SurfaceGui")
	if existing then existing:Destroy() end

	local gui             = Instance.new("SurfaceGui")
	gui.Name              = "LeaderboardGui"
	gui.Face              = Enum.NormalId.Front
	gui.CanvasSize        = Vector2.new(CANVAS_W, CANVAS_H)
	gui.LightInfluence    = 0   -- unaffected by scene lighting
	gui.Parent            = board

	local bg              = Instance.new("Frame")
	bg.Size               = UDim2.new(1, 0, 1, 0)
	bg.BackgroundColor3   = BG_COL
	bg.BorderSizePixel    = 0
	bg.Parent             = gui

	makeLabel(bg, "LEADERBOARD",
		UDim2.new(1, 0, 0, 48), UDim2.new(0, 0, 0, 4),
		Enum.Font.GothamBold, 32, TEXT_COL, Enum.TextXAlignment.Center)

	-- Divider line under title
	local div             = Instance.new("Frame")
	div.Size              = UDim2.new(0.9, 0, 0, 2)
	div.Position          = UDim2.new(0.05, 0, 0, 52)
	div.BackgroundColor3  = HEADER_COL
	div.BorderSizePixel   = 0
	div.Parent            = bg

	-- Fetch all three categories concurrently.
	local bestTimes:  { Entry } = {}
	local totalRuns:  { Entry } = {}
	local totalKills: { Entry } = {}

	task.spawn(function()
		local ok1, r1 = pcall(function() return GetLeaderboard:InvokeServer("bestTime")   end)
		local ok2, r2 = pcall(function() return GetLeaderboard:InvokeServer("totalRuns")  end)
		local ok3, r3 = pcall(function() return GetLeaderboard:InvokeServer("totalKills") end)

		if ok1 and type(r1) == "table" then bestTimes  = r1 end
		if ok2 and type(r2) == "table" then totalRuns  = r2 end
		if ok3 and type(r3) == "table" then totalKills = r3 end

		buildColumn(bg, "BEST TIME",    0,       bestTimes,  fmtTime)
		buildColumn(bg, "TOTAL RUNS",   1/3,     totalRuns,  fmtNum)
		buildColumn(bg, "TOTAL KILLS",  2/3,     totalKills, fmtNum)
	end)
end

-- ── Attach to leaderboard board ──────────────────────────────────────────────

local function hookBoard(inst: Instance)
	if inst:IsA("BasePart") then
		buildGui(inst)
	end
end

for _, tagged in ipairs(CollectionService:GetTagged("LeaderboardBoard")) do
	hookBoard(tagged)
end
CollectionService:GetInstanceAddedSignal("LeaderboardBoard"):Connect(hookBoard)

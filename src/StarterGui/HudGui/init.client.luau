--!strict
-- HudGui/init.client.luau  (LocalScript — Rojo: .client.luau suffix)
-- Dark fantasy dungeon HUD built entirely in Luau with vanilla Roblox UI APIs.
-- Elements: Compass (top center) | Gold + HP (top left) |
--           Portrait (bottom left) | Weapon + Minimap (bottom right)
-- All positions use AnchorPoint + UDim2 for resolution independence.

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

-- Disable default Roblox UI — we supply our own HP bar and gold display
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- ─────────────────────────────────────────
-- STYLE CONSTANTS
-- ─────────────────────────────────────────
local C_BG_DARK = Color3.fromRGB(18, 14, 10)
local C_BG_PANEL = Color3.fromRGB(28, 22, 16)
local C_GOLD = Color3.fromRGB(218, 170, 60)
local C_TEXT = Color3.fromRGB(220, 185, 75)
local C_BORDER = Color3.fromRGB(110, 85, 25)
local C_HP_HIGH = Color3.fromRGB(70, 190, 70)
local C_HP_MID = Color3.fromRGB(200, 140, 30)
local C_HP_LOW = Color3.fromRGB(200, 50, 50)

-- ─────────────────────────────────────────
-- HELPERS
-- ─────────────────────────────────────────

local function addCorner(parent: GuiObject, px: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, px)
	c.Parent = parent
end

local function addStroke(parent: GuiObject, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function makeFrame(
	parent: Instance,
	name: string,
	anchor: Vector2,
	pos: UDim2,
	size: UDim2,
	color: Color3,
	transparency: number?
): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = anchor
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency or 0
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local function makeLabel(
	parent: GuiObject,
	name: string,
	text: string,
	anchor: Vector2,
	pos: UDim2,
	size: UDim2,
	color: Color3,
	fontSize: number,
	alignment: Enum.TextXAlignment?
): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Text = text
	l.AnchorPoint = anchor
	l.Position = pos
	l.Size = size
	l.BackgroundTransparency = 1
	l.TextColor3 = color
	l.Font = Enum.Font.GothamBold
	l.TextSize = fontSize
	l.TextXAlignment = alignment or Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end

-- ─────────────────────────────────────────
-- SCREEN GUI
-- ─────────────────────────────────────────

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "HudGui"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.IgnoreGuiInset = false
screenGui.Parent = playerGui

-- ─────────────────────────────────────────
-- COMPASS  (top center)
-- ─────────────────────────────────────────

local compassBg =
	makeFrame(screenGui, "Compass", Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 10), UDim2.new(0, 84, 0, 84), C_BG_PANEL)
addCorner(compassBg, 42) -- full circle
addStroke(compassBg, C_BORDER, 2)

-- Inner ring decoration
local innerRing = makeFrame(
	compassBg,
	"InnerRing",
	Vector2.new(0.5, 0.5),
	UDim2.new(0.5, 0, 0.5, 0),
	UDim2.new(0, 60, 0, 60),
	C_BG_DARK
)
addCorner(innerRing, 30)
addStroke(innerRing, C_BORDER, 1)

-- Cardinal direction labels
local cardinals = {
	{ dir = "N", anchor = Vector2.new(0.5, 0), pos = UDim2.new(0.5, 0, 0, 6) },
	{ dir = "S", anchor = Vector2.new(0.5, 1), pos = UDim2.new(0.5, 0, 1, -6) },
	{ dir = "W", anchor = Vector2.new(0, 0.5), pos = UDim2.new(0, 6, 0.5, 0) },
	{ dir = "E", anchor = Vector2.new(1, 0.5), pos = UDim2.new(1, -6, 0.5, 0) },
}
for _, c in ipairs(cardinals) do
	makeLabel(
		compassBg,
		"Dir_" .. c.dir,
		c.dir,
		c.anchor,
		c.pos,
		UDim2.new(0, 14, 0, 14),
		C_TEXT,
		10,
		Enum.TextXAlignment.Center
	)
end

-- Needle container: Roblox rotates a Frame around its own center, not its AnchorPoint.
-- Wrapping the needle in a full-compass-size transparent container means the container
-- center == compass center, so rotating the container pivots the needle correctly.
local needleContainer = makeFrame(compassBg, "NeedleContainer",
	Vector2.new(0.5, 0.5),
	UDim2.new(0.5, 0, 0.5, 0),
	UDim2.new(1, 0, 1, 0),
	Color3.fromRGB(0, 0, 0), 1)

local needle = makeFrame(needleContainer, "Needle",
	Vector2.new(0.5, 1),
	UDim2.new(0.5, 0, 0.5, 0),
	UDim2.new(0, 2, 0, 22),
	Color3.fromRGB(220, 60, 60))
addCorner(needle, 1)

-- Camera direction arrow: a separate container that rotates with the camera.
-- The arrow child sits just outside the compass circle at the top and orbits
-- around the edge as the camera turns, showing where you are looking.
local camArrowContainer = makeFrame(compassBg, "CamArrowContainer",
	Vector2.new(0.5, 0.5),
	UDim2.new(0.5, 0, 0.5, 0),
	UDim2.new(1, 0, 1, 0),
	Color3.fromRGB(0, 0, 0), 1)

local camArrow = Instance.new("Frame")
camArrow.Name             = "CamArrow"
camArrow.AnchorPoint      = Vector2.new(0.5, 1)
camArrow.Position         = UDim2.new(0.5, 0, 0, -4)  -- 4 px above compass edge
camArrow.Size             = UDim2.new(0, 10, 0, 10)
camArrow.BackgroundColor3 = Color3.fromRGB(100, 200, 255)
camArrow.BorderSizePixel  = 0
camArrow.Parent           = camArrowContainer
addCorner(camArrow, 2)

-- Center pin (rendered last so it sits above the needle)
local pin = makeFrame(compassBg, "Pin", Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, 0), UDim2.new(0, 5, 0, 5), C_GOLD)
addCorner(pin, 3)

-- ─────────────────────────────────────────
-- STATS PANEL  (top left: gold + HP bar)
-- ─────────────────────────────────────────

local statsPanel =
	makeFrame(screenGui, "StatsPanel", Vector2.new(0, 0), UDim2.new(0, 10, 0, 10), UDim2.new(0, 168, 0, 74), C_BG_PANEL)
addCorner(statsPanel, 6)
addStroke(statsPanel, C_BORDER, 2)

-- Gold row
local goldRow =
	makeFrame(statsPanel, "GoldRow", Vector2.new(0, 0), UDim2.new(0, 8, 0, 8), UDim2.new(1, -16, 0, 28), C_BG_PANEL, 1)

local coinIcon = Instance.new("ImageLabel")
coinIcon.Name = "CoinIcon"
coinIcon.AnchorPoint = Vector2.new(0, 0.5)
coinIcon.Position = UDim2.new(0, 0, 0.5, 0)
coinIcon.Size = UDim2.new(0, 22, 0, 22)
coinIcon.BackgroundTransparency = 1
coinIcon.Image = "rbxassetid://0"
coinIcon.ImageColor3 = C_GOLD
coinIcon.Parent = goldRow

local goldLabel = makeLabel(
	goldRow,
	"GoldLabel",
	"0",
	Vector2.new(0, 0.5),
	UDim2.new(0, 28, 0.5, 0),
	UDim2.new(1, -28, 1, 0),
	C_GOLD,
	16
)

-- HP bar area
local hpArea =
	makeFrame(statsPanel, "HPArea", Vector2.new(0, 1), UDim2.new(0, 8, 1, -8), UDim2.new(1, -16, 0, 24), C_BG_DARK)
addCorner(hpArea, 4)
addStroke(hpArea, Color3.fromRGB(70, 25, 25), 1)

makeLabel(
	hpArea,
	"HPTag",
	"HP",
	Vector2.new(0, 0.5),
	UDim2.new(0, 4, 0.5, 0),
	UDim2.new(0, 20, 1, 0),
	C_TEXT,
	9,
	Enum.TextXAlignment.Center
)

local hpTrack = makeFrame(
	hpArea,
	"HPTrack",
	Vector2.new(0, 0.5),
	UDim2.new(0, 26, 0.5, 0),
	UDim2.new(1, -30, 0, 10),
	Color3.fromRGB(15, 8, 8)
)
addCorner(hpTrack, 3)

local hpFill = makeFrame(
	hpTrack,
	"HPFill",
	Vector2.new(0, 0.5),
	UDim2.new(0, 0, 0.5, 0),
	UDim2.new(0.75, 0, 1, 0), -- 75 / 100 default
	C_HP_HIGH
)
addCorner(hpFill, 3)

-- ─────────────────────────────────────────
-- CHARACTER PORTRAIT  (bottom left)
-- ─────────────────────────────────────────

local portrait =
	makeFrame(screenGui, "Portrait", Vector2.new(0, 1), UDim2.new(0, 10, 1, -10), UDim2.new(0, 76, 0, 76), C_BG_PANEL)
addCorner(portrait, 6)
addStroke(portrait, C_BORDER, 2)

local portraitImg = Instance.new("ImageLabel")
portraitImg.Name = "PortraitImage"
portraitImg.AnchorPoint = Vector2.new(0.5, 0.5)
portraitImg.Position = UDim2.new(0.5, 0, 0.48, 0)
portraitImg.Size = UDim2.new(0.82, 0, 0.72, 0)
portraitImg.BackgroundTransparency = 1
portraitImg.Image = "rbxassetid://0"
portraitImg.ScaleType = Enum.ScaleType.Fit
portraitImg.Parent = portrait

makeLabel(
	portrait,
	"PortraitName",
	player.Name,
	Vector2.new(0.5, 1),
	UDim2.new(0.5, 0, 1, -2),
	UDim2.new(1, 0, 0, 14),
	C_TEXT,
	9,
	Enum.TextXAlignment.Center
)

-- ─────────────────────────────────────────
-- WEAPON DISPLAY  (bottom right, left of minimap)
-- ─────────────────────────────────────────

local weaponFrame = makeFrame(
	screenGui,
	"WeaponDisplay",
	Vector2.new(1, 1),
	UDim2.new(1, -120, 1, -10),
	UDim2.new(0, 108, 0, 52),
	C_BG_PANEL
)
addCorner(weaponFrame, 6)
addStroke(weaponFrame, C_BORDER, 2)

local weaponIcon = Instance.new("ImageLabel")
weaponIcon.Name = "WeaponIcon"
weaponIcon.AnchorPoint = Vector2.new(0, 0.5)
weaponIcon.Position = UDim2.new(0, 6, 0.5, 0)
weaponIcon.Size = UDim2.new(0, 28, 0, 28)
weaponIcon.BackgroundTransparency = 1
weaponIcon.Image = "rbxassetid://0"
weaponIcon.ImageColor3 = Color3.fromRGB(180, 175, 220)
weaponIcon.Parent = weaponFrame

local weaponNameLabel = makeLabel(
	weaponFrame,
	"WeaponName",
	"Shadow Blade",
	Vector2.new(0, 0.5),
	UDim2.new(0, 40, 0.35, 0),
	UDim2.new(1, -46, 0, 14),
	C_TEXT,
	11
)
weaponNameLabel.TextWrapped = true

makeLabel(
	weaponFrame,
	"WeaponType",
	"Longsword",
	Vector2.new(0, 0.5),
	UDim2.new(0, 40, 0.65, 0),
	UDim2.new(1, -46, 0, 11),
	Color3.fromRGB(150, 130, 80),
	9
)

-- ─────────────────────────────────────────
-- MINIMAP  (bottom right)
-- ─────────────────────────────────────────

local minimap = makeFrame(
	screenGui,
	"Minimap",
	Vector2.new(1, 1),
	UDim2.new(1, -10, 1, -10),
	UDim2.new(0, 100, 0, 100),
	Color3.fromRGB(10, 12, 18)
)
addCorner(minimap, 6)
addStroke(minimap, C_BORDER, 2)

makeLabel(
	minimap,
	"MapTag",
	"MAP",
	Vector2.new(0, 0),
	UDim2.new(0, 5, 0, 3),
	UDim2.new(0, 28, 0, 12),
	C_BORDER,
	7,
	Enum.TextXAlignment.Left
)

-- ── Dungeon layout on minimap ─────────────────────────────────────────────
-- The dungeon is always a fixed 3×3 grid. Room centers in world space:
--   colToX(col) = col * 40       → col 0=0, 1=40, 2=80
--   rowToZ(row) = (row-1) * 40   → row 0=-40, 1=0, 2=40
-- World view mapped onto the minimap: X [-20, 100], Z [-60, 60] (range 120).
local MAP_MIN_X   = -20
local MAP_MIN_Z   = -60
local MAP_RANGE   = 120   -- same on both axes so the grid stays square

local TILE_SIZE   = 30
local CORR_LEN    = 10
local STRIDE      = TILE_SIZE + CORR_LEN   -- 40 studs between room centres

local UV_ROOM     = TILE_SIZE / MAP_RANGE   -- 0.25 — room side in UV space
local UV_CORR_LEN = CORR_LEN  / MAP_RANGE   -- 0.083 — corridor length
local UV_CORR_W   = 6         / MAP_RANGE   -- 0.050 — corridor width

local C_ROOM   = Color3.fromRGB(65,  58, 50)
local C_EXIT   = Color3.fromRGB(95,  78, 22)
local C_CORR   = Color3.fromRGB(48,  43, 36)

local function worldToUV(wx: number, wz: number): (number, number)
	return (wx - MAP_MIN_X) / MAP_RANGE,
	       (wz - MAP_MIN_Z) / MAP_RANGE
end

local function drawTile(u: number, v: number, uw: number, vh: number, color: Color3)
	local f = Instance.new("Frame")
	f.AnchorPoint        = Vector2.new(0.5, 0.5)
	f.Position           = UDim2.new(u, 0, v, 0)
	f.Size               = UDim2.new(uw, 0, vh, 0)
	f.BackgroundColor3   = color
	f.BorderSizePixel    = 0
	f.Parent             = minimap
end

-- 9 rooms
for row = 0, 2 do
	for col = 0, 2 do
		local wx = col * STRIDE
		local wz = (row - 1) * STRIDE
		local u, v = worldToUV(wx, wz)
		drawTile(u, v, UV_ROOM, UV_ROOM, (row == 1 and col == 1) and C_EXIT or C_ROOM)
	end
end

-- 6 horizontal corridors (3 rows × 2 gaps each)
for row = 0, 2 do
	for col = 0, 1 do
		local wx = col * STRIDE + TILE_SIZE / 2 + CORR_LEN / 2
		local wz = (row - 1) * STRIDE
		local u, v = worldToUV(wx, wz)
		drawTile(u, v, UV_CORR_LEN, UV_CORR_W, C_CORR)
	end
end

-- 6 vertical corridors (3 cols × 2 gaps each)
for col = 0, 2 do
	for row = 0, 1 do
		local wx = col * STRIDE
		local wz = (row - 1) * STRIDE + TILE_SIZE / 2 + CORR_LEN / 2
		local u, v = worldToUV(wx, wz)
		drawTile(u, v, UV_CORR_W, UV_CORR_LEN, C_CORR)
	end
end

-- Player dot and direction arrow — created last so they render above the layout
local playerDot = makeFrame(
	minimap,
	"PlayerDot",
	Vector2.new(0.5, 0.5),
	UDim2.new(0.5, 0, 0.5, 0),
	UDim2.new(0, 6, 0, 6),
	Color3.fromRGB(100, 200, 255)
)
addCorner(playerDot, 3)

-- Arrow is a child of the dot so rotating the dot pivots the arrow around the dot center
local dirArrow = makeFrame(
	playerDot,
	"DirArrow",
	Vector2.new(0.5, 1),
	UDim2.new(0.5, 0, 0, 0),  -- bottom edge flush with dot top, extends upward
	UDim2.new(0, 2, 0, 8),
	Color3.fromRGB(255, 100, 100)
)

-- ─────────────────────────────────────────
-- LIVE UPDATES
-- ─────────────────────────────────────────

-- HP bar: color and width react to health percentage
local function updateHP(humanoid: Humanoid)
	local pct = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
	hpFill.Size = UDim2.new(pct, 0, 1, 0)
	if pct > 0.5 then
		hpFill.BackgroundColor3 = C_HP_HIGH
	elseif pct > 0.25 then
		hpFill.BackgroundColor3 = C_HP_MID
	else
		hpFill.BackgroundColor3 = C_HP_LOW
	end
end

local function onCharacterAdded(char: Model)
	local humanoid = char:WaitForChild("Humanoid") :: Humanoid
	updateHP(humanoid)
	humanoid.HealthChanged:Connect(function()
		updateHP(humanoid)
	end)
end

if player.Character then
	task.spawn(onCharacterAdded, player.Character :: Model)
end
player.CharacterAdded:Connect(onCharacterAdded)

-- Gold: watch leaderstats.Gold for changes
local function hookGold(ls: Folder)
	local gold = ls:WaitForChild("Gold", 5)
	if not gold or not gold:IsA("IntValue") then
		return
	end
	goldLabel.Text = tostring(gold.Value)
	gold.Changed:Connect(function(val: number)
		goldLabel.Text = tostring(val)
	end)
end

local ls = player:FindFirstChild("leaderstats")
if ls and ls:IsA("Folder") then
	hookGold(ls :: Folder)
else
	player.ChildAdded:Connect(function(child)
		if child.Name == "leaderstats" and child:IsA("Folder") then
			hookGold(child :: Folder)
		end
	end)
end

-- Compass needle + minimap dot: update every render frame
RunService.RenderStepped:Connect(function()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end

	-- Compass: rotate needle to point toward world north (-Z axis)
	-- yaw = 0 when camera faces -Z (north); needle at rotation 0 = pointing up
	local lookFlat = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
	if lookFlat.Magnitude > 0.001 then
		local yaw = math.atan2(lookFlat.X, -lookFlat.Z)
		needleContainer.Rotation    = math.deg(yaw)
		camArrowContainer.Rotation  = math.deg(yaw)
		playerDot.Rotation          = math.deg(yaw)
	end

	-- Minimap dot: use same world→UV mapping as the layout tiles
	local char = player.Character
	local hrp  = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		local u, v = worldToUV(hrp.Position.X, hrp.Position.Z)
		u = math.clamp(u, 0.04, 0.96)
		v = math.clamp(v, 0.04, 0.96)
		playerDot.Position = UDim2.new(u, 0, v, 0)
	end
end)

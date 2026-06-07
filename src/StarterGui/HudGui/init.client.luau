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
	"Coins: 0",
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

-- Load the player's headshot thumbnail asynchronously
task.spawn(function()
	local ok, url = pcall(function()
		return Players:GetUserThumbnailAsync(
			player.UserId,
			Enum.ThumbnailType.HeadShot,
			Enum.ThumbnailSize.Size100x100
		)
	end)
	if ok and typeof(url) == "string" then
		portraitImg.Image = url
	end
end)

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

-- ── Dungeon layout on minimap (data-driven from Workspace.Dungeon) ──────────
-- Reads each placed room's GridRow / GridCol / RoomType / Doors attributes (set
-- by the ModularDungeon generator) so the map always matches the actual random
-- layout, and rebuilds whenever a new dungeon appears.
minimap.ClipsDescendants = true

local DUN_DEFAULT_GRID = 5
local DUN_DEFAULT_ROOM = 34

-- World→UV mapping, refreshed on each (re)build; the live player dot reads these.
local mapMinX  = -DUN_DEFAULT_ROOM / 2
local mapMinZ  = -DUN_DEFAULT_ROOM / 2
local mapRange = DUN_DEFAULT_GRID * DUN_DEFAULT_ROOM

local C_ROOM     = Color3.fromRGB(72, 64, 54)
local C_ENTRANCE = Color3.fromRGB(70, 165, 95)
local C_BOSS     = Color3.fromRGB(180, 60, 60)
local C_TREASURE = Color3.fromRGB(200, 165, 60)
local C_CONN     = Color3.fromRGB(45, 41, 34)
local C_EXIT     = Color3.fromRGB(70, 130, 235) -- escape hatch marker (blue)

local DIR_BITS = { N = 1, E = 2, S = 4, W = 8 }

local function worldToUV(wx: number, wz: number): (number, number)
	return (wx - mapMinX) / mapRange, (wz - mapMinZ) / mapRange
end

local function colorForType(roomType): Color3
	if roomType == "Entrance" then
		return C_ENTRANCE
	elseif roomType == "Boss" then
		return C_BOSS
	elseif roomType == "Treasure" then
		return C_TREASURE
	end
	return C_ROOM
end

-- Parse a "Doors" attribute string ("N,E") into an N=1/E=2/S=4/W=8 bit mask.
local function parseDoors(text): number
	local mask = 0
	if typeof(text) == "string" then
		for tok in string.gmatch(text, "[^,]+") do
			local bit = DIR_BITS[string.upper((string.gsub(tok, "%s", "")))]
			if bit then
				mask = bit32.bor(mask, bit)
			end
		end
	end
	return mask
end

local layoutTiles: { GuiObject } = {}

local function drawTile(u: number, v: number, uw: number, vh: number, color: Color3, z: number)
	local f = Instance.new("Frame")
	f.AnchorPoint        = Vector2.new(0.5, 0.5)
	f.Position           = UDim2.new(u, 0, v, 0)
	f.Size               = UDim2.new(uw, 0, vh, 0)
	f.BackgroundColor3   = color
	f.BorderSizePixel    = 0
	f.ZIndex             = z
	f.Parent             = minimap
	table.insert(layoutTiles, f)
end

local function buildMinimap(dungeon: Instance?)
	for _, f in layoutTiles do
		f:Destroy()
	end
	table.clear(layoutTiles)
	if not dungeon then
		return
	end

	local grid = dungeon:GetAttribute("GridSize")
	local roomSize = dungeon:GetAttribute("RoomSize")
	grid = (typeof(grid) == "number") and grid or DUN_DEFAULT_GRID
	roomSize = (typeof(roomSize) == "number") and roomSize or DUN_DEFAULT_ROOM

	mapRange = grid * roomSize
	mapMinX = -roomSize / 2
	mapMinZ = -roomSize / 2

	local uvRoom    = (roomSize * 0.8) / mapRange
	local uvConnLen = (roomSize * 0.28) / mapRange
	local uvConnW   = (roomSize * 0.16) / mapRange

	for _, model in dungeon:GetChildren() do
		if model:IsA("Model") then
			local row = model:GetAttribute("GridRow")
			local col = model:GetAttribute("GridCol")
			if typeof(row) == "number" and typeof(col) == "number" then
				-- Multi-cell rooms (the 2×2 boss lair) draw as one bigger tile.
				local spanR = model:GetAttribute("RoomSpanRows")
				local spanC = model:GetAttribute("RoomSpanCols")
				spanR = (typeof(spanR) == "number") and spanR or 1
				spanC = (typeof(spanC) == "number") and spanC or 1
				local wx = (col - 1 + (spanC - 1) / 2) * roomSize
				local wz = (row - 1 + (spanR - 1) / 2) * roomSize
				-- Door connectors, drawn once per shared edge (only E and S) for
				-- single-cell rooms; the big boss tile abuts its neighbours directly.
				if spanR == 1 and spanC == 1 then
					local mask = parseDoors(model:GetAttribute("Doors"))
					if bit32.band(mask, DIR_BITS.E) ~= 0 then
						local cu, cv = worldToUV(wx + roomSize / 2, wz)
						drawTile(cu, cv, uvConnLen, uvConnW, C_CONN, 2)
					end
					if bit32.band(mask, DIR_BITS.S) ~= 0 then
						local cu, cv = worldToUV(wx, wz + roomSize / 2)
						drawTile(cu, cv, uvConnW, uvConnLen, C_CONN, 2)
					end
				end
				local u, v = worldToUV(wx, wz)
				drawTile(u, v, uvRoom * spanC, uvRoom * spanR, colorForType(model:GetAttribute("RoomType")), 3)
				-- Blue square marks the room holding the escape hatch.
				if model:GetAttribute("HasExit") then
					drawTile(u, v, uvRoom * 0.45, uvRoom * 0.45, C_EXIT, 5)
				end
			end
		end
	end

	local mapTag = minimap:FindFirstChild("MapTag")
	if mapTag and mapTag:IsA("GuiObject") then
		mapTag.ZIndex = 20
	end
end

-- Build now if a dungeon already exists, and rebuild when one (re)appears or
-- streams its rooms in. A one-frame debounce avoids rebuilding 25× on join.
local rebuildScheduled = false
local function scheduleRebuild(dungeon: Instance)
	if rebuildScheduled then
		return
	end
	rebuildScheduled = true
	task.defer(function()
		rebuildScheduled = false
		buildMinimap(dungeon)
	end)
end

local function watchDungeon(dungeon: Instance)
	buildMinimap(dungeon)
	dungeon.ChildAdded:Connect(function()
		scheduleRebuild(dungeon)
	end)
	dungeon.ChildRemoved:Connect(function()
		scheduleRebuild(dungeon)
	end)
end

do
	local existing = workspace:FindFirstChild("Dungeon")
	if existing then
		watchDungeon(existing)
	end
	workspace.ChildAdded:Connect(function(child)
		if child.Name == "Dungeon" then
			watchDungeon(child)
		end
	end)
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

-- Keep the player marker above the layout tiles.
playerDot.ZIndex = 20
dirArrow.ZIndex = 21

-- ─────────────────────────────────────────
-- BATTLE-ROYALE ZONE OVERLAY  (projected onto the minimap)
-- ─────────────────────────────────────────
-- Server (ZoneController) broadcasts the phase-based kill zone on the "ZoneUpdated"
-- remote. We project it onto the existing minimap reusing worldToUV + the live
-- mapRange, so it tracks dungeon rebuilds. Darkness fill = 4 black rectangles around
-- the safe circle's bounding box (always covers corners, asset-free) + an optional
-- inscribed-circle mask image that rounds the bbox corners into a true circle. The
-- player dot (ZIndex 20) already renders above all of this.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ZoneShared = ReplicatedStorage:WaitForChild("Shared")
local ZoneConfig = require(ZoneShared:WaitForChild("Config")).ZONE
local ZONE_MASK_IMAGE = ZoneConfig.MINIMAP_MASK_IMAGE
local ZONE_DARK_T = ZoneConfig.MINIMAP_DARK_TRANSPARENCY
local C_ZONE_SAFE = Color3.fromRGB(200, 200, 200)
local C_ZONE_NEXT = Color3.fromRGB(255, 255, 255)
local BLACK = Color3.fromRGB(0, 0, 0)

-- A black, semi-transparent darkness rectangle (positioned/sized per frame).
local function makeDarkRect(name: string): Frame
	local f = makeFrame(minimap, name, Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(0, 0), BLACK, ZONE_DARK_T)
	f.ZIndex = 8
	f.Visible = false
	return f
end

local darkTop = makeDarkRect("ZoneDarkTop")
local darkBottom = makeDarkRect("ZoneDarkBottom")
local darkLeft = makeDarkRect("ZoneDarkLeft")
local darkRight = makeDarkRect("ZoneDarkRight")

-- Optional circular cutout: darkens the four corners of the circle's bounding box so
-- the hole reads as a circle. Skipped entirely when no asset is configured (no error).
local zoneMask = Instance.new("ImageLabel")
zoneMask.Name = "ZoneDarkMask"
zoneMask.BackgroundTransparency = 1
zoneMask.AnchorPoint = Vector2.new(0.5, 0.5)
zoneMask.ZIndex = 8
zoneMask.Image = ZONE_MASK_IMAGE
zoneMask.ImageColor3 = BLACK
zoneMask.ImageTransparency = ZONE_DARK_T
zoneMask.Visible = false
zoneMask.Parent = minimap

-- A no-fill circular ring (UICorner 0.5 → circle on the square minimap).
local function makeRing(name: string, z: number, color: Color3, thickness: number): Frame
	local f = makeFrame(minimap, name, Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0, 0), BLACK, 1)
	f.ZIndex = z
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = f
	addStroke(f, color, thickness)
	f.Visible = false
	return f
end

local safeRing = makeRing("ZoneSafeRing", 9, C_ZONE_SAFE, 2)   -- current safe-zone edge
local nextRing = makeRing("ZoneNextRing", 10, C_ZONE_NEXT, 1)  -- next-zone preview (pause only)

-- Timer + status text, parented to the ScreenGui (NOT the minimap, which clips),
-- stacked just above the bottom-right minimap.
local zoneTimer = makeLabel(
	screenGui, "ZoneTimer", "",
	Vector2.new(1, 1), UDim2.new(1, -10, 1, -114), UDim2.new(0, 100, 0, 22),
	Color3.fromRGB(235, 235, 235), 18, Enum.TextXAlignment.Center
)
zoneTimer.TextStrokeTransparency = 0.4
zoneTimer.ZIndex = 50
zoneTimer.Visible = false

local zoneStatus = makeLabel(
	screenGui, "ZoneStatus", "",
	Vector2.new(1, 1), UDim2.new(1, -10, 1, -138), UDim2.new(0, 150, 0, 16),
	Color3.fromRGB(235, 235, 235), 11, Enum.TextXAlignment.Center
)
zoneStatus.TextStrokeTransparency = 0.4
zoneStatus.ZIndex = 50
zoneStatus.Visible = false

-- Format seconds as m:ss.
local function fmtZoneTime(t: number?): string
	local secs = math.max(0, math.floor((t or 0) + 0.5))
	return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
end

local zoneState: { [string]: any }? = nil

local function hideZone()
	darkTop.Visible = false
	darkBottom.Visible = false
	darkLeft.Visible = false
	darkRight.Visible = false
	zoneMask.Visible = false
	safeRing.Visible = false
	nextRing.Visible = false
	zoneTimer.Visible = false
	zoneStatus.Visible = false
end

-- Project the latest zone state onto the minimap. Reads the live mapRange so it stays
-- aligned after a dungeon rebuild. Called on every ZoneUpdated tick (10 Hz).
local function renderZone()
	local s = zoneState
	if not s or s.phaseType == "cleared" or not s.currentCenter or s.currentRadius == math.huge then
		hideZone()
		return
	end

	local c = s.currentCenter
	local u, v = worldToUV(c.X, c.Z)
	local r = s.currentRadius / mapRange
	local left = math.clamp(u - r, 0, 1)
	local right = math.clamp(u + r, 0, 1)
	local top = math.clamp(v - r, 0, 1)
	local bottom = math.clamp(v + r, 0, 1)

	-- 4 rectangles filling everything outside the circle's bounding box.
	darkTop.Position = UDim2.fromScale(0, 0)
	darkTop.Size = UDim2.fromScale(1, top)
	darkBottom.Position = UDim2.fromScale(0, bottom)
	darkBottom.Size = UDim2.fromScale(1, 1 - bottom)
	darkLeft.Position = UDim2.fromScale(0, top)
	darkLeft.Size = UDim2.fromScale(left, bottom - top)
	darkRight.Position = UDim2.fromScale(right, top)
	darkRight.Size = UDim2.fromScale(1 - right, bottom - top)
	darkTop.Visible, darkBottom.Visible, darkLeft.Visible, darkRight.Visible = true, true, true, true

	-- Inscribed-circle mask over the bounding box (if an asset is configured).
	if ZONE_MASK_IMAGE ~= "" then
		zoneMask.Position = UDim2.fromScale(u, v)
		zoneMask.Size = UDim2.fromScale(2 * r, 2 * r)
		zoneMask.Visible = true
	end

	-- Safe-zone edge ring.
	safeRing.Position = UDim2.fromScale(u, v)
	safeRing.Size = UDim2.fromScale(2 * r, 2 * r)
	safeRing.Visible = true

	-- Next-zone preview ring — only during PAUSE, when a target exists.
	if s.phaseType == "pause" and s.nextCenter and s.nextRadius then
		local nu, nv = worldToUV(s.nextCenter.X, s.nextCenter.Z)
		local nr = s.nextRadius / mapRange
		nextRing.Position = UDim2.fromScale(nu, nv)
		nextRing.Size = UDim2.fromScale(2 * nr, 2 * nr)
		nextRing.Visible = true
	else
		nextRing.Visible = false
	end

	-- Status + countdown.
	local statusText = ""
	if s.phaseType == "pause" then
		statusText = "DARKNESS CLOSING IN"
	elseif s.phaseType == "shrink" then
		statusText = "DARKNESS MOVING"
	elseif s.phaseType == "final" then
		statusText = "FINAL ZONE"
	end
	zoneStatus.Text = statusText
	zoneStatus.Visible = statusText ~= ""

	if s.phaseType == "final" then
		zoneTimer.Visible = false
	else
		zoneTimer.Text = fmtZoneTime(s.timeRemaining)
		zoneTimer.Visible = true
	end
end

do
	local zoneRemote = ZoneShared:WaitForChild("ZoneUpdated", 30)
	if zoneRemote and zoneRemote:IsA("RemoteEvent") then
		(zoneRemote :: RemoteEvent).OnClientEvent:Connect(function(state)
			zoneState = state
			renderZone()
		end)
	end
end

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
	goldLabel.Text = "Coins: " .. tostring(gold.Value)
	gold.Changed:Connect(function(val: number)
		goldLabel.Text = "Coins: " .. tostring(val)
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
		needleContainer.Rotation = math.deg(yaw)
		playerDot.Rotation       = math.deg(yaw)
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

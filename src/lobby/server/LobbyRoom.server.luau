--!strict
-- LobbyRoom.server.luau
-- Procedurally constructs the hub room: floor, walls, ceiling, SpawnLocation,
-- a leaderboard board on the north wall, and a lobby-kiosk with a ProximityPrompt.
-- CollectionService tags allow other scripts to find the board and kiosk by tag.

local CollectionService = game:GetService("CollectionService")
local Workspace         = game:GetService("Workspace")

local FLOOR_SIZE      = 80
local WALL_H          = 18
local WALL_T          = 2
local HALF            = FLOOR_SIZE / 2

local COL_STONE  = BrickColor.new("Medium stone grey")
local COL_DARK   = BrickColor.new("Dark stone grey")
local COL_BLACK  = BrickColor.new("Black")
local COL_RED    = BrickColor.new("Bright red")
local MAT_SLATE  = Enum.Material.Slate
local MAT_SMOOTH = Enum.Material.SmoothPlastic

local room = Instance.new("Model")
room.Name  = "LobbyRoom"
room.Parent = Workspace

local function part(name: string, size: Vector3, cf: CFrame, col: BrickColor, mat: Enum.Material): Part
	local p         = Instance.new("Part")
	p.Name          = name
	p.Size          = size
	p.CFrame        = cf
	p.Anchored      = true
	p.BrickColor    = col
	p.Material      = mat
	p.Parent        = room
	return p
end

-- ── Structure ────────────────────────────────────────────────────────────────

-- Floor sits with its top face at Y = 0.
part("Floor",
	Vector3.new(FLOOR_SIZE, 1, FLOOR_SIZE),
	CFrame.new(0, -0.5, 0),
	COL_STONE, MAT_SLATE)

part("Ceiling",
	Vector3.new(FLOOR_SIZE, 1, FLOOR_SIZE),
	CFrame.new(0, WALL_H + 0.5, 0),
	COL_DARK, MAT_SMOOTH)

-- Walls span Y 0 → WALL_H.
part("WallNorth",
	Vector3.new(FLOOR_SIZE + WALL_T * 2, WALL_H, WALL_T),
	CFrame.new(0, WALL_H / 2, -HALF),
	COL_STONE, MAT_SMOOTH)
part("WallSouth",
	Vector3.new(FLOOR_SIZE + WALL_T * 2, WALL_H, WALL_T),
	CFrame.new(0, WALL_H / 2, HALF),
	COL_STONE, MAT_SMOOTH)
part("WallEast",
	Vector3.new(WALL_T, WALL_H, FLOOR_SIZE),
	CFrame.new(HALF, WALL_H / 2, 0),
	COL_STONE, MAT_SMOOTH)
part("WallWest",
	Vector3.new(WALL_T, WALL_H, FLOOR_SIZE),
	CFrame.new(-HALF, WALL_H / 2, 0),
	COL_STONE, MAT_SMOOTH)

-- ── Spawn ────────────────────────────────────────────────────────────────────

local spawn       = Instance.new("SpawnLocation")
spawn.Name        = "LobbySpawn"
spawn.Size        = Vector3.new(8, 1, 8)
spawn.CFrame      = CFrame.new(0, 0.5, 20)
spawn.Anchored    = true
spawn.BrickColor  = COL_DARK
spawn.Material    = MAT_SMOOTH
spawn.Neutral     = true
spawn.TeamColor   = BrickColor.new("White")
spawn.Duration    = 0
spawn.Parent      = room

-- ── Leaderboard board (north wall interior) ──────────────────────────────────

local board = part("LeaderboardBoard",
	Vector3.new(54, 14, 0.5),
	CFrame.new(0, 8, -(HALF - 1.25)),
	COL_BLACK, MAT_SMOOTH)
CollectionService:AddTag(board, "LeaderboardBoard")

-- Frame around board
part("BoardFrameTop",    Vector3.new(58, 1, 1), CFrame.new(0, 15.5, -(HALF - 1.25)), COL_DARK, MAT_SMOOTH)
part("BoardFrameBottom", Vector3.new(58, 1, 1), CFrame.new(0,  0.5, -(HALF - 1.25)), COL_DARK, MAT_SMOOTH)
part("BoardFrameLeft",   Vector3.new(1, 16, 1), CFrame.new(-28, 8,  -(HALF - 1.25)), COL_DARK, MAT_SMOOTH)
part("BoardFrameRight",  Vector3.new(1, 16, 1), CFrame.new( 28, 8,  -(HALF - 1.25)), COL_DARK, MAT_SMOOTH)

-- ── Lobby kiosk (centre of room, facing south) ───────────────────────────────

local kiosk = part("LobbyKiosk",
	Vector3.new(8, 5, 3),
	CFrame.new(0, 2.5, -5),
	COL_DARK, MAT_SMOOTH)
CollectionService:AddTag(kiosk, "LobbyKiosk")

-- Sign banner above kiosk
local sign = part("KioskSign",
	Vector3.new(8, 2, 0.4),
	CFrame.new(0, 6.5, -5),
	COL_RED, MAT_SMOOTH)

local signGui       = Instance.new("SurfaceGui")
signGui.Face        = Enum.NormalId.Front
signGui.CanvasSize  = Vector2.new(400, 100)
signGui.Parent      = sign

local signLabel        = Instance.new("TextLabel")
signLabel.Size         = UDim2.new(1, 0, 1, 0)
signLabel.Text         = "DUNGEON PORTAL"
signLabel.Font         = Enum.Font.GothamBold
signLabel.TextScaled   = true
signLabel.TextColor3   = Color3.new(1, 1, 1)
signLabel.BackgroundTransparency = 1
signLabel.Parent       = signGui

local prompt                    = Instance.new("ProximityPrompt")
prompt.ActionText               = "Open Lobbies"
prompt.ObjectText               = ""
prompt.KeyboardKeyCode          = Enum.KeyCode.E
prompt.HoldDuration             = 0
prompt.MaxActivationDistance    = 12
prompt.Parent                   = kiosk

-- ── Wall torches ─────────────────────────────────────────────────────────────

local torchSpots = {
	Vector3.new(-HALF + 2.5, 7, -HALF / 2),
	Vector3.new(-HALF + 2.5, 7,  HALF / 2),
	Vector3.new( HALF - 2.5, 7, -HALF / 2),
	Vector3.new( HALF - 2.5, 7,  HALF / 2),
	Vector3.new(-HALF / 2,   7, -HALF + 2.5),
	Vector3.new( HALF / 2,   7, -HALF + 2.5),
}

for i, pos in ipairs(torchSpots) do
	local base     = part("Torch" .. i, Vector3.new(0.6, 2, 0.6), CFrame.new(pos), BrickColor.new("Reddish brown"), MAT_SMOOTH)
	local flame    = part("Flame" .. i, Vector3.new(0.4, 0.4, 0.4), CFrame.new(pos + Vector3.new(0, 1.4, 0)), BrickColor.new("Bright orange"), MAT_SMOOTH)
	local light    = Instance.new("PointLight")
	light.Brightness = 4
	light.Color      = Color3.fromRGB(255, 150, 50)
	light.Range      = 22
	light.Parent     = flame

	local fire    = Instance.new("Fire")
	fire.Size     = 2
	fire.Heat     = 6
	fire.Color    = Color3.fromRGB(255, 120, 20)
	fire.SecondaryColor = Color3.fromRGB(255, 60, 0)
	fire.Parent   = flame
end

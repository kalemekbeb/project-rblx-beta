--!strict
-- DungeonGenerator.luau (ModuleScript)
-- Builds a linear procedural dungeon: entrance → N middle rooms → exit, joined
-- by straight east-west corridors. Geometry parented under Workspace.Dungeon.
-- Public surface:
--   generate()           → DungeonGenResult { spawnCFrame, exitPart }
--   destroy()            → tear down the Dungeon folder
--   setDungeonLighting() → apply dark/foggy atmosphere for a run
--   resetLighting()      → restore Roblox + project defaults for the lobby
--
-- No Touched logic lives here — GameManager owns win detection via the
-- "ExitTile" CollectionService tag this module attaches to the exit floor.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Types = require(Shared:WaitForChild("Types"))

type DungeonGenResult = Types.DungeonGenResult

local DUNGEON_FOLDER_NAME = "Dungeon"
local SPAWN_TILE_TAG = "SpawnTile"
local EXIT_TILE_TAG = "ExitTile"

local FLOOR_THICKNESS = 1
local WALL_HEIGHT = 16
local WALL_THICKNESS = 1
local CORRIDOR_LENGTH = 10
local TORCH_CORRIDOR_SPACING = 15

local NOOK_WIDTH_MIN = 3
local NOOK_WIDTH_MAX = 5
local NOOK_DEPTH_MIN = 3
local NOOK_DEPTH_MAX = 5
local NOOK_CHANCE    = 0.65  -- probability each N/S wall gets a nook

local DUNGEON_BRICK_COLOR = BrickColor.new("Dark grey")
local TORCH_BRICK_COLOR = BrickColor.new("Reddish brown")
local TORCH_LIGHT_COLOR = Color3.fromRGB(255, 140, 30)

local DUNGEON_AMBIENT = Color3.fromRGB(15, 15, 15)
local DUNGEON_BRIGHTNESS = 0.1
local DUNGEON_FOG_END = 60
local DUNGEON_FOG_COLOR = Color3.fromRGB(10, 10, 10)

-- Project defaults restored by resetLighting(). Hardcoded to default.project.json values
-- for Ambient/Brightness; Roblox engine defaults for Fog (no fog effectively).
local DEFAULT_AMBIENT = Color3.fromRGB(0, 0, 0)
local DEFAULT_BRIGHTNESS = 2
local DEFAULT_FOG_START = 0
local DEFAULT_FOG_END = 100000
local DEFAULT_FOG_COLOR = Color3.fromRGB(192, 192, 192)

local DungeonGenerator = {}

--==========================================================
-- Geometry helpers
--==========================================================

-- Apply the standard dungeon material/colour/anchor settings.
-- params: part
local function setStoneSurface(part: BasePart)
	part.Anchored = true
	part.CanCollide = true
	part.Material = Enum.Material.SmoothPlastic
	part.BrickColor = DUNGEON_BRICK_COLOR
end

-- Build a flat axis-aligned rectangular floor part. Top surface sits at Y=0.
-- params: parent, centerX, sizeX, sizeZ
-- returns: the new floor BasePart
local function buildFloor(parent: Instance, centerX: number, sizeX: number, sizeZ: number): BasePart
	local part = Instance.new("Part")
	part.Size = Vector3.new(sizeX, FLOOR_THICKNESS, sizeZ)
	part.CFrame = CFrame.new(centerX, -FLOOR_THICKNESS / 2, 0)
	setStoneSurface(part)
	part.Parent = parent
	return part
end

-- Build a flat ceiling part whose bottom face aligns with the top of the walls.
-- params: parent, centerX, centerZ, sizeX, sizeZ
local function buildCeiling(parent: Instance, centerX: number, centerZ: number, sizeX: number, sizeZ: number)
	local part = Instance.new("Part")
	part.Size = Vector3.new(sizeX, FLOOR_THICKNESS, sizeZ)
	part.CFrame = CFrame.new(centerX, FLOOR_THICKNESS + WALL_HEIGHT, centerZ)
	setStoneSurface(part)
	part.Parent = parent
end

-- Build one span of a segmented wall between world-X positions x1 and x2.
-- No-ops on zero-length segments so callers don't need to guard.
-- params: parent, x1, x2, wallCenterZ, wallY
local function buildWallSegment(parent: Instance, x1: number, x2: number, wallCenterZ: number, wallY: number)
	local len = x2 - x1
	if len < 0.1 then
		return
	end
	local part = Instance.new("Part")
	part.Size  = Vector3.new(len, WALL_HEIGHT, WALL_THICKNESS)
	part.CFrame = CFrame.new((x1 + x2) / 2, wallY, wallCenterZ)
	setStoneSurface(part)
	part.Parent = parent
end

-- Carve a recessed alcove into a N or S wall.
-- wallInnerZ: Z of the wall's room-facing surface (+half for north, -half for south).
-- nookDir:    +1 for north (alcove deepens in +Z), -1 for south.
-- Returns gapLeft, gapRight — the X gap that must be left open in the parent wall.
-- params: parent, centerX, wallInnerZ, nookDir, wallY
-- returns: gapLeft, gapRight
local function buildNook(
	parent: Instance,
	centerX: number,
	wallInnerZ: number,
	nookDir: number,
	wallY: number
): (number, number)
	local tileSize = Config.DUNGEON.TILE_SIZE
	local nookWidth = math.random(NOOK_WIDTH_MIN, NOOK_WIDTH_MAX)
	local nookDepth = math.random(NOOK_DEPTH_MIN, NOOK_DEPTH_MAX)

	-- Random X within the wall; keep at least 1 stud of solid wall on each side.
	local spread = math.max(0, math.floor(tileSize / 2 - nookWidth / 2 - 1))
	local nookCenterX = centerX + (spread > 0 and math.random(-spread, spread) or 0)

	-- Z extents of the alcove space.
	local wallOuterZ = wallInnerZ + nookDir * WALL_THICKNESS
	local nookEndZ   = wallOuterZ + nookDir * nookDepth
	local nookMidZ   = (wallInnerZ + nookEndZ) / 2
	local sideLen    = WALL_THICKNESS + nookDepth

	-- Floor at room level.
	local nookFloor = Instance.new("Part")
	nookFloor.Size   = Vector3.new(nookWidth, FLOOR_THICKNESS, sideLen)
	nookFloor.CFrame = CFrame.new(nookCenterX, -FLOOR_THICKNESS / 2, nookMidZ)
	setStoneSurface(nookFloor)
	nookFloor.Parent = parent

	-- Back wall (deepest face of alcove).
	local backWallCenterZ = nookEndZ + nookDir * WALL_THICKNESS / 2
	local backPart = Instance.new("Part")
	backPart.Size   = Vector3.new(nookWidth + WALL_THICKNESS * 2, WALL_HEIGHT, WALL_THICKNESS)
	backPart.CFrame = CFrame.new(nookCenterX, wallY, backWallCenterZ)
	setStoneSurface(backPart)
	backPart.Parent = parent

	-- Left and right side walls.
	local leftX  = nookCenterX - nookWidth / 2 - WALL_THICKNESS / 2
	local rightX = nookCenterX + nookWidth / 2 + WALL_THICKNESS / 2
	local leftPart = Instance.new("Part")
	leftPart.Size   = Vector3.new(WALL_THICKNESS, WALL_HEIGHT, sideLen)
	leftPart.CFrame = CFrame.new(leftX, wallY, nookMidZ)
	setStoneSurface(leftPart)
	leftPart.Parent = parent
	local rightPart = Instance.new("Part")
	rightPart.Size   = Vector3.new(WALL_THICKNESS, WALL_HEIGHT, sideLen)
	rightPart.CFrame = CFrame.new(rightX, wallY, nookMidZ)
	setStoneSurface(rightPart)
	rightPart.Parent = parent

	-- Ceiling (same height as main room; small Z overlap with room ceiling is fine).
	buildCeiling(parent, nookCenterX, nookMidZ, nookWidth + WALL_THICKNESS * 2, sideLen)

	return nookCenterX - nookWidth / 2, nookCenterX + nookWidth / 2
end

-- Build an axis-aligned wall part centred at `position` with the given size.
-- params: parent, position, size
-- returns: the new wall BasePart
local function buildWall(parent: Instance, position: Vector3, size: Vector3): BasePart
	local part = Instance.new("Part")
	part.Size = size
	part.CFrame = CFrame.new(position)
	setStoneSurface(part)
	part.Parent = parent
	return part
end

-- Build a single torch (vertical cylinder handle + PointLight) at `position` and
-- start its per-torch flicker task. The flicker self-cleans when the handle's
-- parent goes nil (i.e. when the Dungeon folder is destroyed).
-- params: parent, position
local function placeTorch(parent: Instance, position: Vector3)
	local handle = Instance.new("Part")
	handle.Shape = Enum.PartType.Cylinder
	-- Cylinder length runs along local X. Rotate 90° around Z so it stands vertical.
	handle.Size = Vector3.new(1, 0.6, 0.6)
	handle.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	handle.Material = Enum.Material.SmoothPlastic
	handle.BrickColor = TORCH_BRICK_COLOR
	handle.Anchored = true
	handle.CanCollide = false
	handle.Parent = parent

	local light = Instance.new("PointLight")
	light.Range = 16
	light.Brightness = 0.75
	light.Color = TORCH_LIGHT_COLOR
	light.Parent = handle

	-- Per-torch flicker loop. Exits when the handle is destroyed.
	task.spawn(function()
		while handle.Parent do
			light.Brightness = 0.60 + math.random() * 0.30
			task.wait(0.05 + math.random() * 0.05)
		end
	end)
end

-- Build one wall along the east or west edge of a room. If `hasOpening` is true,
-- the wall is split into two segments leaving a corridor-width gap centred on Z=0.
-- params: parent, wallX, hasOpening, tileSize, corridorWidth, wallY
local function buildSideWall(
	parent: Instance,
	wallX: number,
	hasOpening: boolean,
	tileSize: number,
	corridorWidth: number,
	wallY: number
)
	if hasOpening then
		local segLen = (tileSize - corridorWidth) / 2
		local segOffset = (corridorWidth / 2) + (segLen / 2)
		buildWall(parent, Vector3.new(wallX, wallY, -segOffset), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, segLen))
		buildWall(parent, Vector3.new(wallX, wallY, segOffset), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, segLen))
	else
		buildWall(parent, Vector3.new(wallX, wallY, 0), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, tileSize))
	end
end

-- Build a complete dungeon room: floor, four walls (with corridor openings on
-- east/west as flagged), and one torch per wall segment.
-- params: parent, centerX, hasWest, hasEast
-- returns: the room's floor BasePart so the caller can tag it
local function buildRoom(parent: Instance, centerX: number, hasWest: boolean, hasEast: boolean): BasePart
	local tileSize = Config.DUNGEON.TILE_SIZE
	local corridorWidth = Config.DUNGEON.CORRIDOR_WIDTH
	local half = tileSize / 2
	local wallY = FLOOR_THICKNESS / 2 + WALL_HEIGHT / 2

	local floor = buildFloor(parent, centerX, tileSize, tileSize)

	-- North + South walls extend by WALL_THICKNESS on each side to seal the
	-- corners against the east/west walls.
	local nsLen    = tileSize + (WALL_THICKNESS * 2)
	local wallLeft  = centerX - nsLen / 2
	local wallRight = centerX + nsLen / 2

	-- North wall (Z = +half): random chance of a nook.
	if math.random() < NOOK_CHANCE then
		local gapL, gapR = buildNook(parent, centerX, half, 1, wallY)
		buildWallSegment(parent, wallLeft, gapL, half + WALL_THICKNESS / 2, wallY)
		buildWallSegment(parent, gapR, wallRight, half + WALL_THICKNESS / 2, wallY)
	else
		buildWall(parent, Vector3.new(centerX, wallY, half + WALL_THICKNESS / 2), Vector3.new(nsLen, WALL_HEIGHT, WALL_THICKNESS))
	end

	-- South wall (Z = -half): independent nook roll.
	if math.random() < NOOK_CHANCE then
		local gapL, gapR = buildNook(parent, centerX, -half, -1, wallY)
		buildWallSegment(parent, wallLeft, gapL, -half - WALL_THICKNESS / 2, wallY)
		buildWallSegment(parent, gapR, wallRight, -half - WALL_THICKNESS / 2, wallY)
	else
		buildWall(parent, Vector3.new(centerX, wallY, -half - WALL_THICKNESS / 2), Vector3.new(nsLen, WALL_HEIGHT, WALL_THICKNESS))
	end

	-- East / west walls (split if a corridor connects there).
	buildSideWall(parent, centerX + half + WALL_THICKNESS / 2, hasEast, tileSize, corridorWidth, wallY)
	buildSideWall(parent, centerX - half - WALL_THICKNESS / 2, hasWest, tileSize, corridorWidth, wallY)

	-- One torch per room, wall-mounted on the south wall at mid-height.
	placeTorch(parent, Vector3.new(centerX, 6, -half + 1))

	buildCeiling(parent, centerX, 0, nsLen, nsLen)

	return floor
end

-- Build a corridor between two adjacent rooms: floor + two side walls + torches
-- spaced along its length.
-- params: parent, startX, endX
local function buildCorridor(parent: Instance, startX: number, endX: number)
	local corridorWidth = Config.DUNGEON.CORRIDOR_WIDTH
	local length = endX - startX
	if length <= 0 then
		return
	end
	local centerX = (startX + endX) / 2
	local halfWidth = corridorWidth / 2
	local wallY = FLOOR_THICKNESS / 2 + WALL_HEIGHT / 2

	local floor = Instance.new("Part")
	floor.Size = Vector3.new(length, FLOOR_THICKNESS, corridorWidth)
	floor.CFrame = CFrame.new(centerX, -FLOOR_THICKNESS / 2, 0)
	setStoneSurface(floor)
	floor.Parent = parent

	buildWall(parent, Vector3.new(centerX, wallY, halfWidth + WALL_THICKNESS / 2), Vector3.new(length, WALL_HEIGHT, WALL_THICKNESS))
	buildWall(parent, Vector3.new(centerX, wallY, -halfWidth - WALL_THICKNESS / 2), Vector3.new(length, WALL_HEIGHT, WALL_THICKNESS))

	-- One torch per ~TORCH_CORRIDOR_SPACING studs of corridor, alternating walls
	-- so consecutive corridors don't all light the same side.
	local count = math.max(1, math.floor(length / TORCH_CORRIDOR_SPACING))
	local spacing = length / (count + 1)
	for i = 1, count do
		local x = startX + i * spacing
		local z = (i % 2 == 1) and halfWidth or -halfWidth
		placeTorch(parent, Vector3.new(x, 2, z))
	end

	buildCeiling(parent, centerX, 0, length, corridorWidth + WALL_THICKNESS * 2)
end

--==========================================================
-- Lighting
--==========================================================

-- Apply dark, foggy dungeon atmosphere. Called by GameManager at run start.
function DungeonGenerator.setDungeonLighting()
	Lighting.Ambient = DUNGEON_AMBIENT
	Lighting.Brightness = DUNGEON_BRIGHTNESS
	Lighting.FogStart = 0
	Lighting.FogEnd = DUNGEON_FOG_END
	Lighting.FogColor = DUNGEON_FOG_COLOR
end

-- Restore default lobby lighting. Called by GameManager during CLEANUP so the
-- lobby isn't left in dungeon-dark between runs.
function DungeonGenerator.resetLighting()
	Lighting.Ambient = DEFAULT_AMBIENT
	Lighting.Brightness = DEFAULT_BRIGHTNESS
	Lighting.FogStart = DEFAULT_FOG_START
	Lighting.FogEnd = DEFAULT_FOG_END
	Lighting.FogColor = DEFAULT_FOG_COLOR
end

--==========================================================
-- Public lifecycle
--==========================================================

-- Destroy the existing Dungeon folder and everything inside it. The torch
-- flicker tasks notice handle.Parent == nil on their next iteration and exit.
-- Lighting is intentionally NOT reset here — GameManager calls resetLighting()
-- separately so generate() can call destroy() without flashing the lobby.
function DungeonGenerator.destroy()
	local existing = Workspace:FindFirstChild(DUNGEON_FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
end

-- Generate a fresh dungeon. Tears down any previous one first.
-- returns: DungeonGenResult — the player spawn CFrame and the exit BasePart
function DungeonGenerator.generate(): DungeonGenResult
	DungeonGenerator.destroy()

	local roomCount = math.random(Config.DUNGEON.ROOM_COUNT_MIN, Config.DUNGEON.ROOM_COUNT_MAX)
	local tileSize = Config.DUNGEON.TILE_SIZE
	local stride = tileSize + CORRIDOR_LENGTH

	local folder = Instance.new("Folder")
	folder.Name = DUNGEON_FOLDER_NAME
	folder.Parent = Workspace

	local spawnFloor: BasePart? = nil
	local exitFloor: BasePart? = nil

	for i = 1, roomCount do
		local centerX = (i - 1) * stride
		local hasWest = i > 1
		local hasEast = i < roomCount
		local floor = buildRoom(folder, centerX, hasWest, hasEast)
		if i == 1 then
			spawnFloor = floor
			CollectionService:AddTag(floor, SPAWN_TILE_TAG)
		end
		if i == roomCount then
			exitFloor = floor
			CollectionService:AddTag(floor, EXIT_TILE_TAG)
		end
	end

	for i = 1, roomCount - 1 do
		local startX = (i - 1) * stride + tileSize / 2
		local endX = i * stride - tileSize / 2
		buildCorridor(folder, startX, endX)
	end

	-- Loop above always sets both — ROOM_COUNT_MIN is >= 1, so room 1 = spawn and
	-- room N = exit are always assigned. Cast away the optional for the return type.
	local spawn = spawnFloor :: BasePart
	local exit = exitFloor :: BasePart
	local spawnPos = spawn.Position
	return {
		spawnCFrame = CFrame.new(spawnPos.X, spawnPos.Y + 5, spawnPos.Z),
		exitPart = exit,
	}
end

return DungeonGenerator

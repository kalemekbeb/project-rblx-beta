--!strict
-- DungeonGenerator.luau (ModuleScript)
-- Builds a 3×3 grid dungeon. Each room connects to all cardinal neighbours via
-- corridors. One random perimeter room is chosen as spawn each run. The centre
-- room (1,1) is always tagged ExitTile. Darkness always starts from the west
-- column so west spawners feel maximum pressure; east spawners have more runway
-- but must navigate back toward the approaching wall.
--
-- Public surface:
--   generate()           → DungeonGenResult { spawnCFrame, exitPart, wallStartCFrame }
--   destroy()            → tear down the Dungeon folder
--   setDungeonLighting() → apply dark/foggy atmosphere for a run
--   resetLighting()      → restore Roblox + project defaults for the lobby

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
local NOOK_CHANCE    = 0.65

local DUNGEON_BRICK_COLOR = BrickColor.new("Dark grey")
local TORCH_BRICK_COLOR = BrickColor.new("Reddish brown")
local TORCH_LIGHT_COLOR = Color3.fromRGB(255, 140, 30)

local DUNGEON_AMBIENT = Color3.fromRGB(15, 15, 15)
local DUNGEON_BRIGHTNESS = 0.1
local DUNGEON_FOG_END = 60
local DUNGEON_FOG_COLOR = Color3.fromRGB(10, 10, 10)

local DEFAULT_AMBIENT = Color3.fromRGB(0, 0, 0)
local DEFAULT_BRIGHTNESS = 2
local DEFAULT_FOG_START = 0
local DEFAULT_FOG_END = 100000
local DEFAULT_FOG_COLOR = Color3.fromRGB(192, 192, 192)

local DungeonGenerator = {}

--==========================================================
-- Geometry helpers
--==========================================================

-- params: part
local function setStoneSurface(part: BasePart)
	part.Anchored = true
	part.CanCollide = true
	part.Material = Enum.Material.SmoothPlastic
	part.BrickColor = DUNGEON_BRICK_COLOR
end

-- Build a floor slab centred at (centerX, -FLOOR_THICKNESS/2, centerZ).
-- params: parent, centerX, centerZ, sizeX, sizeZ
-- returns: the new floor BasePart
local function buildFloor(
	parent: Instance,
	centerX: number,
	centerZ: number,
	sizeX: number,
	sizeZ: number
): BasePart
	local part = Instance.new("Part")
	part.Size = Vector3.new(sizeX, FLOOR_THICKNESS, sizeZ)
	part.CFrame = CFrame.new(centerX, -FLOOR_THICKNESS / 2, centerZ)
	setStoneSurface(part)
	part.Parent = parent
	return part
end

-- Build a ceiling whose bottom aligns with the top of the walls.
-- params: parent, centerX, centerZ, sizeX, sizeZ
local function buildCeiling(
	parent: Instance,
	centerX: number,
	centerZ: number,
	sizeX: number,
	sizeZ: number
)
	local part = Instance.new("Part")
	part.Size = Vector3.new(sizeX, FLOOR_THICKNESS, sizeZ)
	part.CFrame = CFrame.new(centerX, FLOOR_THICKNESS + WALL_HEIGHT, centerZ)
	setStoneSurface(part)
	part.Parent = parent
end

-- Build a wall spanning world-X positions [x1, x2] at Z=wallCenterZ.
-- No-ops on degenerate spans so callers don't need to guard.
-- params: parent, x1, x2, wallCenterZ, wallY
local function buildWallSegment(
	parent: Instance,
	x1: number,
	x2: number,
	wallCenterZ: number,
	wallY: number
)
	local len = x2 - x1
	if len < 0.1 then return end
	local part = Instance.new("Part")
	part.Size  = Vector3.new(len, WALL_HEIGHT, WALL_THICKNESS)
	part.CFrame = CFrame.new((x1 + x2) / 2, wallY, wallCenterZ)
	setStoneSurface(part)
	part.Parent = parent
end

-- Build a wall part at an arbitrary position and size.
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

-- Carve a recessed alcove into a N or S wall (Z-facing walls).
-- wallInnerZ: room-facing surface of the wall.
-- nookDir: +1 alcove deepens in +Z, -1 in -Z.
-- Returns gapLeft, gapRight — X positions of the corridor opening in the parent wall.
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

	local spread = math.max(0, math.floor(tileSize / 2 - nookWidth / 2 - 1))
	local nookCenterX = centerX + (spread > 0 and math.random(-spread, spread) or 0)

	local wallOuterZ = wallInnerZ + nookDir * WALL_THICKNESS
	local nookEndZ   = wallOuterZ + nookDir * nookDepth
	local nookMidZ   = (wallInnerZ + nookEndZ) / 2
	local sideLen    = WALL_THICKNESS + nookDepth

	local nookFloor = Instance.new("Part")
	nookFloor.Size   = Vector3.new(nookWidth, FLOOR_THICKNESS, sideLen)
	nookFloor.CFrame = CFrame.new(nookCenterX, -FLOOR_THICKNESS / 2, nookMidZ)
	setStoneSurface(nookFloor)
	nookFloor.Parent = parent

	local backWallCenterZ = nookEndZ + nookDir * WALL_THICKNESS / 2
	local backPart = Instance.new("Part")
	backPart.Size   = Vector3.new(nookWidth + WALL_THICKNESS * 2, WALL_HEIGHT, WALL_THICKNESS)
	backPart.CFrame = CFrame.new(nookCenterX, wallY, backWallCenterZ)
	setStoneSurface(backPart)
	backPart.Parent = parent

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

	buildCeiling(parent, nookCenterX, nookMidZ, nookWidth + WALL_THICKNESS * 2, sideLen)

	return nookCenterX - nookWidth / 2, nookCenterX + nookWidth / 2
end

-- Place a flickering torch at `position`.
-- params: parent, position
local function placeTorch(parent: Instance, position: Vector3)
	local handle = Instance.new("Part")
	handle.Shape = Enum.PartType.Cylinder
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

	task.spawn(function()
		while handle.Parent do
			light.Brightness = 0.60 + math.random() * 0.30
			task.wait(0.05 + math.random() * 0.05)
		end
	end)
end

-- Build one room of the 3×3 grid. N/S walls may have corridor openings OR nooks.
-- E/W walls may have corridor openings (opening centered on the room's Z centre).
-- N/S wall openings (for Z corridors) are centred on the room's X centre.
-- params: parent, centerX, centerZ, openWest, openEast, openNorth, openSouth
-- returns: the room's floor BasePart so the caller can tag it
local function buildRoom(
	parent: Instance,
	centerX: number,
	centerZ: number,
	openWest: boolean,
	openEast: boolean,
	openNorth: boolean,
	openSouth: boolean
): BasePart
	local tileSize = Config.DUNGEON.TILE_SIZE
	local corridorWidth = Config.DUNGEON.CORRIDOR_WIDTH
	local half = tileSize / 2
	local wallY = FLOOR_THICKNESS / 2 + WALL_HEIGHT / 2
	-- N/S walls extend past the corners to seal them against the E/W walls.
	local nsLen = tileSize + WALL_THICKNESS * 2
	local wallLeft  = centerX - nsLen / 2
	local wallRight = centerX + nsLen / 2

	local floor = buildFloor(parent, centerX, centerZ, tileSize, tileSize)

	local northWallZ = centerZ + half + WALL_THICKNESS / 2
	local southWallZ = centerZ - half - WALL_THICKNESS / 2

	-- North wall (+Z side): opening for a Z corridor, or nook/solid.
	if openNorth then
		buildWallSegment(parent, wallLeft,               centerX - corridorWidth / 2, northWallZ, wallY)
		buildWallSegment(parent, centerX + corridorWidth / 2, wallRight,              northWallZ, wallY)
	elseif math.random() < NOOK_CHANCE then
		local gapL, gapR = buildNook(parent, centerX, centerZ + half, 1, wallY)
		buildWallSegment(parent, wallLeft, gapL, northWallZ, wallY)
		buildWallSegment(parent, gapR, wallRight, northWallZ, wallY)
	else
		buildWall(parent, Vector3.new(centerX, wallY, northWallZ), Vector3.new(nsLen, WALL_HEIGHT, WALL_THICKNESS))
	end

	-- South wall (-Z side)
	if openSouth then
		buildWallSegment(parent, wallLeft,               centerX - corridorWidth / 2, southWallZ, wallY)
		buildWallSegment(parent, centerX + corridorWidth / 2, wallRight,              southWallZ, wallY)
	elseif math.random() < NOOK_CHANCE then
		local gapL, gapR = buildNook(parent, centerX, centerZ - half, -1, wallY)
		buildWallSegment(parent, wallLeft, gapL, southWallZ, wallY)
		buildWallSegment(parent, gapR, wallRight, southWallZ, wallY)
	else
		buildWall(parent, Vector3.new(centerX, wallY, southWallZ), Vector3.new(nsLen, WALL_HEIGHT, WALL_THICKNESS))
	end

	-- East wall (+X side): opening centred at Z=centerZ.
	local eastWallX = centerX + half + WALL_THICKNESS / 2
	if openEast then
		local segLen    = (tileSize - corridorWidth) / 2
		local segOffset = corridorWidth / 2 + segLen / 2
		buildWall(parent, Vector3.new(eastWallX, wallY, centerZ - segOffset), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, segLen))
		buildWall(parent, Vector3.new(eastWallX, wallY, centerZ + segOffset), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, segLen))
	else
		buildWall(parent, Vector3.new(eastWallX, wallY, centerZ), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, tileSize))
	end

	-- West wall (-X side)
	local westWallX = centerX - half - WALL_THICKNESS / 2
	if openWest then
		local segLen    = (tileSize - corridorWidth) / 2
		local segOffset = corridorWidth / 2 + segLen / 2
		buildWall(parent, Vector3.new(westWallX, wallY, centerZ - segOffset), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, segLen))
		buildWall(parent, Vector3.new(westWallX, wallY, centerZ + segOffset), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, segLen))
	else
		buildWall(parent, Vector3.new(westWallX, wallY, centerZ), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, tileSize))
	end

	placeTorch(parent, Vector3.new(centerX, 6, centerZ - half + 1))
	buildCeiling(parent, centerX, centerZ, nsLen, nsLen)

	return floor
end

-- Build an east-west corridor at a given Z centre.
-- params: parent, startX, endX, centerZ
local function buildXCorridor(parent: Instance, startX: number, endX: number, centerZ: number)
	local corridorWidth = Config.DUNGEON.CORRIDOR_WIDTH
	local length = endX - startX
	if length <= 0 then return end
	local centerX   = (startX + endX) / 2
	local halfWidth = corridorWidth / 2
	local wallY     = FLOOR_THICKNESS / 2 + WALL_HEIGHT / 2

	local floor = Instance.new("Part")
	floor.Size  = Vector3.new(length, FLOOR_THICKNESS, corridorWidth)
	floor.CFrame = CFrame.new(centerX, -FLOOR_THICKNESS / 2, centerZ)
	setStoneSurface(floor)
	floor.Parent = parent

	buildWall(parent, Vector3.new(centerX, wallY, centerZ + halfWidth + WALL_THICKNESS / 2), Vector3.new(length, WALL_HEIGHT, WALL_THICKNESS))
	buildWall(parent, Vector3.new(centerX, wallY, centerZ - halfWidth - WALL_THICKNESS / 2), Vector3.new(length, WALL_HEIGHT, WALL_THICKNESS))

	local count   = math.max(1, math.floor(length / TORCH_CORRIDOR_SPACING))
	local spacing = length / (count + 1)
	for i = 1, count do
		local x = startX + i * spacing
		local z = (i % 2 == 1) and (centerZ + halfWidth) or (centerZ - halfWidth)
		placeTorch(parent, Vector3.new(x, 2, z))
	end

	buildCeiling(parent, centerX, centerZ, length, corridorWidth + WALL_THICKNESS * 2)
end

-- Build a north-south corridor at a given X centre.
-- params: parent, centerX, startZ, endZ
local function buildZCorridor(parent: Instance, centerX: number, startZ: number, endZ: number)
	local corridorWidth = Config.DUNGEON.CORRIDOR_WIDTH
	local length = endZ - startZ
	if length <= 0 then return end
	local centerZ   = (startZ + endZ) / 2
	local halfWidth = corridorWidth / 2
	local wallY     = FLOOR_THICKNESS / 2 + WALL_HEIGHT / 2

	local floor = Instance.new("Part")
	floor.Size  = Vector3.new(corridorWidth, FLOOR_THICKNESS, length)
	floor.CFrame = CFrame.new(centerX, -FLOOR_THICKNESS / 2, centerZ)
	setStoneSurface(floor)
	floor.Parent = parent

	buildWall(parent, Vector3.new(centerX + halfWidth + WALL_THICKNESS / 2, wallY, centerZ), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, length))
	buildWall(parent, Vector3.new(centerX - halfWidth - WALL_THICKNESS / 2, wallY, centerZ), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, length))

	local count   = math.max(1, math.floor(length / TORCH_CORRIDOR_SPACING))
	local spacing = length / (count + 1)
	for i = 1, count do
		local z = startZ + i * spacing
		local x = (i % 2 == 1) and (centerX + halfWidth) or (centerX - halfWidth)
		placeTorch(parent, Vector3.new(x, 2, z))
	end

	buildCeiling(parent, centerX, centerZ, corridorWidth + WALL_THICKNESS * 2, length)
end

--==========================================================
-- Lighting
--==========================================================

function DungeonGenerator.setDungeonLighting()
	Lighting.Ambient = DUNGEON_AMBIENT
	Lighting.Brightness = DUNGEON_BRIGHTNESS
	Lighting.FogStart = 0
	Lighting.FogEnd = DUNGEON_FOG_END
	Lighting.FogColor = DUNGEON_FOG_COLOR
end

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

function DungeonGenerator.destroy()
	local existing = Workspace:FindFirstChild(DUNGEON_FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
end

-- Generate a fresh 3×3 dungeon. Picks a random perimeter room for spawn;
-- always tags the centre room as the exit. Darkness start is always the west
-- column so the wall pressure is consistent regardless of spawn position.
-- returns: DungeonGenResult
function DungeonGenerator.generate(): DungeonGenResult
	DungeonGenerator.destroy()

	local tileSize = Config.DUNGEON.TILE_SIZE
	local stride   = tileSize + CORRIDOR_LENGTH
	local half     = tileSize / 2
	local GRID     = 3

	local folder = Instance.new("Folder")
	folder.Name = DUNGEON_FOLDER_NAME
	folder.Parent = Workspace

	-- Grid helpers: col → X, row → Z (row 1 = Z=0 so the grid is world-centred).
	local function colToX(col: number): number return col * stride end
	local function rowToZ(row: number): number return (row - 1) * stride end

	-- Build all 9 rooms. Store floors in a flat 1-based array: index = row*GRID+col+1.
	local floorParts: {BasePart} = {}

	for row = 0, GRID - 1 do
		for col = 0, GRID - 1 do
			local cx = colToX(col)
			local cz = rowToZ(row)
			local floor = buildRoom(
				folder, cx, cz,
				col > 0,          -- openWest
				col < GRID - 1,   -- openEast
				row < GRID - 1,   -- openNorth (+Z)
				row > 0           -- openSouth (-Z)
			)
			floorParts[row * GRID + col + 1] = floor

			if row == 1 and col == 1 then
				CollectionService:AddTag(floor, EXIT_TILE_TAG)
			end
		end
	end

	-- East-west corridors (3 rows × 2 gaps).
	for row = 0, GRID - 1 do
		for col = 0, GRID - 2 do
			buildXCorridor(folder, colToX(col) + half, colToX(col + 1) - half, rowToZ(row))
		end
	end

	-- North-south corridors (3 cols × 2 gaps).
	for col = 0, GRID - 1 do
		for row = 0, GRID - 2 do
			buildZCorridor(folder, colToX(col), rowToZ(row) + half, rowToZ(row + 1) - half)
		end
	end

	-- Collect perimeter rooms and pick a random spawn.
	local edgeIndices: {number} = {}
	for row = 0, GRID - 1 do
		for col = 0, GRID - 1 do
			if row == 0 or row == GRID - 1 or col == 0 or col == GRID - 1 then
				table.insert(edgeIndices, row * GRID + col + 1)
			end
		end
	end

	local spawnFloor = floorParts[edgeIndices[math.random(1, #edgeIndices)]]
	CollectionService:AddTag(spawnFloor, SPAWN_TILE_TAG)

	local spawnPos = spawnFloor.Position

	-- Darkness always starts from just west of col=0, regardless of spawn.
	local wallStartCFrame = CFrame.new(colToX(0), 5, 0)

	return {
		spawnCFrame    = CFrame.new(spawnPos.X, spawnPos.Y + 5, spawnPos.Z),
		exitPart       = floorParts[1 * GRID + 1 + 1],  -- row=1, col=1 → index 5
		wallStartCFrame = wallStartCFrame,
	}
end

return DungeonGenerator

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

local WIN_HATCH_TAG = "WinHatch"
local WIN_GRATE_TAG = "WinGrate"

local HATCH_SIZE = 4    -- hatch square side length (studs)
local SEWER_Y    = -22  -- world Y of the sewer floor top surface

local FLOOR_THICKNESS = 1
local WALL_HEIGHT = 16
local WALL_THICKNESS = 1
local CORRIDOR_LENGTH = 10

local NOOK_WIDTH_MIN = 3
local NOOK_WIDTH_MAX = 5
local NOOK_DEPTH_MIN = 3
local NOOK_DEPTH_MAX = 5
local NOOK_CHANCE    = 0.65

local DUNGEON_BRICK_COLOR = BrickColor.new("Dark grey")

-- Floor aesthetics — rocky grave texture with debris
local FLOOR_LIFT     = 0.5   -- floor top = Y 0.5, exactly matching wall bottom (FLOOR_THICKNESS/2)
local FLOOR_MATERIAL = Enum.Material.Slate
local FLOOR_COLOR    = Color3.fromRGB(42, 32, 24)  -- dark muddy stone
local BONE_COLOR     = Color3.fromRGB(208, 196, 170)
local DIRT_COLOR     = Color3.fromRGB(36, 23, 12)

local CEILING_LIGHT_TAG        = "CeilingLight"
local CEILING_LIGHT_BRIGHTNESS = 0.08  -- very dim; dungeon should feel almost dark
local CEILING_LIGHT_RANGE      = 48
local CEILING_LIGHT_COLOR      = Color3.fromRGB(255, 200, 130)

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

-- Slate-based surface for all floor slabs.
-- params: part
local function setFloorSurface(part: BasePart)
	part.Anchored = true
	part.CanCollide = true
	part.Material = FLOOR_MATERIAL
	part.Color = FLOOR_COLOR
end

-- Build a floor slab. Top surface sits at Y = FLOOR_LIFT (raised above Baseplate).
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
	part.CFrame = CFrame.new(centerX, FLOOR_LIFT - FLOOR_THICKNESS / 2, centerZ)
	setFloorSurface(part)
	part.Parent = parent
	return part
end

-- Scatter bone fragments and dirt patches across a room floor.
-- params: parent, centerX, centerZ
local function addFloorDebris(parent: Instance, centerX: number, centerZ: number)
	local half = Config.DUNGEON.TILE_SIZE / 2 - 2
	local yBase = FLOOR_LIFT

	for _ = 1, math.random(4, 7) do
		local bx = centerX + (math.random() * 2 - 1) * half
		local bz = centerZ + (math.random() * 2 - 1) * half
		local bone = Instance.new("Part")
		bone.Size = Vector3.new(0.25, 0.12, math.random() * 1.2 + 0.3)
		bone.CFrame = CFrame.new(bx, yBase + 0.06, bz) * CFrame.Angles(0, math.random() * math.pi * 2, 0)
		bone.Material = Enum.Material.SmoothPlastic
		bone.Color = BONE_COLOR
		bone.Anchored = true
		bone.CanCollide = false
		bone.CastShadow = false
		bone.Parent = parent
	end

	for _ = 1, math.random(3, 5) do
		local dx = centerX + (math.random() * 2 - 1) * half
		local dz = centerZ + (math.random() * 2 - 1) * half
		local patch = Instance.new("Part")
		patch.Size = Vector3.new(math.random() * 2.5 + 0.8, 0.07, math.random() * 2.5 + 0.8)
		patch.CFrame = CFrame.new(dx, yBase + 0.035, dz) * CFrame.Angles(0, math.random() * math.pi, 0)
		patch.Material = Enum.Material.Ground
		patch.Color = DIRT_COLOR
		patch.Anchored = true
		patch.CanCollide = false
		patch.CastShadow = false
		patch.Parent = parent
	end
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
	nookFloor.CFrame = CFrame.new(nookCenterX, FLOOR_LIFT - FLOOR_THICKNESS / 2, nookMidZ)
	setFloorSurface(nookFloor)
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
	addFloorDebris(parent, centerX, centerZ)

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

	buildCeiling(parent, centerX, centerZ, nsLen, nsLen)

	-- Ceiling light — tagged so the client can dim it as the wall passes through.
	local lightPart = Instance.new("Part")
	lightPart.Name = "CeilingLight"
	lightPart.Size = Vector3.new(2, 0.2, 2)
	lightPart.CFrame = CFrame.new(centerX, WALL_HEIGHT - 0.15, centerZ)
	lightPart.Anchored = true
	lightPart.CanCollide = false
	lightPart.CastShadow = false
	lightPart.Transparency = 1  -- invisible anchor; visible panel caused z-fighting
	lightPart.Parent = parent

	local pointLight = Instance.new("PointLight")
	pointLight.Range = CEILING_LIGHT_RANGE
	pointLight.Brightness = CEILING_LIGHT_BRIGHTNESS
	pointLight.Color = CEILING_LIGHT_COLOR
	pointLight.Parent = lightPart

	CollectionService:AddTag(lightPart, CEILING_LIGHT_TAG)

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
	floor.CFrame = CFrame.new(centerX, FLOOR_LIFT - FLOOR_THICKNESS / 2, centerZ)
	setFloorSurface(floor)
	floor.Parent = parent

	buildWall(parent, Vector3.new(centerX, wallY, centerZ + halfWidth + WALL_THICKNESS / 2), Vector3.new(length, WALL_HEIGHT, WALL_THICKNESS))
	buildWall(parent, Vector3.new(centerX, wallY, centerZ - halfWidth - WALL_THICKNESS / 2), Vector3.new(length, WALL_HEIGHT, WALL_THICKNESS))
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
	floor.CFrame = CFrame.new(centerX, FLOOR_LIFT - FLOOR_THICKNESS / 2, centerZ)
	setFloorSurface(floor)
	floor.Parent = parent

	buildWall(parent, Vector3.new(centerX + halfWidth + WALL_THICKNESS / 2, wallY, centerZ), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, length))
	buildWall(parent, Vector3.new(centerX - halfWidth - WALL_THICKNESS / 2, wallY, centerZ), Vector3.new(WALL_THICKNESS, WALL_HEIGHT, length))
	buildCeiling(parent, centerX, centerZ, corridorWidth + WALL_THICKNESS * 2, length)
end

-- Place a wall torch (wood stick + Fire + warm PointLight) at pos.
-- Groups handle + fire into a Model tagged "DungeonTorch".
-- DarknessEffect destroys the model when the zone contracts past it.
-- params: parent, pos
local function buildTorch(parent: Instance, pos: Vector3)
	local model = Instance.new("Model")
	model.Name   = "Torch"
	model.Parent = parent

	local handle = Instance.new("Part")
	handle.Size       = Vector3.new(0.2, 1, 0.2)
	handle.CFrame     = CFrame.new(pos)
	handle.Anchored   = true
	handle.CanCollide = false
	handle.CastShadow = false
	handle.Material   = Enum.Material.Wood
	handle.Color      = Color3.fromRGB(85, 55, 25)
	handle.Parent     = model

	local fireAnchor = Instance.new("Part")
	fireAnchor.Size        = Vector3.new(0.1, 0.1, 0.1)
	fireAnchor.CFrame      = CFrame.new(pos + Vector3.new(0, 0.65, 0))
	fireAnchor.Anchored    = true
	fireAnchor.CanCollide  = false
	fireAnchor.Transparency = 1
	fireAnchor.CastShadow  = false
	fireAnchor.Parent      = model

	local fire = Instance.new("Fire")
	fire.Size           = 2
	fire.Heat           = 5
	fire.Color          = Color3.fromRGB(255, 110, 15)
	fire.SecondaryColor = Color3.fromRGB(255, 190, 40)
	fire.Parent         = fireAnchor

	local light = Instance.new("PointLight")
	light.Range      = 18
	light.Brightness = 8
	light.Color      = Color3.fromRGB(255, 140, 50)
	light.Parent     = fireAnchor

	CollectionService:AddTag(model, "DungeonTorch")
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

	-- Remove the default Roblox Baseplate so it can't z-fight with dungeon floors.
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then baseplate:Destroy() end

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
			-- Centre room: replace the solid floor with 4 slabs leaving a
			-- HATCH_SIZE × HATCH_SIZE hole so the opened hatch reveals the drop below.
			if row == 1 and col == 1 then
				floor:Destroy()
				local h         = HATCH_SIZE / 2
				local outerHalf = tileSize / 2
				local sideLen   = outerHalf - h          -- (15 - 2) = 13 studs
				floor = buildFloor(folder, cx, cz - (h + sideLen / 2), tileSize, sideLen)  -- south
				buildFloor(folder, cx, cz + (h + sideLen / 2), tileSize, sideLen)           -- north
				buildFloor(folder, cx - (h + sideLen / 2), cz, sideLen, h * 2)              -- west middle
				buildFloor(folder, cx + (h + sideLen / 2), cz, sideLen, h * 2)              -- east middle
			end
			floorParts[row * GRID + col + 1] = floor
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

	-- ── Win sequence geometry ──────────────────────────────────────────────────
	-- Centre room (row=1, col=1) hosts the hatch. Below it sits a small sewer room
	-- accessed via ladder ProximityPrompt. The sewer grate triggers the win condition.
	local exitCX = colToX(1)
	local exitCZ = rowToZ(1)

	-- Hatch — sits flush on the centre room floor.
	local hatch = Instance.new("Part")
	hatch.Name       = "WinHatch"
	hatch.Size       = Vector3.new(HATCH_SIZE, 0.4, HATCH_SIZE)
	hatch.CFrame     = CFrame.new(exitCX, FLOOR_LIFT + 0.2, exitCZ)
	hatch.Anchored   = true
	hatch.CanCollide = true
	hatch.Material   = Enum.Material.Metal
	hatch.Color      = Color3.fromRGB(55, 40, 20)
	hatch.Parent     = folder
	local hatchPrompt = Instance.new("ProximityPrompt")
	hatchPrompt.ObjectText            = "Hatch"
	hatchPrompt.ActionText            = "Open"
	hatchPrompt.KeyboardKeyCode       = Enum.KeyCode.E
	hatchPrompt.MaxActivationDistance = 5
	hatchPrompt.HoldDuration          = 0
	hatchPrompt.Parent                = hatch
	CollectionService:AddTag(hatch, WIN_HATCH_TAG)

	-- Connecting shaft — 4×4 inner corridor from sewer floor up to dungeon floor underside.
	-- The dungeon floor (with its 4×4 hatch hole) acts as the ceiling; no separate ceiling needed.
	local shaftTop    = FLOOR_LIFT - FLOOR_THICKNESS  -- underside of dungeon floor (Y = -0.5)
	local shaftHeight = shaftTop - SEWER_Y            -- total shaft height (21.5 studs)
	local shaftMidY   = (SEWER_Y + shaftTop) / 2      -- vertical centre of shaft (Y = -11.25)
	local shaftHalf   = HATCH_SIZE / 2 + WALL_THICKNESS / 2  -- half outer shaft width (2.5 studs)

	local sewerFloor = Instance.new("Part")
	sewerFloor.Size       = Vector3.new(HATCH_SIZE + WALL_THICKNESS * 2, FLOOR_THICKNESS, HATCH_SIZE + WALL_THICKNESS * 2)
	sewerFloor.CFrame     = CFrame.new(exitCX, SEWER_Y - FLOOR_THICKNESS / 2, exitCZ)
	sewerFloor.Anchored   = true
	sewerFloor.CanCollide = true
	sewerFloor.Material   = Enum.Material.Concrete
	sewerFloor.Color      = Color3.fromRGB(50, 55, 50)
	sewerFloor.Parent     = folder

	-- Four shaft walls stretching from sewer floor to dungeon floor underside.
	-- N/S walls span the full outer width (including corner thickness); E/W walls fill the gap between them.
	buildWall(folder, Vector3.new(exitCX,             shaftMidY, exitCZ + shaftHalf), Vector3.new(HATCH_SIZE + WALL_THICKNESS * 2, shaftHeight, WALL_THICKNESS))
	buildWall(folder, Vector3.new(exitCX,             shaftMidY, exitCZ - shaftHalf), Vector3.new(HATCH_SIZE + WALL_THICKNESS * 2, shaftHeight, WALL_THICKNESS))
	buildWall(folder, Vector3.new(exitCX + shaftHalf, shaftMidY, exitCZ),             Vector3.new(WALL_THICKNESS, shaftHeight, HATCH_SIZE))
	buildWall(folder, Vector3.new(exitCX - shaftHalf, shaftMidY, exitCZ),             Vector3.new(WALL_THICKNESS, shaftHeight, HATCH_SIZE))

	-- Eerie green light at the shaft bottom so the grate interaction is visible.
	local sewerLightPart = Instance.new("Part")
	sewerLightPart.Size         = Vector3.new(0.5, 0.2, 0.5)
	sewerLightPart.CFrame       = CFrame.new(exitCX, SEWER_Y + 3, exitCZ)
	sewerLightPart.Anchored     = true
	sewerLightPart.CanCollide   = false
	sewerLightPart.Transparency = 0.4
	sewerLightPart.Material     = Enum.Material.Neon
	sewerLightPart.Color        = Color3.fromRGB(80, 200, 80)
	sewerLightPart.Parent       = folder
	local sewerLight = Instance.new("PointLight")
	sewerLight.Range      = shaftHeight
	sewerLight.Brightness = 2
	sewerLight.Color      = Color3.fromRGB(80, 200, 80)
	sewerLight.Parent     = sewerLightPart

	-- Invisible TrussPart embedded in the south wall — inner face flush with shaft interior
	-- so it doesn't protrude into the hole. Players climb by walking up to the south wall.
	local ladder = Instance.new("TrussPart")
	ladder.Name         = "ShaftLadder"
	ladder.Size         = Vector3.new(1, shaftHeight, WALL_THICKNESS)
	ladder.CFrame       = CFrame.new(exitCX, shaftMidY, exitCZ + shaftHalf)
	ladder.Anchored     = true
	ladder.Transparency = 1
	ladder.Parent       = folder

	-- Single chain mesh hanging in the shaft centre.
	local chain         = Instance.new("Part")
	chain.Size          = Vector3.new(1, 1, 1)
	chain.CFrame        = CFrame.new(exitCX, shaftMidY, exitCZ + shaftHalf - WALL_THICKNESS)
	chain.Anchored      = true
	chain.CanCollide    = false
	chain.Color         = Color3.fromRGB(80, 75, 65)
	chain.Material      = Enum.Material.Metal
	chain.Parent        = folder

	local chainMesh     = Instance.new("SpecialMesh")
	chainMesh.MeshType  = Enum.MeshType.FileMesh
	chainMesh.MeshId    = "rbxassetid://120295872934193"
	chainMesh.Scale     = Vector3.new(0.4, 0.4, 0.4)
	chainMesh.Parent    = chain

	-- Sewer grate — hold E for 2.5 s to trigger the win.
	local grate = Instance.new("Part")
	grate.Name         = "WinGrate"
	grate.Size         = Vector3.new(3, 0.2, 3)
	grate.CFrame       = CFrame.new(exitCX, SEWER_Y + 0.1, exitCZ)
	grate.Anchored     = true
	grate.CanCollide   = false
	grate.Material     = Enum.Material.Metal
	grate.Color        = Color3.fromRGB(80, 90, 80)
	grate.Transparency = 0.3
	grate.Parent       = folder
	local gratePrompt = Instance.new("ProximityPrompt")
	gratePrompt.ObjectText            = "Sewer Grate"
	gratePrompt.ActionText            = "Enter the Sewers"
	gratePrompt.KeyboardKeyCode       = Enum.KeyCode.E
	gratePrompt.MaxActivationDistance = 5
	gratePrompt.HoldDuration          = 2.5
	gratePrompt.Parent                = grate
	CollectionService:AddTag(grate, WIN_GRATE_TAG)

	-- Torch pass — runs after all geometry is complete so a failure can't abort the dungeon.
	local torchInset = 1.5
	for row = 0, GRID - 1 do
		for col = 0, GRID - 1 do
			local cx   = colToX(col)
			local cz   = rowToZ(row)
			local h    = half  -- tileSize / 2, already computed above
			local torchY = FLOOR_LIFT + 4.5
			pcall(buildTorch, folder, Vector3.new(cx - h + torchInset, torchY, cz - h + torchInset))
			pcall(buildTorch, folder, Vector3.new(cx + h - torchInset, torchY, cz + h - torchInset))
		end
	end

	return {
		spawnCFrame    = CFrame.new(spawnPos.X, spawnPos.Y + 5, spawnPos.Z),
		exitPart       = floorParts[1 * GRID + 1 + 1],  -- row=1, col=1 → index 5; still used by DarknessManager
		wallStartCFrame = wallStartCFrame,
	}
end

return DungeonGenerator

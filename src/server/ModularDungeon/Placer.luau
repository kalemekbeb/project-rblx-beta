--!strict
-- Placer.luau (ModuleScript)
-- Positions a room in the world. Two entry points:
--   • place()      — for an IMPORTED library Model: clone, rotate to face its
--                    doors the right way, anchor, cap leftover doorways.
--   • placeBuilt() — for a freshly built procedural Model (already the exact
--                    mask): just position + anchor (no rotation, no capping).
-- Both stamp the room with metadata (type, theme, encounter) for later systems.

local DoorMask = require(script.Parent.DoorMask)
local Config = require(script.Parent.DungeonConfig)
local Grid = require(script.Parent.Grid)
local RoomLibrary = require(script.Parent.RoomLibrary)

local Placer = {}

-- World-space offset of each edge's midpoint + the wall orientation used to cap
-- a doorway there. North is -Z, South +Z, East +X, West -X.
local EDGE_INFO = {
	{ bit = DoorMask.N, dir = Vector3.new(0, 0, -1), axis = "X" },
	{ bit = DoorMask.E, dir = Vector3.new(1, 0, 0), axis = "Z" },
	{ bit = DoorMask.S, dir = Vector3.new(0, 0, 1), axis = "X" },
	{ bit = DoorMask.W, dir = Vector3.new(-1, 0, 0), axis = "Z" },
}

-- World position of a cell's floor centre. The dungeon's origin cell (1,1) sits
-- at world (0,0,0); grids grow east (+X) and south (+Z). Floor top is at Y=0.
-- params: row, col
-- returns: Vector3
function Placer.worldPosition(row: number, col: number): Vector3
	return Vector3.new((col - 1) * Config.ROOM_SIZE, 0, (row - 1) * Config.ROOM_SIZE)
end

-- Anchor every BasePart in a model so the static dungeon never falls or drifts.
-- (Door slabs re-anchor themselves; their welded bands stay unanchored to follow.)
local function anchorAll(model: Model)
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
		end
	end
end

-- Stamp a placed room with metadata other systems (spawns, AI, loot) can read.
local function tagRoom(model: Model, cell: Grid.Cell)
	model:SetAttribute("RoomType", cell.roomType)
	model:SetAttribute("Theme", cell.theme)
	model:SetAttribute("EncounterTag", cell.encounterTag)
	model:SetAttribute("MonsterPool", table.concat(cell.monsterPool, ","))
	model:SetAttribute("GridRow", cell.row)
	model:SetAttribute("GridCol", cell.col)
end

-- Build a wall plugging an unused doorway on an imported room.
local function capDoorway(parent: Instance, center: Vector3, edge)
	local half = Config.ROOM_SIZE / 2
	local pad = Config.WALL_THICKNESS * 2
	local h = Config.WALL_HEIGHT_MAX
	local t = Config.WALL_THICKNESS

	local size = if edge.axis == "X"
		then Vector3.new(Config.DOOR_WIDTH + pad, h, t)
		else Vector3.new(t, h, Config.DOOR_WIDTH + pad)

	local block = Instance.new("Part")
	block.Name = "DoorBlock"
	block.Size = size
	block.CFrame = CFrame.new(center + edge.dir * half + Vector3.new(0, h / 2, 0))
	block.Anchored = true
	block.CanCollide = true
	block.Material = Enum.Material.SmoothPlastic
	block.Color = Color3.fromRGB(40, 40, 45)
	block.Parent = parent
end

-- Place an IMPORTED library room (rotate to satisfy the cell, cap extras).
-- params: dungeonFolder, pick (RoomLibrary.Pick), cell
-- returns: the placed Model clone
function Placer.place(dungeonFolder: Instance, pick: RoomLibrary.Pick, cell: Grid.Cell): Model
	local clone = pick.model:Clone()
	local center = Placer.worldPosition(cell.row, cell.col)

	-- A CW quarter-turn is a NEGATIVE rotation about +Y, so this stays in
	-- lockstep with DoorMask.rotateCW.
	local yaw = math.rad(-90 * pick.rotationSteps)
	clone:PivotTo(CFrame.new(center) * CFrame.Angles(0, yaw, 0))
	anchorAll(clone)

	for _, edge in EDGE_INFO do
		if DoorMask.has(pick.extraMask, edge.bit) then
			capDoorway(clone, center, edge)
		end
	end

	tagRoom(clone, cell)
	clone.Parent = dungeonFolder
	return clone
end

-- Place a freshly BUILT procedural room (already the exact mask, no rotation).
-- A multi-cell room (e.g. the 2×2 boss lair) passes centerOverride to sit at the
-- centre of its block rather than at its anchor cell.
-- params: dungeonFolder, model (built at the local origin), cell, centerOverride?
-- returns: the placed Model
function Placer.placeBuilt(dungeonFolder: Instance, model: Model, cell: Grid.Cell, centerOverride: Vector3?): Model
	local center = centerOverride or Placer.worldPosition(cell.row, cell.col)
	model:PivotTo(CFrame.new(center))
	anchorAll(model)
	tagRoom(model, cell)
	model.Parent = dungeonFolder
	return model
end

return Placer

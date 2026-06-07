--!strict
-- Generator.luau (ModuleScript)
-- The conductor. Ties the other modules together into one call:
--   1. pick / print a seed so runs are reproducible,
--   2. build the abstract grid (types, themes, door masks, encounters),
--   3. for each cell, use an imported Model if one fits, else build a
--      decorated themed room procedurally,
--   4. hang an interactable door in every shared doorway between rooms.
--
-- Requireable so either init.server.luau (auto-build) or your GameManager can
-- drive it. Server-side only — never require this from a LocalScript.

local Lighting = game:GetService("Lighting")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.DungeonConfig)
local DoorMask = require(script.Parent.DoorMask)
local Doors = require(script.Parent.Doors)
local Grid = require(script.Parent.Grid)
local Placer = require(script.Parent.Placer)
local RoomBuilder = require(script.Parent.RoomBuilder)
local RoomLibrary = require(script.Parent.RoomLibrary)
local WinExit = require(script.Parent.WinExit)
local InteractableSpawner = require(script.Parent.InteractableSpawner)
local Spawner = require(script.Parent.Spawner)

local Generator = {}

export type BuildResult = {
	seed: number,
	dungeonFolder: Folder,
	spawnCFrame: CFrame,   -- where to drop players in (above the entrance floor)
	entrance: Grid.Cell,
	boss: Grid.Cell,
	exitPart: BasePart?,   -- the escape hatch (good darkness target)
	exitPosition: Vector3?,
}

-- Remove any previously built dungeon so re-running starts clean.
local function clearExisting()
	local existing = Workspace:FindFirstChild(Config.DUNGEON_FOLDER)
	if existing then
		existing:Destroy()
	end
end

-- Find the optional ServerStorage/RoomModules folder (imported Blender rooms).
-- Returns nil if there are no imports yet — that's fine, we build procedurally.
local function getRoomModulesFolder(): Folder?
	local folder = ServerStorage:FindFirstChild(Config.ROOM_MODULES_FOLDER)
	return if folder and folder:IsA("Folder") then folder else nil
end

-- Hang interactable doors in every shared doorway. We walk only the East and
-- South edges of each cell so each shared boundary is visited exactly once.
local function placeDoors(folder: Instance, grid: Grid.GridResult)
	local n = Config.GRID_SIZE
	for row = 1, n do
		for col = 1, n do
			local cell = grid.cells[row][col]
			local a = Placer.worldPosition(row, col)

			-- East neighbour → an east–west passage (door spans Z). Skip edges
			-- internal to the boss block (both cells boss) — that's open hall.
			if col < n and DoorMask.has(cell.mask, DoorMask.E) then
				local neighbour = grid.cells[row][col + 1]
				if not (cell.isBoss and neighbour.isBoss) then
					local b = Placer.worldPosition(row, col + 1)
					Doors.build(folder, (a + b) / 2, "X")
				end
			end
			-- South neighbour → a north–south passage (door spans X).
			if row < n and DoorMask.has(cell.mask, DoorMask.S) then
				local neighbour = grid.cells[row + 1][col]
				if not (cell.isBoss and neighbour.isBoss) then
					local b = Placer.worldPosition(row + 1, col)
					Doors.build(folder, (a + b) / 2, "Z")
				end
			end
		end
	end
end

-- Build a complete dungeon.
-- params: seedOverride (number?) — force a specific seed; otherwise uses
--         Config.SEED, or a fresh random seed which is printed.
-- returns: BuildResult
function Generator.build(seedOverride: number?): BuildResult
	-- Resolve the seed. A fixed seed reproduces an identical map.
	local seed = seedOverride or Config.SEED or Random.new():NextInteger(1, 2147483646)
	print(string.format("[ModularDungeon] Generating %dx%d dungeon with seed %d.",
		Config.GRID_SIZE, Config.GRID_SIZE, seed))
	local rng = Random.new(seed)

	-- Index any imported rooms (optional). Procedural rooms cover everything else.
	local roomModules = getRoomModulesFolder()
	local library = if roomModules then RoomLibrary.build(roomModules) else {}

	local grid = Grid.build(rng)

	clearExisting()

	-- Remove the default Baseplate: its top surface sits at Y=0, coplanar with
	-- our room floors, which causes z-fighting (the floor flickers to studs).
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end

	local dungeonFolder = Instance.new("Folder")
	dungeonFolder.Name = Config.DUNGEON_FOLDER
	-- Publish grid dimensions so the client minimap can draw the real layout.
	dungeonFolder:SetAttribute("GridSize", Config.GRID_SIZE)
	dungeonFolder:SetAttribute("RoomSize", Config.ROOM_SIZE)
	dungeonFolder.Parent = Workspace

	-- The boss lair is one big 2×2 room. Build it once at the block centre and
	-- skip the other three boss cells. Its centre sits half a room +X/+Z of the
	-- anchor (top-left) cell.
	local half = Config.ROOM_SIZE / 2
	local bossCenter = Placer.worldPosition(grid.boss.row, grid.boss.col) + Vector3.new(half, 0, half)

	-- Rooms eligible to host the escape hatch (not the boss lair, not the entrance).
	local eligibleExitRooms: { { cell: Grid.Cell, model: Model } } = {}

	-- Place every room: imported Model if one fits, otherwise build it.
	for row = 1, Config.GRID_SIZE do
		for col = 1, Config.GRID_SIZE do
			local cell = grid.cells[row][col]
			if cell.isBoss then
				-- Only the anchor cell builds the lair; the other three are absorbed.
				if cell == grid.boss then
					local model = RoomBuilder.buildBoss(rng)
					local placed = Placer.placeBuilt(dungeonFolder, model, cell, bossCenter)
					placed:SetAttribute("RoomSpanRows", 2)
					placed:SetAttribute("RoomSpanCols", 2)
				end
			else
				local placed: Model
				local pick = RoomLibrary.tryPick(library, cell.roomType, cell.mask, rng)
				if pick then
					placed = Placer.place(dungeonFolder, pick, cell)
				elseif Config.BUILD_PROCEDURAL_WHEN_NO_MODEL then
					local model = RoomBuilder.build(cell.theme, cell.mask, rng)
					placed = Placer.placeBuilt(dungeonFolder, model, cell)
				else
					error(string.format(
						"[ModularDungeon] No room for cell (%d,%d) type '%s' and procedural build is off.",
						row, col, cell.roomType
					))
				end
				if cell.roomType ~= "Entrance" then
					table.insert(eligibleExitRooms, { cell = cell, model = placed })
				end
			end
		end
	end

	-- Carve the escape hatch into one random eligible room. Uses the seeded rng so
	-- the same seed keeps the exit in the same room.
	local exitPart: BasePart? = nil
	local exitPosition: Vector3? = nil
	if #eligibleExitRooms > 0 then
		local choice = eligibleExitRooms[rng:NextInteger(1, #eligibleExitRooms)]
		local roomCenter = Placer.worldPosition(choice.cell.row, choice.cell.col)
		exitPart = WinExit.build(choice.model, roomCenter)
		exitPosition = roomCenter
		choice.model:SetAttribute("HasExit", true)
	end

	-- Doors between rooms.
	placeDoors(dungeonFolder, grid)

	-- Interactables (chests / shrines / traps / ground loot) from each room's
	-- Spawns markers, using the SAME rng so a seed reproduces identical spawns.
	InteractableSpawner.populate(dungeonFolder, rng)

	-- Dormant bone-pile enemies on the room "Enemy" markers (same rng → the same
	-- seed always heaps bones in the same spots). They only wake when a player
	-- gets close; the BonePileManager drives that at runtime off the "BonePile" tag.
	Spawner.spawnBonePiles(dungeonFolder, rng)

	local spawnCenter = Placer.worldPosition(grid.entrance.row, grid.entrance.col)
	local spawnCFrame = CFrame.new(spawnCenter + Vector3.new(0, 5, 0))

	print(string.format(
		"[ModularDungeon] Done. Entrance at (%d,%d), Boss at (%d,%d). Seed %d.",
		grid.entrance.row, grid.entrance.col, grid.boss.row, grid.boss.col, seed
	))

	return {
		seed = seed,
		dungeonFolder = dungeonFolder,
		spawnCFrame = spawnCFrame,
		entrance = grid.entrance,
		boss = grid.boss,
		exitPart = exitPart,
		exitPosition = exitPosition,
	}
end

-- Tear down the built dungeon (used by GameManager on run cleanup).
function Generator.destroy()
	clearExisting()
end

-- Moody dungeon atmosphere so the torches/candles read.
function Generator.applyLighting()
	Lighting.Ambient = Color3.fromRGB(12, 12, 16)
	Lighting.Brightness = 1
	Lighting.FogStart = 0
	Lighting.FogEnd = 95
	Lighting.FogColor = Color3.fromRGB(10, 10, 12)
end

-- Restore Roblox/project default lighting (for the lobby between runs).
function Generator.resetLighting()
	Lighting.Ambient = Color3.fromRGB(0, 0, 0)
	Lighting.Brightness = 2
	Lighting.FogStart = 0
	Lighting.FogEnd = 100000
	Lighting.FogColor = Color3.fromRGB(192, 192, 192)
end

return Generator

--!strict
-- Grid.luau (ModuleScript)
-- Builds the ABSTRACT dungeon layout: a GRID_SIZE × GRID_SIZE table of cells,
-- where each cell knows its room type, its medieval theme, the door mask it
-- needs, and an encounter tag + monster pool for a future spawn system.
--
-- No geometry happens here — this is pure data. The RoomBuilder/Placer turn it
-- into parts.
--
-- Connectivity: with Config.FULL_CONNECTIVITY (the default) every room opens
-- onto ALL of its in-grid neighbours, so the centre boss room is reachable from
-- anywhere. Interior cells get 4 doors, edges 3, corners 2.
--
-- Grid coordinates:
--   row 1 = North edge, row increases going South.
--   col 1 = West  edge, col increases going East.
-- Neighbours: N=(row-1,col) S=(row+1,col) E=(row,col+1) W=(row,col-1).

local DoorMask = require(script.Parent.DoorMask)
local Config = require(script.Parent.DungeonConfig)

local Grid = {}

export type Cell = {
	row: number,
	col: number,
	roomType: string,        -- "Normal" | "Entrance" | "Boss" | "Treasure"
	theme: string,           -- e.g. "Library", "Boss", "Entrance"
	mask: number,            -- required open-edge door mask (see DoorMask)
	encounterTag: string,    -- "Safe" | "Pack" | "Elite" | "Boss"
	monsterPool: { string }, -- candidate monsters for a later spawner
	isBoss: boolean,         -- part of the 2×2 boss block
}

export type GridResult = {
	cells: { { Cell } },
	entrance: Cell,
	boss: Cell,              -- the boss block's anchor (top-left) cell
	bossCells: { Cell },     -- all 4 cells the boss lair occupies
}

-- The four step directions with their grid delta and the door bit they open.
local DIRECTIONS = {
	{ dr = -1, dc = 0, bit = DoorMask.N },
	{ dr = 0, dc = 1, bit = DoorMask.E },
	{ dr = 1, dc = 0, bit = DoorMask.S },
	{ dr = 0, dc = -1, bit = DoorMask.W },
}

-- True when (row, col) is inside the grid.
local function inBounds(row: number, col: number): boolean
	local n = Config.GRID_SIZE
	return row >= 1 and row <= n and col >= 1 and col <= n
end

-- Build the abstract grid for one run.
-- params: rng (Random) — the single seeded RNG threaded through generation
-- returns: GridResult
function Grid.build(rng: Random): GridResult
	local n = Config.GRID_SIZE
	local centre = math.floor((n + 1) / 2) -- 5×5 → row/col 3

	-- 1) Door masks. Full connectivity → a cell opens toward every neighbour
	--    that exists in the grid. (A spanning-tree mode could go here later.)
	local function maskFor(row: number, col: number): number
		local mask = 0
		for _, dir in DIRECTIONS do
			if inBounds(row + dir.dr, col + dir.dc) then
				mask = bit32.bor(mask, dir.bit)
			end
		end
		return mask
	end

	-- 2) Lay out cells and assign types. Centre = Boss; one random edge cell =
	--    Entrance; the rest Normal with a small Treasure chance.
	local edgeCells: { Cell } = {}
	local cells: { { Cell } } = {}

	for row = 1, n do
		cells[row] = {}
		for col = 1, n do
			local cell: Cell = {
				row = row,
				col = col,
				roomType = "Normal",
				theme = "Normal",
				mask = maskFor(row, col),
				encounterTag = "Pack",
				monsterPool = {},
				isBoss = false,
			}
			cells[row][col] = cell
			if row == 1 or row == n or col == 1 or col == n then
				table.insert(edgeCells, cell)
			end
		end
	end

	-- The boss lair is a 2×2 block (~4 normal rooms) anchored at the most central
	-- interior block: top-left = (centre-1, centre-1). For a 5×5 grid that's the
	-- four middle cells, all interior, so the lair always has neighbours on every
	-- side. `boss` is the anchor (top-left) cell; the lair is built once there.
	local bossTop = centre - 1
	local bossLeft = centre - 1
	local bossCells: { Cell } = {}
	for r = bossTop, bossTop + 1 do
		for c = bossLeft, bossLeft + 1 do
			local cell = cells[r][c]
			cell.roomType = "Boss"
			cell.isBoss = true
			table.insert(bossCells, cell)
		end
	end
	local bossCell = cells[bossTop][bossLeft]

	local entranceCell = edgeCells[rng:NextInteger(1, #edgeCells)]
	entranceCell.roomType = "Entrance"

	for row = 1, n do
		for col = 1, n do
			local cell = cells[row][col]
			if cell.roomType == "Normal" and rng:NextNumber() < Config.TREASURE_CHANCE then
				cell.roomType = "Treasure"
			end
		end
	end

	-- 3) Assign a theme, encounter tag and monster pool to every cell.
	for row = 1, n do
		for col = 1, n do
			local cell = cells[row][col]
			if cell.roomType == "Normal" then
				cell.theme = Config.NORMAL_THEMES[rng:NextInteger(1, #Config.NORMAL_THEMES)]
			else
				cell.theme = cell.roomType -- Boss / Entrance / Treasure use their type as theme
			end
			cell.encounterTag = Config.ENCOUNTER_BY_TYPE[cell.roomType] or "Pack"
			cell.monsterPool = Config.MONSTER_POOLS[cell.theme] or {}
		end
	end

	return {
		cells = cells,
		entrance = entranceCell,
		boss = bossCell,
		bossCells = bossCells,
	}
end

return Grid

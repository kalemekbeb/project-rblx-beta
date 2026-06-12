--!nocheck
-- run.luau (lune) — headless unit tests for the ModularDungeon generation logic.
-- Run from the project root:   lune run tests/run.luau
-- Exits non-zero if any check fails, so it's CI/automation friendly.

local process = require("@lune/process")
local harness = require("./harness")

local DoorMask = harness.load("DoorMask")
local Config = harness.load("DungeonConfig")
local Grid = harness.load("Grid")
local RoomLibrary = harness.load("RoomLibrary")

local N, E, S, W = DoorMask.N, DoorMask.E, DoorMask.S, DoorMask.W
local bor = bit32.bor

local passed, failed = 0, 0
local function check(name: string, cond: boolean)
	if cond then
		passed += 1
	else
		failed += 1
		print("  FAIL  " .. name)
	end
end

local function section(title: string)
	print("\n[" .. title .. "]")
end

----------------------------------------------------------------------
section("DoorMask")
----------------------------------------------------------------------
check("rotateCW N->E", DoorMask.rotateCW(N, 1) == E)
check("rotateCW E->S", DoorMask.rotateCW(E, 1) == S)
check("rotateCW S->W", DoorMask.rotateCW(S, 1) == W)
check("rotateCW W->N", DoorMask.rotateCW(W, 1) == N)
check("rotateCW full turn", DoorMask.rotateCW(N, 4) == N)
check("rotateCW 180", DoorMask.rotateCW(N, 2) == S)
check("rotateCW straight invariant under 180", DoorMask.rotateCW(bor(N, S), 2) == bor(N, S))
check("rotateCW straight N|S -> E|W", DoorMask.rotateCW(bor(N, S), 1) == bor(E, W))
check("fromString N,E", DoorMask.fromString("N,E") == bor(N, E))
check("fromString empty = sealed", DoorMask.fromString("") == 0)
check("fromString tolerant of case/space", DoorMask.fromString(" w , n ") == bor(W, N))
check("toString round-trip", DoorMask.fromString(DoorMask.toString(bor(N, E, W))) == bor(N, E, W))
check("contains superset", DoorMask.contains(15, bor(N, S)) == true)
check("contains rejects missing", DoorMask.contains(bor(N, E), 15) == false)
check("extras = unwanted doors", DoorMask.extras(15, bor(N, S)) == bor(E, W))
check("count cross = 4", DoorMask.count(15) == 4)
check("count sealed = 0", DoorMask.count(0) == 0)

----------------------------------------------------------------------
section("Grid — full connectivity, types, masks")
----------------------------------------------------------------------
local n = Config.GRID_SIZE
local centre = math.floor((n + 1) / 2)
local g = Grid.build(harness.newRandom(1))

check("boss anchor at block top-left", g.boss.row == centre - 1 and g.boss.col == centre - 1)
check("boss occupies 4 cells", #g.bossCells == 4)
do
	local allBoss = true
	for r = centre - 1, centre do
		for c = centre - 1, centre do
			local cell = g.cells[r][c]
			if cell.roomType ~= "Boss" or not cell.isBoss then
				allBoss = false
			end
		end
	end
	check("central 2x2 all boss", allBoss)
end
check("grid centre cell is boss", g.cells[centre][centre].isBoss == true)
check("corner (1,1) opens E,S only", g.cells[1][1].mask == bor(E, S))
check("corner (1,n) opens S,W only", g.cells[1][n].mask == bor(S, W))
check("corner (n,1) opens N,E only", g.cells[n][1].mask == bor(N, E))
check("corner (n,n) opens N,W only", g.cells[n][n].mask == bor(N, W))
check("top edge (1,centre) opens E,S,W", g.cells[1][centre].mask == bor(E, S, W))
check("interior centre opens all 4", g.cells[centre][centre].mask == 15)

-- Exactly one entrance, and it sits on the perimeter.
do
	local entrances = 0
	for r = 1, n do
		for c = 1, n do
			if g.cells[r][c].roomType == "Entrance" then
				entrances += 1
			end
		end
	end
	local e = g.entrance
	local onEdge = e.row == 1 or e.row == n or e.col == 1 or e.col == n
	check("exactly one entrance", entrances == 1)
	check("entrance on perimeter", onEdge)
end

-- Every cell carries an encounter tag and monster pool of the right shape.
do
	local ok = true
	for r = 1, n do
		for c = 1, n do
			local cell = g.cells[r][c]
			if type(cell.encounterTag) ~= "string" or type(cell.monsterPool) ~= "table" then
				ok = false
			end
		end
	end
	check("every cell tagged with encounter + pool", ok)
end

----------------------------------------------------------------------
section("Grid — reachability + determinism")
----------------------------------------------------------------------
-- BFS over open doorways: the entrance must reach the boss.
local function reachable(cells, from, to): boolean
	local dirs = {
		{ dr = -1, dc = 0, bit = N },
		{ dr = 0, dc = 1, bit = E },
		{ dr = 1, dc = 0, bit = S },
		{ dr = 0, dc = -1, bit = W },
	}
	local seen = { [from.row .. "," .. from.col] = true }
	local stack = { from }
	while #stack > 0 do
		local c = table.remove(stack)
		if c.row == to.row and c.col == to.col then
			return true
		end
		for _, d in dirs do
			if DoorMask.has(cells[c.row][c.col].mask, d.bit) then
				local nr, nc = c.row + d.dr, c.col + d.dc
				local key = nr .. "," .. nc
				if cells[nr] and cells[nr][nc] and not seen[key] then
					seen[key] = true
					table.insert(stack, cells[nr][nc])
				end
			end
		end
	end
	return false
end
check("entrance reaches boss", reachable(g.cells, g.entrance, g.boss))

-- Same seed → identical layout (types, themes, masks).
do
	local a = Grid.build(harness.newRandom(42))
	local b = Grid.build(harness.newRandom(42))
	local identical = a.boss.row == b.boss.row and a.entrance.col == b.entrance.col
	for r = 1, n do
		for c = 1, n do
			local ca, cb = a.cells[r][c], b.cells[r][c]
			if ca.roomType ~= cb.roomType or ca.theme ~= cb.theme or ca.mask ~= cb.mask then
				identical = false
			end
		end
	end
	check("same seed -> identical map", identical)

	-- Different seed → (almost surely) a different layout.
	local d = Grid.build(harness.newRandom(99999))
	local anyDiff = false
	for r = 1, n do
		for c = 1, n do
			if a.cells[r][c].theme ~= d.cells[r][c].theme then
				anyDiff = true
			end
		end
	end
	check("different seed -> different map", anyDiff)
end

----------------------------------------------------------------------
section("RoomLibrary.tryPick — rotation matching + fallback")
----------------------------------------------------------------------
local rng = harness.newRandom(7)

-- Exact match under rotation: a T-room (N,E,S) should serve any 3-door request.
do
	local lib = { Normal = { { model = { Name = "T" }, baseMask = bor(N, E, S) } } }
	local required = DoorMask.rotateCW(bor(N, E, S), 2) -- some rotated 3-door layout
	local pick = RoomLibrary.tryPick(lib, "Normal", required, rng)
	check("exact: pick returned", pick ~= nil)
	check("exact: no extra doors", pick ~= nil and pick.extraMask == 0)
	check(
		"exact: rotation reproduces required",
		pick ~= nil and DoorMask.rotateCW(bor(N, E, S), pick.rotationSteps) == required
	)
end

-- Superset fallback: only a cross (all 4) is available for a 2-door request;
-- it's used and the extra doors are reported for capping.
do
	local lib = { Normal = { { model = { Name = "Cross" }, baseMask = 15 } } }
	local required = bor(N, S)
	local pick = RoomLibrary.tryPick(lib, "Normal", required, rng)
	check("fallback: pick returned", pick ~= nil)
	check("fallback: extras are the unused doors", pick ~= nil and pick.extraMask == bor(E, W))
	check("fallback: room actually covers the request", pick ~= nil and DoorMask.contains(15, required))
end

-- No room of that type → nil (so the Generator falls back to procedural).
do
	local pick = RoomLibrary.tryPick({}, "Ghost", bor(N, S), rng)
	check("missing type -> nil", pick == nil)
end

----------------------------------------------------------------------
section("Spawner — bone-pile planning")
----------------------------------------------------------------------
local Spawner = harness.load("Spawner")
local srng = harness.newRandom(3)

-- Entrance band is {0,0} → never any piles, even with markers available.
check("Entrance → no piles", #Spawner.planRoom("Entrance", 4, srng) == 0)
-- No markers → nothing to fill regardless of room type.
check("zero markers → no piles", #Spawner.planRoom("Normal", 0, srng) == 0)

-- Helper: indices must be within [1, markerCount], unique, and ascending.
local function validIndices(list, markerCount)
	local seen = {}
	local prev = 0
	for _, idx in list do
		if idx < 1 or idx > markerCount then return false end
		if seen[idx] then return false end
		if idx <= prev then return false end -- ascending & distinct
		seen[idx] = true
		prev = idx
	end
	return true
end

do
	local nRule = Config.ENEMY_PILES_BY_TYPE.Normal
	local allOk, countOk = true, true
	for _ = 1, 40 do
		local p = Spawner.planRoom("Normal", 4, srng)
		if not validIndices(p, 4) then allOk = false end
		if #p < nRule.min or #p > nRule.max then countOk = false end
	end
	check("Normal piles within configured band", countOk)
	check("Normal indices valid (unique, sorted, in range)", allOk)
end

do
	-- Boss band {3,4} but only 2 markers → clamps to 2.
	local p = Spawner.planRoom("Boss", 2, srng)
	check("Boss clamps target to marker count", #p == 2)
	check("Boss clamped indices valid", validIndices(p, 2))
end

do
	-- Determinism: same seed → identical plan.
	local a = Spawner.planRoom("Treasure", 5, harness.newRandom(99))
	local b = Spawner.planRoom("Treasure", 5, harness.newRandom(99))
	local same = #a == #b
	if same then
		for i = 1, #a do
			if a[i] ~= b[i] then same = false end
		end
	end
	check("planRoom is deterministic for a fixed seed", same)
end

----------------------------------------------------------------------
section("SpawnMath + loot rolls")
----------------------------------------------------------------------
local SpawnMath = harness.load("SpawnMath")
local LootRoller = harness.load("LootRoller")
local LootTables = harness.load("LootTables")

do
	local w = { Apple = 1, Pear = 1, Plum = 1 }
	local a, b = harness.newRandom(5), harness.newRandom(5)
	local same, valid = true, true
	for _ = 1, 20 do
		local x, y = SpawnMath.weightedPick(w, a), SpawnMath.weightedPick(w, b)
		if x ~= y then
			same = false
		end
		if x ~= "Apple" and x ~= "Pear" and x ~= "Plum" then
			valid = false
		end
	end
	check("weightedPick same seed → same sequence", same)
	check("weightedPick only returns valid keys", valid)
end
check("weightedPick empty map → nil", SpawnMath.weightedPick({}, harness.newRandom(1)) == nil)
check("weightedPick all-zero weights → nil", SpawnMath.weightedPick({ X = 0 }, harness.newRandom(1)) == nil)

do
	local drop = LootRoller.rollRarity("Common", harness.newRandom(9))
	local ids = {}
	for _, e in LootTables.tables.Common do
		ids[e.id] = true
	end
	check("rollRarity returns a drop", drop ~= nil)
	check("rollRarity id is from the table", drop ~= nil and ids[drop.id] == true)
	check("rollRarity quantity >= 1", drop ~= nil and drop.quantity >= 1)
end
check("rollRarity unknown rarity → nil", LootRoller.rollRarity("Nope", harness.newRandom(1)) == nil)

----------------------------------------------------------------------
section("SpawnPlanner — fills, rules, determinism")
----------------------------------------------------------------------
local SpawnPlanner = harness.load("SpawnPlanner")
local SpawnRules = harness.load("SpawnRules")

local function normalMarkers()
	return {
		{ name = "Chest_A", type = "Chest" },
		{ name = "Chest_B", type = "Chest" },
		{ name = "Chest_C", type = "Chest" },
		{ name = "Loot_A", type = "Loot" },
		{ name = "Loot_B", type = "Loot" },
		{ name = "Loot_C", type = "Loot" },
		{ name = "Shrine_A", type = "Shrine" },
		{ name = "Trap_A", type = "Trap" },
		{ name = "Trap_B", type = "Trap" },
	}
end

local function countKind(fills, kind)
	local n = 0
	for _, f in fills do
		if f.kind == kind then
			n += 1
		end
	end
	return n
end

do
	local rulesN = SpawnRules.forRoomType("Normal")
	local f1 = SpawnPlanner.plan(normalMarkers(), rulesN, harness.newRandom(123))
	local f2 = SpawnPlanner.plan(normalMarkers(), rulesN, harness.newRandom(123))
	local same = #f1 == #f2
	if same then
		for i = 1, #f1 do
			if f1[i].index ~= f2[i].index or f1[i].kind ~= f2[i].kind or f1[i].subtype ~= f2[i].subtype then
				same = false
			end
		end
	end
	check("plan same seed → identical fills", same)
end

do
	local rulesE = SpawnRules.forRoomType("Entrance")
	local anyTrap = false
	for seed = 1, 40 do
		for _, f in SpawnPlanner.plan(normalMarkers(), rulesE, harness.newRandom(seed)) do
			if f.kind == "Trap" then
				anyTrap = true
			end
		end
	end
	check("Entrance never spawns traps", not anyTrap)
end

do
	local rulesB = SpawnRules.forRoomType("Boss")
	local bossMarkers = {
		{ name = "Chest_Throne", type = "Chest" },
		{ name = "Loot_L", type = "Loot" },
		{ name = "Loot_R", type = "Loot" },
	}
	local alwaysGold = true
	local chestWithLoot = nil
	for seed = 1, 15 do
		local hasGold = false
		for _, f in SpawnPlanner.plan(bossMarkers, rulesB, harness.newRandom(seed)) do
			if f.kind == "Chest" and f.subtype == "Gold" then
				hasGold = true
				chestWithLoot = f
			end
		end
		if not hasGold then
			alwaysGold = false
		end
	end
	check("Boss always yields a Gold chest", alwaysGold)
	check("Boss chest carries pre-rolled loot", chestWithLoot ~= nil and chestWithLoot.loot ~= nil and #chestWithLoot.loot >= 1)
end

do
	local rulesN = SpawnRules.forRoomType("Normal")
	local overMax = false
	for seed = 1, 40 do
		local counts = { Chest = 0, Loot = 0, Shrine = 0, Trap = 0 }
		for _, f in SpawnPlanner.plan(normalMarkers(), rulesN, harness.newRandom(seed)) do
			counts[f.kind] += 1
		end
		if counts.Chest > rulesN.Chest.max or counts.Loot > rulesN.Loot.max or counts.Trap > rulesN.Trap.max then
			overMax = true
		end
	end
	check("fills respect each type's max", not overMax)
end

-- Guaranteed chests per room (the revamp): min always met, leans toward two.
do
	local rulesN = SpawnRules.forRoomType("Normal")
	local minOk, sawTwo = true, false
	for seed = 1, 60 do
		local c = countKind(SpawnPlanner.plan(normalMarkers(), rulesN, harness.newRandom(seed)), "Chest")
		if c < rulesN.Chest.min then
			minOk = false
		end
		if c == 2 then
			sawTwo = true
		end
	end
	check("Normal room always has at least one chest", minOk)
	check("Normal room can roll two chests", sawTwo)
end

do
	local rulesE = SpawnRules.forRoomType("Entrance")
	local always1 = true
	for seed = 1, 30 do
		if countKind(SpawnPlanner.plan(normalMarkers(), rulesE, harness.newRandom(seed)), "Chest") ~= 1 then
			always1 = false
		end
	end
	check("Entrance gives exactly one chest", always1)
end

do
	local rulesT = SpawnRules.forRoomType("Treasure")
	local atLeastTwo = true
	for seed = 1, 30 do
		if countKind(SpawnPlanner.plan(normalMarkers(), rulesT, harness.newRandom(seed)), "Chest") < rulesT.Chest.min then
			atLeastTwo = false
		end
	end
	check("Treasure gives at least two chests", atLeastTwo)
end

----------------------------------------------------------------------
section("InventoryConfig — grid footprints")
----------------------------------------------------------------------
local IC = harness.loadPath("src/lobby/shared/InventoryConfig.luau")

do
	local ok = true
	for idx = 1, IC.GRID_SLOTS do
		local c, r = IC.gridColRow(idx)
		if IC.gridIndex(c, r) ~= idx then
			ok = false
		end
	end
	check("gridIndex/gridColRow round-trip", ok)
end

-- NOTE: the item catalogue is bridged from ReplicatedStorage.ItemData at runtime,
-- which isn't reachable headlessly — ITEMS is empty here by design, so sizeOf
-- only has its unknown-id default to verify. Item-specific behaviour is covered
-- by the InventoryGrid section below with injected fake defs.
do
	local uw, uh = IC.sizeOf("nope")
	check("unknown item defaults to 1x1", uw == 1 and uh == 1)
	check("headless catalogue is empty (ItemData bridge unavailable)", #IC.ITEMS == 0)
end

local function listEq(a, b): boolean
	if not a or #a ~= #b then
		return false
	end
	for i = 1, #b do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end
check("1x1 footprint at cell 1", listEq(IC.footprintCells(1, 1, 1), { 1 }))
check("2x2 footprint at cell 1", listEq(IC.footprintCells(1, 2, 2), { 1, 2, 11, 12 }))
check("1x4 footprint at cell 1", listEq(IC.footprintCells(1, 1, 4), { 1, 11, 21, 31 }))
check("2-wide off the right edge is nil", IC.footprintCells(10, 2, 1) == nil)
check("4-tall off the bottom edge is nil", IC.footprintCells(21, 1, 4) == nil)

----------------------------------------------------------------------
section("InventoryGrid — move / swap / merge")
----------------------------------------------------------------------
local IG = harness.loadPath("src/lobby/shared/InventoryGrid.luau")
local function emptyState()
	return { grid = {}, equip = {}, quick = {} }
end
local st = IG.stack
local gridRef = function(i) return { zone = "grid", index = i } end

-- InventoryGrid takes its config injected, so the tests run against a small fake
-- catalogue (the real one is bridged from ItemData and unavailable headlessly).
-- Grid maths (footprintCells / GRID_SLOTS) delegates to the real InventoryConfig.
local FAKE_ITEMS: { [string]: any } = {
	ring   = { id = "ring",   category = "Ring",       stackable = false, w = 1, h = 1 },
	ring2  = { id = "ring2",  category = "Ring",       stackable = false, w = 1, h = 1 },
	helm   = { id = "helm",   category = "Helmet",     stackable = false, w = 2, h = 2 },
	sword  = { id = "sword",  category = "Weapon",     stackable = false, w = 1, h = 3 },
	great  = { id = "great",  category = "Weapon",     stackable = false, w = 1, h = 4 },
	knife  = { id = "knife",  category = "Consumable", stackable = true, maxStack = 99, w = 1, h = 1 },
	potion = { id = "potion", category = "Consumable", stackable = true, maxStack = 99, w = 1, h = 1 },
}
local FakeCfg = {
	GRID_SLOTS = IC.GRID_SLOTS,
	byId = FAKE_ITEMS,
	footprintCells = IC.footprintCells,
	sizeOf = function(defId)
		local d = FAKE_ITEMS[defId]
		if d then return d.w or 1, d.h or 1 end
		return 1, 1
	end,
	categoryOf = function(stack)
		local d = stack and FAKE_ITEMS[stack.defId]
		return d and d.category or nil
	end,
	fitsSlot = function(stack, slotId)
		if not stack then return false end
		local d = FAKE_ITEMS[stack.defId]
		local accepts = IC.SLOT_ACCEPTS[slotId]
		return d ~= nil and accepts ~= nil and d.category == accepts
	end,
}

-- Plain move into an empty grid cell.
do
	local s = emptyState()
	s.grid[1] = st("ring")
	local ok = IG.doMove(FakeCfg, s, gridRef(1), gridRef(5))
	check("move to empty grid cell", ok == true and s.grid[5] ~= nil and s.grid[5].defId == "ring" and s.grid[1] == nil)
end

-- Guard cases: same slot, empty source, off-grid footprint.
do
	local s = emptyState()
	s.grid[1] = st("ring")
	local ok1, err1 = IG.doMove(FakeCfg, s, gridRef(1), gridRef(1))
	check("same slot rejected", ok1 == false and err1 == "Same slot")
	local ok2, err2 = IG.doMove(FakeCfg, s, gridRef(20), gridRef(5))
	check("empty source rejected", ok2 == false and err2 == "Nothing to move")
	s.grid[1] = nil
	s.grid[2] = st("great") -- 1x4
	local ok3, err3 = IG.doMove(FakeCfg, s, gridRef(2), gridRef(21)) -- anchor row 2 + h4 overflows
	check("off-grid footprint rejected", ok3 == false and err3 == "Off grid")
end

-- Grid↔grid swap of two 1x1 items that both fit.
do
	local s = emptyState()
	s.grid[1] = st("ring")
	s.grid[5] = st("ring2")
	local ok = IG.doMove(FakeCfg, s, gridRef(1), gridRef(5))
	check("1x1 swap succeeds", ok == true and s.grid[5].defId == "ring" and s.grid[1].defId == "ring2")
end

-- Stack merge of like stackables; partial-then-full behaviour.
do
	local s = emptyState()
	s.grid[1] = st("knife", 10)
	s.grid[2] = st("knife", 5)
	local ok = IG.doMove(FakeCfg, s, gridRef(1), gridRef(2))
	check("stack merge combines counts", ok == true and s.grid[2].count == 15 and s.grid[1] == nil)

	local s2 = emptyState()
	s2.grid[1] = st("potion", 5)
	s2.grid[2] = st("potion", 99) -- full (maxStack 99)
	local ok2, err2 = IG.doMove(FakeCfg, s2, gridRef(1), gridRef(2))
	check("merge into full stack rejected", ok2 == false and err2 == "Stack full" and s2.grid[1].count == 5 and s2.grid[2].count == 99)
end

-- Grid → equip: valid category, and a type mismatch.
do
	local s = emptyState()
	s.grid[1] = st("sword")
	local ok = IG.doMove(FakeCfg, s, gridRef(1), { zone = "equip", index = "Weapon1" })
	check("equip valid weapon", ok == true and s.equip.Weapon1.defId == "sword" and s.grid[1] == nil)

	local s2 = emptyState()
	s2.grid[1] = st("ring")
	local ok2, err2 = IG.doMove(FakeCfg, s2, gridRef(1), { zone = "equip", index = "Helmet" })
	check("equip type mismatch rejected", ok2 == false and err2 == "Item doesn't fit there")
end

-- Equip → grid: a multi-cell weapon drops back into the grid.
do
	local s = emptyState()
	s.equip.Weapon1 = st("sword") -- 1x3
	local ok = IG.doMove(FakeCfg, s, { zone = "equip", index = "Weapon1" }, gridRef(1))
	check("unequip into grid", ok == true and s.grid[1].defId == "sword" and s.equip.Weapon1 == nil)
end

-- Swap where the displaced item won't fit back (off-grid) → original state restored.
do
	local s = emptyState()
	s.grid[1] = st("helm")    -- 2x2 occupies 1,2,11,12
	s.grid[10] = st("ring")   -- top-right corner
	local ok, err = IG.doMove(FakeCfg, s, gridRef(10), gridRef(1)) -- helm would land at col9 → off-grid
	check("unfittable swap rejected", ok == false and err == "Doesn't fit")
	check("unfittable swap restores state", s.grid[1].defId == "helm" and s.grid[10].defId == "ring")
end

-- A footprint overlapping two distinct items can't be placed.
do
	local s = emptyState()
	s.grid[1] = st("helm") -- 2x2
	s.grid[5] = st("ring")
	s.grid[6] = st("ring2")
	local ok, err = IG.doMove(FakeCfg, s, gridRef(1), gridRef(5)) -- 2x2 at 5 covers 5,6,15,16 (two items)
	check("placement over two items rejected", ok == false and err == "Doesn't fit" and s.grid[1].defId == "helm")
end

-- addItemToGrid: place, merge-then-overflow, and a full grid.
do
	local s = emptyState()
	local added = IG.addItemToGrid(FakeCfg, s, "potion", 10)
	check("addItemToGrid places a fresh stack", added == 10 and s.grid[1] ~= nil and s.grid[1].count == 10)

	local s2 = emptyState()
	s2.grid[1] = st("potion", 95)
	local added2 = IG.addItemToGrid(FakeCfg, s2, "potion", 10) -- 4 top cell 1, 6 spill to a new cell
	check("addItemToGrid merges then spills", added2 == 10 and s2.grid[1].count == 99)

	local s3 = emptyState()
	for i = 1, IC.GRID_SLOTS do s3.grid[i] = st("ring") end -- grid full of 1x1s
	local added3 = IG.addItemToGrid(FakeCfg, s3, "ring", 1)
	check("addItemToGrid returns 0 when full", added3 == 0)
end

----------------------------------------------------------------------
section("ZoneMath — battle-royale zone geometry")
----------------------------------------------------------------------
local ZoneMath = harness.loadPath("src/server/Modules/ZoneMath.luau")

-- randomNextCircle: the next circle must always be fully contained in the current
-- one (offset.Magnitude + nextRadius <= currentRadius) across many seeds.
do
	local contained = true
	for seed = 1, 200 do
		local nx, nz = ZoneMath.randomNextCircle(50, 50, 100, 40, harness.newRandom(seed))
		local dist = math.sqrt((nx - 50) ^ 2 + (nz - 50) ^ 2)
		if dist + 40 > 100 + 1e-6 then
			contained = false
		end
	end
	check("randomNextCircle keeps next circle inside current", contained)
end

-- When the next radius isn't smaller, the center can't move (no room to offset).
do
	local nx, nz = ZoneMath.randomNextCircle(12, -7, 30, 30, harness.newRandom(1))
	check("randomNextCircle equal radius → center unchanged", nx == 12 and nz == -7)
	local bx, bz = ZoneMath.randomNextCircle(12, -7, 30, 45, harness.newRandom(1))
	check("randomNextCircle bigger next → center unchanged", bx == 12 and bz == -7)
end

-- Deterministic for a fixed seed.
do
	local ax, az = ZoneMath.randomNextCircle(0, 0, 100, 25, harness.newRandom(77))
	local bx, bz = ZoneMath.randomNextCircle(0, 0, 100, 25, harness.newRandom(77))
	check("randomNextCircle deterministic for fixed seed", ax == bx and az == bz)
end

-- lerpCircle: endpoints and midpoint, plus t clamping.
do
	local x0, z0, r0 = ZoneMath.lerpCircle(0, 0, 100, 10, 20, 40, 0)
	check("lerpCircle t=0 → A", x0 == 0 and z0 == 0 and r0 == 100)
	local x1, z1, r1 = ZoneMath.lerpCircle(0, 0, 100, 10, 20, 40, 1)
	check("lerpCircle t=1 → B", x1 == 10 and z1 == 20 and r1 == 40)
	local xm, zm, rm = ZoneMath.lerpCircle(0, 0, 100, 10, 20, 40, 0.5)
	check("lerpCircle midpoint", xm == 5 and zm == 10 and rm == 70)
	local xc, _, rc = ZoneMath.lerpCircle(0, 0, 100, 10, 20, 40, 2)
	check("lerpCircle clamps t>1 to B", xc == 10 and rc == 40)
	local xn, _, rn = ZoneMath.lerpCircle(0, 0, 100, 10, 20, 40, -1)
	check("lerpCircle clamps t<0 to A", xn == 0 and rn == 100)
end

-- isOutside: edge is inside; beyond is outside; center is inside.
do
	check("isOutside center is inside", ZoneMath.isOutside(0, 0, 0, 0, 10) == false)
	check("isOutside exactly on edge is inside", ZoneMath.isOutside(10, 0, 0, 0, 10) == false)
	check("isOutside beyond edge is outside", ZoneMath.isOutside(11, 0, 0, 0, 10) == true)
	check("isOutside ignores Y (uses X/Z only)", ZoneMath.isOutside(3, 4, 0, 0, 10) == false)
end

----------------------------------------------------------------------
print(string.format("\n%d passed, %d failed", passed, failed))
if failed > 0 then
	process.exit(1)
end

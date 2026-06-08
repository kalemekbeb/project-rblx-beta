--!strict
-- InventoryGrid.luau (ModuleScript) — PURE LOGIC, no Instances
-- The server-authoritative inventory grid maths: occupancy, multi-cell fit, item
-- placement, and move/swap/merge. Extracted from InventoryManager so it can be
-- unit-tested headlessly (the same way ZoneMath / Spawner are).
--
-- Dependency-injected: every function takes a `cfg` table (the InventoryConfig)
-- as its first argument instead of `require`-ing it, so the module stays
-- dependency-free and loadable in the lune test harness. InventoryManager passes
-- its real InventoryConfig; tests pass a loaded copy.
--
-- `cfg` must expose: GRID_SLOTS, byId, sizeOf, footprintCells, fitsSlot, categoryOf.
-- State is a plain table: { grid = {ItemStack?}, equip = {[string]:ItemStack?},
-- quick = {ItemStack?} }. No Roblox APIs are touched here.

local InventoryGrid = {}

export type ItemStack = { defId: string, count: number }
export type Ref = { zone: string, index: any }
export type GridState = {
	grid: { ItemStack? },
	equip: { [string]: ItemStack? },
	quick: { ItemStack? },
}

-- Build an item stack. Pure; mirrors InventoryManager's local `stack`.
function InventoryGrid.stack(defId: string, count: number?): ItemStack
	return { defId = defId, count = count or 1 }
end

-- Map every covered grid cell -> the anchor that owns it (optionally ignoring anchors).
function InventoryGrid.occupancy(cfg: any, s: GridState, ignore: { [number]: boolean }?): { [number]: number }
	local occ: { [number]: number } = {}
	for anchor = 1, cfg.GRID_SLOTS do
		local it = s.grid[anchor]
		if it and (not ignore or not ignore[anchor]) then
			local w, h = cfg.sizeOf(it.defId)
			local cells = cfg.footprintCells(anchor, w, h)
			if cells then
				for _, c in cells do
					occ[c] = anchor
				end
			end
		end
	end
	return occ
end

-- Can a w×h item anchor at `index`, treating `ignore` anchors as empty?
function InventoryGrid.gridFits(cfg: any, s: GridState, index: number, w: number, h: number, ignore: { [number]: boolean }?): boolean
	local cells = cfg.footprintCells(index, w, h)
	if not cells then
		return false
	end
	local occ = InventoryGrid.occupancy(cfg, s, ignore)
	for _, c in cells do
		if occ[c] then
			return false
		end
	end
	return true
end

-- First anchor (row by row) where a w×h item fits, or nil if the grid is full.
function InventoryGrid.findGridSpace(cfg: any, s: GridState, w: number, h: number, ignore: { [number]: boolean }?): number?
	for anchor = 1, cfg.GRID_SLOTS do
		if InventoryGrid.gridFits(cfg, s, anchor, w, h, ignore) then
			return anchor
		end
	end
	return nil
end

-- Add `count` of an item into the grid: merge stackables, then place each unit
-- where its footprint fits (preferring `targetIndex`). Returns the amount added.
function InventoryGrid.addItemToGrid(cfg: any, s: GridState, defId: string, count: number, targetIndex: number?): number
	local def = cfg.byId[defId]
	if not def or count <= 0 then
		return 0
	end
	local w, h = cfg.sizeOf(defId)
	local cap = (def.stackable and (def.maxStack or 99)) or 1
	local added = 0

	-- Stackables: merge into the dropped-on cell, then any existing partial stacks.
	if def.stackable then
		if targetIndex then
			local cell = s.grid[targetIndex]
			if cell and cell.defId == defId and cell.count < cap then
				local moved = math.min(cap - cell.count, count - added)
				cell.count += moved
				added += moved
			end
		end
		for i = 1, cfg.GRID_SLOTS do
			if added >= count then
				break
			end
			local cell = s.grid[i]
			if cell and cell.defId == defId and cell.count < cap then
				local moved = math.min(cap - cell.count, count - added)
				cell.count += moved
				added += moved
			end
		end
	end

	-- Place the remainder. Prefer the dropped-on cell, then scan for free space.
	if added < count and targetIndex and InventoryGrid.gridFits(cfg, s, targetIndex, w, h, nil) then
		local moved = math.min(cap, count - added)
		s.grid[targetIndex] = InventoryGrid.stack(defId, moved)
		added += moved
	end
	while added < count do
		local anchor = InventoryGrid.findGridSpace(cfg, s, w, h, nil)
		if not anchor then
			break
		end
		local moved = math.min(cap, count - added)
		s.grid[anchor] = InventoryGrid.stack(defId, moved)
		added += moved
	end
	return added
end

-- ── Cell access (zone + index) ───────────────────────────────────────────────
function InventoryGrid.getCell(s: GridState, ref: Ref): ItemStack?
	if ref.zone == "grid" then return s.grid[ref.index] end
	if ref.zone == "quick" then return s.quick[ref.index] end
	if ref.zone == "equip" then return s.equip[ref.index] end
	return nil
end

function InventoryGrid.setCell(s: GridState, ref: Ref, value: ItemStack?)
	if ref.zone == "grid" then s.grid[ref.index] = value
	elseif ref.zone == "quick" then s.quick[ref.index] = value
	elseif ref.zone == "equip" then s.equip[ref.index] = value end
end

-- Can `item` legally occupy the cell addressed by `ref`?
function InventoryGrid.canPlace(cfg: any, item: ItemStack, ref: Ref): boolean
	if ref.zone == "grid" then
		return true                                   -- grid accepts anything
	elseif ref.zone == "equip" then
		return cfg.fitsSlot(item, ref.index)          -- type-locked
	elseif ref.zone == "quick" then
		return cfg.categoryOf(item) == "Consumable"
	end
	return false
end

-- ── Mutations ────────────────────────────────────────────────────────────────

-- Merge `src` (at `from`) into `dst` if they're the same stackable item.
-- Returns (handled, ok): handled = same-item case, ok = some was merged.
function InventoryGrid.tryStackMerge(cfg: any, s: GridState, from: Ref, src: ItemStack, dst: ItemStack): (boolean, boolean)
	if dst.defId ~= src.defId then return false, false end
	local def = cfg.byId[src.defId]
	if not (def and def.stackable) then return false, false end
	local maxStack = def.maxStack or math.huge
	local space = maxStack - dst.count
	if space <= 0 then return true, false end
	local moved = math.min(space, src.count)
	dst.count += moved
	src.count -= moved
	if src.count <= 0 then InventoryGrid.setCell(s, from, nil) end
	return true, true
end

-- Move `src` (at `from`) onto grid anchor `toIndex`: place into free space, merge
-- a matching stackable, or swap with a single overlapping item. Multi-cell aware.
function InventoryGrid.moveToGrid(cfg: any, s: GridState, from: Ref, src: ItemStack, toIndex: number): (boolean, string?)
	local w, h = cfg.sizeOf(src.defId)
	local cells = cfg.footprintCells(toIndex, w, h)
	if not cells then return false, "Off grid" end

	local fromGrid = from.zone == "grid"
	local ignore: { [number]: boolean } = {}
	if fromGrid then ignore[from.index] = true end

	-- Distinct other items overlapping the destination footprint.
	local occ = InventoryGrid.occupancy(cfg, s, ignore)
	local overlapSet: { [number]: boolean } = {}
	for _, c in cells do
		local a = occ[c]
		if a then overlapSet[a] = true end
	end
	local overlaps: { number } = {}
	for a in overlapSet do table.insert(overlaps, a) end

	if #overlaps == 0 then
		InventoryGrid.setCell(s, from, nil)
		s.grid[toIndex] = src
		return true
	end
	if #overlaps > 1 then
		return false, "Doesn't fit"
	end

	local otherAnchor = overlaps[1]
	local other = s.grid[otherAnchor]
	if not other then return false, "Doesn't fit" end

	local handled, ok = InventoryGrid.tryStackMerge(cfg, s, from, src, other)
	if handled then
		if ok then return true end
		return false, "Stack full"
	end

	if fromGrid then
		-- Grid ↔ grid swap: vacate both, then confirm both fit without overlapping.
		local ow, oh = cfg.sizeOf(other.defId)
		local savedFrom = s.grid[from.index]
		s.grid[from.index] = nil
		s.grid[otherAnchor] = nil
		local srcCells = cfg.footprintCells(toIndex, w, h)
		local otherCells = cfg.footprintCells(from.index, ow, oh)
		local fits = (srcCells ~= nil) and (otherCells ~= nil)
		if fits then
			local occ2 = InventoryGrid.occupancy(cfg, s, nil)
			local used: { [number]: boolean } = {}
			for _, c in (srcCells :: { number }) do
				if occ2[c] then fits = false end
				used[c] = true
			end
			if fits then
				for _, c in (otherCells :: { number }) do
					if occ2[c] or used[c] then fits = false end
				end
			end
		end
		if fits then
			s.grid[toIndex] = src
			s.grid[from.index] = other
			return true
		end
		s.grid[from.index] = savedFrom
		s.grid[otherAnchor] = other
		return false, "Doesn't fit"
	else
		-- Single slot → grid swap: the displaced item must fit the slot.
		if not InventoryGrid.canPlace(cfg, other, from) then return false, "Can't swap" end
		InventoryGrid.setCell(s, from, nil)
		s.grid[otherAnchor] = nil
		s.grid[toIndex] = src
		InventoryGrid.setCell(s, from, other)
		return true
	end
end

-- Move `src` (at `from`) into single slot `to` (equip / quick).
function InventoryGrid.moveToSlot(cfg: any, s: GridState, from: Ref, src: ItemStack, to: Ref): (boolean, string?)
	if not InventoryGrid.canPlace(cfg, src, to) then return false, "Item doesn't fit there" end
	local dst = InventoryGrid.getCell(s, to)
	if not dst then
		InventoryGrid.setCell(s, from, nil)
		InventoryGrid.setCell(s, to, src)
		return true
	end
	local handled, ok = InventoryGrid.tryStackMerge(cfg, s, from, src, dst)
	if handled then
		if ok then return true end
		return false, "Stack full"
	end

	if from.zone == "grid" then
		-- Displaced slot item drops back into the grid (using its own footprint).
		local dw, dh = cfg.sizeOf(dst.defId)
		local anchor: number? = nil
		if InventoryGrid.gridFits(cfg, s, from.index, dw, dh, { [from.index] = true }) then
			anchor = from.index
		else
			anchor = InventoryGrid.findGridSpace(cfg, s, dw, dh, { [from.index] = true })
		end
		if not anchor then return false, "No room to swap" end
		InventoryGrid.setCell(s, from, nil)
		InventoryGrid.setCell(s, to, src)
		s.grid[anchor] = dst
		return true
	else
		if not InventoryGrid.canPlace(cfg, dst, from) then return false, "Can't swap into source" end
		InventoryGrid.setCell(s, from, dst)
		InventoryGrid.setCell(s, to, src)
		return true
	end
end

-- Move/swap the item at `from` to `to`. Returns (ok, err).
function InventoryGrid.doMove(cfg: any, s: GridState, from: Ref, to: Ref): (boolean, string?)
	if from.zone == to.zone and from.index == to.index then
		return false, "Same slot"
	end
	local src = InventoryGrid.getCell(s, from)
	if not src then return false, "Nothing to move" end
	if to.zone == "grid" then
		return InventoryGrid.moveToGrid(cfg, s, from, src, to.index)
	end
	return InventoryGrid.moveToSlot(cfg, s, from, src, to)
end

return InventoryGrid

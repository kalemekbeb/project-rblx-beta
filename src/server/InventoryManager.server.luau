--!strict
-- InventoryManager.server.luau (lobby place)
-- Server-authoritative inventory: per-player grid (50), equipment slots (10),
-- quick-action banks (6), active bank indices, and gold. The client (InventoryUI)
-- only renders the synced state and forwards intents; every mutation is validated
-- here.
--
-- Remote surface (parented to ReplicatedStorage.Shared, matching ShopManager):
--   InventorySync   (RemoteEvent  server -> client) — full InventoryPayload, on
--                    join and after every accepted action.
--   InventoryAction (RemoteFunction client -> server) — one action table in,
--                    (ok: boolean, err: string?) out. Action types:
--                      move      { from = Ref, to = Ref }
--                      rightClick{ ref = Ref }
--                      cycleBank { bank = "A" | "B" }
--                      useActive { bank = "A" | "B" }
--                    where Ref = { zone = "grid"|"equip"|"quick", index = number|string }
--
-- State is in-memory for now (this is the UI/interaction system); persistence can
-- be layered on later via the same DataStore pattern as ShopManager.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ServerStorage   = game:GetService("ServerStorage")
local LobbyShared     = ReplicatedStorage:WaitForChild("LobbyShared")
local InventoryConfig = require(LobbyShared:WaitForChild("InventoryConfig"))
local Shared          = ReplicatedStorage:WaitForChild("Shared")

type ItemStack    = InventoryConfig.ItemStack
type ItemCategory = InventoryConfig.ItemCategory

-- ── Per-player state ─────────────────────────────────────────────────────────
type InvState = {
	grid    : { ItemStack? },              -- 1..GRID_SLOTS (sparse-ish; nil = empty)
	equip   : { [string]: ItemStack? },    -- slotId -> stack
	quick   : { ItemStack? },              -- 1..QUICK_SLOTS
	activeA : number,                      -- active index within BANK_A
	activeB : number,                      -- active index within BANK_B
	activeWeapon : string,                 -- "Weapon1" | "Weapon2" — only this one's stats apply
	gold    : number,
}

local state: { [Player]: InvState } = {}

-- ── Remotes ──────────────────────────────────────────────────────────────────
local InventorySync: RemoteEvent = Instance.new("RemoteEvent")
InventorySync.Name   = "InventorySync"
InventorySync.Parent = Shared

local InventoryAction: RemoteFunction = Instance.new("RemoteFunction")
InventoryAction.Name   = "InventoryAction"
InventoryAction.Parent = Shared

-- ── Helpers ──────────────────────────────────────────────────────────────────

local function stack(defId: string, count: number?): ItemStack
	return { defId = defId, count = count or 1 }
end

-- ── Grid occupancy (multi-cell items) ────────────────────────────────────────
local sizeOf = InventoryConfig.sizeOf
local footprintCells = InventoryConfig.footprintCells

-- Map every covered cell -> the anchor that owns it (optionally ignoring anchors).
local function occupancy(s: InvState, ignore: { [number]: boolean }?): { [number]: number }
	local occ: { [number]: number } = {}
	for anchor = 1, InventoryConfig.GRID_SLOTS do
		local it = s.grid[anchor]
		if it and (not ignore or not ignore[anchor]) then
			local w, h = sizeOf(it.defId)
			local cells = footprintCells(anchor, w, h)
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
local function gridFits(s: InvState, index: number, w: number, h: number, ignore: { [number]: boolean }?): boolean
	local cells = footprintCells(index, w, h)
	if not cells then
		return false
	end
	local occ = occupancy(s, ignore)
	for _, c in cells do
		if occ[c] then
			return false
		end
	end
	return true
end

-- First anchor (row by row) where a w×h item fits, or nil if the grid is full.
local function findGridSpace(s: InvState, w: number, h: number, ignore: { [number]: boolean }?): number?
	for anchor = 1, InventoryConfig.GRID_SLOTS do
		if gridFits(s, anchor, w, h, ignore) then
			return anchor
		end
	end
	return nil
end

-- Add `count` of an item into the grid: merge stackables, then place each unit
-- where its footprint fits (preferring `targetIndex`). Returns the amount added
-- (less than count if there's no room).
local function addItemToGrid(s: InvState, defId: string, count: number, targetIndex: number?): number
	local def = InventoryConfig.byId[defId]
	if not def or count <= 0 then
		return 0
	end
	local w, h = sizeOf(defId)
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
		for i = 1, InventoryConfig.GRID_SLOTS do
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
	if added < count and targetIndex and gridFits(s, targetIndex, w, h, nil) then
		local moved = math.min(cap, count - added)
		s.grid[targetIndex] = stack(defId, moved)
		added += moved
	end
	while added < count do
		local anchor = findGridSpace(s, w, h, nil)
		if not anchor then
			break
		end
		local moved = math.min(cap, count - added)
		s.grid[anchor] = stack(defId, moved)
		added += moved
	end
	return added
end

-- Build the demo starting loadout (mirrors the reference image roughly).
local function freshState(): InvState
	local s: InvState = {
		grid    = {},
		equip   = {},
		quick   = {},
		activeA = InventoryConfig.BANK_A[1],
		activeB = InventoryConfig.BANK_B[1],
		activeWeapon = "Weapon1",
		gold    = 42,
	}
	-- Equipment
	s.equip.Helmet     = stack("knight_helm")
	s.equip.Chestplate = stack("iron_chestplate")
	s.equip.Pants      = stack("iron_pants")
	s.equip.Boots      = stack("iron_boots")
	s.equip.Gloves     = stack("leather_gloves")
	s.equip.Pendant    = stack("gold_pendant")
	s.equip.RingLeft   = stack("ruby_ring")
	s.equip.Weapon1    = stack("iron_sword")
	s.equip.Weapon2    = stack("greatsword")
	-- Quick banks: A = potion/bandage, B = knives/torch
	s.quick[1] = stack("health_potion", 15)
	s.quick[2] = stack("bandage", 10)
	s.quick[4] = stack("throwing_knife", 15)
	s.quick[5] = stack("torch", 5)
	-- Grid: a few loose items
	s.grid[1]  = stack("throwing_knife", 15)
	s.grid[2]  = stack("throwing_knife", 10)
	s.grid[3]  = stack("throwing_knife", 15)
	s.grid[11] = stack("health_potion", 3)
	s.grid[12] = stack("bandage", 6)
	s.grid[13] = stack("silver_ring")
	return s
end

local function getOrCreate(player: Player): InvState
	local existing = state[player]
	if existing then return existing end
	local s = freshState()
	state[player] = s
	return s
end

-- ── Cell access (zone + index) ───────────────────────────────────────────────
-- A "Ref" addresses one cell: grid index (number), equip slot (string id), or
-- quick index (number). getCell/setCell normalise access across the three zones.

type Ref = { zone: string, index: any }

local function validRef(s: InvState, ref: any): boolean
	if type(ref) ~= "table" then return false end
	local zone, index = ref.zone, ref.index
	if zone == "grid" then
		return type(index) == "number" and index >= 1 and index <= InventoryConfig.GRID_SLOTS and index == math.floor(index)
	elseif zone == "quick" then
		return type(index) == "number" and index >= 1 and index <= InventoryConfig.QUICK_SLOTS and index == math.floor(index)
	elseif zone == "equip" then
		return type(index) == "string" and InventoryConfig.SLOT_ACCEPTS[index] ~= nil
	end
	return false
end

local function getCell(s: InvState, ref: Ref): ItemStack?
	if ref.zone == "grid"  then return s.grid[ref.index] end
	if ref.zone == "quick" then return s.quick[ref.index] end
	if ref.zone == "equip" then return s.equip[ref.index] end
	return nil
end

local function setCell(s: InvState, ref: Ref, value: ItemStack?)
	if ref.zone == "grid"  then s.grid[ref.index]  = value
	elseif ref.zone == "quick" then s.quick[ref.index] = value
	elseif ref.zone == "equip" then s.equip[ref.index] = value end
end

-- Can `item` legally occupy the cell addressed by `ref`?
local function canPlace(item: ItemStack, ref: Ref): boolean
	if ref.zone == "grid" then
		return true                                   -- grid accepts anything
	elseif ref.zone == "equip" then
		return InventoryConfig.fitsSlot(item, ref.index) -- type-locked
	elseif ref.zone == "quick" then
		return InventoryConfig.categoryOf(item) == "Consumable"
	end
	return false
end

-- ── Mutations ────────────────────────────────────────────────────────────────

-- Move/swap the item at `from` to `to`. Handles: empty-target move, occupied-
-- target swap (validating both directions), and same-item stack merge. Returns
-- (ok, err).
-- Merge `src` (at `from`) into `dst` if they're the same stackable item.
-- Returns (handled, ok): handled = same-item case, ok = some was merged.
local function tryStackMerge(s: InvState, from: Ref, src: ItemStack, dst: ItemStack): (boolean, boolean)
	if dst.defId ~= src.defId then return false, false end
	local def = InventoryConfig.byId[src.defId]
	if not (def and def.stackable) then return false, false end
	local maxStack = def.maxStack or math.huge
	local space = maxStack - dst.count
	if space <= 0 then return true, false end
	local moved = math.min(space, src.count)
	dst.count += moved
	src.count -= moved
	if src.count <= 0 then setCell(s, from, nil) end
	return true, true
end

-- Move `src` (at `from`) onto grid anchor `toIndex`: place into free space, merge
-- a matching stackable, or swap with a single overlapping item. Multi-cell aware.
local function moveToGrid(s: InvState, from: Ref, src: ItemStack, toIndex: number): (boolean, string?)
	local w, h = sizeOf(src.defId)
	local cells = footprintCells(toIndex, w, h)
	if not cells then return false, "Off grid" end

	local fromGrid = from.zone == "grid"
	local ignore: { [number]: boolean } = {}
	if fromGrid then ignore[from.index] = true end

	-- Distinct other items overlapping the destination footprint.
	local occ = occupancy(s, ignore)
	local overlapSet: { [number]: boolean } = {}
	for _, c in cells do
		local a = occ[c]
		if a then overlapSet[a] = true end
	end
	local overlaps: { number } = {}
	for a in overlapSet do table.insert(overlaps, a) end

	if #overlaps == 0 then
		setCell(s, from, nil)
		s.grid[toIndex] = src
		return true
	end
	if #overlaps > 1 then
		return false, "Doesn't fit"
	end

	local otherAnchor = overlaps[1]
	local other = s.grid[otherAnchor]
	if not other then return false, "Doesn't fit" end

	local handled, ok = tryStackMerge(s, from, src, other)
	if handled then
		if ok then return true end
		return false, "Stack full"
	end

	if fromGrid then
		-- Grid ↔ grid swap: vacate both, then confirm both fit without overlapping.
		local ow, oh = sizeOf(other.defId)
		local savedFrom = s.grid[from.index]
		s.grid[from.index] = nil
		s.grid[otherAnchor] = nil
		local srcCells = footprintCells(toIndex, w, h)
		local otherCells = footprintCells(from.index, ow, oh)
		local fits = (srcCells ~= nil) and (otherCells ~= nil)
		if fits then
			local occ2 = occupancy(s, nil)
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
		if not canPlace(other, from) then return false, "Can't swap" end
		setCell(s, from, nil)
		s.grid[otherAnchor] = nil
		s.grid[toIndex] = src
		setCell(s, from, other)
		return true
	end
end

-- Move `src` (at `from`) into single slot `to` (equip / quick).
local function moveToSlot(s: InvState, from: Ref, src: ItemStack, to: Ref): (boolean, string?)
	if not canPlace(src, to) then return false, "Item doesn't fit there" end
	local dst = getCell(s, to)
	if not dst then
		setCell(s, from, nil)
		setCell(s, to, src)
		return true
	end
	local handled, ok = tryStackMerge(s, from, src, dst)
	if handled then
		if ok then return true end
		return false, "Stack full"
	end

	if from.zone == "grid" then
		-- Displaced slot item drops back into the grid (using its own footprint).
		local dw, dh = sizeOf(dst.defId)
		local anchor: number? = nil
		if gridFits(s, from.index, dw, dh, { [from.index] = true }) then
			anchor = from.index
		else
			anchor = findGridSpace(s, dw, dh, { [from.index] = true })
		end
		if not anchor then return false, "No room to swap" end
		setCell(s, from, nil)
		setCell(s, to, src)
		s.grid[anchor] = dst
		return true
	else
		if not canPlace(dst, from) then return false, "Can't swap into source" end
		setCell(s, from, dst)
		setCell(s, to, src)
		return true
	end
end

-- Move/swap the item at `from` to `to`.
local function doMove(s: InvState, from: Ref, to: Ref): (boolean, string?)
	if from.zone == to.zone and from.index == to.index then
		return false, "Same slot"
	end
	local src = getCell(s, from)
	if not src then return false, "Nothing to move" end
	if to.zone == "grid" then
		return moveToGrid(s, from, src, to.index)
	end
	return moveToSlot(s, from, src, to)
end

-- Right-click toggle: grid item -> matching equip/quick slot; equipped/quick item
-- -> first empty grid cell.
local function doRightClick(s: InvState, ref: Ref): (boolean, string?)
	local item = getCell(s, ref)
	if not item then return false, "Empty" end

	if ref.zone == "grid" then
		local cat = InventoryConfig.categoryOf(item)
		if cat == "Consumable" then
			-- First empty quick slot, else swap into the active-A slot.
			for i = 1, InventoryConfig.QUICK_SLOTS do
				if s.quick[i] == nil then
					return doMove(s, ref, { zone = "quick", index = i })
				end
			end
			-- All quick slots occupied: merge if possible, else swap into bank-A active.
			return doMove(s, ref, { zone = "quick", index = s.activeA })
		else
			local prefs = cat and InventoryConfig.CATEGORY_SLOTS[cat]
			if not prefs then return false, "Not equippable" end
			-- First empty preferred slot, else swap into the first preferred slot.
			for _, slotId in ipairs(prefs) do
				if s.equip[slotId] == nil then
					return doMove(s, ref, { zone = "equip", index = slotId })
				end
			end
			return doMove(s, ref, { zone = "equip", index = prefs[1] })
		end
	else
		-- Equipped or quick item -> back to inventory (first spot its footprint fits).
		local w, h = sizeOf(item.defId)
		local dest = findGridSpace(s, w, h)
		if not dest then return false, "Inventory full" end
		return doMove(s, ref, { zone = "grid", index = dest })
	end
end

-- Advance the active slot within a bank, looping.
local function doCycleBank(s: InvState, bank: string): (boolean, string?)
	local order: { number }
	local current: number
	if bank == "A" then
		order, current = InventoryConfig.BANK_A, s.activeA
	elseif bank == "B" then
		order, current = InventoryConfig.BANK_B, s.activeB
	else
		return false, "Bad bank"
	end
	-- find current position in the bank order, advance with wraparound
	local pos = 1
	for i, idx in ipairs(order) do
		if idx == current then pos = i; break end
	end
	local nextIdx = order[(pos % #order) + 1]
	if bank == "A" then s.activeA = nextIdx else s.activeB = nextIdx end
	return true
end

-- Use one unit from the active slot of a bank (Mouse1 on a held consumable).
-- Decrements the stack; clears the slot at zero. The actual consumable effect is
-- gameplay-side and out of scope here — this just spends the item.
local function doUseActive(s: InvState, bank: string): (boolean, string?)
	local activeIdx: number
	if bank == "A" then
		activeIdx = s.activeA
	elseif bank == "B" then
		activeIdx = s.activeB
	else
		return false, "Bad bank"
	end
	local item = s.quick[activeIdx]
	if not item then return false, "Empty slot" end
	item.count -= 1
	if item.count <= 0 then s.quick[activeIdx] = nil end
	return true
end

-- ── Sync ─────────────────────────────────────────────────────────────────────

-- Plain-table copy of state for replication. Stacks are already plain tables; we
-- shallow-copy so the client can't hold a reference into server state.
local function buildPayload(s: InvState)
	-- Dense arrays (false = empty): a sparse array truncates at the first nil
	-- when sent over a RemoteEvent, dropping every cell after the first gap.
	local grid = {}
	for i = 1, InventoryConfig.GRID_SLOTS do
		local it = s.grid[i]
		grid[i] = it and { defId = it.defId, count = it.count } or false
	end
	local equip = {}
	for slotId, it in pairs(s.equip) do
		if it then equip[slotId] = { defId = it.defId, count = it.count } end
	end
	local quick = {}
	for i = 1, InventoryConfig.QUICK_SLOTS do
		local it = s.quick[i]
		quick[i] = it and { defId = it.defId, count = it.count } or false
	end
	return {
		grid    = grid,
		equip   = equip,
		quick   = quick,
		activeA = s.activeA,
		activeB = s.activeB,
		activeWeapon = s.activeWeapon,
		gold    = s.gold,
	}
end

local function sync(player: Player)
	if not player.Parent then return end
	InventorySync:FireClient(player, buildPayload(state[player] or getOrCreate(player)))
end

-- ── Stat-system bridge ───────────────────────────────────────────────────────
-- Sum the equipped slots' Part-2 stat contributions (Armor Rating + attribute
-- mods). StatManager invokes GetEquipStats; equip changes fire RecomputeStats so
-- the stat panel updates live (acceptance: equipping gear updates derived stats).
local function equipStats(s: InvState): { armorRating: number, attributeMods: { [string]: number }, attributeBonus: { [string]: number } }
	local armorRating = 0
	local mods: { [string]: number } = {}
	local bonus: { [string]: number } = {}
	for _, slotId in ipairs(InventoryConfig.EQUIP_SLOTS) do
		-- A weapon's stats only apply while it's the one held; skip the inactive slot.
		local isWeapon = (slotId == "Weapon1" or slotId == "Weapon2")
		if isWeapon and slotId ~= s.activeWeapon then continue end
		local stack = s.equip[slotId]
		local def = stack and InventoryConfig.byId[stack.defId]
		if def then
			armorRating += def.armorRating or 0
			if def.attributeMods then
				for a, v in pairs(def.attributeMods) do mods[a] = (mods[a] or 0) + v end
			end
			if def.attributeBonus then
				for a, v in pairs(def.attributeBonus) do bonus[a] = (bonus[a] or 0) + v end
			end
		end
	end
	return { armorRating = armorRating, attributeMods = mods, attributeBonus = bonus }
end

local GetEquipStats: BindableFunction = Instance.new("BindableFunction")
GetEquipStats.Name = "GetEquipStats"
GetEquipStats.Parent = ServerStorage
GetEquipStats.OnInvoke = function(player: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return nil end
	return equipStats(getOrCreate(player))
end

-- Map of equip slotId -> item defId (only filled slots) for ArmourVisuals / previews.
local GetEquipItems: BindableFunction = Instance.new("BindableFunction")
GetEquipItems.Name = "GetEquipItems"
GetEquipItems.Parent = ServerStorage
GetEquipItems.OnInvoke = function(player: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return nil end
	local s = getOrCreate(player)
	local out: { [string]: string } = {}
	for _, slotId in ipairs(InventoryConfig.EQUIP_SLOTS) do
		local stack = s.equip[slotId]
		if stack then out[slotId] = stack.defId end
	end
	return out
end

local function fireRecompute(player: Player)
	local rc = ServerStorage:FindFirstChild("RecomputeStats")
	if rc and rc:IsA("BindableEvent") then rc:Fire(player) end
end

-- ── Server-side grant APIs (chest / loot system) ─────────────────────────────
-- Add items / gold to a player's inventory from server code, then sync. The
-- ChestService and Rewards invoke these BindableFunctions.

local InventoryAddItem: BindableFunction = Instance.new("BindableFunction")
InventoryAddItem.Name = "InventoryAddItem"
InventoryAddItem.Parent = ServerStorage
InventoryAddItem.OnInvoke = function(player: any, defId: any, count: any, targetIndex: any): number
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return 0 end
	if type(defId) ~= "string" or type(count) ~= "number" then return 0 end
	local s = getOrCreate(player)
	local ti = (type(targetIndex) == "number") and math.floor(targetIndex) or nil
	local added = addItemToGrid(s, defId, math.floor(count), ti)
	if added > 0 then
		sync(player)
		fireRecompute(player)
	end
	return added
end

local InventoryAddGold: BindableFunction = Instance.new("BindableFunction")
InventoryAddGold.Name = "InventoryAddGold"
InventoryAddGold.Parent = ServerStorage
InventoryAddGold.OnInvoke = function(player: any, amount: any): number
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return 0 end
	if type(amount) ~= "number" then return 0 end
	local s = getOrCreate(player)
	s.gold += math.max(0, math.floor(amount))
	sync(player)
	return s.gold
end

-- ── Action dispatch ──────────────────────────────────────────────────────────

InventoryAction.OnServerInvoke = function(player: Player, action: any): (boolean, string?)
	if type(action) ~= "table" or type(action.type) ~= "string" then
		return false, "Bad action"
	end
	local s = getOrCreate(player)
	local ok, err

	if action.type == "move" then
		if not validRef(s, action.from) or not validRef(s, action.to) then
			return false, "Bad ref"
		end
		ok, err = doMove(s, action.from, action.to)
	elseif action.type == "rightClick" then
		if not validRef(s, action.ref) then return false, "Bad ref" end
		ok, err = doRightClick(s, action.ref)
	elseif action.type == "cycleBank" then
		ok, err = doCycleBank(s, action.bank)
	elseif action.type == "useActive" then
		ok, err = doUseActive(s, action.bank)
	elseif action.type == "setWeapon" then
		-- Select which weapon is "held" (only its stats apply).
		if action.slot ~= "Weapon1" and action.slot ~= "Weapon2" then
			return false, "Bad weapon slot"
		end
		if s.activeWeapon ~= action.slot then
			s.activeWeapon = action.slot
			ok = true
		else
			ok, err = false, "Already active"
		end
	else
		return false, "Unknown action"
	end

	if ok then
		sync(player)
		fireRecompute(player)  -- equip/inventory changed -> refresh the stat panel
	end
	return ok, err
end

-- ── Lifecycle ────────────────────────────────────────────────────────────────

local function onPlayerAdded(player: Player)
	getOrCreate(player)
	-- Sync once the client UI is listening. Character spawn is a reliable "client
	-- scripts are running" signal in this project.
	if player.Character then
		sync(player)
	else
		local conn: RBXScriptConnection? = nil
		conn = player.CharacterAdded:Connect(function()
			sync(player)
			if conn then conn:Disconnect(); conn = nil end
		end)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player)
	state[player] = nil
end)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

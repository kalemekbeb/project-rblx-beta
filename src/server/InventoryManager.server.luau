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
--                      drop      { ref = Ref }   — spill the stack on the floor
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
local InventoryGrid   = require(LobbyShared:WaitForChild("InventoryGrid"))
local Shared          = ReplicatedStorage:WaitForChild("Shared")
-- Server sibling: applies the actual consumable/throwable effects on use.
local ConsumableEffects = require(script.Parent:WaitForChild("Modules"):WaitForChild("ConsumableEffects"))
-- Spawns dropped-item pickups on the dungeon floor (shift+RMB).
local DroppedItem = require(script.Parent:WaitForChild("ModularDungeon"):WaitForChild("DroppedItem"))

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
	-- What's physically in the hands: the active weapon slot, the active slot of a
	-- quick bank, or nothing (holstered via X). Drives the held Tool (SwordGiver).
	heldMode : string,                     -- "weapon" | "bank" | "none"
	heldBank : string,                     -- "A" | "B" (meaningful while heldMode == "bank")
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

-- Thin wrappers over the pure InventoryGrid module (InventoryConfig injected). The
-- logic + its unit tests live in LobbyShared/InventoryGrid; these keep the existing
-- call sites in this file unchanged.
local function findGridSpace(s: InvState, w: number, h: number, ignore: { [number]: boolean }?): number?
	return InventoryGrid.findGridSpace(InventoryConfig, s, w, h, ignore)
end

local function addItemToGrid(s: InvState, defId: string, count: number, targetIndex: number?): number
	return InventoryGrid.addItemToGrid(InventoryConfig, s, defId, count, targetIndex)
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
		heldMode = "weapon", -- spawn with the active weapon drawn
		heldBank = "A",
	}
	-- Equipment: the Dark and Darker "squire" starter kit (base-tier real items).
	-- No Pendant/Ring starters — the new catalogue's necklaces/rings are Treasure.
	s.equip.Helmet     = stack("leather_cap")
	s.equip.Chestplate = stack("padded_tunic")
	s.equip.Pants      = stack("cloth_pants")
	s.equip.Boots      = stack("old_shoes")
	s.equip.Gloves     = stack("leather_gloves")
	s.equip.Weapon1    = stack("arming_sword")
	s.equip.Weapon2    = stack("falchion")
	-- Quick banks: A = heals, B = throwables/light. Counts respect wiki stack sizes.
	s.quick[1] = stack("potion_of_healing", 3)
	s.quick[2] = stack("bandage", 3)
	s.quick[3] = stack("potion_of_protection", 3) -- TEST: draw with key 3, cycle to it
	s.quick[4] = stack("throwing_knife", 2)
	s.quick[5] = stack("torch", 2)
	-- Grid: a few loose items (footprints: knife/bandage/gem 1×1, chalice 1×2)
	s.grid[1]  = stack("throwing_knife", 2)
	s.grid[2]  = stack("bandage", 2)
	s.grid[11] = stack("blue_sapphire")
	s.grid[12] = stack("ruby")
	s.grid[13] = stack("gold_chalice")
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

local function validRef(_s: InvState, ref: any): boolean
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

-- Cell access + move/swap/merge: thin wrappers over the pure InventoryGrid module
-- (logic + unit tests live there; InventoryConfig is injected).
local function getCell(s: InvState, ref: Ref): ItemStack?
	return InventoryGrid.getCell(s, ref)
end

-- Move/swap the item at `from` to `to`. Returns (ok, err).
local function doMove(s: InvState, from: Ref, to: Ref): (boolean, string?)
	return InventoryGrid.doMove(InventoryConfig, s, from, to)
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

-- ── Drop to the dungeon floor (shift+RMB) ────────────────────────────────────
-- Floor CFrame a few studs in front of the player's feet (raycast down to the
-- real floor; falls back to just below the root if nothing is hit).
local function dropCFrameFor(player: Player): CFrame?
	local char = player.Character
	if not char then
		return nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return nil
	end
	local front = hrp.Position + hrp.CFrame.LookVector * 3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char :: Instance }
	params.IgnoreWater = true
	local hit = workspace:Raycast(front + Vector3.new(0, 3, 0), Vector3.new(0, -24, 0), params)
	local y = hit and hit.Position.Y or (hrp.Position.Y - 2.5)
	return CFrame.new(front.X, y, front.Z)
end

-- The world container dropped pickups live under (kept beside the dungeon so a
-- run teardown removes them too).
local function dropContainer(): Instance
	local dungeon = workspace:FindFirstChild("Dungeon")
	local host = dungeon or workspace
	local folder = host:FindFirstChild("DroppedItems")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "DroppedItems"
		folder.Parent = host
	end
	return folder
end

-- Drop the whole stack at `ref` onto the floor as a pickup. The slot is cleared
-- and the item reappears as a ground pickup (E to take it back).
local function doDrop(player: Player, s: InvState, ref: Ref): (boolean, string?)
	local item = getCell(s, ref)
	if not item then
		return false, "Empty"
	end
	local cf = dropCFrameFor(player)
	if not cf then
		return false, "No character"
	end
	if ref.zone == "grid" then
		s.grid[ref.index] = nil
	elseif ref.zone == "quick" then
		s.quick[ref.index] = nil
	elseif ref.zone == "equip" then
		s.equip[ref.index] = nil
	else
		return false, "Bad zone"
	end
	DroppedItem.spawn(dropContainer(), cf, item.defId, item.count)
	return true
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
-- The effect (heal / throw / light / buff) is applied by ConsumableEffects; the
-- stack is only consumed when the effect actually fired, so a full-health heal
-- or an unusable item never wastes a charge.
local function doUseActive(player: Player, s: InvState, bank: string, charge: number?, aim: Vector3?): (boolean, string?)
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
	local ok, err = ConsumableEffects.use(player, item.defId, charge, aim)
	if not ok then
		return false, err
	end
	-- NOTE: effects may yield (drink/wrap animations); re-read the slot in case
	-- the inventory changed mid-sequence, and only then consume.
	local after = s.quick[activeIdx]
	if after and after.defId == item.defId then
		after.count -= 1
		if after.count <= 0 then s.quick[activeIdx] = nil end
	end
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

-- Snapshot a player's entire carried haul (grid + equipped + quick + gold) as a
-- flat, JSON-safe table, used by the ExtractionPortal to pack loot into
-- TeleportData on extraction. Returns { gold, items = { {defId, count}, ... } }.
local InventorySnapshot: BindableFunction = Instance.new("BindableFunction")
InventorySnapshot.Name = "InventorySnapshot"
InventorySnapshot.Parent = ServerStorage
InventorySnapshot.OnInvoke = function(player: any): { gold: number, items: { { defId: string, count: number } } }
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return { gold = 0, items = {} }
	end
	local s = state[player]
	if not s then
		return { gold = 0, items = {} }
	end
	local items: { { defId: string, count: number } } = {}
	local function collect(stackTable: { [any]: ItemStack? })
		for _, it in pairs(stackTable) do
			if it then
				table.insert(items, { defId = it.defId, count = it.count })
			end
		end
	end
	collect(s.grid)
	collect(s.equip)
	collect(s.quick)
	return { gold = s.gold or 0, items = items }
end

-- ── Held-item sync (SwordGiver bridge) ───────────────────────────────────────
-- Server-only event telling SwordGiver what the player physically holds:
--   (player, "weapon", defId)     — the active weapon slot's item (keys 1/2)
--   (player, "consumable", defId) — the active quick-bank slot's item (keys 3/4)
--   (player, nil, nil)            — bare hands (empty slot, or holstered via X)
local HeldItemSync: BindableEvent = Instance.new("BindableEvent")
HeldItemSync.Name = "HeldItemSync"
HeldItemSync.Parent = ServerStorage

local function syncHeld(player: Player, s: InvState)
	if s.heldMode == "weapon" then
		local item = s.equip[s.activeWeapon]
		HeldItemSync:Fire(player, item and "weapon" or nil, item and item.defId or nil)
	elseif s.heldMode == "bank" then
		local idx = if s.heldBank == "B" then s.activeB else s.activeA
		local item = s.quick[idx]
		HeldItemSync:Fire(player, item and "consumable" or nil, item and item.defId or nil)
	else
		HeldItemSync:Fire(player, nil, nil)
	end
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
	elseif action.type == "drop" then
		if not validRef(s, action.ref) then return false, "Bad ref" end
		ok, err = doDrop(player, s, action.ref)
	elseif action.type == "cycleBank" then
		if action.bank ~= "A" and action.bank ~= "B" then
			return false, "Bad bank"
		end
		if s.heldMode ~= "bank" or s.heldBank ~= action.bank then
			-- First press DRAWS the bank's active slot into the hand;
			-- pressing the same key again cycles within the bank.
			s.heldMode = "bank"
			s.heldBank = action.bank
			ok = true
		else
			ok, err = doCycleBank(s, action.bank)
		end
	elseif action.type == "useActive" then
		local charge = if type(action.charge) == "number" then math.clamp(action.charge, 0, 1) else nil
		local aim = if typeof(action.aim) == "Vector3" then action.aim :: Vector3 else nil
		ok, err = doUseActive(player, s, action.bank, charge, aim)
	elseif action.type == "torchMelee" then
		-- LMB bash with a held torch: damage only, never consumes. Valid only
		-- while the torch is actually drawn from a quick bank.
		if s.heldMode ~= "bank" then
			return false, "No torch drawn"
		end
		local idx = if s.heldBank == "B" then s.activeB else s.activeA
		local held = s.quick[idx]
		if not held or held.defId ~= "torch" then
			return false, "No torch drawn"
		end
		return ConsumableEffects.torchMelee(player)
	elseif action.type == "setWeapon" then
		-- Select which weapon is "held" (only its stats apply). Also switches
		-- back to weapon mode when a consumable was drawn.
		if action.slot ~= "Weapon1" and action.slot ~= "Weapon2" then
			return false, "Bad weapon slot"
		end
		if s.activeWeapon ~= action.slot or s.heldMode ~= "weapon" then
			s.activeWeapon = action.slot
			s.heldMode = "weapon"
			ok = true
		else
			-- Already drawn: not a state change, but re-assert the held tool so
			-- pressing the key again restores a missing weapon.
			syncHeld(player, s)
			ok, err = false, "Already active"
		end
	elseif action.type == "holster" then
		-- X: put everything away (weapon or consumable).
		if s.heldMode == "none" then
			ok, err = false, "Already holstered"
		else
			s.heldMode = "none"
			ok = true
		end
	else
		return false, "Unknown action"
	end

	if ok then
		sync(player)
		fireRecompute(player)  -- equip/inventory changed -> refresh the stat panel
		syncHeld(player, s)    -- hands may have changed -> update the held tool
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
	-- Persistent: every (re)spawn re-equips the active inventory weapon (the old
	-- tool dies with the character). Short wait lets the Backpack settle.
	player.CharacterAdded:Connect(function()
		task.wait(0.2)
		local s = state[player]
		if s and player.Parent then
			syncHeld(player, s)
		end
	end)
	if player.Character then
		local s = state[player]
		if s then
			syncHeld(player, s)
		end
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player)
	state[player] = nil
end)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

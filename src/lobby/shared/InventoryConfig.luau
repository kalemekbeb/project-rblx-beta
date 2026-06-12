--!strict
-- InventoryConfig.luau (shared)
-- Data model for the Armour / Weapons / Inventory system: equipment slots, the
-- item taxonomy, the inventory grid dimensions, the quick-action banks, and a
-- demo item catalogue so the UI has something to render before real items exist.
--
-- This file is pure data — no Roblox instances — so it can be required from both
-- the server (InventoryManager, authority) and the client (InventoryUI, render).
-- Behaviour lives in InventoryManager; layout/visuals live in InventoryUI. The
-- only thing shared here is the contract both sides agree on.

local InventoryConfig = {}

-- ── Item categories ──────────────────────────────────────────────────────────
-- Every item belongs to exactly one category. Equipment slots are type-locked
-- to one category (see SLOT_ACCEPTS); "Consumable" items go into quick-action
-- slots and stack. "Gem" and "Treasure" are grid-only (sellable loot — they fit
-- no equip slot and no quick bank).
export type ItemCategory =
	"Helmet" | "Chestplate" | "Pants" | "Boots" | "Gloves"
	| "Pendant" | "Ring" | "Weapon" | "Consumable"
	| "Gem" | "Treasure"

-- ── Equipment slots ──────────────────────────────────────────────────────────
-- Unique slot ids. Rings are two physical slots (left / right hand) that both
-- accept the "Ring" category. Weapons are two slots bound to keys 1 and 2.
InventoryConfig.EQUIP_SLOTS = {
	"Helmet", "Chestplate", "Pants", "Boots", "Gloves",
	"Pendant", "RingLeft", "RingRight",
	"Weapon1", "Weapon2",
} :: { string }

-- Which item category each equip slot accepts. Equipping is type-locked: an item
-- can only drop onto a slot whose accepted category matches the item's category.
InventoryConfig.SLOT_ACCEPTS = {
	Helmet     = "Helmet",
	Chestplate = "Chestplate",
	Pants      = "Pants",
	Boots      = "Boots",
	Gloves     = "Gloves",
	Pendant    = "Pendant",
	RingLeft   = "Ring",
	RingRight  = "Ring",
	Weapon1    = "Weapon",
	Weapon2    = "Weapon",
} :: { [string]: ItemCategory }

-- Slots a category can occupy, in preference order (used by right-click / drag
-- auto-placement). Ring tries left then right; Weapon tries slot 1 then 2.
InventoryConfig.CATEGORY_SLOTS = {
	Helmet     = { "Helmet" },
	Chestplate = { "Chestplate" },
	Pants      = { "Pants" },
	Boots      = { "Boots" },
	Gloves     = { "Gloves" },
	Pendant    = { "Pendant" },
	Ring       = { "RingLeft", "RingRight" },
	Weapon     = { "Weapon1", "Weapon2" },
} :: { [string]: { string } }

-- ── Inventory grid ───────────────────────────────────────────────────────────
InventoryConfig.GRID_WIDTH  = 10
InventoryConfig.GRID_HEIGHT = 5
InventoryConfig.GRID_SLOTS  = InventoryConfig.GRID_WIDTH * InventoryConfig.GRID_HEIGHT -- 50

-- ── Quick-action banks ───────────────────────────────────────────────────────
-- 6 quick slots total, split into two banks of 3. Bank A = quick indices 1-3
-- (cycled by key 3), Bank B = quick indices 4-6 (cycled by key 4). Each bank has
-- one active slot; cycling advances active within the bank and loops.
InventoryConfig.QUICK_SLOTS = 6
InventoryConfig.BANK_A = { 1, 2, 3 } :: { number }
InventoryConfig.BANK_B = { 4, 5, 6 } :: { number }

-- ── Keybinds ─────────────────────────────────────────────────────────────────
-- Centralised so client input handling and any tutorial UI agree.
InventoryConfig.KEYS = {
	Weapon1     = Enum.KeyCode.One,
	Weapon2     = Enum.KeyCode.Two,
	-- Bank B (throwables/torch) cycles on 3; Bank A (heals) cycles on 4.
	CycleBankA  = Enum.KeyCode.Four,
	CycleBankB  = Enum.KeyCode.Three,
	Holster     = Enum.KeyCode.X,
	ToggleInv   = Enum.KeyCode.Tab,
}

-- ── Item definitions ─────────────────────────────────────────────────────────
-- A demo catalogue. `icon` is an emoji/text placeholder (no asset ids yet) shown
-- centred in the slot; `color` tints the slot background slightly so categories
-- read at a glance. `maxStack` only applies to stackable consumables.
export type ItemDef = {
	id        : string,
	name      : string,
	category  : ItemCategory,
	icon      : string,        -- text/emoji placeholder (swap for ImageLabel asset later)
	color     : Color3,        -- subtle slot tint
	stackable : boolean,
	maxStack  : number?,       -- nil = not stackable
	imageId   : string?,       -- optional rbxassetid:// (preferred over icon when set)
	description : string?,     -- wiki effect/flavour text (tooltip)
	damage    : number?,       -- wiki physical base damage (weapons/throwables/torch)
	-- Inventory footprint, in grid cells (width × height). Default 1×1 when nil.
	w : number?,
	h : number?,
	-- Stat-system contribution (Part 2) — summed by StatManager when equipped.
	armorRating    : number?,                    -- Armor Rating from this item
	attributeMods  : { [string]: number }?,      -- flat attribute additions, e.g. { Will = 3 }
	attributeBonus : { [string]: number }?,      -- multiplicative (step 2), e.g. { Will = 0.05 } = +5%
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- ── Item catalogue (bridged from ItemData) ───────────────────────────────────
-- The catalogue is generated at require time from ReplicatedStorage.ItemData —
-- the wiki-sourced item database (real names, uploaded icons, real stats). This
-- module remains the inventory-facing contract (equip categories, footprints,
-- stacking); ItemData remains the single source of truth for item data.
--
-- Headless note: in the lune test harness ItemData isn't reachable, so the
-- pcall fails and ITEMS stays empty — the grid maths below is pure and tests
-- inject their own fake defs.

-- ItemData armor slotType -> equip category.
local ARMOR_SLOT_TO_CATEGORY: { [string]: ItemCategory } = {
	Head = "Helmet",
	Chest = "Chestplate",
	Legs = "Pants",
	Foot = "Boots",
	Hands = "Gloves",
}

-- Subtle slot tints per category (flat darks, no gradients).
local CATEGORY_TINT: { [string]: Color3 } = {
	Helmet = rgb(150, 155, 165),
	Chestplate = rgb(120, 130, 150),
	Pants = rgb(120, 130, 150),
	Boots = rgb(120, 130, 150),
	Gloves = rgb(120, 80, 55),
	Weapon = rgb(140, 145, 155),
	Consumable = rgb(180, 60, 70),
	Gem = rgb(80, 120, 210),
	Treasure = rgb(220, 190, 110),
}

-- The equip-system category for an ItemData def. Shields share the Weapon slots;
-- throwables and utility tools count as Consumable so they work from quick banks.
local function uiCategory(def: any): ItemCategory
	local cat = def.category
	if cat == "Armor" then
		local slot = def.armor and def.armor.slotType
		return ARMOR_SLOT_TO_CATEGORY[slot] or "Chestplate"
	elseif cat == "Weapon" then
		if def.subtype == "Throwable" then
			return "Consumable"
		end
		return "Weapon"
	elseif cat == "Shield" then
		return "Weapon"
	elseif cat == "Consumable" or cat == "Utility" then
		return "Consumable"
	elseif cat == "Gem" then
		return "Gem"
	end
	return "Treasure"
end

-- Grid footprint (w×h cells) for an ItemData def, by category/subtype: armour is
-- 2-wide, two-handers 1×4, one-handers 1×3, daggers 1×2, small loot 1×1.
local function footprintFor(def: any): (number, number)
	local cat, sub, id = def.category, def.subtype, def.id
	if cat == "Armor" then
		local slot = def.armor and def.armor.slotType
		if slot == "Chest" then
			return 2, 3
		end
		return 2, 2
	elseif cat == "Shield" then
		if id == "pavise" then
			return 2, 3
		end
		return 2, 2
	elseif cat == "Weapon" then
		if sub == "Dagger" then
			return 1, 2
		elseif sub == "Throwable" then
			return 1, 1
		elseif sub == "Crossbow" then
			return 2, 3
		elseif sub == "Bow" or sub == "Polearm" or sub == "Staff" then
			return 1, 4
		elseif sub == "Magic" then
			if id == "spellbook" then
				return 2, 2
			end
			return 1, 1 -- crystal ball
		end
		-- Sword / Axe / Mace: hand type decides.
		local twoH = def.weapon and def.weapon.handType == "Two Handed"
		if twoH then
			return 1, 4
		end
		return 1, 3
	elseif cat == "Utility" then
		if id == "torch" then
			return 1, 2
		elseif id == "pickaxe" then
			return 1, 3
		elseif id == "campfire_kit" or id == "hunting_trap" then
			return 2, 2
		end
		return 1, 1
	elseif cat == "Treasure" then
		if id == "gold_bowl" or id == "gold_candelabra" or id == "gold_crown" then
			return 2, 2
		elseif id == "gold_chalice" or id == "silver_chalice" or id == "gold_waterpot"
			or id == "gold_candle_holder" or id == "ceremonial_dagger" then
			return 1, 2
		end
		return 1, 1
	end
	return 1, 1 -- Gem / Consumable / default
end

InventoryConfig.ITEMS = {} :: { ItemDef }
do
	local ok, all = pcall(function()
		local ReplicatedStorage = game:GetService("ReplicatedStorage")
		return require(ReplicatedStorage:WaitForChild("ItemData")).all()
	end)
	if ok and type(all) == "table" then
		-- Stable alphabetical order so UIs and debug listings are deterministic.
		local list: { any } = {}
		for _, def in all :: { [string]: any } do
			table.insert(list, def)
		end
		table.sort(list, function(a, b)
			return a.id < b.id
		end)
		for _, def in list do
			local category = uiCategory(def)
			local w, h = footprintFor(def)
			local stackable = (def.stackSize or 1) > 1
			table.insert(InventoryConfig.ITEMS, {
				id = def.id,
				name = def.displayName,
				category = category,
				icon = "?", -- legacy text fallback; imageId is what renders
				color = CATEGORY_TINT[category] or rgb(140, 140, 150),
				stackable = stackable,
				maxStack = if stackable then def.stackSize else nil,
				imageId = def.icon, -- resolved "rbxassetid://<imageId>" from ItemData
				description = def.description,
				damage = def.weapon and def.weapon.physicalBaseDamage or nil,
				w = w,
				h = h,
				armorRating = def.armorRating,
				attributeMods = def.modifiers,
			})
		end
	end
end

-- id -> ItemDef lookup, built once.
InventoryConfig.byId = {} :: { [string]: ItemDef }
for _, def in ipairs(InventoryConfig.ITEMS) do
	InventoryConfig.byId[def.id] = def
end

-- ── Item instances ───────────────────────────────────────────────────────────
-- What actually lives in slots: a definition id plus a stack count (always 1 for
-- non-stackables). The server holds these; the client receives plain copies.
export type ItemStack = {
	defId : string,
	count : number,
}

-- Convenience: the category of an item stack, or nil if the def is unknown.
function InventoryConfig.categoryOf(stack: ItemStack?): ItemCategory?
	if not stack then return nil end
	local def = InventoryConfig.byId[stack.defId]
	return def and def.category or nil
end

-- True if `stack` (its category) is allowed in equip slot `slotId`.
function InventoryConfig.fitsSlot(stack: ItemStack?, slotId: string): boolean
	if not stack then return false end
	local accepts = InventoryConfig.SLOT_ACCEPTS[slotId]
	if not accepts then return false end
	return InventoryConfig.categoryOf(stack) == accepts
end

-- ── Grid footprint maths (multi-cell items) ──────────────────────────────────
-- The grid is GRID_WIDTH × GRID_HEIGHT cells, addressed by a 1-based index that
-- runs row by row. An item is anchored at its TOP-LEFT cell and covers w×h cells.

-- 1-based index → 0-based (col, row).
function InventoryConfig.gridColRow(index: number): (number, number)
	local i = index - 1
	return i % InventoryConfig.GRID_WIDTH, math.floor(i / InventoryConfig.GRID_WIDTH)
end

-- 0-based (col, row) → 1-based index.
function InventoryConfig.gridIndex(col: number, row: number): number
	return row * InventoryConfig.GRID_WIDTH + col + 1
end

-- The footprint (w×h) of an item's size, defaulting to 1×1 for unknown items.
function InventoryConfig.sizeOf(defId: string): (number, number)
	local def = InventoryConfig.byId[defId]
	if def then
		return def.w or 1, def.h or 1
	end
	return 1, 1
end

-- Cell indices covered by an item anchored (top-left) at `anchorIndex`, or nil if
-- the w×h box would run off the grid edge.
function InventoryConfig.footprintCells(anchorIndex: number, w: number, h: number): { number }?
	local col, row = InventoryConfig.gridColRow(anchorIndex)
	if col + w > InventoryConfig.GRID_WIDTH or row + h > InventoryConfig.GRID_HEIGHT then
		return nil
	end
	local cells = {}
	for dr = 0, h - 1 do
		for dc = 0, w - 1 do
			table.insert(cells, InventoryConfig.gridIndex(col + dc, row + dr))
		end
	end
	return cells
end

return InventoryConfig

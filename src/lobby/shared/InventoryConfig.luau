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
-- slots and stack.
export type ItemCategory =
	"Helmet" | "Chestplate" | "Pants" | "Boots" | "Gloves"
	| "Pendant" | "Ring" | "Weapon" | "Consumable"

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
	CycleBankA  = Enum.KeyCode.Three,
	CycleBankB  = Enum.KeyCode.Four,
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

-- Footprint sizes (w×h cells): armour is bulky (2-wide), weapons are tall
-- 1-wide (dagger 1×2, one-hand sword 1×3, two-hander 1×4), rings/consumables 1×1.
InventoryConfig.ITEMS = {
	-- Armour (armorRating feeds Physical Damage Reduction)
	{ id = "knight_helm",    name = "Knight Helm",     category = "Helmet",     icon = "\u{26D1}", color = rgb(150,155,165), stackable = false, w = 2, h = 2, armorRating = 8 },
	{ id = "iron_chestplate",name = "Iron Chestplate", category = "Chestplate", icon = "\u{1F455}", color = rgb(120,130,150), stackable = false, w = 2, h = 3, armorRating = 30 },
	{ id = "iron_pants",     name = "Iron Greaves",    category = "Pants",      icon = "\u{1F456}", color = rgb(120,130,150), stackable = false, w = 2, h = 3, armorRating = 18 },
	{ id = "iron_boots",     name = "Iron Boots",      category = "Boots",      icon = "\u{1F462}", color = rgb(120,130,150), stackable = false, w = 2, h = 2, armorRating = 10 },
	{ id = "leather_gloves", name = "Leather Gloves",  category = "Gloves",     icon = "\u{1F9E4}", color = rgb(120, 80, 55), stackable = false, w = 2, h = 2, armorRating = 4 },
	-- Jewellery (attribute mods)
	{ id = "gold_pendant",   name = "Gold Pendant",    category = "Pendant",    icon = "\u{1F4FF}", color = rgb(220,190,110), stackable = false, w = 1, h = 1, attributeMods = { Will = 3 } },
	{ id = "ruby_ring",      name = "Ruby Ring",       category = "Ring",       icon = "\u{1F48D}", color = rgb(180, 60, 70), stackable = false, w = 1, h = 1, attributeMods = { Will = 2 } },
	{ id = "silver_ring",    name = "Silver Ring",     category = "Ring",       icon = "\u{1F48D}", color = rgb(190,195,205), stackable = false, w = 1, h = 1, attributeMods = { Knowledge = 2 } },
	-- Weapons (attribute mods while held)
	{ id = "stiletto",       name = "Stiletto",        category = "Weapon",     icon = "\u{1F5E1}", color = rgb(100,100,110), stackable = false, w = 1, h = 2, attributeMods = { Agility = 3 } },
	{ id = "greatsword",     name = "Greatsword",      category = "Weapon",     icon = "\u{2694}",  color = rgb(110,115,125), stackable = false, w = 1, h = 4, attributeMods = { Strength = 5 } },
	{ id = "iron_sword",     name = "Iron Sword",      category = "Weapon",     icon = "\u{1F5E1}", color = rgb(170,175,185), stackable = false, w = 1, h = 3, attributeMods = { Strength = 2 } },
	-- Consumables (stackable, 1×1)
	{ id = "health_potion",  name = "Health Potion",   category = "Consumable", icon = "\u{1F9EA}", color = rgb(180, 60, 70), stackable = true, maxStack = 99, w = 1, h = 1 },
	{ id = "bandage",        name = "Bandage",         category = "Consumable", icon = "\u{1FA79}", color = rgb(220,220,210), stackable = true, maxStack = 99, w = 1, h = 1 },
	{ id = "throwing_knife", name = "Throwing Knife",  category = "Consumable", icon = "\u{1F52A}", color = rgb(160,165,175), stackable = true, maxStack = 99, w = 1, h = 1 },
	{ id = "torch",          name = "Torch",           category = "Consumable", icon = "\u{1F526}", color = rgb(230,160, 70), stackable = true, maxStack = 99, w = 1, h = 1 },
} :: { ItemDef }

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

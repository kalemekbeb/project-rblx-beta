--!strict
-- Types.luau (ModuleScript)
-- Shared type definitions for a single item entry. EVERY category module
-- (Gems, Weapons, Armor, Consumables, Misc) returns a `{ [string]: ItemDef }`
-- conforming to this schema, so entries stay consistent across files and the
-- UI/spawn layers can rely on one shape.
--
-- Field sourcing: all gameplay numbers come from the Dark and Darker wiki
-- (darkanddarker.wiki.spellsandguns.com). Never invent values — if the wiki
-- lacks a field, leave it nil / empty.

local Types = {}

-- Dark and Darker rarity ladder. Some items (notably gems) exist across several
-- rarities at once, so `rarity` may be a single value OR a list.
export type Rarity = "Poor" | "Common" | "Uncommon" | "Rare" | "Epic" | "Legend" | "Unique"

export type Category =
	"Gem"
	| "Weapon"
	| "Armor"
	| "Shield"
	| "Jewelry"
	| "Consumable"
	| "Utility"
	| "Treasure"
	| "Misc"

-- Weapon combat stats (present only on category == "Weapon"/"Shield"). Fields are
-- provisional until the first weapon page is scraped during the bulk pass, at
-- which point the exact wiki field set gets locked in.
export type WeaponStats = {
	physicalBaseDamage: number?, -- "Physical Base Weapon Damage" (base/tier value)
	magicBaseDamage: number?,    -- "Magical Base Weapon Damage" when present
	gearMagicalDamage: number?,  -- "Gear Magical Damage" flat bonus (casters)
	armorPenetration: number?,   -- "Armor Penetration" %, when present
	magicalPenetration: number?, -- "Magical Penetration" %, when present
	moveSpeed: number?,          -- "Move Speed" modifier, e.g. -20
	quiverSize: number?,         -- "Quiver Size" for bows/crossbows
	weaponType: string?,         -- "Sword", "Axe", "Mace", "Polearm, Axe", ...
	slotType: string?,           -- "Main-Hand", "Off-Hand", "Two-Hand"
	handType: string?,           -- "One Handed" / "Two Handed"
	requiredClass: { string }?,  -- classes allowed to equip
}

-- Armor defensive stats (present on category == "Armor"). Attribute bonuses
-- (Strength, Agility, Will, Knowledge, Magical Power, Memory Capacity Add, ...)
-- live in the item's `modifiers` map, not here.
export type ArmorStats = {
	armorType: string?,                 -- "Plate" / "Cloth" / "Leather"
	slotType: string?,                  -- "Head" / "Chest" / "Hands" / "Legs" / "Feet"
	moveSpeed: number?,                 -- "Move Speed" modifier
	magicalResistance: number?,         -- "Magical Resistance"
	projectileDamageReduction: number?, -- "Projectile Damage Reduction" %
	headshotDamageReduction: number?,   -- "Headshot Damage Reduction" %
	requiredClass: { string }?,         -- classes allowed to equip
}

-- A complete, data-driven item definition.
export type ItemDef = {
	-- ── Identity ──────────────────────────────────────────────────────────────
	id: string,             -- snake_case unique key (also the table key)
	displayName: string,    -- wiki display name, e.g. "Blue Sapphire"
	category: Category,
	subtype: string?,       -- finer type, e.g. "Dagger", "Helmet", "Gem"

	-- ── Icon binding ──────────────────────────────────────────────────────────
	icon: string,           -- default/representative rbxassetid:// ("rbxassetid://0" until uploaded)
	iconSource: string,     -- default source PNG basename, e.g. "Item_Icon_BlueSapphire"
	                        -- (the upload pass fills `icon`/`icons` by resolving sources)
	-- Rarity-tiered items (weapons/shields with _0.._5 icons) carry a per-rarity
	-- icon map; UI uses icons[rarity] when present, else falls back to `icon`.
	-- Tier-suffix -> rarity convention: 0=Poor 1=Common 2=Uncommon 3=Rare 4=Epic
	-- 5=Legend (Unique uses bespoke art, not in the _0.._5 set).
	icons: { [string]: string }?,       -- rarity name -> rbxassetid
	iconSources: { [string]: string }?, -- rarity name -> source PNG basename

	-- ── Economy / inventory ───────────────────────────────────────────────────
	stackSize: number,      -- max per stack ("Stack Size" on the wiki)
	sellPrice: number?,     -- gold to The Collector ("Sell Price")

	-- ── Classification ────────────────────────────────────────────────────────
	rarity: (Rarity | { Rarity })?, -- single, or a list for multi-rarity items (gems)
	description: string?,           -- flavour text from the wiki
	dropSources: { string },        -- currently [] — wiki "Dropped By" is disabled site-wide

	-- ── Type-specific (present per category) ──────────────────────────────────
	armorRating: number?,            -- armor / shield: "Armor Rating"
	weapon: WeaponStats?,            -- weapons / shields: combat stats
	armor: ArmorStats?,              -- armor: defensive stats
	modifiers: { [string]: number }?, -- attribute bonuses (gear) / enchant effects (gems)
}

-- A category module's exported shape.
export type ItemTable = { [string]: ItemDef }

return Types

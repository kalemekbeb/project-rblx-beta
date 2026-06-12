--!strict
-- Weapons.luau (ModuleScript) — DATA ONLY
-- Weapon definitions. Stats sourced from the Dark and Darker wiki
-- (darkanddarker.wiki.spellsandguns.com). Tiered weapons collapse into ONE entry
-- with a per-rarity icon map (see Types: tier-suffix -> rarity convention).
-- Combat numbers are the wiki's base values.

local Types = require(script.Parent.Types)

-- Per-rarity icon-source map from a base name + the rarity tiers that have icon
-- files (suffix order: Poor,Common,Uncommon,Rare,Epic,Legend = 0..5).
local TIER_ORDER = { "Poor", "Common", "Uncommon", "Rare", "Epic", "Legend" }
local ALL_TIERS = { 0, 1, 2, 3, 4, 5 }
local function tierIcons(base: string, tiers: { number }): ({ [string]: string }, { string })
	local sources: { [string]: string } = {}
	local rarities: { string } = {}
	for _, n in tiers do
		local rarity = TIER_ORDER[n + 1]
		if rarity then
			sources[rarity] = base .. "_" .. tostring(n)
			table.insert(rarities, rarity)
		end
	end
	return sources, rarities
end

-- Build a tiered weapon entry. `tiers` defaults to all six (0..5).
local function weapon(
	id: string,
	name: string,
	subtype: string,
	iconBase: string,
	stats: Types.WeaponStats,
	description: string,
	tiers: { number }?
): Types.ItemDef
	local sources, rarities = tierIcons(iconBase, tiers or ALL_TIERS)
	return {
		id = id,
		displayName = name,
		category = "Weapon",
		subtype = subtype,
		icon = "rbxassetid://0",            -- resolved by init from iconSource
		iconSource = sources["Common"] or (iconBase .. "_0"),
		icons = {},                          -- resolved by init from iconSources
		iconSources = sources,
		stackSize = 1,
		rarity = rarities,
		description = description,
		dropSources = {},
		weapon = stats,
	}
end

-- Build a tiered shield entry (category "Shield"): armorRating up top, the rest
-- of the off-hand stats in the weapon block. All shields have the full 0..5 set.
local function shield(
	id: string,
	name: string,
	iconBase: string,
	armorRating: number,
	stats: Types.WeaponStats,
	description: string
): Types.ItemDef
	local sources, rarities = tierIcons(iconBase, ALL_TIERS)
	return {
		id = id,
		displayName = name,
		category = "Shield",
		subtype = "Shield",
		icon = "rbxassetid://0",
		iconSource = sources["Common"] or (iconBase .. "_0"),
		icons = {},
		iconSources = sources,
		stackSize = 1,
		rarity = rarities,
		description = description,
		dropSources = {},
		armorRating = armorRating,
		weapon = stats,
	}
end

-- Build a single-icon weapon (no _0..5 tier art in the icon set; the item still
-- has rarities in-game, we just have one icon for it). `stackSize` defaults to 1.
local function weaponSingle(
	id: string,
	name: string,
	subtype: string,
	iconSource: string,
	stats: Types.WeaponStats,
	description: string,
	stackSize: number?
): Types.ItemDef
	return {
		id = id,
		displayName = name,
		category = "Weapon",
		subtype = subtype,
		icon = "rbxassetid://0",
		iconSource = iconSource,
		stackSize = stackSize or 1,
		description = description,
		dropSources = {},
		weapon = stats,
	}
end

local Weapons: Types.ItemTable = {
	["arming_sword"] = weapon("arming_sword", "Arming Sword", "Sword", "Item_Icon_Armingsword", {
		physicalBaseDamage = 27, moveSpeed = -20, weaponType = "Sword",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Ranger", "Bard" },
	}, "A thin blade with leather bindings, supporting a firm grip for hasty attacks that feel light to the hand."),

	["longsword"] = weapon("longsword", "Longsword", "Sword", "Item_Icon_Longsword", {
		physicalBaseDamage = 36, moveSpeed = -30, weaponType = "Sword",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Fighter", "Warlock", "Sorcerer" },
	}, "A very long blade crafted from durable metal with a staunch hilt, heavy yet still feels nimble in your grasp."),

	["zweihander"] = weapon("zweihander", "Zweihander", "Sword", "Item_Icon_Zweihander", {
		physicalBaseDamage = 39, moveSpeed = -40, weaponType = "Sword",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Fighter", "Barbarian", "Warlock" },
	}, "The sheer weight and length of this mighty double-edge blade can be felt pulling on you as you swing."),

	["falchion"] = weapon("falchion", "Falchion", "Sword", "Item_Icon_Falchion", {
		physicalBaseDamage = 33, moveSpeed = -25, weaponType = "Sword",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Bard", "Warlock", "Sorcerer" },
	}, "A curved iron blade and broad hilt, the curvature of the blade is foreign and enigmatic."),

	["rapier"] = weapon("rapier", "Rapier", "Sword", "Item_Icon_Rapier", {
		physicalBaseDamage = 22, moveSpeed = -15, weaponType = "Sword",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Ranger", "Rogue", "Bard" },
	}, "A slender but sharp blade crafted with a protective hand guard. Effective at both cutting and thrusting."),

	["bardiche"] = weapon("bardiche", "Bardiche", "Polearm", "Item_Icon_Bardiche", {
		physicalBaseDamage = 44, moveSpeed = -45, weaponType = "Polearm, Axe",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Barbarian", "Warlock" },
	}, "Crafted with a light wooden base that grows wider in order to support an oversized, curved metal blade nailed to it's head."),

	["felling_axe"] = weapon("felling_axe", "Felling Axe", "Axe", "Item_Icon_FellingAxe", {
		physicalBaseDamage = 38, moveSpeed = -30, weaponType = "Axe",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Barbarian" },
	}, "Forged with aged wood and sturdy metal, it's rigid blade can cut through most surface."),

	["flanged_mace"] = weapon("flanged_mace", "Flanged Mace", "Mace", "Item_Icon_FlangedMace", {
		physicalBaseDamage = 32, armorPenetration = 15, moveSpeed = -20, weaponType = "Mace",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Cleric", "Druid" },
	}, "A slow and heavy mace designed with crown-shaped blunt edges, supporting even reckless swings."),

	["war_maul"] = weapon("war_maul", "War Maul", "Mace", "Item_Icon_WarMaul", {
		physicalBaseDamage = 42, armorPenetration = 20, moveSpeed = -50, weaponType = "Mace",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Barbarian", "Cleric" },
	}, "Only the sturdiest wooden hilt could sustain the giant metal slab on top. The weight of this maul can be felt in every swing."),

	["crystal_sword"] = weapon("crystal_sword", "Crystal Sword", "Sword", "Item_Icon_CrystalSword", {
		physicalBaseDamage = 13, magicBaseDamage = 14, moveSpeed = -25, weaponType = "MagicStuff, Sword",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Wizard", "Warlock", "Sorcerer" },
	}, "An enigma to what materials this blade is composed of, allowing magic to flow through it."),

	["recurve_bow"] = weapon("recurve_bow", "Recurve Bow", "Bow", "Item_Icon_RecurveBow", {
		physicalBaseDamage = 25, armorPenetration = 5, moveSpeed = -40, quiverSize = 8, weaponType = "Bow",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Ranger" },
	}, "Crafted with bends, striking a balance between speed and accuracy, capable of dispatching enemies from afar."),

	["windlass_crossbow"] = weapon("windlass_crossbow", "Windlass Crossbow", "Crossbow", "Item_Icon_WindlassCrossbow", {
		physicalBaseDamage = 37, armorPenetration = 40, moveSpeed = -50, quiverSize = 1, weaponType = "Crossbow",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Ranger" },
	}, "Crafted with added metal around it's wooden bend for a more stable shot, requiring a bit of effort to reload."),

	["wizard_staff"] = weapon("wizard_staff", "Magic Staff", "Staff", "Item_Icon_WizardStaff", {
		physicalBaseDamage = 29, gearMagicalDamage = 4, magicalPenetration = 15, moveSpeed = -20, weaponType = "Staff, MagicStuff",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Wizard", "Cleric", "Warlock", "Druid", "Sorcerer" },
	}, "A staff carefully crafted with spiraling branches from a magical tree that encase an enchanted orb."),

	["spellbook"] = weapon("spellbook", "Spellbook", "Magic", "Item_Icon_SpellBook", {
		physicalBaseDamage = 18, gearMagicalDamage = 1, magicalPenetration = 5, moveSpeed = -10, weaponType = "MagicStuff",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Wizard", "Cleric", "Warlock", "Druid", "Sorcerer" },
	}, "Crafted from engraved leather bindings and pages etched with magical ancient runes and markings."),

	["rondel_dagger"] = weapon("rondel_dagger", "Rondel Dagger", "Dagger", "Item_Icon_RondelDagger", {
		physicalBaseDamage = 16, armorPenetration = 7, moveSpeed = -10, weaponType = "Dagger",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Wizard", "Rogue", "Bard", "Druid" },
	}, "An elegant weapon with one of the sharpest points that can pierce even the most sturdy armor."),

	["hatchet"] = weapon("hatchet", "Hatchet", "Axe", "Item_Icon_Hatchet", {
		physicalBaseDamage = 27, moveSpeed = -20, weaponType = "Axe",
		slotType = "Off-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Barbarian" },
	}, "Compact in size and balanced weight makes it easy to wield for both utility and combat purposes."),

	-- Only a tier-0 icon exists for these (no _1.._5 art in the set).
	["quarterstaff"] = weapon("quarterstaff", "Quarterstaff", "Staff", "Item_Icon_Quarterstaff", {
		physicalBaseDamage = 35, armorPenetration = 5, moveSpeed = -30, weaponType = "Mace, Staff",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Barbarian", "Wizard", "Cleric", "Warlock", "Druid", "Sorcerer" },
	}, "Crafted from hardwood, this long shaft is a traditional and reliable weapon and tool.", { 0 }),

	["kris_dagger"] = weapon("kris_dagger", "Kris Dagger", "Dagger", "Item_Icon_KrisDagger", {
		physicalBaseDamage = 16, moveSpeed = -10, weaponType = "Dagger",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Rogue", "Warlock" },
	}, "A wavy blade that causes multiple jagged wounds with every stab. It's handle, also curved for a better grip.", { 0 }),

	["stiletto_dagger"] = weapon("stiletto_dagger", "Stiletto Dagger", "Dagger", "Item_Icon_StilettoDagger", {
		physicalBaseDamage = 17, armorPenetration = 7, moveSpeed = -10, weaponType = "Dagger",
		slotType = "Off-Hand", handType = "One Handed",
		requiredClass = { "Rogue" },
	}, "A slim and subtle assassination weapon with a thick, sturdy hilt that allows for masterful combat techniques.", { 0 }),

	-- ── Shields ─────────────────────────────────────────────────────────────────
	["buckler"] = shield("buckler", "Buckler", "Item_Icon_Buckler", 17, {
		moveSpeed = -10, weaponType = "Shield", slotType = "Off-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Cleric", "Bard" },
	}, "A small shield with a handle located directly behind the boss, guarding oneself in close-quarter combat."),

	["heater_shield"] = shield("heater_shield", "Heater Shield", "Item_Icon_HeaterShield", 20, {
		moveSpeed = -18, weaponType = "Shield", slotType = "Off-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Cleric", "Warlock" },
	}, "Made from attenuated wood overlaid with leather, providing more defenses and stability against brunt attacks."),

	["pavise"] = shield("pavise", "Pavise", "Item_Icon_Pavise", 30, {
		moveSpeed = -50, weaponType = "Shield", slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Fighter", "Ranger" },
	}, "An extremely large shield with a prominent ridge crafted in it's center, offering maximum protection."),

	["round_shield"] = shield("round_shield", "Round Shield", "Item_Icon_RoundShield", 20, {
		moveSpeed = -13, weaponType = "Shield", slotType = "Off-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Cleric", "Barbarian" },
	}, "A medium sized round wooden shield with leather accents, versatile and impactful in the users hand."),

	-- ── Single-icon weapons (one icon in the set; rarities still apply in-game) ──
	["battle_axe"] = weaponSingle("battle_axe", "Battle Axe", "Axe", "Item_Icon_BattleAxe", {
		physicalBaseDamage = 43, moveSpeed = -30, weaponType = "Axe",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Fighter", "Barbarian" },
	}, "An axe with a strong wooden hilt and a single blade embedded deeply in the wood."),

	["halberd"] = weaponSingle("halberd", "Halberd", "Polearm", "Item_Icon_Halberd", {
		physicalBaseDamage = 45, moveSpeed = -50, weaponType = "Polearm",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Fighter", "Warlock" },
	}, "A two handed pole-arm with a long reach, devised with an axe blade containing a sharp spike firmly fasted to the end."),

	["spear"] = weaponSingle("spear", "Spear", "Polearm", "Item_Icon_Spear", {
		physicalBaseDamage = 34, moveSpeed = -40, weaponType = "Polearm",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Fighter", "Druid" },
	}, "Constructed by melding a piercing metal tip to a strong wooden pole, giving it a long deadly reach."),

	["longbow"] = weaponSingle("longbow", "Longbow", "Bow", "Item_Icon_Longbow", {
		physicalBaseDamage = 31, armorPenetration = 10, moveSpeed = -50, quiverSize = 6, weaponType = "Bow",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Ranger" },
	}, "Carved from yew wood with reinforced leather binds for steady gripping. It strikes from long distances with accuracy."),

	["crossbow"] = weaponSingle("crossbow", "Crossbow", "Crossbow", "Item_Icon_CrossBow", {
		physicalBaseDamage = 33, armorPenetration = 30, moveSpeed = -50, quiverSize = 1, weaponType = "Crossbow",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Fighter", "Ranger", "Wizard", "Bard" },
	}, "A powerful mechanical weapon, a single-shot crossbow with a crank that's very abrasive to the hand."),

	["horsemans_axe"] = weaponSingle("horsemans_axe", "Horseman's Axe", "Axe", "Item_Icon_HorsemansAxe", {
		physicalBaseDamage = 28, moveSpeed = -22, weaponType = "Axe",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Fighter", "Barbarian" },
	}, "A nimble axe, forged with a thin hilt that makes it suitable for one hand, enabling mobility in battle."),

	["morning_star"] = weaponSingle("morning_star", "Morning Star", "Mace", "Item_Icon_Morningstar", {
		physicalBaseDamage = 32, armorPenetration = 15, moveSpeed = -25, weaponType = "Mace",
		slotType = "Main-Hand", handType = "One Handed",
		requiredClass = { "Cleric", "Druid" },
	}, "Heavy to the hand, the sharpened spikes of this morningstar are perfect for bludgeoning attacks."),

	-- Throwables (Utility slot, stack 2).
	["throwing_knife"] = weaponSingle("throwing_knife", "Throwing Knife", "Throwable", "Item_Icon_ThrowingKnife", {
		physicalBaseDamage = 10, moveSpeed = -10, weaponType = "Dagger",
		slotType = "Utility", handType = "Two Handed",
		requiredClass = { "Rogue", "Wizard", "Bard" },
	}, "Meticulously crafted sharp knives that can be thrown from a distance and pierce through even plate armor.", 2),

	["francisca_axe"] = weaponSingle("francisca_axe", "Francisca Axe", "Throwable", "Item_Icon_FranciscaAxe", {
		physicalBaseDamage = 12, moveSpeed = -10, weaponType = "Axe",
		slotType = "Utility", handType = "Two Handed",
		requiredClass = { "Barbarian", "Fighter", "Bard" },
	}, "A Lightweight small throwing axe that can take out enemies from a distance.", 2),

	["survival_bow"] = weaponSingle("survival_bow", "Survival Bow", "Bow", "Item_Icon_SurvivalBow", {
		physicalBaseDamage = 17, moveSpeed = -30, quiverSize = 10, weaponType = "Bow",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Ranger", "Bard" },
	}, "This fast and lightweight wooden bow was improvised by adventurers for survival."),

	["double_axe"] = weaponSingle("double_axe", "Double Axe", "Axe", "Item_Icon_DoubleAxe", {
		physicalBaseDamage = 44, moveSpeed = -35, weaponType = "Axe",
		slotType = "Main-Hand", handType = "Two Handed",
		requiredClass = { "Barbarian" },
	}, "This heavy formidable weapon is capable of delivering devastating blows from both ends."),

	["crystal_ball"] = weaponSingle("crystal_ball", "Crystal Ball", "Magic", "Item_Icon_CrystalBall", {
		gearMagicalDamage = 3, magicalPenetration = 10, moveSpeed = -15, weaponType = "MagicStuff",
		slotType = "Off-Hand", handType = "One Handed",
		requiredClass = { "Wizard", "Warlock", "Druid", "Sorcerer" },
	}, "A dense glass ball made of mysterious origins, able to harness and focus magical energy."),

	-- Castillon Dagger: tiered, but its icon files use a custom suffix scheme
	-- (_0001/1001/2001/3001/5001 = Poor/Common/Uncommon/Rare/Legend; no Epic art).
	["castillon_dagger"] = {
		id = "castillon_dagger",
		displayName = "Castillon Dagger",
		category = "Weapon",
		subtype = "Dagger",
		icon = "rbxassetid://0",
		iconSource = "Item_Icon_CastillonDagger_1001",
		icons = {},
		iconSources = {
			Poor = "Item_Icon_CastillonDagger_0001",
			Common = "Item_Icon_CastillonDagger_1001",
			Uncommon = "Item_Icon_CastillonDagger_2001",
			Rare = "Item_Icon_CastillonDagger_3001",
			Legend = "Item_Icon_CastillonDagger_5001",
		},
		stackSize = 1,
		rarity = { "Poor", "Common", "Uncommon", "Rare", "Legend" },
		description = "Crafted with a fine blade narrowing to a sharp point. The hilts riveted design ensuring a firm grip.",
		dropSources = {},
		weapon = {
			physicalBaseDamage = 20, moveSpeed = -10, weaponType = "Dagger",
			slotType = "Off-Hand", handType = "One Handed",
			requiredClass = { "Rogue", "Fighter", "Bard", "Druid" },
		},
	},
}

return Weapons

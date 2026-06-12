--!strict
-- Armor.luau (ModuleScript) — DATA ONLY
-- Armor definitions. Stats sourced from the Dark and Darker wiki
-- (darkanddarker.wiki.spellsandguns.com). Most armor icons are single-art (no
-- _0..5 tiers), so entries store one iconSource. Attribute bonuses go in
-- `modifiers`; defensive numbers in `armor`; Armor Rating up top.

local Types = require(script.Parent.Types)

-- Single-icon armor piece. `modifiers` is the attribute-bonus map (may be nil).
local function armor(
	id: string,
	name: string,
	iconSource: string,
	armorRating: number,
	stats: Types.ArmorStats,
	modifiers: { [string]: number }?,
	description: string
): Types.ItemDef
	return {
		id = id,
		displayName = name,
		category = "Armor",
		subtype = stats.slotType,
		icon = "rbxassetid://0",
		iconSource = iconSource,
		stackSize = 1,
		description = description,
		dropSources = {},
		armorRating = armorRating,
		armor = stats,
		modifiers = modifiers,
	}
end

local Armor: Types.ItemTable = {
	["armet"] = armor("armet", "Armet", "Item_Icon_Armet", 48, {
		armorType = "Plate", slotType = "Head", moveSpeed = -7,
		projectileDamageReduction = 2.1, headshotDamageReduction = 28,
		requiredClass = { "Fighter" },
	}, { Strength = 1 }, "Molded heavy movable face and cheek plate armor, fully protecting the head from blows."),

	["chaperon"] = armor("chaperon", "Chaperon", "Item_Icon_Chaperon", 23, {
		armorType = "Cloth", slotType = "Head", moveSpeed = -2,
		magicalResistance = 20, headshotDamageReduction = 10,
		requiredClass = { "Cleric", "Sorcerer" },
	}, { Will = 1 }, "A cloth hood favored by the faithful and the arcane."),

	["doublet"] = armor("doublet", "Doublet", "Item_Icon_Doublet", 44, {
		armorType = "Cloth", slotType = "Chest", moveSpeed = -4,
		requiredClass = { "Rogue", "Ranger", "Fighter" },
	}, { Dexterity = 1 }, "Lightweight and breathable. Typically favored by those who prefer to blend in."),

	["frock"] = armor("frock", "Frock", "Item_Icon_Frock", 42, {
		armorType = "Cloth", slotType = "Chest", moveSpeed = -4, magicalResistance = 25,
		requiredClass = { "Wizard", "Cleric", "Warlock", "Druid", "Sorcerer" },
	}, { Knowledge = 1 }, "Made with broadcloth, a much heavier wool. Humble and modest."),

	["gjermundbu"] = armor("gjermundbu", "Gjermundbu", "Item_Icon_Gjermundbu", 35, {
		armorType = "Plate", slotType = "Head", moveSpeed = -4,
		magicalResistance = 15, projectileDamageReduction = 1.2, headshotDamageReduction = 17,
		requiredClass = { "Barbarian" },
	}, { Vigor = 1 }, "Reinforced metal that cover most of the head and face, transitioning to flexible chainmail for lower half."),

	["wizard_hat"] = armor("wizard_hat", "Wizard Hat", "Item_Icon_WizardHat", 20, {
		armorType = "Cloth", slotType = "Head", moveSpeed = -2, headshotDamageReduction = 10,
		requiredClass = { "Wizard", "Warlock" },
	}, { ["Magical Power"] = 1, ["Memory Capacity Add"] = 3 }, "\u{201C}The taller the wizard hat the more superior the wizard.\u{201D} - Wizard in the Sky."),

	["ranger_hood"] = armor("ranger_hood", "Ranger Hood", "Item_Icon_RangerHood", 25, {
		armorType = "Cloth", slotType = "Head", moveSpeed = -2, headshotDamageReduction = 10,
		requiredClass = { "Ranger" },
	}, { Agility = 1 }, "Lightweight and breathable, cut to hug the head and protect from the elements."),

	["rogue_cowl"] = armor("rogue_cowl", "Rogue Cowl", "Item_Icon_RogueCowl", 25, {
		armorType = "Cloth", slotType = "Head", moveSpeed = -2, headshotDamageReduction = 10,
		requiredClass = { "Rogue" },
	}, { Agility = 1 }, "Crafted with dark cloth, cut to obscure the face of those who lurk in the shadows."),

	["oracle_robe"] = armor("oracle_robe", "Oracle Robe", "Item_Icon_OracleRobe", 47, {
		armorType = "Cloth", slotType = "Chest", moveSpeed = -4, magicalResistance = 25,
		requiredClass = { "Wizard", "Cleric", "Warlock", "Druid", "Sorcerer" },
	}, { Knowledge = 1 }, "Layers of light delicate fabrics, some dyed others embordered with intricate gold designs, wrapped in a silk sash."),

	["mystic_vestments"] = armor("mystic_vestments", "Mystic Vestments", "Item_Icon_MysticVestments", 46, {
		armorType = "Cloth", slotType = "Chest", moveSpeed = -4, magicalResistance = 25,
		requiredClass = { "Wizard", "Cleric", "Warlock", "Druid" },
	}, { Will = 1 }, "Perfect attire for any mystic, cozy and functional, all while maintaining the mysterious vibe."),

	-- ── Legs / Feet / Hands / more chest ────────────────────────────────────────
	["heavy_boots"] = armor("heavy_boots", "Heavy Boots", "Item_Icon_HeavyBoots", 33, {
		armorType = "Leather", slotType = "Foot", moveSpeed = 5,
	}, { Strength = 1 }, "Heavy duty boots lined with thick wooly fur, that can help the wearer overcome hurdles or stand firm and strong."),

	["heavy_leather_leggings"] = armor("heavy_leather_leggings", "Heavy Leather Leggings", "Item_Icon_HeavyLeatherLeggings", 60, {
		armorType = "Leather", slotType = "Legs", moveSpeed = -6,
	}, { Vigor = 1 }, "Made using a much thicker, heavier leather. Added protection over the knees."),

	["leather_leggings"] = armor("leather_leggings", "Leather Leggings", "Item_Icon_LeatherLeggings", 43, {
		armorType = "Leather", slotType = "Legs", moveSpeed = -4,
	}, { Will = 1 }, "Crafted using rough leathers, shaped and sewn to fit the body comfortably."),

	["laced_turnshoe"] = armor("laced_turnshoe", "Laced Turnshoe", "Item_Icon_LacedTurnshoe", 14, {
		armorType = "Leather", slotType = "Foot", moveSpeed = 7,
	}, { Agility = 1 }, "Thick hide shoes, topped with laces for a secure fit."),

	["lightfoot_boots"] = armor("lightfoot_boots", "Lightfoot Boots", "Item_Icon_LightfootBoots", 3, {
		armorType = "Leather", slotType = "Foot", moveSpeed = 7,
	}, nil, "Made with light durable leather, allowing one to move swiftly through a variety of obstacles."),

	["loose_trousers"] = armor("loose_trousers", "Loose Trousers", "Item_Icon_LooseTrousers", 20, {
		armorType = "Cloth", slotType = "Legs", moveSpeed = -2,
	}, { Agility = 1 }, "Extremely light, soft breathable canvas cotton trousers."),

	["rugged_boots"] = armor("rugged_boots", "Rugged Boots", "Item_Icon_RuggedBoots", 25, {
		armorType = "Leather", slotType = "Foot", moveSpeed = 6,
	}, { Vigor = 1 }, "Crafted with thick leather and lined with warm compact fur."),

	-- NB: this icon filename uses the "Icom" typo from the source set.
	["riveted_gloves"] = armor("riveted_gloves", "Riveted Gloves", "Item_Icom_RivetedGloves", 17, {
		armorType = "Leather", slotType = "Hands",
	}, { Strength = 1 }, "Gloves lined with the softest mink fur, reinforced leather with wrist bracing to ensure a steady grip."),

	["rawhide_gloves"] = armor("rawhide_gloves", "Rawhide Gloves", "Item_Icon_RawhideGloves", 16, {
		armorType = "Leather", slotType = "Hands",
	}, { Knowledge = 1, Resourcefulness = 1 }, "Buttery soft lambskin leather, toasty warm all while leaving no fingerprints behind."),

	["northern_full_tunic"] = armor("northern_full_tunic", "Northern Full Tunic", "Item_Icon_NorthernFullTunic", 100, {
		armorType = "Leather", slotType = "Chest", moveSpeed = -10, magicalResistance = 10,
		requiredClass = { "Barbarian" },
	}, { Dexterity = 1 }, "When functionality meets comfort you get a soft tunic with closely weaved chainmail vest on top."),

	["marauder_outfit"] = armor("marauder_outfit", "Marauder Outfit", "Item_Icon_MarauderOutfit", 67, {
		armorType = "Leather", slotType = "Chest", moveSpeed = -6,
		requiredClass = { "Rogue", "Warlock" },
	}, { Agility = 1 }, "Rugged layered leathers favored by those who take what they want."),

	["regal_gambeson"] = armor("regal_gambeson", "Regal Gambeson", "Item_Icon_RegalGambeson", 80, {
		armorType = "Cloth", slotType = "Chest", moveSpeed = -8,
	}, { Vigor = 1 }, "Beautifully dyed quilting wool with smooth leather straps ensuring a good fit."),

	["templar_armor"] = armor("templar_armor", "Templar Armor", "Item_Icon_TemplarArmor", 81, {
		armorType = "Plate", slotType = "Chest", moveSpeed = -9, magicalResistance = 20,
		requiredClass = { "Fighter", "Cleric" },
	}, { Will = 1 }, "A brilliant blend of plate and cloth armor, helping to protect against physical and magic attacks."),

	["dark_plate_armor"] = armor("dark_plate_armor", "Dark Plate Armor", "Item_Icon_DarkPlateArmor", 101, {
		armorType = "Plate", slotType = "Chest", moveSpeed = -11, magicalResistance = 32, projectileDamageReduction = 3.5,
		requiredClass = { "Fighter" },
	}, { Vigor = 1 }, "This fashionable dark plate armor is heavy and strong, good against physical as well as magical attacks."),

	-- ── Set pieces (icon names differ from wiki item names; mapped where confident) ──
	["plate_pants"] = armor("plate_pants", "Plate Pants", "Item_Icon_PlateArmor_Pants", 75, {
		armorType = "Plate", slotType = "Legs", moveSpeed = -8, magicalResistance = -5, projectileDamageReduction = 2.5,
		requiredClass = { "Fighter", "Cleric" },
	}, { Strength = 1 }, "Extremely heavy, compromising speed for extra protection."),

	["plate_boots"] = armor("plate_boots", "Plate Boots", "Item_Icon_PlateArmor_Boots", 42, {
		armorType = "Plate", slotType = "Foot", moveSpeed = 4, magicalResistance = -5, projectileDamageReduction = 1.8,
		requiredClass = { "Fighter", "Cleric" },
	}, { Vigor = 1 }, "Provides heavy physical protection, but definitely harder to sneak around in."),

	["padded_tunic"] = armor("padded_tunic", "Padded Tunic", "Item_Icon_Gambeson_Chest", 58, {
		armorType = "Cloth", slotType = "Chest", moveSpeed = -5,
	}, { Strength = 1 }, "Made from quilting wool, offering padded layers of protection. The flexible soft armor allows for mobility with ease."),

	-- Plate set (icon names PlateArmor_*)
	["visored_barbuta_helm"] = armor("visored_barbuta_helm", "Visored Barbuta Helm", "Item_Icon_PlateArmor_Helmet", 42, {
		armorType = "Plate", slotType = "Head", moveSpeed = -6, projectileDamageReduction = 1.8, headshotDamageReduction = 21,
		requiredClass = { "Fighter" },
	}, { Will = 1, ["Action Speed"] = 1.4 }, "The inside of this intimidating helm is lined with a soft padding to help protect against head focused attacks."),

	["fine_cuirass"] = armor("fine_cuirass", "Fine Cuirass", "Item_Icon_PlateArmor_Chest", 135, {
		armorType = "Plate", slotType = "Chest", moveSpeed = -14, magicalResistance = -5, projectileDamageReduction = 3.5,
		requiredClass = { "Fighter" },
	}, { Strength = 1 }, "This armor makes living in impossible situations suddenly possible. Plate armor, uncomfortable to wear and quite heavy."),

	["heavy_gauntlets"] = armor("heavy_gauntlets", "Heavy Gauntlets", "Item_Icon_PlateArmor_Gloves", 31, {
		armorType = "Plate", slotType = "Hands", moveSpeed = -1, magicalResistance = -5, projectileDamageReduction = 1.5,
		requiredClass = { "Fighter", "Cleric" },
	}, { Dexterity = 1 }, "Made from fine plate steel offering maximum protection for your digits."),

	-- Leather set (icon names LeatherArmor_*)
	["kettle_hat"] = armor("kettle_hat", "Kettle Hat", "Item_Icon_LeatherArmor_Helmet", 30, {
		armorType = "Plate", slotType = "Head", moveSpeed = -3, projectileDamageReduction = 0.6, headshotDamageReduction = 15, magicalResistance = 10,
		requiredClass = { "Fighter", "Cleric" },
	}, { Knowledge = 1 }, "Strong and functional, not only offering protection against head attacks but from bad hair days."),

	["warden_outfit"] = armor("warden_outfit", "Warden Outfit", "Item_Icon_LeatherArmor_Chest", 68, {
		armorType = "Leather", slotType = "Chest", moveSpeed = -6,
		requiredClass = { "Ranger", "Warlock" },
	}, { Agility = 1 }, "Crafted with extra layers of hardened leather, supplying body and neck protection."),

	["reinforced_gloves"] = armor("reinforced_gloves", "Reinforced Gloves", "Item_Icon_LeatherArmor_Gloves", 18, {
		armorType = "Leather", slotType = "Hands",
	}, { Vigor = 1 }, "Made with thick yet flexible hide. Adjustable wrist bracing offering extra support and reinforcement."),

	["padded_leggings"] = armor("padded_leggings", "Padded Leggings", "Item_Icon_LeatherArmor_Pants", 29, {
		armorType = "Leather", slotType = "Legs", moveSpeed = -2,
	}, { Vigor = 1 }, "A little protection is better than no protection."),

	["adventurer_boots"] = armor("adventurer_boots", "Adventurer Boots", "Item_Icon_LeatherArmor_Boots", 23, {
		armorType = "Leather", slotType = "Foot", moveSpeed = 6,
	}, { Dexterity = 1 }, "Hardy leather boots, coated with a waterproof wax, sealing in quality and craftsmanship that will last many seasons."),

	-- Gambeson/cloth set (icon names Gambeson_*)
	["leather_cap"] = armor("leather_cap", "Leather Cap", "Item_Icon_Gambeson_Helmet", 31, {
		armorType = "Leather", slotType = "Head", moveSpeed = -3, headshotDamageReduction = 14,
	}, { Vigor = 1 }, "Doubled layered leather cap with reinforced stitching."),

	["leather_gloves"] = armor("leather_gloves", "Leather Gloves", "Item_Icon_Gambeson_Gloves", 15, {
		armorType = "Leather", slotType = "Hands",
	}, { Dexterity = 1 }, "Good quality leather with double stitching for reinforcement, nice and snug."),

	["cloth_pants"] = armor("cloth_pants", "Cloth Pants", "Item_Icon_Gambeson_Pants", 30, {
		armorType = "Cloth", slotType = "Legs", moveSpeed = -3,
	}, { Dexterity = 1 }, "Comfy cloth pants, not offering much as far as protection."),

	["old_shoes"] = armor("old_shoes", "Old Shoes", "Item_Icon_Gambeson_Boots", 16, {
		armorType = "Cloth", slotType = "Foot", moveSpeed = 7,
	}, { Resourcefulness = 1 }, "If the shoe fits wear it, unless it stinks... Then you should probably wash it before putting it on."),
}

return Armor

--!strict
-- Consumables.luau (ModuleScript) — DATA ONLY
-- Consumable items (heals, drinks). Stats sourced from the Dark and Darker wiki
-- (darkanddarker.wiki.spellsandguns.com). Single-icon; `description` carries the
-- wiki effect text where available.

local Types = require(script.Parent.Types)

local function consumable(
	id: string,
	name: string,
	iconSource: string,
	stackSize: number,
	sellPrice: number,
	subtype: string,
	description: string?
): Types.ItemDef
	return {
		id = id,
		displayName = name,
		category = "Consumable",
		subtype = subtype,
		icon = "rbxassetid://0",
		iconSource = iconSource,
		stackSize = stackSize,
		sellPrice = sellPrice,
		description = description,
		dropSources = {},
	}
end

local Consumables: Types.ItemTable = {
	["bandage"] = consumable("bandage", "Bandage", "Item_Icon_Bandage", 3, 0, "Heal",
		"Provides 15 recoverable base healing."),
	["surgical_kit"] = consumable("surgical_kit", "Surgical Kit", "Item_Icon_Medikit", 1, 0, "Heal",
		"Provides 100% max health healing."),
	-- Potions ("Drink" type). Wiki shows no flavour/effect description in the infobox.
	["potion_of_healing"] = consumable("potion_of_healing", "Potion of Healing", "Item_Icon_HealPotion01", 3, 0, "Drink", nil),
	["potion_of_invisibility"] = consumable("potion_of_invisibility", "Potion of Invisibility", "Item_Icon_InvisibilityPotion", 3, 0, "Drink", nil),
	["potion_of_protection"] = consumable("potion_of_protection", "Potion of Protection", "Item_Icon_ProtectionPotion", 3, 0, "Drink", nil),
}

return Consumables

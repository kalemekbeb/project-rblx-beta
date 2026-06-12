--!strict
-- Gems.luau (ModuleScript) — DATA ONLY
-- Gem items. Stats sourced from the Dark and Darker wiki
-- (darkanddarker.wiki.spellsandguns.com). Gems are valuable crafting/enchant
-- materials: used at the Goldsmith to alter enchantments and sold to The
-- Collector. All gems share stack size 3 / sell price 3 and exist across the
-- Common→Legend rarity ladder.

local Types = require(script.Parent.Types)

local function gem(id: string, name: string, iconSource: string, description: string): Types.ItemDef
	return {
		id = id,
		displayName = name,
		category = "Gem",
		subtype = "Gem",
		icon = "rbxassetid://0",
		iconSource = iconSource,
		stackSize = 3,
		sellPrice = 3,
		rarity = { "Common", "Uncommon", "Rare", "Epic", "Legend" },
		description = description,
		dropSources = {}, -- wiki "Dropped By" disabled site-wide (loot rework)
	}
end

local Gems: Types.ItemTable = {
	["blue_sapphire"] = gem("blue_sapphire", "Blue Sapphire", "Item_Icon_BlueSapphire", "The shards of this gem shines a deep blue light."),
	["diamond"] = gem("diamond", "Diamond", "Item_Icon_Diamond", "A beautiful rock that scatters light in a vibrant ray of dancing colors."),
	["emerald"] = gem("emerald", "Emerald", "Item_Icon_Emerald", "A radiant rock of mesmerizing green."),
	["ruby"] = gem("ruby", "Ruby", "Item_Icon_Ruby", "A nice shiny ruby."),
}

return Gems

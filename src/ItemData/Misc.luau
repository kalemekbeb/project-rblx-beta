--!strict
-- Misc.luau (ModuleScript) — DATA ONLY
-- Catch-all: Utility tools (light, traps, keys, lockpicks) and Treasure trinkets.
-- Stats sourced from the Dark and Darker wiki (darkanddarker.wiki.spellsandguns.com).

local Types = require(script.Parent.Types)

local function misc(
	id: string,
	name: string,
	category: Types.Category,
	subtype: string,
	iconSource: string,
	stackSize: number,
	sellPrice: number?,
	description: string?
): Types.ItemDef
	return {
		id = id,
		displayName = name,
		category = category,
		subtype = subtype,
		icon = "rbxassetid://0",
		iconSource = iconSource,
		stackSize = stackSize,
		sellPrice = sellPrice,
		description = description,
		dropSources = {},
	}
end

local Misc: Types.ItemTable = {
	-- ── Utility ─────────────────────────────────────────────────────────────────
	["torch"] = misc("torch", "Torch", "Utility", "LightSource", "Item_Icon_Torch", 2, nil,
		"A wooden stick wrapped in a flammable substance, capable of illuminating the dark."),
	["lantern"] = misc("lantern", "Lantern", "Utility", "LightSource", "Item_Icon_OilLantern", 1, 0,
		"A lantern useful for lighting your way through the dark."),
	["campfire_kit"] = misc("campfire_kit", "Campfire Kit", "Utility", "Installable", "Item_Icom_CampfireKit", 1, 0,
		"Build a Campfire over 10s that will recover HP and Skill cooldowns."),
	["hunting_trap"] = misc("hunting_trap", "Hunting Trap", "Utility", "Installable", "Item_Icon_HuntingTrap", 2, 0,
		"Set a hunting trap that applies a -40% Move Speed debuff and damages the target."),
	["lockpick"] = misc("lockpick", "Lockpick", "Utility", "Tool", "Item_Icon_Lockpick", 3, 1,
		"Opens locked doors and chests. Will not work on doors that require special keys."),
	["skull_key"] = misc("skull_key", "Skull Key", "Utility", "Key", "Item_Icon_Skullkey", 1, 500, nil),
	["golden_key"] = misc("golden_key", "Golden Key", "Utility", "Key", "Item_Icon_GoldenKey", 1, 150, nil),

	["pickaxe"] = misc("pickaxe", "Pickaxe", "Utility", "Tool", "Item_Icon_Pickaxe", 1, 0,
		"A mining tool used to break ore veins and rocks."),

	-- ── Treasure (sold to The Collector) ────────────────────────────────────────
	-- Flavour descriptions omitted (not scraped) rather than invented; sell value
	-- is the meaningful data for loot. Backfill later if desired.
	["ceremonial_dagger"] = misc("ceremonial_dagger", "Ceremonial Dagger", "Treasure", "Treasure", "Item_Icon_CeremonialDagger", 1, 6,
		"An ornate dagger with more style than substance."),
	["gold_bowl"] = misc("gold_bowl", "Gold Bowl", "Treasure", "Treasure", "Item_Icon_GoldBowl", 1, 12, nil),
	["gold_candelabra"] = misc("gold_candelabra", "Gold Candelabra", "Treasure", "Treasure", "Item_Icon_GoldCandelabra", 1, 12, nil),
	["gold_chalice"] = misc("gold_chalice", "Gold Chalice", "Treasure", "Treasure", "Item_Icon_GoldChaliceA", 1, 6, nil),
	["gold_crown"] = misc("gold_crown", "Gold Crown", "Treasure", "Treasure", "Item_Icon_GoldCrown", 1, 12, nil),
	["gold_waterpot"] = misc("gold_waterpot", "Gold Waterpot", "Treasure", "Treasure", "Item_Icon_GoldWaterpot", 1, 12, nil),
	["silver_chalice"] = misc("silver_chalice", "Silver Chalice", "Treasure", "Treasure", "Item_Icon_SilverChalice", 1, 6, nil),
	["gold_candle_holder"] = misc("gold_candle_holder", "Gold Candle Holder", "Treasure", "Treasure", "Item_Icon_GoldCandleHolder", 1, 12, nil),
	["gold_candle_platter"] = misc("gold_candle_platter", "Gold Candle Platter", "Treasure", "Treasure", "Item_Icon_GoldCandlePlatter", 1, 3, nil),
	["gem_necklace"] = misc("gem_necklace", "Gem Necklace", "Treasure", "Treasure", "Item_Icon_GemNecklace", 1, 3, nil),
	["gem_ring"] = misc("gem_ring", "Gem Ring", "Treasure", "Treasure", "Item_Icon_GemRing", 1, 3, nil),
	["pearl_necklace"] = misc("pearl_necklace", "Pearl Necklace", "Treasure", "Treasure", "Item_Icon_PearlNecklace", 1, 3, nil),
	["soul_heart"] = misc("soul_heart", "Soul Heart", "Treasure", "SoulHeart", "Item_Icon_SoulHeart", 1, 5, nil),

	-- ── Currency ────────────────────────────────────────────────────────────────
	["gold_coin"] = misc("gold_coin", "Gold Coin", "Treasure", "Currency", "Item_Icon_GoldCoin", 25, nil, nil),
	["coin_purse"] = misc("coin_purse", "Coin Purse", "Treasure", "Currency", "Item_Icon_CoinPurse", 1, 1, nil),
	["silver_coin"] = misc("silver_coin", "Silver Coin", "Treasure", "Currency", "Item_Icon_SilverCoin", 30, nil, nil),
	["candy_corn"] = misc("candy_corn", "Candy Corn", "Treasure", "Currency", "Item_Icon_CandyCorn", 10, 10, nil),
}

-- The torch doubles as an improvised weapon (wiki: 9 physical base damage, Mace
-- type) — melee bashes and thrown-torch damage read this block.
do
	local torchDef: any = Misc["torch"]
	torchDef.weapon = {
		physicalBaseDamage = 9,
		weaponType = "Mace",
		slotType = "Utility",
		handType = "Two Handed",
	}
end

return Misc

--!strict
-- ShopCatalog.luau
-- Defines the items sold at the lobby's Armour and Weapons stalls.
-- Edit prices / names / descriptions here without touching ShopManager.

local ShopCatalog = {}

export type ItemSlot = "Weapon" | "Armour"

export type ShopItem = {
	id          : string,
	name        : string,
	description : string,
	price       : number,
	slot        : ItemSlot,
	class       : string?,   -- nil = available to every class
}

ShopCatalog.WEAPONS = {
	{ id = "iron_sword",   name = "Iron Sword",   description = "Basic blade. Reliable, balanced.", price = 0,   slot = "Weapon", class = "Fighter" },
	{ id = "steel_sword",  name = "Steel Sword",  description = "Sharper and sturdier than iron.",  price = 150, slot = "Weapon", class = "Fighter" },
	{ id = "greatsword",   name = "Greatsword",   description = "Slow swings, heavy damage.",       price = 350, slot = "Weapon", class = "Fighter" },
	{ id = "dagger",       name = "Dagger",       description = "Fast, low reach. Crits often.",    price = 40,  slot = "Weapon", class = "Fighter" },
	{ id = "curved_blade", name = "Curved Blade", description = "Quick arcs, mid damage.",          price = 200, slot = "Weapon", class = "Fighter" },
} :: { ShopItem }

ShopCatalog.ARMOUR = {
	{ id = "padded_tunic",   name = "Padded Tunic",   description = "Cloth and stuffing. Better than nothing.", price = 0,   slot = "Armour", class = "Fighter" },
	{ id = "leather_armour", name = "Leather Armour", description = "Light, mobile.",                            price = 40,  slot = "Armour", class = "Fighter" },
	{ id = "iron_plate",     name = "Iron Plate",     description = "Solid defence, modest weight.",             price = 120, slot = "Armour", class = "Fighter" },
	{ id = "steel_plate",    name = "Steel Plate",    description = "Heavy and reliable.",                       price = 250, slot = "Armour", class = "Fighter" },
	{ id = "knight_helm",    name = "Knight Helm",    description = "Pairs well with plate.",                    price = 60,  slot = "Armour", class = "Fighter" },
} :: { ShopItem }

-- Items granted free at first connect.
ShopCatalog.STARTER_ITEMS = { "iron_sword", "padded_tunic" } :: { string }

-- Lookup tables built from the above. byShop is the rendered list per stall;
-- byId is the flat id -> item map used for server-side validation.
ShopCatalog.byShop = {
	Armour  = ShopCatalog.ARMOUR,
	Weapons = ShopCatalog.WEAPONS,
}

ShopCatalog.byId = {} :: { [string]: ShopItem }
for _, list in pairs({ ShopCatalog.WEAPONS, ShopCatalog.ARMOUR }) do
	for _, item in ipairs(list) do
		ShopCatalog.byId[item.id] = item
	end
end

return ShopCatalog

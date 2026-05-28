--!strict
-- ShopCatalog.luau
-- Defines the items sold at the lobby's Armour and Weapons stalls.
-- Edit prices / names / descriptions / per-item stats here without touching
-- ShopManager or the dungeon-side loadout code.

local ShopCatalog = {}

export type ItemSlot = "Weapon" | "Armour"

-- Per-weapon stats consumed by the dungeon SwordGiver / SwordHitbox.
-- All four values are multipliers against the Config.SWORD baselines except
-- `color`, which tints the handle (no per-weapon meshes today). Smaller
-- weapons get lower damage, shorter reach, and faster cooldown together.
export type WeaponStats = {
	damage: number, -- multiplier against Config.SWORD.BASE_DAMAGE
	reach: number, -- multiplier against Config.SWORD.SEGMENT_RAY_LENGTH
	cooldown: number, -- multiplier against Config.SWORD.SWING_COOLDOWN (lower = faster)
	color: Color3, -- handle tint
	meshId: string?, -- optional per-weapon mesh asset ID (nil = default sword mesh)
	meshScale: Vector3?, -- optional per-weapon mesh scale (nil = default 0.1,0.1,0.1)
	attackStyle: string?, -- "swing" (default) or "jab" for thrusting weapons
}

-- Per-armour stats consumed by PlayerLoadout in the dungeon.
-- `damageMultiplier` is applied to any damage taken by the player.
export type ArmourStats = {
	maxHealthBonus: number, -- added to Humanoid.MaxHealth on spawn
	damageMultiplier: number, -- 1.0 = full damage, 0.7 = 30% reduction
}

export type ShopItem = {
	id: string,
	name: string,
	description: string,
	price: number,
	slot: ItemSlot,
	class: string?, -- nil = available to every class
	weaponStats: WeaponStats?, -- present when slot == "Weapon"
	armourStats: ArmourStats?, -- present when slot == "Armour"
}

ShopCatalog.WEAPONS = {
	{
		id = "iron_sword",
		name = "Iron Sword",
		description = "Basic blade. Reliable, balanced.",
		price = 0,
		slot = "Weapon",
		class = "Fighter",
		weaponStats = { damage = 1.00, reach = 1.00, cooldown = 1.00, color = Color3.fromRGB(170, 175, 185) },
	},
	{
		id = "steel_sword",
		name = "Steel Sword",
		description = "Sharper and sturdier than iron.",
		price = 150,
		slot = "Weapon",
		class = "Fighter",
		weaponStats = { damage = 1.20, reach = 1.00, cooldown = 1.00, color = Color3.fromRGB(180, 190, 210) },
	},
	{
		id = "greatsword",
		name = "Greatsword",
		description = "Slow swings, heavy damage.",
		price = 350,
		slot = "Weapon",
		class = "Fighter",
		weaponStats = { damage = 1.90, reach = 1.30, cooldown = 1.55, color = Color3.fromRGB(110, 115, 125) },
	},
	{
		id = "dagger",
		name = "Dagger",
		description = "Fast, low reach. Crits often.",
		price = 40,
		slot = "Weapon",
		class = "Fighter",
		weaponStats = { damage = 0.50, reach = 0.60, cooldown = 0.50, color = Color3.fromRGB(215, 175, 135) },
	},
	{
		id = "curved_blade",
		name = "Curved Blade",
		description = "Quick arcs, mid damage.",
		price = 200,
		slot = "Weapon",
		class = "Fighter",
		weaponStats = { damage = 1.00, reach = 0.95, cooldown = 0.80, color = Color3.fromRGB(220, 200, 135) },
	},
	{
		id = "stiletto",
		name = "Stiletto",
		description = "Razor-thin blade. Lethal precision.",
		price = 120,
		slot = "Weapon",
		class = "Fighter",
		weaponStats = {
			damage = 0.70,
			reach = 0.75,
			cooldown = 0.45,
			color = Color3.fromRGB(100, 100, 110),
			meshId = "rbxassetid://91544460251333",
			meshScale = Vector3.new(1, 1, 1),
			attackStyle = "jab",
		},
	},
} :: { ShopItem }

ShopCatalog.ARMOUR = {
	{
		id = "padded_tunic",
		name = "Padded Tunic",
		description = "Cloth and stuffing. Better than nothing.",
		price = 0,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 0, damageMultiplier = 1.00 },
	},
	{
		id = "leather_armour",
		name = "Leather Armour",
		description = "Light, mobile.",
		price = 40,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 10, damageMultiplier = 0.90 },
	},
	{
		id = "iron_plate",
		name = "Iron Plate",
		description = "Solid defence, modest weight.",
		price = 120,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 30, damageMultiplier = 0.75 },
	},
	{
		id = "steel_plate",
		name = "Steel Plate",
		description = "Heavy and reliable.",
		price = 250,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 60, damageMultiplier = 0.60 },
	},
	{
		id = "knight_helm",
		name = "Knight Helm",
		description = "Pairs well with plate.",
		price = 60,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 15, damageMultiplier = 0.95 },
	},
} :: { ShopItem }

-- Items granted free at first connect.
ShopCatalog.STARTER_ITEMS = { "iron_sword", "padded_tunic" } :: { string }

-- Fallback stats used when a player has no JoinData (direct dungeon test runs
-- or first-time loadouts that haven't been populated yet). Mirrors the starter
-- items above.
ShopCatalog.DEFAULT_WEAPON_STATS = {
	damage = 1.00,
	reach = 1.00,
	cooldown = 1.00,
	color = Color3.fromRGB(170, 175, 185),
} :: WeaponStats

ShopCatalog.DEFAULT_ARMOUR_STATS = {
	maxHealthBonus = 0,
	damageMultiplier = 1.00,
} :: ArmourStats

-- Lookup tables built from the above. byShop is the rendered list per stall;
-- byId is the flat id -> item map used for server-side validation.
ShopCatalog.byShop = {
	Armour = ShopCatalog.ARMOUR,
	Weapons = ShopCatalog.WEAPONS,
}

ShopCatalog.byId = {} :: { [string]: ShopItem }
for _, list in pairs({ ShopCatalog.WEAPONS, ShopCatalog.ARMOUR }) do
	for _, item in ipairs(list) do
		ShopCatalog.byId[item.id] = item
	end
end

return ShopCatalog

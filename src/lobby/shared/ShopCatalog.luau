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
	textureId: string?, -- optional baked color texture for the mesh (nil = no texture, uses Part.Color)
	meshScale: Vector3?, -- optional per-weapon THIRD-PERSON mesh scale (nil = default 0.1,0.1,0.1)
	grip: CFrame?, -- optional per-weapon Tool.Grip (nil = default upright sword grip in SwordGiver)
	attackStyle: string?, -- "swing" (default), "jab" (thrust), or "greatsword" (heavy 2-hit combo)
	-- Combo (greatsword): chain a 2nd, heavier hit when the player attacks again
	-- within `comboWindow` seconds of the first. Server-authoritative; the client
	-- mirrors the same window to pick the matching animation.
	comboWindow: number?, -- seconds the combo stays open (nil/0 = no combo)
	attack2Damage: number?, -- damage multiplier applied to the combo's 2nd hit (the payoff slam)
	-- Stat-system contribution (Part 2): flat attribute additions while equipped/held.
	attributeMods: { [string]: number }?, -- e.g. { Strength = 5 } for a heavy weapon
}

-- Per-armour stats consumed by PlayerLoadout in the dungeon.
-- `damageMultiplier` is applied to any damage taken by the player.
export type ArmourStats = {
	maxHealthBonus: number, -- added to Humanoid.MaxHealth on spawn
	damageMultiplier: number, -- 1.0 = full damage, 0.7 = 30% reduction
	-- Stat-system contribution (Part 2): consumed by StatManager.gearContribution.
	armorRating: number?, -- Armor Rating from this item (feeds Physical Damage Reduction)
	attributeMods: { [string]: number }?, -- flat attribute additions, e.g. { Vigor = 3 }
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
	thumbnailId: string?, -- rbxassetid:// for shop UI thumbnail (nil = placeholder)
}

ShopCatalog.WEAPONS = {
	{
		id = "iron_sword",
		name = "Iron Sword",
		description = "Basic blade. Reliable, balanced.",
		price = 0,
		slot = "Weapon",
		class = "Fighter",
		thumbnailId = "rbxassetid://138186040210562",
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
		description = "Heavy 2-hit combo: overhead spin into a crushing slam.",
		price = 300,
		slot = "Weapon",
		class = "Fighter",
		thumbnailId = "rbxassetid://121088903171929",
		weaponStats = {
			damage = 1.90,
			reach = 1.30,
			cooldown = 1.55,
			color = Color3.fromRGB(110, 115, 125),
			-- Greatsword mesh (Blender export, uploaded via Asset Manager). This mesh
			-- imports small, so it needs a far larger scale than the default sword (0.1).
			-- meshScale here drives ONLY the third-person Tool size; the first-person
			-- viewmodel size is set separately by GREATSWORD_VM_SCALE in SwordClient.
			meshId = "rbxassetid://79718010570479",
			meshScale = Vector3.new(1.4, 1.4, 1.4),
			-- Third-person grip: blade hangs DOWN and BEHIND (toward the butt). The
			-- -140° (vs +140°) keeps the same downward steepness but inverts the
			-- front/back direction so the tip points behind, not out in front.
			grip = CFrame.Angles(0, math.rad(180), 0)
				* CFrame.fromMatrix(
					Vector3.new(-0.5, -1.2, 0.4),
					Vector3.new(0, 0, -1),
					Vector3.new(0, 1, 0)
				) * CFrame.Angles(math.rad(-140), 0, 0),
			attackStyle = "greatsword",
			comboWindow = 2.0,
			attack2Damage = 1.7,
		},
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
		thumbnailId = "rbxassetid://117042955257953",
		weaponStats = {
			damage = 0.70,
			reach = 0.75,
			cooldown = 0.45,
			color = Color3.fromRGB(100, 100, 110),
			meshId = "rbxassetid://116174624078250",
			textureId = "rbxassetid://71866651423087",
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
		armourStats = { maxHealthBonus = 0, damageMultiplier = 1.00, armorRating = 5 },
	},
	{
		id = "leather_armour",
		name = "Leather Armour",
		description = "Light, mobile.",
		price = 40,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 10, damageMultiplier = 0.90, armorRating = 12 },
	},
	{
		id = "iron_plate",
		name = "Iron Plate",
		description = "Solid defence, modest weight.",
		price = 120,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 30, damageMultiplier = 0.75, armorRating = 30 },
	},
	{
		id = "steel_plate",
		name = "Steel Plate",
		description = "Heavy and reliable.",
		price = 250,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 60, damageMultiplier = 0.60, armorRating = 55 },
	},
	{
		id = "knight_helm",
		name = "Knight Helm",
		description = "Pairs well with plate.",
		price = 60,
		slot = "Armour",
		class = "Fighter",
		armourStats = { maxHealthBonus = 15, damageMultiplier = 0.95, armorRating = 8 },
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

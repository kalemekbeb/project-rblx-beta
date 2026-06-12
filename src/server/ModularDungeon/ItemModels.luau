--!strict
-- ItemModels.luau (ModuleScript)
-- Builds a low-poly, Part-based 3D model for any ItemData item, SERVER-SIDE, in
-- the project's old-school "union of parts" style (no meshes, no asset uploads).
--
-- Instead of one bespoke model per item, items are grouped into SHAPE ARCHETYPES
-- keyed by category + subtype (gem, sword, axe, bow, helmet, potion, chalice...).
-- One parameterised builder per archetype covers every item; per-item colour comes
-- from `colorFor`. Every model is centred on origin with a PrimaryPart, fits within
-- ~2 studs, and is anchored — callers `:PivotTo(cf)` to place it.
--
--   ItemModels.build(def) -> Model     (def is an ItemData ItemDef)

local ItemModels = {}

-- ── Palette ───────────────────────────────────────────────────────────────────
local STEEL = Color3.fromRGB(175, 180, 190)
local DARK = Color3.fromRGB(70, 74, 84)
local WOOD = Color3.fromRGB(120, 85, 55)
local GOLD = Color3.fromRGB(222, 182, 82)
local SILVER = Color3.fromRGB(200, 205, 215)
local LEATHER = Color3.fromRGB(110, 75, 50)
local CLOTH = Color3.fromRGB(165, 152, 130)
local GLASS = Color3.fromRGB(120, 200, 230)

-- ── Helpers ───────────────────────────────────────────────────────────────────
local function part(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = false
	p.CastShadow = false
	p.Material = material or Enum.Material.SmoothPlastic
	p.Color = color
	p.Parent = model
	return p
end

local function newModel(name: string): Model
	local m = Instance.new("Model")
	m.Name = "Model_" .. name
	return m
end

-- Per-item colour from id/category/subtype heuristics.
local function colorFor(def: any): Color3
	local id = def.id
	if def.category == "Gem" then
		if id == "ruby" then return Color3.fromRGB(200, 50, 60) end
		if id == "emerald" then return Color3.fromRGB(40, 190, 110) end
		if id == "diamond" then return Color3.fromRGB(225, 235, 245) end
		return Color3.fromRGB(50, 110, 230) -- blue sapphire / default
	elseif def.category == "Consumable" then
		if id == "potion_of_invisibility" then return Color3.fromRGB(90, 210, 220) end
		if id == "potion_of_protection" then return Color3.fromRGB(80, 150, 255) end -- matches the shield oval
		return Color3.fromRGB(210, 70, 80) -- healing / default red
	elseif def.category == "Treasure" then
		if string.find(id, "silver") then return SILVER end
		return GOLD
	elseif def.category == "Armor" then
		local at = def.armor and def.armor.armorType
		if at == "Plate" then return STEEL end
		if at == "Cloth" then return CLOTH end
		return LEATHER
	end
	return STEEL -- weapons / shields / default
end

-- ── Archetype builders (each centred on origin, ~<=2 studs) ────────────────────

local function gemModel(def: any): Model
	local m = newModel(def.id)
	local c = colorFor(def)
	local top = part(m, "Gem", Vector3.new(0.9, 0.5, 0.9), CFrame.new(0, 0.25, 0), c, Enum.Material.Glass)
	top.Transparency = 0.15
	local bot = part(m, "Gem", Vector3.new(0.9, 0.7, 0.9), CFrame.new(0, -0.2, 0) * CFrame.Angles(math.pi, 0, 0), c, Enum.Material.Glass)
	bot.Transparency = 0.15
	bot.Shape = Enum.PartType.Wedge -- not ideal but adds a faceted base
	m.PrimaryPart = top
	return m
end

-- Generic bladed weapon: blade + guard + grip. `len`/`bladeW` shape it.
local function bladeModel(def: any, len: number, bladeW: number, twoH: boolean): Model
	local m = newModel(def.id)
	part(m, "Grip", Vector3.new(0.18, twoH and 0.7 or 0.45, 0.18), CFrame.new(0, -len / 2 - 0.2, 0), WOOD)
	part(m, "Guard", Vector3.new(0.7, 0.14, 0.18), CFrame.new(0, -len / 2 + 0.02, 0), DARK)
	local blade = part(m, "Blade", Vector3.new(bladeW, len, 0.08), CFrame.new(0, 0, 0), STEEL, Enum.Material.Metal)
	m.PrimaryPart = blade
	return m
end

local function axeModel(def: any): Model
	local m = newModel(def.id)
	local haft = part(m, "Haft", Vector3.new(0.16, 1.8, 0.16), CFrame.new(0, 0, 0), WOOD)
	part(m, "Head", Vector3.new(0.7, 0.6, 0.12), CFrame.new(0.4, 0.6, 0), STEEL, Enum.Material.Metal)
	m.PrimaryPart = haft
	return m
end

local function maceModel(def: any): Model
	local m = newModel(def.id)
	local haft = part(m, "Haft", Vector3.new(0.16, 1.5, 0.16), CFrame.new(0, -0.2, 0), WOOD)
	local head = part(m, "Head", Vector3.new(0.55, 0.55, 0.55), CFrame.new(0, 0.7, 0), DARK, Enum.Material.Metal)
	head.Shape = Enum.PartType.Ball
	m.PrimaryPart = haft
	return m
end

local function polearmModel(def: any): Model
	local m = newModel(def.id)
	local haft = part(m, "Haft", Vector3.new(0.14, 2.0, 0.14), CFrame.new(0, 0, 0), WOOD)
	part(m, "Head", Vector3.new(0.25, 0.6, 0.08), CFrame.new(0, 1.1, 0), STEEL, Enum.Material.Metal)
	m.PrimaryPart = haft
	return m
end

local function bowModel(def: any): Model
	local m = newModel(def.id)
	local limb = part(m, "Bow", Vector3.new(0.16, 2.0, 0.16), CFrame.new(0, 0, 0), WOOD)
	part(m, "String", Vector3.new(0.03, 1.9, 0.03), CFrame.new(0.25, 0, 0), Color3.fromRGB(230, 230, 220))
	m.PrimaryPart = limb
	return m
end

local function crossbowModel(def: any): Model
	local m = newModel(def.id)
	local stock = part(m, "Stock", Vector3.new(0.18, 1.4, 0.18), CFrame.new(0, 0, 0), WOOD)
	part(m, "Limb", Vector3.new(1.6, 0.14, 0.14), CFrame.new(0, 0.5, 0), DARK, Enum.Material.Metal)
	m.PrimaryPart = stock
	return m
end

local function staffModel(def: any): Model
	local m = newModel(def.id)
	local shaft = part(m, "Shaft", Vector3.new(0.16, 2.0, 0.16), CFrame.new(0, 0, 0), WOOD)
	local orb = part(m, "Orb", Vector3.new(0.45, 0.45, 0.45), CFrame.new(0, 1.05, 0), Color3.fromRGB(120, 180, 240), Enum.Material.Neon)
	orb.Shape = Enum.PartType.Ball
	m.PrimaryPart = shaft
	return m
end

local function orbModel(def: any): Model
	local m = newModel(def.id)
	local orb = part(m, "Orb", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 0, 0), GLASS, Enum.Material.Glass)
	orb.Shape = Enum.PartType.Ball
	orb.Transparency = 0.25
	m.PrimaryPart = orb
	return m
end

local function bookModel(def: any): Model
	local m = newModel(def.id)
	local cover = part(m, "Cover", Vector3.new(1.0, 0.25, 1.3), CFrame.new(0, 0, 0), LEATHER)
	part(m, "Pages", Vector3.new(0.9, 0.18, 1.2), CFrame.new(0, 0.05, 0.02), Color3.fromRGB(235, 230, 215))
	m.PrimaryPart = cover
	return m
end

local function shieldModel(def: any): Model
	local m = newModel(def.id)
	local face = part(m, "Shield", Vector3.new(1.4, 1.6, 0.18), CFrame.new(0, 0, 0), STEEL, Enum.Material.Metal)
	part(m, "Boss", Vector3.new(0.4, 0.4, 0.12), CFrame.new(0, 0, 0.14), GOLD, Enum.Material.Metal)
	m.PrimaryPart = face
	return m
end

local function helmetModel(def: any): Model
	local m = newModel(def.id)
	local dome = part(m, "Dome", Vector3.new(1.0, 0.9, 1.0), CFrame.new(0, 0.1, 0), colorFor(def), Enum.Material.Metal)
	dome.Shape = Enum.PartType.Ball
	part(m, "Rim", Vector3.new(1.05, 0.2, 1.05), CFrame.new(0, -0.3, 0), DARK)
	m.PrimaryPart = dome
	return m
end

local function chestModel(def: any): Model
	local m = newModel(def.id)
	local torso = part(m, "Torso", Vector3.new(1.3, 1.4, 0.7), CFrame.new(0, 0, 0), colorFor(def))
	part(m, "Collar", Vector3.new(1.4, 0.2, 0.75), CFrame.new(0, 0.7, 0), DARK)
	m.PrimaryPart = torso
	return m
end

local function glovesModel(def: any): Model
	local m = newModel(def.id)
	local hand = part(m, "Glove", Vector3.new(0.7, 0.8, 0.35), CFrame.new(0, 0, 0), colorFor(def))
	part(m, "Cuff", Vector3.new(0.75, 0.25, 0.4), CFrame.new(0, -0.45, 0), DARK)
	m.PrimaryPart = hand
	return m
end

local function legsModel(def: any): Model
	local m = newModel(def.id)
	local l = part(m, "LegL", Vector3.new(0.45, 1.3, 0.45), CFrame.new(-0.3, 0, 0), colorFor(def))
	part(m, "LegR", Vector3.new(0.45, 1.3, 0.45), CFrame.new(0.3, 0, 0), colorFor(def))
	m.PrimaryPart = l
	return m
end

local function bootsModel(def: any): Model
	local m = newModel(def.id)
	local shaft = part(m, "Boot", Vector3.new(0.5, 0.9, 0.5), CFrame.new(0, 0.1, 0), colorFor(def))
	part(m, "Sole", Vector3.new(0.55, 0.2, 0.95), CFrame.new(0, -0.45, 0.2), DARK)
	m.PrimaryPart = shaft
	return m
end

local function potionModel(def: any): Model
	local m = newModel(def.id)
	local body = part(m, "Bottle", Vector3.new(0.7, 0.8, 0.7), CFrame.new(0, 0, 0), colorFor(def), Enum.Material.Glass)
	body.Shape = Enum.PartType.Ball
	body.Transparency = 0.2
	part(m, "Neck", Vector3.new(0.25, 0.5, 0.25), CFrame.new(0, 0.55, 0), GLASS, Enum.Material.Glass)
	part(m, "Cork", Vector3.new(0.28, 0.2, 0.28), CFrame.new(0, 0.85, 0), WOOD)
	m.PrimaryPart = body
	return m
end

local function boxModel(def: any, color: Color3): Model
	local m = newModel(def.id)
	local b = part(m, "Box", Vector3.new(1.0, 0.7, 0.7), CFrame.new(0, 0, 0), color)
	part(m, "Strap", Vector3.new(1.02, 0.18, 0.72), CFrame.new(0, 0, 0), DARK)
	m.PrimaryPart = b
	return m
end

local function torchModel(def: any): Model
	local m = newModel(def.id)
	local handle = part(m, "Handle", Vector3.new(0.16, 1.4, 0.16), CFrame.new(0, -0.1, 0), WOOD)
	local flame = part(m, "Flame", Vector3.new(0.4, 0.5, 0.4), CFrame.new(0, 0.75, 0), Color3.fromRGB(255, 150, 50), Enum.Material.Neon)
	flame.Shape = Enum.PartType.Ball
	m.PrimaryPart = handle
	return m
end

local function lanternModel(def: any): Model
	local m = newModel(def.id)
	local cage = part(m, "Cage", Vector3.new(0.7, 0.9, 0.7), CFrame.new(0, 0, 0), DARK, Enum.Material.Metal)
	local glow = part(m, "Glow", Vector3.new(0.4, 0.5, 0.4), CFrame.new(0, 0, 0), Color3.fromRGB(255, 200, 110), Enum.Material.Neon)
	glow.Transparency = 0.3
	part(m, "Handle", Vector3.new(0.5, 0.18, 0.18), CFrame.new(0, 0.6, 0), DARK, Enum.Material.Metal)
	m.PrimaryPart = cage
	return m
end

local function keyModel(def: any): Model
	local m = newModel(def.id)
	local shaft = part(m, "Shaft", Vector3.new(0.12, 1.0, 0.12), CFrame.new(0, -0.1, 0), GOLD, Enum.Material.Metal)
	local bow = part(m, "Bow", Vector3.new(0.5, 0.5, 0.12), CFrame.new(0, 0.5, 0), GOLD, Enum.Material.Metal)
	bow.Shape = Enum.PartType.Cylinder
	bow.CFrame = CFrame.new(0, 0.5, 0) * CFrame.Angles(0, math.pi / 2, 0)
	part(m, "Tooth", Vector3.new(0.25, 0.18, 0.12), CFrame.new(0.12, -0.55, 0), GOLD, Enum.Material.Metal)
	m.PrimaryPart = shaft
	return m
end

local function coinModel(def: any): Model
	local m = newModel(def.id)
	local c = (string.find(def.id, "silver")) and SILVER or GOLD
	local base
	for i = 0, 2 do
		local coin = part(m, "Coin", Vector3.new(0.25, 0.8, 0.8), CFrame.new(0, -0.3 + i * 0.18, i * 0.05) * CFrame.Angles(0, 0, math.pi / 2), c, Enum.Material.Metal)
		coin.Shape = Enum.PartType.Cylinder
		base = base or coin
	end
	m.PrimaryPart = base
	return m
end

local function gobletModel(def: any): Model
	local m = newModel(def.id)
	local c = colorFor(def)
	local cup = part(m, "Cup", Vector3.new(0.7, 0.6, 0.7), CFrame.new(0, 0.3, 0), c, Enum.Material.Metal)
	part(m, "Stem", Vector3.new(0.15, 0.5, 0.15), CFrame.new(0, -0.15, 0), c, Enum.Material.Metal)
	part(m, "Base", Vector3.new(0.6, 0.12, 0.6), CFrame.new(0, -0.45, 0), c, Enum.Material.Metal)
	m.PrimaryPart = cup
	return m
end

local function crownModel(def: any): Model
	local m = newModel(def.id)
	local band = part(m, "Band", Vector3.new(1.0, 0.4, 1.0), CFrame.new(0, 0, 0), GOLD, Enum.Material.Metal)
	band.Shape = Enum.PartType.Cylinder
	band.CFrame = CFrame.new(0, 0, 0) * CFrame.Angles(0, 0, math.pi / 2)
	-- Points around the rim.
	for i = 0, 4 do
		local a = (i / 5) * math.pi * 2
		part(m, "Point", Vector3.new(0.12, 0.35, 0.12), CFrame.new(math.cos(a) * 0.5, 0.25, math.sin(a) * 0.5), GOLD, Enum.Material.Metal)
	end
	m.PrimaryPart = band
	return m
end

local CREAM = Color3.fromRGB(235, 225, 195)
local FLAME = Color3.fromRGB(255, 150, 50)

local function bowlModel(def: any): Model
	local m = newModel(def.id)
	local c = colorFor(def)
	local outer = part(m, "Bowl", Vector3.new(1.3, 0.75, 1.3), CFrame.new(0, 0, 0), c, Enum.Material.Metal)
	outer.Shape = Enum.PartType.Ball
	local inner = part(m, "Hollow", Vector3.new(1.0, 0.7, 1.0), CFrame.new(0, 0.28, 0), DARK, Enum.Material.Metal)
	inner.Shape = Enum.PartType.Ball
	part(m, "Foot", Vector3.new(0.5, 0.15, 0.5), CFrame.new(0, -0.5, 0), c, Enum.Material.Metal)
	m.PrimaryPart = outer
	return m
end

local function potModel(def: any): Model
	local m = newModel(def.id)
	local c = colorFor(def)
	local body = part(m, "Body", Vector3.new(0.95, 1.1, 0.95), CFrame.new(0, 0, 0), c, Enum.Material.Metal)
	body.Shape = Enum.PartType.Ball
	part(m, "Neck", Vector3.new(0.45, 0.35, 0.45), CFrame.new(0, 0.6, 0), c, Enum.Material.Metal)
	part(m, "Handle", Vector3.new(0.16, 0.7, 0.16), CFrame.new(0.55, 0.1, 0) * CFrame.Angles(0, 0, math.rad(20)), c, Enum.Material.Metal)
	m.PrimaryPart = body
	return m
end

local function candleHolderModel(def: any): Model
	local m = newModel(def.id)
	local base = part(m, "Base", Vector3.new(0.55, 0.16, 0.55), CFrame.new(0, -0.5, 0), GOLD, Enum.Material.Metal)
	part(m, "Stem", Vector3.new(0.18, 0.5, 0.18), CFrame.new(0, -0.2, 0), GOLD, Enum.Material.Metal)
	part(m, "Candle", Vector3.new(0.22, 0.6, 0.22), CFrame.new(0, 0.25, 0), CREAM)
	local fl = part(m, "Flame", Vector3.new(0.18, 0.3, 0.18), CFrame.new(0, 0.65, 0), FLAME, Enum.Material.Neon)
	fl.Shape = Enum.PartType.Ball
	m.PrimaryPart = base
	return m
end

local function candelabraModel(def: any): Model
	local m = newModel(def.id)
	local base = part(m, "Base", Vector3.new(0.55, 0.16, 0.55), CFrame.new(0, -0.6, 0), GOLD, Enum.Material.Metal)
	part(m, "Stem", Vector3.new(0.16, 1.0, 0.16), CFrame.new(0, -0.1, 0), GOLD, Enum.Material.Metal)
	part(m, "Arm", Vector3.new(1.2, 0.12, 0.12), CFrame.new(0, 0.3, 0), GOLD, Enum.Material.Metal)
	for _, dx in { -0.55, 0, 0.55 } do
		part(m, "Candle", Vector3.new(0.16, 0.4, 0.16), CFrame.new(dx, 0.55, 0), CREAM)
		local fl = part(m, "Flame", Vector3.new(0.14, 0.24, 0.14), CFrame.new(dx, 0.82, 0), FLAME, Enum.Material.Neon)
		fl.Shape = Enum.PartType.Ball
	end
	m.PrimaryPart = base
	return m
end

local function platterModel(def: any): Model
	local m = newModel(def.id)
	local disc = part(m, "Platter", Vector3.new(1.3, 0.16, 1.3), CFrame.new(0, -0.2, 0), GOLD, Enum.Material.Metal)
	disc.Shape = Enum.PartType.Cylinder
	disc.CFrame = CFrame.new(0, -0.2, 0) * CFrame.Angles(0, 0, math.pi / 2)
	for _, dx in { -0.3, 0.3 } do
		part(m, "Candle", Vector3.new(0.16, 0.45, 0.16), CFrame.new(dx, 0.1, 0), CREAM)
		local fl = part(m, "Flame", Vector3.new(0.14, 0.22, 0.14), CFrame.new(dx, 0.38, 0), FLAME, Enum.Material.Neon)
		fl.Shape = Enum.PartType.Ball
	end
	m.PrimaryPart = disc
	return m
end

local function necklaceModel(def: any): Model
	local m = newModel(def.id)
	local pendantColor = (def.id == "pearl_necklace") and Color3.fromRGB(240, 238, 228) or Color3.fromRGB(80, 130, 230)
	part(m, "ChainL", Vector3.new(0.07, 0.9, 0.07), CFrame.new(-0.28, 0.15, 0) * CFrame.Angles(0, 0, math.rad(22)), GOLD, Enum.Material.Metal)
	part(m, "ChainR", Vector3.new(0.07, 0.9, 0.07), CFrame.new(0.28, 0.15, 0) * CFrame.Angles(0, 0, math.rad(-22)), GOLD, Enum.Material.Metal)
	local pend = part(m, "Pendant", Vector3.new(0.4, 0.4, 0.3), CFrame.new(0, -0.35, 0), pendantColor, Enum.Material.Glass)
	pend.Shape = Enum.PartType.Ball
	m.PrimaryPart = pend
	return m
end

local function ringModel(def: any): Model
	local m = newModel(def.id)
	local band = part(m, "Band", Vector3.new(0.6, 0.6, 0.16), CFrame.new(0, -0.1, 0), GOLD, Enum.Material.Metal)
	band.Shape = Enum.PartType.Cylinder
	band.CFrame = CFrame.new(0, -0.1, 0) * CFrame.Angles(math.pi / 2, 0, 0)
	local stone = part(m, "Stone", Vector3.new(0.3, 0.3, 0.3), CFrame.new(0, 0.25, 0), Color3.fromRGB(80, 130, 230), Enum.Material.Glass)
	stone.Shape = Enum.PartType.Ball
	m.PrimaryPart = band
	return m
end

local function heartModel(def: any): Model
	local m = newModel(def.id)
	local c = Color3.fromRGB(200, 55, 80)
	local lobeL = part(m, "LobeL", Vector3.new(0.55, 0.55, 0.5), CFrame.new(-0.22, 0.2, 0), c)
	lobeL.Shape = Enum.PartType.Ball
	local lobeR = part(m, "LobeR", Vector3.new(0.55, 0.55, 0.5), CFrame.new(0.22, 0.2, 0), c)
	lobeR.Shape = Enum.PartType.Ball
	part(m, "Tip", Vector3.new(0.6, 0.6, 0.5), CFrame.new(0, -0.25, 0) * CFrame.Angles(0, 0, math.rad(45)), c)
	m.PrimaryPart = lobeL
	return m
end

local function defaultModel(def: any): Model
	local m = newModel(def.id)
	local b = part(m, "Item", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 0, 0), colorFor(def))
	m.PrimaryPart = b
	return m
end

-- ── Dispatch ──────────────────────────────────────────────────────────────────
-- Build a 3D model for `def`. Always returns a Model with a PrimaryPart.
function ItemModels.build(def: any): Model
	local cat, sub = def.category, def.subtype

	if cat == "Gem" then
		return gemModel(def)
	elseif cat == "Weapon" then
		if sub == "Axe" then return axeModel(def) end
		if sub == "Mace" then return maceModel(def) end
		if sub == "Polearm" then return polearmModel(def) end
		if sub == "Bow" then return bowModel(def) end
		if sub == "Crossbow" then return crossbowModel(def) end
		if sub == "Staff" then return staffModel(def) end
		if sub == "Magic" then
			return (def.id == "spellbook") and bookModel(def) or orbModel(def)
		end
		if sub == "Dagger" or sub == "Throwable" then return bladeModel(def, 0.9, 0.16, false) end
		return bladeModel(def, 1.6, 0.22, true) -- Sword / default weapon
	elseif cat == "Shield" then
		return shieldModel(def)
	elseif cat == "Armor" then
		local slot = def.armor and def.armor.slotType
		if slot == "Head" then return helmetModel(def) end
		if slot == "Hands" then return glovesModel(def) end
		if slot == "Legs" then return legsModel(def) end
		if slot == "Foot" then return bootsModel(def) end
		return chestModel(def) -- Chest / default
	elseif cat == "Consumable" then
		if sub == "Drink" then return potionModel(def) end
		return boxModel(def, Color3.fromRGB(230, 225, 215)) -- bandage / surgical kit
	elseif cat == "Utility" then
		if def.id == "torch" then return torchModel(def) end
		if def.id == "lantern" then return lanternModel(def) end
		if sub == "Key" then return keyModel(def) end
		return boxModel(def, DARK) -- lockpick / trap / installable / tool
	elseif cat == "Treasure" then
		if sub == "Currency" then return coinModel(def) end
		local id = def.id
		if id == "gold_crown" then return crownModel(def) end
		if id == "gold_bowl" then return bowlModel(def) end
		if id == "gold_waterpot" then return potModel(def) end
		if id == "gold_candelabra" then return candelabraModel(def) end
		if id == "gold_candle_holder" then return candleHolderModel(def) end
		if id == "gold_candle_platter" then return platterModel(def) end
		if id == "gem_necklace" or id == "pearl_necklace" then return necklaceModel(def) end
		if id == "gem_ring" then return ringModel(def) end
		if id == "soul_heart" then return heartModel(def) end
		if id == "ceremonial_dagger" then return bladeModel(def, 0.9, 0.16, false) end
		return gobletModel(def) -- gold/silver chalices
	end

	return defaultModel(def)
end

return ItemModels

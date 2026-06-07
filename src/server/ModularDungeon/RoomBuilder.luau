--!strict
-- RoomBuilder.luau (ModuleScript)
-- Builds a fully decorated, themed room Model procedurally — slate floor with
-- scattered bones and dirt, textured cobblestone walls with proper doorways and
-- lintels, a ceiling, wall torches, and a medieval interior chosen by theme
-- (dining hall, library, prison, armory, crypt, barracks, storage, plus the
-- Entrance / Boss / Treasure specials).
--
-- These are the DEFAULT rooms. They follow the same conventions as a hand-built
-- import (PrimaryPart named "Anchor" at the floor centre + a "Doors" attribute),
-- so the rest of the system treats them identically. Drop a real Model into
-- ServerStorage/RoomModules to override a type.
--
-- Local frame: the floor centre is the origin (0,0,0); the floor's TOP surface
-- sits at local Y=0 so the Anchor rests on the floor. North = -Z, East = +X,
-- South = +Z, West = -X (matching Grid + Placer).

local DoorMask = require(script.Parent.DoorMask)
local Config = require(script.Parent.DungeonConfig)

local RoomBuilder = {}

-- ── Palette / materials (the "old" dungeon look) ─────────────────────────────
local FLOOR_MATERIAL = Enum.Material.Slate
local FLOOR_COLOR = Color3.fromRGB(42, 32, 24) -- dark muddy stone
local WALL_MATERIAL = Enum.Material.Cobblestone
local WALL_COLOR = Color3.fromRGB(68, 66, 72) -- cold grey stone
local CEIL_MATERIAL = Enum.Material.Slate
local CEIL_COLOR = Color3.fromRGB(34, 33, 38)
local BONE_COLOR = Color3.fromRGB(208, 196, 170)
local DIRT_COLOR = Color3.fromRGB(36, 23, 12)
local WOOD_COLOR = Color3.fromRGB(92, 58, 30)
local DARK_WOOD = Color3.fromRGB(60, 38, 20)
local METAL_COLOR = Color3.fromRGB(90, 95, 102)
local GOLD_COLOR = Color3.fromRGB(212, 175, 55)
local CLOTH_RED = Color3.fromRGB(120, 30, 30)

-- Base ceiling height per theme; jittered ±1 and clamped to the config range.
local THEME_HEIGHT: { [string]: number } = {
	Entrance = 13,
	Boss = 19,
	Treasure = 14,
	Dining = 14,
	Library = 18,
	Prison = 11,
	Armory = 13,
	Crypt = 12,
	Barracks = 12,
	Storage = 13,
}

-- ── Small geometry helpers ───────────────────────────────────────────────────

-- Generic anchored block. The workhorse for nearly every part below.
-- params: parent, name, size, cf, color, material
local function block(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = true
	p.Material = material
	p.Color = color
	p.Parent = parent
	return p
end

-- Decorative (non-colliding, no-shadow) block — for tiny/flat/overhead/wall
-- dressing that the player shouldn't bump into (bones, dirt, books, banners…).
local function deco(parent, name, size, cf, color, material): Part
	local p = block(parent, name, size, cf, color, material)
	p.CanCollide = false
	p.CastShadow = false
	return p
end

-- Solid prop — collidable furniture/structure the player can't walk through
-- (tables, benches, prison bars…). No shadow, to keep the light/shadow cost down.
local function prop(parent, name, size, cf, color, material): Part
	local p = block(parent, name, size, cf, color, material)
	p.CastShadow = false
	return p -- CanCollide stays true (from block)
end

-- Place the floor slab; its top surface sits at local Y = 0.
local function buildFloor(parent: Instance)
	local s = Config.ROOM_SIZE
	block(
		parent,
		"Floor",
		Vector3.new(s, Config.FLOOR_THICKNESS, s),
		CFrame.new(0, -Config.FLOOR_THICKNESS / 2, 0),
		FLOOR_COLOR,
		FLOOR_MATERIAL
	)
end

-- Scatter bone fragments and dirt patches across the floor (old aesthetic).
local function buildDebris(parent: Instance, rng: Random)
	local half = Config.ROOM_SIZE / 2 - 2
	for _ = 1, rng:NextInteger(5, 9) do
		local bx = (rng:NextNumber() * 2 - 1) * half
		local bz = (rng:NextNumber() * 2 - 1) * half
		deco(
			parent,
			"Bone",
			Vector3.new(0.25, 0.12, rng:NextNumber() * 1.2 + 0.3),
			CFrame.new(bx, 0.06, bz) * CFrame.Angles(0, rng:NextNumber() * math.pi * 2, 0),
			BONE_COLOR,
			Enum.Material.SmoothPlastic
		)
	end
	for _ = 1, rng:NextInteger(3, 6) do
		local dx = (rng:NextNumber() * 2 - 1) * half
		local dz = (rng:NextNumber() * 2 - 1) * half
		deco(
			parent,
			"Dirt",
			Vector3.new(rng:NextNumber() * 2.5 + 0.8, 0.07, rng:NextNumber() * 2.5 + 0.8),
			CFrame.new(dx, 0.035, dz) * CFrame.Angles(0, rng:NextNumber() * math.pi, 0),
			DIRT_COLOR,
			Enum.Material.Ground
		)
	end
end

-- Build one edge wall, leaving a centred doorway (with a lintel above) if the
-- mask has a door on that edge. `axis` is "X" for N/S walls (run east–west) or
-- "Z" for E/W walls (run north–south).
-- params: parent, edgeOffset (Vector3 to the wall centre), axis, hasDoor, wallHeight
local function buildWall(parent: Instance, edgeOffset: Vector3, axis: string, hasDoor: boolean, wallHeight: number)
	local t = Config.WALL_THICKNESS
	-- N/S walls run a touch long so they seal the corners against the E/W walls.
	local span = if axis == "X" then Config.ROOM_SIZE + t * 2 else Config.ROOM_SIZE
	local midY = wallHeight / 2

	local function seg(length: number, along: number, y: number, h: number)
		-- `along` is the offset along the wall's run axis; `y`/`h` set height.
		local size = if axis == "X" then Vector3.new(length, h, t) else Vector3.new(t, h, length)
		local slide = if axis == "X" then Vector3.new(along, 0, 0) else Vector3.new(0, 0, along)
		local base = Vector3.new(edgeOffset.X, y, edgeOffset.Z)
		block(parent, "Wall", size, CFrame.new(base + slide), WALL_COLOR, WALL_MATERIAL)
	end

	if not hasDoor then
		seg(span, 0, midY, wallHeight)
		return
	end

	local doorW = Config.DOOR_WIDTH
	local doorH = math.min(Config.DOOR_HEIGHT, wallHeight - 1)
	local sideLen = (span - doorW) / 2
	local sideOffset = doorW / 2 + sideLen / 2
	-- Two side panels...
	seg(sideLen, sideOffset, midY, wallHeight)
	seg(sideLen, -sideOffset, midY, wallHeight)
	-- ...and a lintel filling the gap above the doorway.
	local lintelH = wallHeight - doorH
	if lintelH > 0.05 then
		seg(doorW, 0, doorH + lintelH / 2, lintelH)
	end
end

-- Ceiling slab whose underside sits at the top of the walls.
local function buildCeiling(parent: Instance, wallHeight: number)
	local s = Config.ROOM_SIZE + Config.WALL_THICKNESS * 2
	block(
		parent,
		"Ceiling",
		Vector3.new(s, Config.FLOOR_THICKNESS, s),
		CFrame.new(0, wallHeight + Config.FLOOR_THICKNESS / 2, 0),
		CEIL_COLOR,
		CEIL_MATERIAL
	)
end

-- A faint ceiling light (tagged so DarknessEffect can dim it as the zone passes).
local function buildCeilingLight(parent: Instance, wallHeight: number)
	local CollectionService = game:GetService("CollectionService")
	local anchor = deco(parent, "CeilingLight", Vector3.new(2, 0.2, 2), CFrame.new(0, wallHeight - 0.2, 0), CEIL_COLOR, Enum.Material.SmoothPlastic)
	anchor.Transparency = 1
	local light = Instance.new("PointLight")
	light.Range = 46
	light.Brightness = 0.18
	light.Color = Color3.fromRGB(255, 200, 130)
	light.Parent = anchor
	CollectionService:AddTag(anchor, "CeilingLight")
end

-- A wall torch: wood stick + Fire + warm PointLight, grouped + tagged so the
-- darkness effect can destroy it when the zone contracts past it.
local function buildTorch(parent: Instance, pos: Vector3)
	local CollectionService = game:GetService("CollectionService")
	local model = Instance.new("Model")
	model.Name = "Torch"
	model.Parent = parent

	local handle = deco(model, "Handle", Vector3.new(0.25, 1.1, 0.25), CFrame.new(pos), WOOD_COLOR, Enum.Material.Wood)
	handle.CanCollide = false

	local flame = deco(model, "Flame", Vector3.new(0.1, 0.1, 0.1), CFrame.new(pos + Vector3.new(0, 0.7, 0)), BONE_COLOR, Enum.Material.Neon)
	flame.Transparency = 1
	local fire = Instance.new("Fire")
	fire.Size = 2
	fire.Heat = 4
	fire.Color = Color3.fromRGB(255, 110, 15)
	fire.SecondaryColor = Color3.fromRGB(255, 190, 40)
	fire.Parent = flame
	local light = Instance.new("PointLight")
	light.Range = 16
	light.Brightness = 7
	light.Color = Color3.fromRGB(255, 140, 50)
	light.Parent = flame

	CollectionService:AddTag(model, "DungeonTorch")
end

-- Mount two torches on opposite corners so every room has warm light and the
-- centre is visible to navigate toward. (Two — not four — keeps the total
-- dynamic-light count reasonable across 25 rooms.)
local function buildCornerTorches(parent: Instance, wallHeight: number)
	local h = Config.ROOM_SIZE / 2 - 2
	local y = math.min(wallHeight - 3, 5)
	buildTorch(parent, Vector3.new(-h, y, -h))
	buildTorch(parent, Vector3.new(h, y, h))
end

-- Stone corner pillars — structure that breaks up the plain box.
local function buildCornerPillars(parent: Instance, wallHeight: number)
	local h = Config.ROOM_SIZE / 2 - 1.5
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			block(
				parent,
				"Pillar",
				Vector3.new(2.2, wallHeight, 2.2),
				CFrame.new(sx * h, wallHeight / 2, sz * h),
				WALL_COLOR,
				WALL_MATERIAL
			)
		end
	end
end

-- ── Reusable props ───────────────────────────────────────────────────────────

local function buildTable(parent, cx, cz, length, width)
	local topY = 2.6
	prop(parent, "TableTop", Vector3.new(length, 0.3, width), CFrame.new(cx, topY, cz), WOOD_COLOR, Enum.Material.Wood)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			prop(parent, "Leg", Vector3.new(0.4, topY, 0.4), CFrame.new(cx + sx * (length / 2 - 0.5), topY / 2, cz + sz * (width / 2 - 0.5)), DARK_WOOD, Enum.Material.Wood)
		end
	end
end

local function buildBench(parent, cx, cz, length, alongX: boolean)
	local sizeXZ = if alongX then Vector3.new(length, 0.9, 1.2) else Vector3.new(1.2, 0.9, length)
	prop(parent, "Bench", sizeXZ, CFrame.new(cx, 0.45, cz), DARK_WOOD, Enum.Material.Wood)
end

local function buildBookshelf(parent, cf: CFrame, height: number)
	-- Tall wood frame...
	local shelf = block(parent, "Bookshelf", Vector3.new(5, height, 1.2), cf, DARK_WOOD, Enum.Material.Wood)
	shelf.CanCollide = true
	-- ...with rows of coloured "books" on the front face.
	local bookColors = { Color3.fromRGB(120, 40, 40), Color3.fromRGB(40, 70, 120), Color3.fromRGB(60, 100, 50), Color3.fromRGB(150, 130, 60) }
	local rows = math.floor(height / 1.6)
	for r = 1, rows do
		local y = -height / 2 + 0.9 + (r - 1) * 1.6
		for b = -2, 2 do
			local c = bookColors[((r + b) % #bookColors) + 1]
			deco(parent, "Books", Vector3.new(0.8, 1.1, 0.5), cf * CFrame.new(b * 0.9, y, 0.6), c, Enum.Material.SmoothPlastic)
		end
	end
end

local function buildBarrel(parent, pos: Vector3)
	local b = deco(parent, "Barrel", Vector3.new(2, 2.6, 2), CFrame.new(pos + Vector3.new(0, 1.3, 0)), WOOD_COLOR, Enum.Material.Wood)
	b.Shape = Enum.PartType.Cylinder
	b.CFrame = CFrame.new(pos + Vector3.new(0, 1.3, 0)) * CFrame.Angles(0, 0, math.rad(90))
	b.CanCollide = true
end

local function buildCrate(parent, pos: Vector3, size: number)
	local c = block(parent, "Crate", Vector3.new(size, size, size), CFrame.new(pos + Vector3.new(0, size / 2, 0)), WOOD_COLOR, Enum.Material.WoodPlanks)
	c.CanCollide = true
end

local function buildBonePile(parent, pos: Vector3, rng: Random)
	for _ = 1, rng:NextInteger(5, 9) do
		deco(
			parent,
			"Bone",
			Vector3.new(0.3, 0.25, rng:NextNumber() * 1.6 + 0.5),
			CFrame.new(pos + Vector3.new((rng:NextNumber() - 0.5) * 2.5, rng:NextNumber() * 0.6, (rng:NextNumber() - 0.5) * 2.5)) * CFrame.Angles(rng:NextNumber() * 0.4, rng:NextNumber() * math.pi * 2, rng:NextNumber() * 0.4),
			BONE_COLOR,
			Enum.Material.SmoothPlastic
		)
	end
	local skull = deco(parent, "Skull", Vector3.new(0.9, 0.9, 1.1), CFrame.new(pos + Vector3.new(0, 0.5, 0)), BONE_COLOR, Enum.Material.SmoothPlastic)
	skull.Shape = Enum.PartType.Ball
end

local function buildCoffin(parent, cf: CFrame)
	block(parent, "Coffin", Vector3.new(3, 1.6, 7), cf, WALL_COLOR, Enum.Material.Slate)
	deco(parent, "CoffinLid", Vector3.new(3.2, 0.4, 7.2), cf * CFrame.new(0, 1, 0), Color3.fromRGB(80, 78, 84), Enum.Material.Slate)
end

local function buildWeaponRack(parent, cf: CFrame)
	block(parent, "Rack", Vector3.new(6, 5, 0.6), cf, DARK_WOOD, Enum.Material.Wood)
	for i = -2, 2 do
		-- Hung swords: thin blade + crossguard.
		deco(parent, "Blade", Vector3.new(0.25, 3.2, 0.25), cf * CFrame.new(i * 1.1, 0.2, 0.5), METAL_COLOR, Enum.Material.Metal)
		deco(parent, "Guard", Vector3.new(1.1, 0.3, 0.3), cf * CFrame.new(i * 1.1, 1.5, 0.5), WOOD_COLOR, Enum.Material.Wood)
	end
end

local function buildAnvil(parent, pos: Vector3)
	block(parent, "AnvilBase", Vector3.new(1.6, 1.4, 1.6), CFrame.new(pos + Vector3.new(0, 0.7, 0)), DARK_WOOD, Enum.Material.Wood)
	block(parent, "Anvil", Vector3.new(1.4, 0.9, 3), CFrame.new(pos + Vector3.new(0, 1.85, 0)), METAL_COLOR, Enum.Material.Metal)
end

local function buildBed(parent, cx, cz)
	block(parent, "BedFrame", Vector3.new(4, 1, 7), CFrame.new(cx, 0.6, cz), DARK_WOOD, Enum.Material.Wood)
	deco(parent, "Mattress", Vector3.new(3.6, 0.6, 6.4), CFrame.new(cx, 1.3, cz), Color3.fromRGB(120, 110, 95), Enum.Material.Fabric)
	deco(parent, "Pillow", Vector3.new(3, 0.5, 1.6), CFrame.new(cx, 1.7, cz - 2.4), Color3.fromRGB(170, 160, 145), Enum.Material.Fabric)
end

-- A bank of solid prison-cell bars (vertical metal rods + a top rail), with a
-- central gate gap so players can still pass through (full connectivity means a
-- door may sit on the far wall — a wall of bars must not trap anyone).
local function buildBars(parent, cf: CFrame, width: number, height: number, gap: number)
	gap = gap or 0
	local count = math.floor(width / 1.1)
	for i = 0, count do
		local x = -width / 2 + i * (width / count)
		if math.abs(x) > gap / 2 then
			prop(parent, "Bar", Vector3.new(0.3, height, 0.3), cf * CFrame.new(x, height / 2, 0), METAL_COLOR, Enum.Material.Metal)
		end
	end
	-- Top rail sits overhead (players walk under), so it can be decorative.
	deco(parent, "BarRail", Vector3.new(width, 0.3, 0.3), cf * CFrame.new(0, height, 0), METAL_COLOR, Enum.Material.Metal)
end

local function buildBrazier(parent, pos: Vector3)
	local CollectionService = game:GetService("CollectionService")
	local model = Instance.new("Model")
	model.Name = "Brazier"
	model.Parent = parent
	prop(model, "Stem", Vector3.new(0.6, 3, 0.6), CFrame.new(pos + Vector3.new(0, 1.5, 0)), METAL_COLOR, Enum.Material.Metal)
	local bowl = deco(model, "Bowl", Vector3.new(2.4, 1, 2.4), CFrame.new(pos + Vector3.new(0, 3.2, 0)), METAL_COLOR, Enum.Material.Metal)
	bowl.Shape = Enum.PartType.Ball
	local fire = Instance.new("Fire")
	fire.Size = 4
	fire.Heat = 6
	fire.Color = Color3.fromRGB(255, 120, 25)
	fire.Parent = bowl
	local light = Instance.new("PointLight")
	light.Range = 22
	light.Brightness = 8
	light.Color = Color3.fromRGB(255, 150, 60)
	light.Parent = bowl
	CollectionService:AddTag(model, "DungeonTorch")
end

-- ── Theme dispatch ───────────────────────────────────────────────────────────
-- Each function decorates the interior. ctx = { half, wallHeight, rng }.
type Ctx = { half: number, wallHeight: number, rng: Random }

local THEME_BUILDERS: { [string]: (Instance, Ctx) -> () } = {}

THEME_BUILDERS.Entrance = function(parent, ctx)
	-- Welcoming, mostly clear. A banner + a couple of guiding braziers.
	deco(parent, "Banner", Vector3.new(4, 8, 0.3), CFrame.new(0, ctx.wallHeight / 2, -ctx.half + 1), CLOTH_RED, Enum.Material.Fabric)
	deco(parent, "BannerCrest", Vector3.new(2.4, 2.4, 0.4), CFrame.new(0, ctx.wallHeight / 2 + 1, -ctx.half + 1.1), GOLD_COLOR, Enum.Material.Metal)
	buildBrazier(parent, Vector3.new(-5, 0, ctx.half - 5))
	buildBrazier(parent, Vector3.new(5, 0, ctx.half - 5))
end

THEME_BUILDERS.Boss = function(parent, ctx)
	-- Throne on a raised dais, big braziers, scattered bones.
	local dais = block(parent, "Dais", Vector3.new(14, 1.5, 10), CFrame.new(0, 0.75, -ctx.half + 7), WALL_COLOR, Enum.Material.Slate)
	dais.CanCollide = true
	block(parent, "ThroneSeat", Vector3.new(5, 1, 4), CFrame.new(0, 2.5, -ctx.half + 7), DARK_WOOD, Enum.Material.Wood)
	block(parent, "ThroneBack", Vector3.new(5, 7, 1), CFrame.new(0, 5.5, -ctx.half + 8.5), DARK_WOOD, Enum.Material.Wood)
	deco(parent, "ThroneCrest", Vector3.new(2, 2, 0.6), CFrame.new(0, 9, -ctx.half + 9), GOLD_COLOR, Enum.Material.Metal)
	buildBrazier(parent, Vector3.new(-9, 0, -ctx.half + 6))
	buildBrazier(parent, Vector3.new(9, 0, -ctx.half + 6))
	buildBonePile(parent, Vector3.new(-6, 0, 4), ctx.rng)
	buildBonePile(parent, Vector3.new(7, 0, 6), ctx.rng)
end

THEME_BUILDERS.Treasure = function(parent, ctx)
	-- Vault: chests + a glittering gold pile + candles.
	for _, x in { -6, 0, 6 } do
		local chest = block(parent, "Chest", Vector3.new(3, 2.2, 2), CFrame.new(x, 1.1, ctx.half - 5), DARK_WOOD, Enum.Material.Wood)
		deco(parent, "ChestBand", Vector3.new(3.2, 0.4, 2.2), CFrame.new(x, 1.9, ctx.half - 5), GOLD_COLOR, Enum.Material.Metal)
		chest:SetAttribute("PotentialMimic", true) -- hook for a future Mimic monster
	end
	local pile = deco(parent, "GoldPile", Vector3.new(6, 2, 6), CFrame.new(0, 1, 0), GOLD_COLOR, Enum.Material.Foil)
	pile.Shape = Enum.PartType.Ball
	buildBrazier(parent, Vector3.new(-7, 0, -7))
	buildBrazier(parent, Vector3.new(7, 0, -7))
end

THEME_BUILDERS.Dining = function(parent, ctx)
	-- Long central table flanked by benches; plates + a chandelier.
	buildTable(parent, 0, 0, 14, 4)
	buildBench(parent, 0, -3.2, 14, true)
	buildBench(parent, 0, 3.2, 14, true)
	for i = -2, 2 do
		deco(parent, "Plate", Vector3.new(1.2, 0.15, 1.2), CFrame.new(i * 2.6, 2.85, -1), Color3.fromRGB(180, 175, 165), Enum.Material.SmoothPlastic)
		deco(parent, "Plate", Vector3.new(1.2, 0.15, 1.2), CFrame.new(i * 2.6, 2.85, 1), Color3.fromRGB(180, 175, 165), Enum.Material.SmoothPlastic)
	end
	-- Chandelier
	deco(parent, "ChandelierRing", Vector3.new(4, 0.4, 4), CFrame.new(0, ctx.wallHeight - 2, 0), DARK_WOOD, Enum.Material.Wood)
	buildBrazier(parent, Vector3.new(-ctx.half + 4, 0, 0))
end

THEME_BUILDERS.Library = function(parent, ctx)
	-- Tall shelves lining the solid edges + a reading desk.
	-- Shelves flank the doorway (centred at 0), clear of the ±4.5 stud opening.
	buildBookshelf(parent, CFrame.new(-ctx.half + 1.2, ctx.wallHeight / 2, -7) * CFrame.Angles(0, math.rad(90), 0), ctx.wallHeight - 2)
	buildBookshelf(parent, CFrame.new(-ctx.half + 1.2, ctx.wallHeight / 2, 7) * CFrame.Angles(0, math.rad(90), 0), ctx.wallHeight - 2)
	buildBookshelf(parent, CFrame.new(ctx.half - 1.2, ctx.wallHeight / 2, -7) * CFrame.Angles(0, math.rad(-90), 0), ctx.wallHeight - 2)
	buildBookshelf(parent, CFrame.new(ctx.half - 1.2, ctx.wallHeight / 2, 7) * CFrame.Angles(0, math.rad(-90), 0), ctx.wallHeight - 2)
	buildTable(parent, 0, 0, 6, 3)
	prop(parent, "Chair", Vector3.new(2, 3, 2), CFrame.new(0, 1.5, 3), DARK_WOOD, Enum.Material.Wood)
	deco(parent, "Scroll", Vector3.new(2, 0.2, 1.2), CFrame.new(0, 2.85, 0), Color3.fromRGB(200, 190, 150), Enum.Material.SmoothPlastic)
end

THEME_BUILDERS.Prison = function(parent, ctx)
	-- A row of barred cells along one side → instant "sub-areas".
	local bz = ctx.half - 6
	buildBars(parent, CFrame.new(0, 0, bz - 4), ctx.half * 2 - 4, ctx.wallHeight - 1, Config.DOOR_WIDTH)
	for _, x in { -ctx.half + 5, 0, ctx.half - 5 } do
		deco(parent, "Chain", Vector3.new(0.3, ctx.wallHeight - 3, 0.3), CFrame.new(x, (ctx.wallHeight - 3) / 2, -ctx.half + 1.5), METAL_COLOR, Enum.Material.Metal)
	end
	buildBonePile(parent, Vector3.new(-ctx.half + 5, 0, bz), ctx.rng) -- a prisoner who didn't make it
	buildCrate(parent, Vector3.new(ctx.half - 5, 0, bz), 2.5)
end

THEME_BUILDERS.Armory = function(parent, ctx)
	-- Racks sit to one side of the centred doorways so they never block a door.
	buildWeaponRack(parent, CFrame.new(-8, 2.7, -ctx.half + 1))
	buildWeaponRack(parent, CFrame.new(-ctx.half + 1, 2.7, 8) * CFrame.Angles(0, math.rad(90), 0))
	buildAnvil(parent, Vector3.new(6, 0, 5))
	buildBarrel(parent, Vector3.new(ctx.half - 4, 0, ctx.half - 4))
	-- Shields on the wall.
	for _, z in { -3, 3 } do
		local sh = deco(parent, "Shield", Vector3.new(0.3, 3, 2.2), CFrame.new(ctx.half - 1, ctx.wallHeight / 2, z), Color3.fromRGB(90, 30, 30), Enum.Material.Metal)
		sh.Shape = Enum.PartType.Block
	end
end

THEME_BUILDERS.Crypt = function(parent, ctx)
	buildCoffin(parent, CFrame.new(-5, 0.8, -3))
	buildCoffin(parent, CFrame.new(5, 0.8, 3) * CFrame.Angles(0, math.rad(20), 0))
	buildBonePile(parent, Vector3.new(0, 0, 6), ctx.rng)
	buildBonePile(parent, Vector3.new(-ctx.half + 5, 0, ctx.half - 5), ctx.rng)
	-- A few pillars to feel tomb-like.
	block(parent, "Pillar", Vector3.new(2, ctx.wallHeight, 2), CFrame.new(0, ctx.wallHeight / 2, -ctx.half + 5), WALL_COLOR, WALL_MATERIAL)
end

THEME_BUILDERS.Barracks = function(parent, ctx)
	buildBed(parent, -ctx.half + 4, -ctx.half + 6)
	buildBed(parent, -ctx.half + 4, ctx.half - 6)
	buildBed(parent, ctx.half - 4, -ctx.half + 6)
	buildBed(parent, ctx.half - 4, ctx.half - 6)
	buildTable(parent, 0, 0, 5, 3)
	buildCrate(parent, Vector3.new(0, 0, ctx.half - 5), 2)
end

THEME_BUILDERS.Storage = function(parent, ctx)
	-- Stacks of crates and barrels — a maze of clutter.
	buildCrate(parent, Vector3.new(-ctx.half + 5, 0, -ctx.half + 5), 3)
	buildCrate(parent, Vector3.new(-ctx.half + 5, 3, -ctx.half + 5), 2.4)
	buildCrate(parent, Vector3.new(-ctx.half + 5, 0, -ctx.half + 9), 2.4)
	buildCrate(parent, Vector3.new(ctx.half - 5, 0, ctx.half - 5), 3)
	buildCrate(parent, Vector3.new(ctx.half - 8, 0, ctx.half - 5), 2.2)
	buildBarrel(parent, Vector3.new(5, 0, -5))
	buildBarrel(parent, Vector3.new(7, 0, -5))
	buildBarrel(parent, Vector3.new(-6, 0, 6))
end

-- ── Spawn markers ─────────────────────────────────────────────────────────--
-- Candidate slots the InteractableSpawner reads. Each is an invisible anchored
-- marker with a SpawnType attribute; the spawner decides which actually fill.
-- Chest markers sit flush against the walls (offset from the centred doorways and
-- the corner pillars) so chests are never out in the open. Traps and loot stay
-- nearer the middle. Room half-extent is 17.
local NORMAL_SLOTS = {
	{ name = "Chest_A", spawnType = "Chest", pos = Vector3.new(-10, 0, -14.5) }, -- north wall
	{ name = "Chest_B", spawnType = "Chest", pos = Vector3.new(10, 0, 14.5) },   -- south wall
	{ name = "Chest_C", spawnType = "Chest", pos = Vector3.new(14.5, 0, -9) },   -- east wall
	{ name = "Shrine_A", spawnType = "Shrine", pos = Vector3.new(-14.5, 0, 8) }, -- west wall
	{ name = "Trap_A", spawnType = "Trap", pos = Vector3.new(8, 0, -8) },
	{ name = "Trap_B", spawnType = "Trap", pos = Vector3.new(-8, 0, 8) },
	{ name = "Loot_A", spawnType = "Loot", pos = Vector3.new(0, 0, -10) },
	{ name = "Loot_B", spawnType = "Loot", pos = Vector3.new(0, 0, 10) },
	{ name = "Loot_C", spawnType = "Loot", pos = Vector3.new(-9, 0, -2) },
	-- Enemy markers → dormant bone piles (the Spawner picks how many fill). Kept
	-- toward the interior and clear of the centred doorways so a pile never blocks
	-- a passage. Set an "EnemyType" attribute on a marker to choose a variant.
	{ name = "Enemy_A", spawnType = "Enemy", pos = Vector3.new(-6, 0, -6) },
	{ name = "Enemy_B", spawnType = "Enemy", pos = Vector3.new(6, 0, 6) },
	{ name = "Enemy_C", spawnType = "Enemy", pos = Vector3.new(7, 0, -10) },
	{ name = "Enemy_D", spawnType = "Enemy", pos = Vector3.new(-10, 0, 7) },
}

-- Build a "Spawns" folder of marker parts on a room model.
-- params: model, slots ({ {name, spawnType, pos} })
local function addSpawnMarkers(model: Model, slots: { { name: string, spawnType: string, pos: Vector3 } })
	local folder = Instance.new("Folder")
	folder.Name = "Spawns"
	folder.Parent = model
	for _, slot in slots do
		local marker = Instance.new("Part")
		marker.Name = slot.name
		marker.Size = Vector3.new(1, 1, 1)
		marker.CFrame = CFrame.new(slot.pos)
		marker.Anchored = true
		marker.CanCollide = false
		marker.Transparency = 1
		marker.CastShadow = false
		marker:SetAttribute("SpawnType", slot.spawnType)
		marker.Parent = folder
	end
end

-- ── Boss lair (special 2×2 room) ─────────────────────────────────────────────

-- Build the BOSS LAIR: a towering hall the size of 4 normal rooms (2×2) with a
-- super-high ceiling, a blood pentagram ringed by dim candles, a great hanging
-- chandelier, braziers and a throne. Built at the local origin like other rooms;
-- the Generator positions it over the central 2×2 block. Each wall carries TWO
-- doorways (at ±ROOM_SIZE/2) so they line up with the four neighbour rooms per side.
-- params: rng (seeded Random)
-- returns: Model with an Anchor PrimaryPart at the floor centre
function RoomBuilder.buildBoss(rng: Random): Model
	local CollectionService = game:GetService("CollectionService")
	local model = Instance.new("Model")
	model.Name = "Boss_Lair"

	local RS = Config.ROOM_SIZE
	local half = RS -- boss half-extent → full footprint is 2×RS square
	local t = Config.WALL_THICKNESS
	local H = 60 -- super-high, scary ceiling
	local doorH = Config.DOOR_HEIGHT
	local doorW = Config.DOOR_WIDTH
	local BLOOD = Color3.fromRGB(110, 0, 0)
	local IRON = Color3.fromRGB(33, 33, 38)

	-- Floor + scattered bones/dirt.
	block(model, "Floor", Vector3.new(RS * 2, Config.FLOOR_THICKNESS, RS * 2), CFrame.new(0, -Config.FLOOR_THICKNESS / 2, 0), FLOOR_COLOR, FLOOR_MATERIAL)
	buildDebris(model, rng)

	-- Towering walls; two doorways per side at ±RS/2.
	local function bossWall(axis: string, edgeOffset: Vector3)
		local span = if axis == "X" then RS * 2 + t * 2 else RS * 2
		local midY = H / 2
		local function seg(length: number, along: number, y: number, h: number)
			if length <= 0.05 then
				return
			end
			local size = if axis == "X" then Vector3.new(length, h, t) else Vector3.new(t, h, length)
			local slide = if axis == "X" then Vector3.new(along, 0, 0) else Vector3.new(0, 0, along)
			local base = Vector3.new(edgeOffset.X, y, edgeOffset.Z)
			block(model, "Wall", size, CFrame.new(base + slide), WALL_COLOR, WALL_MATERIAL)
		end
		local cursor = -span / 2
		for _, d in { -RS / 2, RS / 2 } do
			seg(d - doorW / 2 - cursor, (cursor + (d - doorW / 2)) / 2, midY, H)
			local lintelH = H - doorH
			if lintelH > 0.05 then
				seg(doorW, d, doorH + lintelH / 2, lintelH)
			end
			cursor = d + doorW / 2
		end
		seg(span / 2 - cursor, (cursor + span / 2) / 2, midY, H)
	end
	bossWall("X", Vector3.new(0, 0, -half - t / 2))
	bossWall("X", Vector3.new(0, 0, half + t / 2))
	bossWall("Z", Vector3.new(half + t / 2, 0, 0))
	bossWall("Z", Vector3.new(-half - t / 2, 0, 0))

	-- Ceiling.
	block(model, "Ceiling", Vector3.new(RS * 2 + t * 2, Config.FLOOR_THICKNESS, RS * 2 + t * 2), CFrame.new(0, H + Config.FLOOR_THICKNESS / 2, 0), CEIL_COLOR, CEIL_MATERIAL)

	-- ── Blood pentagram on the floor ─────────────────────────────────────────
	local function flatLine(x1: number, z1: number, x2: number, z2: number, width: number)
		local dx, dz = x2 - x1, z2 - z1
		local len = math.sqrt(dx * dx + dz * dz)
		local cf = CFrame.new((x1 + x2) / 2, 0.07, (z1 + z2) / 2) * CFrame.Angles(0, math.atan2(-dz, dx), 0)
		deco(model, "Sigil", Vector3.new(len, 0.14, width), cf, BLOOD, Enum.Material.Neon)
	end
	local R = 11
	local pts = {}
	for i = 0, 4 do
		local a = -math.pi / 2 + i * (2 * math.pi / 5)
		pts[i] = { x = math.cos(a) * R, z = math.sin(a) * R }
	end
	-- Star: connect every second point (0-2-4-1-3-0).
	local order = { 0, 2, 4, 1, 3, 0 }
	for i = 1, #order - 1 do
		local a, b = pts[order[i]], pts[order[i + 1]]
		flatLine(a.x, a.z, b.x, b.z, 0.7)
	end
	-- Enclosing circle drawn as short chords.
	local Rc = R + 1.6
	local circleSegs = 40
	for i = 0, circleSegs - 1 do
		local a1 = i / circleSegs * 2 * math.pi
		local a2 = (i + 1) / circleSegs * 2 * math.pi
		flatLine(math.cos(a1) * Rc, math.sin(a1) * Rc, math.cos(a2) * Rc, math.sin(a2) * Rc, 0.5)
	end

	-- A single candle (wax + flame + PointLight), tagged for the darkness system.
	local function buildCandle(pos: Vector3, range: number, brightness: number)
		local m = Instance.new("Model")
		m.Name = "Candle"
		m.Parent = model
		deco(m, "Wax", Vector3.new(0.45, 1.3, 0.45), CFrame.new(pos + Vector3.new(0, 0.65, 0)), Color3.fromRGB(225, 215, 190), Enum.Material.SmoothPlastic)
		local flame = deco(m, "Flame", Vector3.new(0.1, 0.1, 0.1), CFrame.new(pos + Vector3.new(0, 1.45, 0)), BONE_COLOR, Enum.Material.Neon)
		flame.Transparency = 1
		local fire = Instance.new("Fire")
		fire.Size = 1
		fire.Heat = 1
		fire.Color = Color3.fromRGB(255, 150, 45)
		fire.SecondaryColor = Color3.fromRGB(255, 205, 90)
		fire.Parent = flame
		local light = Instance.new("PointLight")
		light.Range = range
		light.Brightness = brightness
		light.Color = Color3.fromRGB(255, 150, 70)
		light.Parent = flame
		CollectionService:AddTag(m, "DungeonTorch")
	end

	-- Dim candles ringing the sigil.
	local candleRing = Rc + 2.5
	for i = 0, 11 do
		local a = i / 12 * 2 * math.pi
		buildCandle(Vector3.new(math.cos(a) * candleRing, 0, math.sin(a) * candleRing), 9, 1.6)
	end

	-- ── Great hanging chandelier (the room's main glow, from high above) ──────
	local hubY = H - 18
	deco(model, "ChandelierChain", Vector3.new(0.35, 18, 0.35), CFrame.new(0, H - 9, 0), IRON, Enum.Material.Metal)
	deco(model, "ChandelierHub", Vector3.new(2, 1.2, 2), CFrame.new(0, hubY, 0), IRON, Enum.Material.Metal)
	local CR = 7
	local ringSegs = 18
	for i = 0, ringSegs - 1 do
		local a1 = i / ringSegs * 2 * math.pi
		local a2 = (i + 1) / ringSegs * 2 * math.pi
		local x1, z1 = math.cos(a1) * CR, math.sin(a1) * CR
		local x2, z2 = math.cos(a2) * CR, math.sin(a2) * CR
		local dx, dz = x2 - x1, z2 - z1
		local cf = CFrame.new((x1 + x2) / 2, hubY, (z1 + z2) / 2) * CFrame.Angles(0, math.atan2(-dz, dx), 0)
		deco(model, "Ring", Vector3.new(math.sqrt(dx * dx + dz * dz) + 0.1, 0.4, 0.4), cf, IRON, Enum.Material.Metal)
	end
	for i = 0, 3 do
		local a = i / 4 * 2 * math.pi
		deco(model, "Arm", Vector3.new(CR, 0.3, 0.3), CFrame.new(math.cos(a) * CR / 2, hubY + 0.2, math.sin(a) * CR / 2) * CFrame.Angles(0, math.atan2(-math.sin(a), math.cos(a)), 0), IRON, Enum.Material.Metal)
	end
	for i = 0, 7 do
		local a = i / 8 * 2 * math.pi
		buildCandle(Vector3.new(math.cos(a) * CR, hubY + 0.3, math.sin(a) * CR), 34, 3.5)
	end

	-- ── Throne, braziers, bones ──────────────────────────────────────────────
	local dais = block(model, "Dais", Vector3.new(18, 2, 12), CFrame.new(0, 1, -half + 9), WALL_COLOR, Enum.Material.Slate)
	dais.CastShadow = false
	block(model, "ThroneSeat", Vector3.new(6, 1.2, 5), CFrame.new(0, 3.6, -half + 9), DARK_WOOD, Enum.Material.Wood)
	block(model, "ThroneBack", Vector3.new(6, 10, 1.2), CFrame.new(0, 8, -half + 11), DARK_WOOD, Enum.Material.Wood)
	deco(model, "ThroneCrest", Vector3.new(2.6, 2.6, 0.8), CFrame.new(0, 13.5, -half + 11.5), GOLD_COLOR, Enum.Material.Metal)
	buildBrazier(model, Vector3.new(-12, 0, -half + 8))
	buildBrazier(model, Vector3.new(12, 0, -half + 8))
	buildBonePile(model, Vector3.new(-R - 4, 0, R + 3), rng)
	buildBonePile(model, Vector3.new(R + 4, 0, R + 4), rng)

	-- Boss spawn slots: a guaranteed high-tier chest in front of the throne + loot,
	-- plus guard bone piles flanking the approach to the throne (the 2×2 lair is
	-- big, so these sit well inside the perimeter doorways at ±RS/2).
	addSpawnMarkers(model, {
		{ name = "Chest_Throne", spawnType = "Chest", pos = Vector3.new(0, 0, -half + 16) },
		{ name = "Loot_L", spawnType = "Loot", pos = Vector3.new(-14, 0, 14) },
		{ name = "Loot_R", spawnType = "Loot", pos = Vector3.new(14, 0, 14) },
		{ name = "Enemy_GuardL", spawnType = "Enemy", pos = Vector3.new(-16, 0, -2) },
		{ name = "Enemy_GuardR", spawnType = "Enemy", pos = Vector3.new(16, 0, -2) },
		{ name = "Enemy_GuardC", spawnType = "Enemy", pos = Vector3.new(0, 0, 16) },
		{ name = "Enemy_GuardF", spawnType = "Enemy", pos = Vector3.new(0, 0, 26) },
	})

	-- Anchor (PrimaryPart). Door capping is handled by the Generator's perimeter pass.
	local anchor = deco(model, Config.ANCHOR_NAME, Vector3.new(2, 1, 2), CFrame.new(0, 0, 0), WALL_COLOR, Enum.Material.SmoothPlastic)
	anchor.Transparency = 1
	model.PrimaryPart = anchor
	model:SetAttribute(Config.DOORS_ATTRIBUTE, "")
	return model
end

-- ── Public build ─────────────────────────────────────────────────────────────

-- Build a complete themed room Model for one cell.
-- params: theme (drives the interior + height), mask (door mask), rng (seeded Random)
-- returns: Model with Anchor PrimaryPart + "Doors" attribute, built at the
--          local origin so the Placer can position it.
function RoomBuilder.build(theme: string, mask: number, rng: Random): Model
	local model = Instance.new("Model")
	model.Name = string.format("%s_%s", theme, DoorMask.toString(mask) ~= "" and DoorMask.toString(mask) or "Sealed")

	-- Pick a height for this theme, jitter it, clamp to the allowed range.
	local base = THEME_HEIGHT[theme] or 13
	local wallHeight = math.clamp(base + rng:NextInteger(-1, 1), Config.WALL_HEIGHT_MIN, Config.WALL_HEIGHT_MAX)
	local half = Config.ROOM_SIZE / 2

	-- Shell: floor, debris, four walls, ceiling, lighting.
	buildFloor(model)
	buildDebris(model, rng)
	buildWall(model, Vector3.new(0, 0, -half - Config.WALL_THICKNESS / 2), "X", DoorMask.has(mask, DoorMask.N), wallHeight)
	buildWall(model, Vector3.new(0, 0, half + Config.WALL_THICKNESS / 2), "X", DoorMask.has(mask, DoorMask.S), wallHeight)
	buildWall(model, Vector3.new(half + Config.WALL_THICKNESS / 2, 0, 0), "Z", DoorMask.has(mask, DoorMask.E), wallHeight)
	buildWall(model, Vector3.new(-half - Config.WALL_THICKNESS / 2, 0, 0), "Z", DoorMask.has(mask, DoorMask.W), wallHeight)
	buildCeiling(model, wallHeight)
	buildCeilingLight(model, wallHeight)
	buildCornerTorches(model, wallHeight)

	-- Interior: themed props. (Boss room skips the corner pillars so the throne
	-- area stays open.)
	if theme ~= "Boss" and theme ~= "Entrance" then
		buildCornerPillars(model, wallHeight)
	end
	local builder = THEME_BUILDERS[theme]
	if builder then
		builder(model, { half = half, wallHeight = wallHeight, rng = rng })
	end

	-- Candidate interactable slots for the spawner.
	addSpawnMarkers(model, NORMAL_SLOTS)

	-- Invisible floor-centre Anchor → PrimaryPart.
	local anchor = deco(model, Config.ANCHOR_NAME, Vector3.new(2, 1, 2), CFrame.new(0, 0, 0), WALL_COLOR, Enum.Material.SmoothPlastic)
	anchor.Transparency = 1
	model.PrimaryPart = anchor

	model:SetAttribute(Config.DOORS_ATTRIBUTE, DoorMask.toString(mask))
	return model
end

return RoomBuilder

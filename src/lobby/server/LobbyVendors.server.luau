--!strict
-- LobbyVendors.server.luau
-- Builds the three vendor stalls (Armour NW, Weapons NE, Training SW) and the
-- relocated leaderboard pillar at the north end of the plaza. All visual
-- decoration; no interaction wired yet — these are placeholders waiting for
-- the shop / class-selection systems described in project_todos.md.

local CollectionService = game:GetService("CollectionService")
local Workspace         = game:GetService("Workspace")

local room = Workspace:WaitForChild("LobbyRoom")

local COL_STONE = BrickColor.new("Medium stone grey")
local COL_DARK  = BrickColor.new("Dark stone grey")
local COL_BLACK = BrickColor.new("Really black")
local COL_BROWN = BrickColor.new("Reddish brown")
local COL_RED   = BrickColor.new("Crimson")
local COL_GOLD  = BrickColor.new("Br. yellowish orange")
local COL_BLUE  = BrickColor.new("Bright blue")
local COL_SILVER_RGB = Color3.fromRGB(170, 175, 185)
local MAT_SLATE  = Enum.Material.Slate
local MAT_WOOD   = Enum.Material.WoodPlanks
local MAT_METAL  = Enum.Material.Metal
local MAT_FABRIC = Enum.Material.Fabric
local MAT_NEON   = Enum.Material.Neon
local MAT_SMOOTH = Enum.Material.SmoothPlastic

-- ── Helpers ──────────────────────────────────────────────────────────────────

local function part(name: string, size: Vector3, cf: CFrame, col: BrickColor, mat: Enum.Material): Part
	local p         = Instance.new("Part")
	p.Name          = name
	p.Size          = size
	p.CFrame        = cf
	p.Anchored      = true
	p.BrickColor    = col
	p.Material      = mat
	p.Parent        = room
	return p
end

local function colorPart(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material): Part
	local p         = Instance.new("Part")
	p.Name          = name
	p.Size          = size
	p.CFrame        = cf
	p.Anchored      = true
	p.Color         = color
	p.Material      = mat
	p.Parent        = room
	return p
end

local function sphere(name: string, size: Vector3, cf: CFrame, col: BrickColor, mat: Enum.Material): Part
	local p = part(name, size, cf, col, mat)
	p.Shape = Enum.PartType.Ball
	return p
end

local function cylinder(name: string, size: Vector3, cf: CFrame, col: BrickColor, mat: Enum.Material): Part
	local p = part(name, size, cf, col, mat)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function makeSurfaceSign(parent: BasePart, text: string)
	local gui            = Instance.new("SurfaceGui")
	gui.Face             = Enum.NormalId.Front
	gui.CanvasSize       = Vector2.new(400, 120)
	gui.LightInfluence   = 0
	gui.Parent           = parent
	local label                  = Instance.new("TextLabel")
	label.Size                   = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Text                   = text
	label.Font                   = Enum.Font.GothamBold
	label.TextScaled             = true
	label.TextColor3             = Color3.new(1, 1, 1)
	label.TextStrokeColor3       = Color3.new(0, 0, 0)
	label.TextStrokeTransparency = 0.4
	label.Parent                 = gui
end

-- Single wooden barrel; the cylinder is rotated so its axis is vertical.
local function buildBarrel(name: string, pos: Vector3)
	cylinder(name,
		Vector3.new(2.8, 2.2, 2.2),
		CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90)),
		COL_BROWN, MAT_WOOD)
end

-- ── Helper: shopfront frame ──────────────────────────────────────────────────
-- Three stone walls + wooden roof + wooden counter + hanging sign out front.
-- Returns a small descriptor so callers can position props relative to the
-- frame without re-deriving its dimensions.

type ShopFrame = {
	origin     : Vector3,
	width      : number,
	depth      : number,
	height     : number,
	backWallZ  : number,  -- z of the inside face of the back wall
	leftInnerX : number,  -- x of the inside face of the left wall
	rightInnerX: number,  -- x of the inside face of the right wall
}

local SHOP_W, SHOP_D, SHOP_H = 16, 12, 10

local function buildShopFrame(name: string, origin: Vector3, label: string): ShopFrame
	local W, D, H = SHOP_W, SHOP_D, SHOP_H

	part(name .. "Back",
		Vector3.new(W, H, 1),
		CFrame.new(origin.X, origin.Y + H / 2, origin.Z - D / 2),
		COL_STONE, MAT_SLATE)
	part(name .. "LeftWall",
		Vector3.new(1, H, D),
		CFrame.new(origin.X - W / 2, origin.Y + H / 2, origin.Z),
		COL_STONE, MAT_SLATE)
	part(name .. "RightWall",
		Vector3.new(1, H, D),
		CFrame.new(origin.X + W / 2, origin.Y + H / 2, origin.Z),
		COL_STONE, MAT_SLATE)
	part(name .. "Roof",
		Vector3.new(W + 2, 0.5, D + 2),
		CFrame.new(origin.X, origin.Y + H + 0.5, origin.Z),
		COL_BROWN, MAT_WOOD)
	-- Front counter (open-facing south).
	part(name .. "Counter",
		Vector3.new(W - 2, 3, 2),
		CFrame.new(origin.X, origin.Y + 1.5, origin.Z + D / 2 - 1.5),
		COL_BROWN, MAT_WOOD)
	-- Hanging sign post + board out front.
	part(name .. "SignPost",
		Vector3.new(0.5, 5, 0.5),
		CFrame.new(origin.X, origin.Y + H + 2.5, origin.Z + D / 2 + 1.5),
		COL_BROWN, MAT_WOOD)
	local signBoard = part(name .. "Sign",
		Vector3.new(7, 2.2, 0.3),
		CFrame.new(origin.X, origin.Y + H + 1.5, origin.Z + D / 2 + 1.5),
		COL_BROWN, MAT_WOOD)
	makeSurfaceSign(signBoard, label)

	return {
		origin      = origin,
		width       = W,
		depth       = D,
		height      = H,
		backWallZ   = origin.Z - D / 2 + 0.5,
		leftInnerX  = origin.X - W / 2 + 0.5,
		rightInnerX = origin.X + W / 2 - 0.5,
	}
end

-- ── Vendor: ARMOUR (NW) ──────────────────────────────────────────────────────
-- Stone shopfront with: two armour stands (post + chestplate + helm), two
-- shields propped on the side walls, three barrels along the front, and a
-- pile of plate scraps on the counter.

local function buildArmourVendor()
	local origin = Vector3.new(-35, 0, -35)
	local shop = buildShopFrame("Armour", origin, "ARMOUR")

	-- Armour stands behind the counter.
	for i, dx in ipairs({ -3.5, 3.5 }) do
		local sx = origin.X + dx
		local sz = shop.backWallZ + 2.5
		-- Post
		part("ArmourStandPost" .. i, Vector3.new(0.4, 6, 0.4),
			CFrame.new(sx, 3, sz), COL_DARK, MAT_METAL)
		-- Shoulder cross-bar
		part("ArmourStandShoulder" .. i, Vector3.new(2.6, 0.3, 0.3),
			CFrame.new(sx, 5.2, sz), COL_DARK, MAT_METAL)
		-- Chestplate (silver)
		colorPart("ArmourStandChest" .. i, Vector3.new(2.6, 3, 1.2),
			CFrame.new(sx, 4, sz), COL_SILVER_RGB, MAT_METAL)
		-- Helm
		colorPart("ArmourStandHelm" .. i, Vector3.new(1.4, 1.4, 1.4),
			CFrame.new(sx, 6.2, sz), COL_SILVER_RGB, MAT_METAL).Shape = Enum.PartType.Ball
	end

	-- Shields propped on the inside of each side wall. Cylinder default axis
	-- is local +X — no rotation needed for a vertical disc facing inward.
	for i, sideX in ipairs({ shop.leftInnerX + 0.5, shop.rightInnerX - 0.5 }) do
		local shieldZ = origin.Z + 1
		local shield = cylinder("ArmourShield" .. i,
			Vector3.new(0.35, 3.2, 3.2),
			CFrame.new(sideX, 2.2, shieldZ),
			COL_RED, MAT_METAL)
		-- Gold cross on the shield face.
		part("ArmourShieldCross" .. i,
			Vector3.new(0.4, 2.4, 0.4),
			CFrame.new(sideX + (i == 1 and 0.25 or -0.25), 2.2, shieldZ),
			COL_GOLD, MAT_METAL)
		part("ArmourShieldBar" .. i,
			Vector3.new(0.4, 0.4, 2),
			CFrame.new(sideX + (i == 1 and 0.25 or -0.25), 2.2, shieldZ),
			COL_GOLD, MAT_METAL)
	end

	-- Barrels along the front counter line.
	buildBarrel("ArmourBarrel1", Vector3.new(origin.X - 6.5, 1.1, origin.Z + 5.5))
	buildBarrel("ArmourBarrel2", Vector3.new(origin.X - 6.5, 1.1, origin.Z + 3.0))
	buildBarrel("ArmourBarrel3", Vector3.new(origin.X + 6.5, 1.1, origin.Z + 5.5))

	-- Pile of plate scraps on the counter (a small stacked cube heap).
	colorPart("ArmourScrap1", Vector3.new(1.6, 0.6, 1.4),
		CFrame.new(origin.X - 1, 3.4, origin.Z + 4.5),
		COL_SILVER_RGB, MAT_METAL)
	colorPart("ArmourScrap2", Vector3.new(1.2, 0.5, 1.0),
		CFrame.new(origin.X + 0.8, 3.55, origin.Z + 4.7) * CFrame.Angles(0, math.rad(20), 0),
		COL_SILVER_RGB, MAT_METAL)
end

-- ── Vendor: WEAPONS (NE) ─────────────────────────────────────────────────────
-- Swords mounted on the back wall, a barrel of swords (hilts up), magic
-- staves leaning against the side wall, and a small stack of spellbooks on
-- the counter.

local function buildSwordOnWall(name: string, cf: CFrame)
	-- Blade
	colorPart(name .. "Blade", Vector3.new(0.2, 4, 0.55),
		cf, COL_SILVER_RGB, MAT_METAL)
	-- Crossguard
	colorPart(name .. "Guard", Vector3.new(0.25, 0.3, 1.8),
		cf * CFrame.new(0, -2.1, 0), COL_SILVER_RGB, MAT_METAL)
	-- Grip
	part(name .. "Grip", Vector3.new(0.25, 1, 0.45),
		cf * CFrame.new(0, -2.7, 0), COL_BROWN, MAT_FABRIC)
	-- Pommel
	sphere(name .. "Pommel", Vector3.new(0.45, 0.45, 0.45),
		cf * CFrame.new(0, -3.3, 0), COL_GOLD, MAT_METAL)
end

local function buildStaff(name: string, basePos: Vector3, leanAngle: number, crystalColor: BrickColor)
	-- A staff is a tall thin pole tilted slightly with a glowing crystal at the top.
	local poleCF = CFrame.new(basePos + Vector3.new(0, 3, 0)) * CFrame.Angles(0, 0, leanAngle)
	part(name .. "Pole", Vector3.new(0.3, 6, 0.3),
		poleCF, COL_BROWN, MAT_WOOD)
	-- The crystal sits above the pole's tip; compute the offset along the tilted axis.
	local tipOffset = CFrame.Angles(0, 0, leanAngle) * Vector3.new(0, 3.3, 0)
	sphere(name .. "Crystal", Vector3.new(0.7, 0.7, 0.7),
		CFrame.new(basePos + Vector3.new(0, 3, 0) + tipOffset),
		crystalColor, MAT_NEON)
end

local function buildWeaponsVendor()
	local origin = Vector3.new(35, 0, -35)
	local shop = buildShopFrame("Weapons", origin, "WEAPONS")

	-- Three swords mounted on the back wall, slightly above the counter.
	local swordRowY = 5.5
	for i, dx in ipairs({ -4.5, 0, 4.5 }) do
		local cf = CFrame.new(origin.X + dx, swordRowY + 2.4, shop.backWallZ + 0.5)
		buildSwordOnWall("WeaponWallSword" .. i, cf)
	end

	-- A barrel of swords (hilts up): a barrel with three swords sticking out the top.
	local barrelPos = Vector3.new(origin.X - 5, 1.1, origin.Z + 1.5)
	buildBarrel("WeaponBarrel1", barrelPos)
	for i, dx in ipairs({ -0.6, 0, 0.6 }) do
		local hiltX = barrelPos.X + dx
		local hiltZ = barrelPos.Z + (i - 2) * 0.4
		local upCF = CFrame.new(hiltX, 4.2, hiltZ) * CFrame.Angles(math.rad(10) * (i - 2), 0, math.rad(6) * (i - 2))
		colorPart("BarrelSwordBlade" .. i, Vector3.new(0.18, 3.5, 0.5),
			upCF, COL_SILVER_RGB, MAT_METAL)
		colorPart("BarrelSwordGuard" .. i, Vector3.new(0.22, 0.25, 1.5),
			upCF * CFrame.new(0, -1.85, 0), COL_SILVER_RGB, MAT_METAL)
		part("BarrelSwordGrip" .. i, Vector3.new(0.22, 0.8, 0.4),
			upCF * CFrame.new(0, -2.4, 0), COL_BROWN, MAT_FABRIC)
	end

	-- Two staves leaning against the right side wall.
	buildStaff("WeaponStaff1",
		Vector3.new(shop.rightInnerX - 0.6, 0, origin.Z + 1),
		math.rad(-12), COL_BLUE)
	buildStaff("WeaponStaff2",
		Vector3.new(shop.rightInnerX - 0.6, 0, origin.Z + 3.5),
		math.rad(-12), COL_RED)

	-- Stack of spellbooks on the counter.
	local counterTopY = 3.2
	local counterZ    = origin.Z + 4.5
	colorPart("Spellbook1", Vector3.new(1.6, 0.45, 1.1),
		CFrame.new(origin.X + 3, counterTopY, counterZ),
		Color3.fromRGB(70, 30, 20), MAT_FABRIC)
	colorPart("Spellbook2", Vector3.new(1.5, 0.4, 1.05),
		CFrame.new(origin.X + 3.1, counterTopY + 0.4, counterZ + 0.15) * CFrame.Angles(0, math.rad(8), 0),
		Color3.fromRGB(40, 50, 110), MAT_FABRIC)
	colorPart("Spellbook3", Vector3.new(1.4, 0.4, 1.0),
		CFrame.new(origin.X + 2.95, counterTopY + 0.8, counterZ - 0.05) * CFrame.Angles(0, math.rad(-12), 0),
		Color3.fromRGB(30, 70, 30), MAT_FABRIC)
end

-- ── Vendor: TRAINING (SW area) ───────────────────────────────────────────────
-- Three training dummies in a row and two bullseye targets on posts. Open
-- ground (no walls/roof) so it reads as a "training corner" rather than a shop.

local function buildTrainingDummy(name: string, pos: Vector3)
	-- Vertical post planted in the ground.
	part(name .. "Post", Vector3.new(0.6, 5.5, 0.6),
		CFrame.new(pos.X, 2.75, pos.Z), COL_BROWN, MAT_WOOD)
	-- Torso block strapped to the post.
	part(name .. "Torso", Vector3.new(2.2, 3, 1.2),
		CFrame.new(pos.X, 4.2, pos.Z), COL_BROWN, MAT_FABRIC)
	-- Arms (two short cross-bars sticking out either side).
	part(name .. "ArmL", Vector3.new(2.6, 0.6, 0.6),
		CFrame.new(pos.X - 2, 4.7, pos.Z), COL_BROWN, MAT_WOOD)
	part(name .. "ArmR", Vector3.new(2.6, 0.6, 0.6),
		CFrame.new(pos.X + 2, 4.7, pos.Z), COL_BROWN, MAT_WOOD)
	-- Head (sphere).
	sphere(name .. "Head", Vector3.new(1.4, 1.4, 1.4),
		CFrame.new(pos.X, 6.2, pos.Z), COL_BROWN, MAT_FABRIC)
end

local function buildBullseyeTarget(name: string, pos: Vector3)
	-- Wooden A-frame stand: two angled legs + a crossbar at the top.
	part(name .. "LegL", Vector3.new(0.45, 6, 0.45),
		CFrame.new(pos.X - 1.4, 3, pos.Z) * CFrame.Angles(0, 0, math.rad(8)),
		COL_BROWN, MAT_WOOD)
	part(name .. "LegR", Vector3.new(0.45, 6, 0.45),
		CFrame.new(pos.X + 1.4, 3, pos.Z) * CFrame.Angles(0, 0, math.rad(-8)),
		COL_BROWN, MAT_WOOD)
	part(name .. "Crossbar", Vector3.new(3.5, 0.4, 0.4),
		CFrame.new(pos.X, 5.6, pos.Z), COL_BROWN, MAT_WOOD)
	-- Concentric rings: outer white, red, white, red, bullseye (smaller cylinders stacked).
	local rings = {
		{ r = 3.0, c = Color3.fromRGB(240, 240, 240) },
		{ r = 2.4, c = Color3.fromRGB(220, 40, 40)   },
		{ r = 1.8, c = Color3.fromRGB(240, 240, 240) },
		{ r = 1.2, c = Color3.fromRGB(220, 40, 40)   },
		{ r = 0.6, c = Color3.fromRGB(255, 215, 0)   },
	}
	for i, r in ipairs(rings) do
		-- Cylinder's axis is local +X. Rotating -90° around world Y points the
		-- axis along world +Z, so the flat disc face is visible from spawn.
		-- Inner rings (higher i) sit slightly forward in Z so they layer over
		-- the outer ones without z-fighting.
		local depth   = 0.3
		local zOffset = (i - 1) * 0.08
		local ring    = colorPart(name .. "Ring" .. i,
			Vector3.new(depth, r.r * 2, r.r * 2),
			CFrame.new(pos.X, 4, pos.Z + 0.3 + zOffset)
				* CFrame.Angles(0, math.rad(-90), 0),
			r.c, MAT_SMOOTH)
		ring.Shape = Enum.PartType.Cylinder
	end
end

local function buildTrainingArea()
	local areaOriginZ = 28
	local areaOriginX = -35

	-- Sign on a post so players know what this corner is for.
	part("TrainingSignPost",
		Vector3.new(0.5, 6, 0.5),
		CFrame.new(areaOriginX, 3, areaOriginZ - 8),
		COL_BROWN, MAT_WOOD)
	local trainingSign = part("TrainingSign",
		Vector3.new(7, 2, 0.3),
		CFrame.new(areaOriginX, 6.5, areaOriginZ - 8),
		COL_BROWN, MAT_WOOD)
	makeSurfaceSign(trainingSign, "TRAINING")

	-- Three dummies in a row, facing south (toward spawn).
	for i, dx in ipairs({ -6, 0, 6 }) do
		buildTrainingDummy("TrainingDummy" .. i,
			Vector3.new(areaOriginX + dx, 0, areaOriginZ))
	end

	-- Two bullseye targets a bit further south, behind the dummies.
	buildBullseyeTarget("TrainingTarget1",
		Vector3.new(areaOriginX - 4, 0, areaOriginZ + 7))
	buildBullseyeTarget("TrainingTarget2",
		Vector3.new(areaOriginX + 4, 0, areaOriginZ + 7))
end

-- ── Leaderboard pillar (north-center, faces south toward spawn) ──────────────

local function buildLeaderboardPillar()
	local pillarPos = Vector3.new(0, 0, -50)

	-- Stone base.
	part("LeaderboardBase",
		Vector3.new(12, 2, 6),
		CFrame.new(pillarPos.X, 1, pillarPos.Z),
		COL_DARK, MAT_SLATE)
	-- Main shaft.
	part("LeaderboardShaft",
		Vector3.new(10, 18, 4),
		CFrame.new(pillarPos.X, 11, pillarPos.Z),
		COL_STONE, MAT_SLATE)
	-- Capstone.
	part("LeaderboardCap",
		Vector3.new(12, 1.5, 5),
		CFrame.new(pillarPos.X, 20.5, pillarPos.Z),
		COL_DARK, MAT_SLATE)

	-- The actual leaderboard surface, slightly raised off the front of the
	-- shaft so LeaderboardUI's SurfaceGui is clearly visible from the plaza.
	local board = part("LeaderboardBoard",
		Vector3.new(9, 14, 0.3),
		CFrame.new(pillarPos.X, 11, pillarPos.Z + 2.1),
		COL_BLACK, MAT_SMOOTH)
	CollectionService:AddTag(board, "LeaderboardBoard")
end

-- ── Build everything ─────────────────────────────────────────────────────────

buildArmourVendor()
buildWeaponsVendor()
buildTrainingArea()
buildLeaderboardPillar()

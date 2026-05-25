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
	-- NormalId.Front is the part's -Z face (counter-intuitive but that's the
	-- Roblox convention); our signs are built without rotation and need to be
	-- read from the south side, so we render on the +Z face = Back.
	local gui            = Instance.new("SurfaceGui")
	gui.Face             = Enum.NormalId.Back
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

local SHOP_W, SHOP_D, SHOP_H = 24, 14, 12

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
	-- Front counter (open-facing south). Tagged "ShopCounter" with a "ShopType"
	-- attribute so ShopManager can find it and parent a ProximityPrompt.
	local counter = part(name .. "Counter",
		Vector3.new(W - 2, 3, 2),
		CFrame.new(origin.X, origin.Y + 1.5, origin.Z + D / 2 - 1.5),
		COL_BROWN, MAT_WOOD)
	counter:SetAttribute("ShopType", name)
	CollectionService:AddTag(counter, "ShopCounter")
	-- Big rooftop sign: a wooden board with a dark trim plate behind it,
	-- sitting along the front edge of the roof. Visible from across the plaza.
	local signH       = 4
	local signW       = W - 1
	local signCenterY = origin.Y + H + 1 + signH / 2
	local signCenterZ = origin.Z + D / 2 - 0.25
	part(name .. "RoofSignTrim",
		Vector3.new(signW + 0.6, signH + 0.6, 0.4),
		CFrame.new(origin.X, signCenterY, signCenterZ - 0.25),
		COL_DARK, MAT_SLATE)
	local signBoard = part(name .. "RoofSign",
		Vector3.new(signW, signH, 0.4),
		CFrame.new(origin.X, signCenterY, signCenterZ),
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
-- Stone shopfront with three bulky plate-armour stands lined up at the back,
-- helmets mounted on each side wall, shields propped on the side walls, and
-- barrels along the front counter.

-- One armour stand: tassets + belt + chest + shoulder pauldrons with outward
-- spikes + gorget + head sphere + visored helmet with red plume. Stand height
-- caps just under SHOP_H so dummies clear the ceiling.
local function buildArmourStand(idx: number, sx: number, sz: number)
	-- Hidden support post inside the dummy.
	part("ArmourStandPost" .. idx, Vector3.new(0.5, 6, 0.5),
		CFrame.new(sx, 3, sz), COL_DARK, MAT_METAL)

	-- Tassets (skirt of plates at hip level).
	colorPart("ArmourTassets" .. idx, Vector3.new(2.6, 1.4, 1.7),
		CFrame.new(sx, 2.5, sz), COL_SILVER_RGB, MAT_METAL)
	-- Belt: a darker fabric band between tassets and chest.
	colorPart("ArmourBelt" .. idx, Vector3.new(2.8, 0.4, 1.8),
		CFrame.new(sx, 3.4, sz), Color3.fromRGB(80, 50, 30), MAT_FABRIC)
	-- Chestplate (thicker than the original brick).
	colorPart("ArmourChest" .. idx, Vector3.new(3.0, 3.2, 1.6),
		CFrame.new(sx, 5.2, sz), COL_SILVER_RGB, MAT_METAL)
	-- Vertical center ridge down the chestplate for plate-armour detail.
	colorPart("ArmourChestRidge" .. idx, Vector3.new(0.35, 3.0, 1.8),
		CFrame.new(sx, 5.3, sz), Color3.fromRGB(205, 205, 220), MAT_METAL)

	-- Pauldrons (rounded shoulder plates) with outward-pointing spikes for
	-- the "pointy plate-armour" silhouette.
	for j, dxs in ipairs({ -2.0, 2.0 }) do
		colorPart("ArmourPauldron" .. idx .. "_" .. j,
			Vector3.new(1.8, 1.6, 2.0),
			CFrame.new(sx + dxs, 6.6, sz),
			COL_SILVER_RGB, MAT_METAL)
		-- Spike: thin block angled outward and down off the pauldron.
		local sign = dxs > 0 and 1 or -1
		colorPart("ArmourPauldronSpike" .. idx .. "_" .. j,
			Vector3.new(0.5, 1.8, 0.6),
			CFrame.new(sx + dxs + sign * 1.0, 6.5, sz)
				* CFrame.Angles(0, 0, math.rad(-sign * 55)),
			COL_SILVER_RGB, MAT_METAL)
	end

	-- Gorget (neck collar between chest and head).
	colorPart("ArmourGorget" .. idx, Vector3.new(1.8, 0.6, 1.4),
		CFrame.new(sx, 7.5, sz), COL_SILVER_RGB, MAT_METAL)

	-- Head sphere (kept visible — helmet sits on top, not over).
	local head = colorPart("ArmourHead" .. idx,
		Vector3.new(1.1, 1.1, 1.1),
		CFrame.new(sx, 8.3, sz),
		Color3.fromRGB(220, 200, 170), MAT_SMOOTH)
	head.Shape = Enum.PartType.Ball

	-- Visored helmet perched on top of the head.
	colorPart("ArmourHelm" .. idx, Vector3.new(1.5, 1.5, 1.9),
		CFrame.new(sx, 9.4, sz), COL_SILVER_RGB, MAT_METAL)
	colorPart("ArmourVisor" .. idx, Vector3.new(1.6, 0.3, 0.3),
		CFrame.new(sx, 9.4, sz + 0.95),
		Color3.fromRGB(15, 15, 15), MAT_METAL)
	-- Red fabric plume crest.
	part("ArmourPlume" .. idx,
		Vector3.new(0.4, 1.2, 1.0),
		CFrame.new(sx, 10.8, sz), COL_RED, MAT_FABRIC)
end

-- Wall-mounted helmet. `style` picks the silhouette:
--   "great"   — rectangular great-helm with a cross slit
--   "knight"  — rounded helm with a horizontal visor + crest ridge on top
--   "barbute" — rounded helm with a Y-shaped front opening
-- cf orients the helmet; the visor/slit/opening parts are placed in the
-- helmet's local +Z direction (so cf rotation aims them at the viewer).
local function buildWallHelm(name: string, cf: CFrame, style: string)
	if style == "great" then
		colorPart(name .. "Body", Vector3.new(1.8, 2.2, 1.8),
			cf, COL_SILVER_RGB, MAT_METAL)
		colorPart(name .. "SlitH", Vector3.new(1.5, 0.25, 0.2),
			cf * CFrame.new(0, 0.3, 0.95),
			Color3.fromRGB(15, 15, 15), MAT_METAL)
		colorPart(name .. "SlitV", Vector3.new(0.25, 1.0, 0.2),
			cf * CFrame.new(0, -0.1, 0.95),
			Color3.fromRGB(15, 15, 15), MAT_METAL)
	elseif style == "knight" then
		colorPart(name .. "Body", Vector3.new(1.7, 1.8, 1.9),
			cf, COL_SILVER_RGB, MAT_METAL)
		colorPart(name .. "Visor", Vector3.new(1.6, 0.3, 0.25),
			cf * CFrame.new(0, 0.1, 1.0),
			Color3.fromRGB(15, 15, 15), MAT_METAL)
		colorPart(name .. "Crest", Vector3.new(0.25, 0.4, 1.8),
			cf * CFrame.new(0, 1.0, 0),
			Color3.fromRGB(200, 200, 215), MAT_METAL)
	else  -- "barbute"
		colorPart(name .. "Body", Vector3.new(1.6, 1.8, 1.7),
			cf, COL_SILVER_RGB, MAT_METAL)
		colorPart(name .. "OpeningV", Vector3.new(0.35, 1.2, 0.2),
			cf * CFrame.new(0, -0.1, 0.9),
			Color3.fromRGB(15, 15, 15), MAT_METAL)
		colorPart(name .. "OpeningTopL", Vector3.new(0.7, 0.3, 0.2),
			cf * CFrame.new(-0.3, 0.55, 0.9)
				* CFrame.Angles(0, 0, math.rad(35)),
			Color3.fromRGB(15, 15, 15), MAT_METAL)
		colorPart(name .. "OpeningTopR", Vector3.new(0.7, 0.3, 0.2),
			cf * CFrame.new(0.3, 0.55, 0.9)
				* CFrame.Angles(0, 0, math.rad(-35)),
			Color3.fromRGB(15, 15, 15), MAT_METAL)
	end
end

local function buildArmourVendor()
	local origin = Vector3.new(-35, 0, -35)
	local shop = buildShopFrame("Armour", origin, "ARMOUR")

	-- Three bulky armour stands along the back wall. Spacing has to be >= 8
	-- studs so the angled pauldron spikes on adjacent dummies don't overlap.
	for i, dx in ipairs({ -8, 0, 8 }) do
		buildArmourStand(i, origin.X + dx, shop.backWallZ + 2.8)
	end

	-- Four helmets mounted on the side walls (two per side, fore and aft).
	-- For left-wall helms, rotating +90° around Y aims their +Z (front) toward
	-- world +X (into the shop). Right wall uses -90° for the mirror case.
	-- Helmet centers are offset 1 stud inward so the helmet body sits flush
	-- against the wall rather than half-buried in it.
	local sideHelms = {
		{ x = shop.leftInnerX  + 1.0, y = 7.5, z = origin.Z - 2.5, rot = math.rad(90),  style = "knight"  },
		{ x = shop.leftInnerX  + 1.0, y = 7.5, z = origin.Z + 2.5, rot = math.rad(90),  style = "barbute" },
		{ x = shop.rightInnerX - 1.0, y = 7.5, z = origin.Z - 2.5, rot = math.rad(-90), style = "great"   },
		{ x = shop.rightInnerX - 1.0, y = 7.5, z = origin.Z + 2.5, rot = math.rad(-90), style = "knight"  },
	}
	for i, h in ipairs(sideHelms) do
		local cf = CFrame.new(h.x, h.y, h.z) * CFrame.Angles(0, h.rot, 0)
		buildWallHelm("ArmourSideHelm" .. i, cf, h.style)
	end

	-- Shields propped against each side wall, low. Cylinder default axis is
	-- local +X so the disc face points perpendicular to the wall.
	for i, sideX in ipairs({ shop.leftInnerX + 0.5, shop.rightInnerX - 0.5 }) do
		local shieldZ = origin.Z + 4.5  -- toward the front, away from the helmets at z=origin.Z±2.5
		cylinder("ArmourShield" .. i,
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
	buildBarrel("ArmourBarrel1", Vector3.new(origin.X - 10, 1.1, origin.Z + 6))
	buildBarrel("ArmourBarrel2", Vector3.new(origin.X - 10, 1.1, origin.Z + 3.5))
	buildBarrel("ArmourBarrel3", Vector3.new(origin.X + 10, 1.1, origin.Z + 6))
	buildBarrel("ArmourBarrel4", Vector3.new(origin.X + 10, 1.1, origin.Z + 3.5))

	-- Pile of plate scraps on the counter.
	colorPart("ArmourScrap1", Vector3.new(1.6, 0.6, 1.4),
		CFrame.new(origin.X - 1, 3.4, origin.Z + 4.5),
		COL_SILVER_RGB, MAT_METAL)
	colorPart("ArmourScrap2", Vector3.new(1.2, 0.5, 1.0),
		CFrame.new(origin.X + 0.8, 3.55, origin.Z + 4.7)
			* CFrame.Angles(0, math.rad(20), 0),
		COL_SILVER_RGB, MAT_METAL)
end

-- ── Vendor: WEAPONS (NE) ─────────────────────────────────────────────────────
-- Wall-mounted blades of varied size + a barrel of swords with handles
-- sticking up, magic staves leaning against the side wall, and a stack of
-- spellbooks on the counter.

-- One blade weapon, blade pointing up, centered at cf. The guard/grip/pommel
-- cascade downward from the blade's midpoint. Passing different bladeLen /
-- bladeW / guardW / gripLen gives daggers, longswords, greatswords, etc.
local function buildBladeWeapon(
	name      : string,
	cf        : CFrame,
	bladeLen  : number,
	bladeW    : number,
	guardW    : number,
	gripLen   : number
)
	local bladeHalf  = bladeLen / 2
	local guardY     = -bladeHalf - 0.15
	local gripY      = guardY    - gripLen / 2 - 0.15
	local pommelY    = gripY     - gripLen / 2 - 0.25
	colorPart(name .. "Blade", Vector3.new(0.2, bladeLen, bladeW),
		cf, COL_SILVER_RGB, MAT_METAL)
	colorPart(name .. "Guard", Vector3.new(0.25, 0.3, guardW),
		cf * CFrame.new(0, guardY, 0), COL_SILVER_RGB, MAT_METAL)
	part(name .. "Grip", Vector3.new(0.25, gripLen, 0.45),
		cf * CFrame.new(0, gripY, 0), COL_BROWN, MAT_FABRIC)
	sphere(name .. "Pommel", Vector3.new(0.45, 0.45, 0.45),
		cf * CFrame.new(0, pommelY, 0), COL_GOLD, MAT_METAL)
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

	-- Wall-mounted weapons. Spec columns:
	--   dx, y, rot (radians), bladeLen, bladeW, guardW, gripLen
	-- The three originals (entries 2/3/4) keep dx -4.5/0/+4.5 and the same
	-- size as before; everything else is variety (greatsword, shortsword,
	-- two angled daggers).
	local wallWeapons = {
		{ -8.5, 8.0, 0,                5.5, 0.70, 2.4, 1.6 },  -- greatsword
		{ -4.5, 7.9, 0,                4.0, 0.55, 1.8, 1.0 },  -- longsword (original L)
		{  0.0, 7.9, 0,                4.0, 0.55, 1.8, 1.0 },  -- longsword (original C)
		{  4.5, 7.9, 0,                4.0, 0.55, 1.8, 1.0 },  -- longsword (original R)
		{  8.5, 7.5, 0,                3.0, 0.50, 1.5, 0.9 },  -- shortsword
		{ -7.0, 4.5, math.rad( 20),    1.6, 0.40, 0.9, 0.7 },  -- dagger angled left
		{  7.0, 4.5, math.rad(-20),    1.6, 0.40, 0.9, 0.7 },  -- dagger angled right
	}
	for i, w in ipairs(wallWeapons) do
		local cf = CFrame.new(origin.X + w[1], w[2], shop.backWallZ + 0.5)
			* CFrame.Angles(0, 0, w[3])
		buildBladeWeapon("WeaponWall" .. i, cf, w[4], w[5], w[6], w[7])
	end

	-- Barrel of swords with handles sticking UP (blades down in the barrel).
	-- The barrel sits on the floor at y=1.1 with ~2.2 stud height; the visible
	-- hilt rides above y=2.5 and the short blade descends inside the barrel.
	local barrelPos = Vector3.new(origin.X - 5, 1.1, origin.Z + 1.5)
	buildBarrel("WeaponBarrel1", barrelPos)
	for i, dx in ipairs({ -0.6, 0, 0.6 }) do
		local hiltX = barrelPos.X + dx
		local hiltZ = barrelPos.Z + (i - 2) * 0.4
		-- Slight per-sword tilt for variety; the small +X tilt fans them apart.
		local hiltCF = CFrame.new(hiltX, 4.4, hiltZ)
			* CFrame.Angles(math.rad(8) * (i - 2), 0, math.rad(6) * (i - 2))
		sphere("BarrelSwordPommel" .. i, Vector3.new(0.4, 0.4, 0.4),
			hiltCF, COL_GOLD, MAT_METAL)
		part("BarrelSwordGrip" .. i, Vector3.new(0.22, 0.9, 0.4),
			hiltCF * CFrame.new(0, -0.65, 0), COL_BROWN, MAT_FABRIC)
		colorPart("BarrelSwordGuard" .. i, Vector3.new(0.22, 0.25, 1.4),
			hiltCF * CFrame.new(0, -1.25, 0), COL_SILVER_RGB, MAT_METAL)
		-- Blade descends downward, ending just above the floor.
		colorPart("BarrelSwordBlade" .. i, Vector3.new(0.18, 2.5, 0.5),
			hiltCF * CFrame.new(0, -2.65, 0), COL_SILVER_RGB, MAT_METAL)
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
		CFrame.new(origin.X + 3.1, counterTopY + 0.4, counterZ + 0.15)
			* CFrame.Angles(0, math.rad(8), 0),
		Color3.fromRGB(40, 50, 110), MAT_FABRIC)
	colorPart("Spellbook3", Vector3.new(1.4, 0.4, 1.0),
		CFrame.new(origin.X + 2.95, counterTopY + 0.8, counterZ - 0.05)
			* CFrame.Angles(0, math.rad(-12), 0),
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

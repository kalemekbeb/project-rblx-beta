--!strict
-- LobbyDecor.server.luau
-- Surrounds the plaza with castle silhouettes (eight towers + curtain walls
-- on the north / east / west spans) and broken dungeon ruins further out, plus
-- six perimeter torches inside the floor border. All parts attach to the
-- LobbyRoom Model created by LobbyRoom.server.luau.

local Workspace = game:GetService("Workspace")

local room = Workspace:WaitForChild("LobbyRoom")

local COL_STONE = BrickColor.new("Medium stone grey")
local COL_DARK  = BrickColor.new("Dark stone grey")
local COL_BROWN = BrickColor.new("Reddish brown")
local MAT_SLATE  = Enum.Material.Slate
local MAT_WOOD   = Enum.Material.WoodPlanks
local MAT_SMOOTH = Enum.Material.SmoothPlastic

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

-- ── Castle towers + curtain walls ────────────────────────────────────────────
-- Eight towers in a ring around the plaza; curtain walls span between them on
-- every side except the south, which is left open so the player can see out
-- toward the void and feels less boxed-in when standing near the party circles.

local PLAZA_HALF   = 60        -- mirrors LobbyRoom FLOOR_SIZE/2
local TOWER_R      = 7
local TOWER_RING_R = PLAZA_HALF + 18
local SHORT_H      = 34
local TALL_H       = 52
local WALL_H       = 18

local TOWER_COUNT = 8

type TowerPoint = { x: number, z: number, h: number }
local towerPoints: { TowerPoint } = {}
for i = 0, TOWER_COUNT - 1 do
	local theta = (i / TOWER_COUNT) * math.pi * 2
	local x = math.cos(theta) * TOWER_RING_R
	local z = math.sin(theta) * TOWER_RING_R
	table.insert(towerPoints, { x = x, z = z, h = (i % 2 == 0) and TALL_H or SHORT_H })
end

local function buildTower(idx: number, cx: number, cz: number, h: number)
	part("TowerShaft" .. idx, Vector3.new(TOWER_R * 2, h, TOWER_R * 2),
		CFrame.new(cx, h / 2, cz), COL_STONE, MAT_SLATE)
	-- Top platform (slightly wider than the shaft).
	part("TowerTop" .. idx, Vector3.new(TOWER_R * 2 + 1.4, 0.6, TOWER_R * 2 + 1.4),
		CFrame.new(cx, h + 0.3, cz), COL_DARK, MAT_SLATE)
	-- Crenellations: alternating short blocks around the rim.
	local crenH    = 2.5
	local crenSize = 1.6
	local rimR     = TOWER_R + 0.2
	local steps    = 8
	for i = 0, steps - 1 do
		if i % 2 == 0 then
			local theta = (i / steps) * math.pi * 2
			local rx = math.cos(theta) * rimR
			local rz = math.sin(theta) * rimR
			part("Cren" .. idx .. "_" .. i, Vector3.new(crenSize, crenH, crenSize),
				CFrame.new(cx + rx, h + 0.6 + crenH / 2, cz + rz),
				COL_DARK, MAT_SLATE)
		end
	end
end

for i, t in ipairs(towerPoints) do
	buildTower(i, t.x, t.z, t.h)
end

local function buildCurtainWall(idx: number, ax: number, az: number, bx: number, bz: number, h: number)
	local dx = bx - ax
	local dz = bz - az
	local span = math.sqrt(dx * dx + dz * dz)
	local len  = span - TOWER_R * 2
	if len <= 0 then return end
	local cx    = (ax + bx) / 2
	local cz    = (az + bz) / 2
	local angle = math.atan2(dz, dx)
	-- Main wall body.
	local wall          = Instance.new("Part")
	wall.Name           = "CurtainWall" .. idx
	wall.Size           = Vector3.new(len, h, 3)
	wall.CFrame         = CFrame.new(cx, h / 2, cz) * CFrame.Angles(0, -angle, 0)
	wall.Anchored       = true
	wall.BrickColor     = COL_STONE
	wall.Material       = MAT_SLATE
	wall.Parent         = room
	-- Darker crenellation strip across the top.
	local cap           = Instance.new("Part")
	cap.Name            = "CurtainCap" .. idx
	cap.Size            = Vector3.new(len, 1.4, 3.2)
	cap.CFrame          = CFrame.new(cx, h + 0.7, cz) * CFrame.Angles(0, -angle, 0)
	cap.Anchored        = true
	cap.BrickColor      = COL_DARK
	cap.Material        = MAT_SLATE
	cap.Parent          = room
end

-- Connect adjacent towers, but skip the south-facing span(s) so the plaza
-- stays open to the south. We treat any tower with z >= 30 as "south side."
for i = 1, TOWER_COUNT do
	local a = towerPoints[i]
	local b = towerPoints[(i % TOWER_COUNT) + 1]
	if not (a.z >= 30 and b.z >= 30) then
		buildCurtainWall(i, a.x, a.z, b.x, b.z, WALL_H)
	end
end

-- ── Distant ruined towers / dungeon silhouettes ──────────────────────────────
-- A handful of broken structures further out for depth. Pure scenery; no
-- collision so a wandering player who somehow gets out there doesn't get stuck.

local ruins = {
	{ x = -130, z = -115, h = 30, w = 14, d = 14 },
	{ x =  140, z = -105, h = 26, w = 12, d = 16 },
	{ x = -120, z =   90, h = 18, w = 10, d = 10 },
	{ x =  130, z =  100, h = 22, w = 12, d = 12 },
	{ x =    0, z = -175, h = 40, w = 22, d = 18 },
}
for i, r in ipairs(ruins) do
	local main = part("Ruin" .. i, Vector3.new(r.w, r.h, r.d),
		CFrame.new(r.x, r.h / 2 - 3, r.z), COL_DARK, MAT_SLATE)
	main.CanCollide = false
	local chunk = part("RuinChunk" .. i, Vector3.new(r.w * 0.6, r.h * 0.6, r.d * 0.6),
		CFrame.new(r.x + r.w * 0.7, r.h * 0.3 - 3, r.z + 2.5)
			* CFrame.Angles(0, math.rad(15), math.rad(-8)),
		COL_DARK, MAT_SLATE)
	chunk.CanCollide = false
end

-- ── Perimeter torches (inside the floor border) ──────────────────────────────

local torchSpots = {
	Vector3.new(-PLAZA_HALF + 3, 0, -PLAZA_HALF + 3),
	Vector3.new( PLAZA_HALF - 3, 0, -PLAZA_HALF + 3),
	Vector3.new(-PLAZA_HALF + 3, 0,  PLAZA_HALF - 3),
	Vector3.new( PLAZA_HALF - 3, 0,  PLAZA_HALF - 3),
	Vector3.new(-PLAZA_HALF + 3, 0,  0),
	Vector3.new( PLAZA_HALF - 3, 0,  0),
}

for i, pos in ipairs(torchSpots) do
	part("TorchPost" .. i,
		Vector3.new(0.8, 7, 0.8),
		CFrame.new(pos + Vector3.new(0, 3.5, 0)),
		COL_BROWN, MAT_WOOD)
	local flame = part("Flame" .. i,
		Vector3.new(0.6, 0.6, 0.6),
		CFrame.new(pos + Vector3.new(0, 7.5, 0)),
		BrickColor.new("Bright orange"), MAT_SMOOTH)
	flame.CanCollide = false

	local pl                = Instance.new("PointLight")
	pl.Brightness           = 5
	pl.Range                = 28
	pl.Color                = Color3.fromRGB(255, 150, 50)
	pl.Parent               = flame

	local fire              = Instance.new("Fire")
	fire.Size               = 3
	fire.Heat               = 8
	fire.Color              = Color3.fromRGB(255, 120, 20)
	fire.SecondaryColor     = Color3.fromRGB(255, 60, 0)
	fire.Parent             = flame
end

-- ── Center campfire ──────────────────────────────────────────────────────────
-- Ring of stones, crossed logs, big bright flame in the middle of the plaza
-- so the spawn area is well-lit despite the night sky.

do
	local CAMPFIRE_POS = Vector3.new(0, 0, 0)
	local stoneRingR   = 2.6
	local stoneCount   = 8

	for i = 0, stoneCount - 1 do
		local theta = (i / stoneCount) * math.pi * 2
		local sx    = CAMPFIRE_POS.X + math.cos(theta) * stoneRingR
		local sz    = CAMPFIRE_POS.Z + math.sin(theta) * stoneRingR
		local stone = Instance.new("Part")
		stone.Name        = "CampfireStone" .. i
		stone.Size        = Vector3.new(1.2, 1.0, 1.0)
		stone.CFrame      = CFrame.new(sx, 0.5, sz)
			* CFrame.Angles(math.rad(8 * (i % 3 - 1)), theta, 0)
		stone.Anchored    = true
		stone.BrickColor  = COL_DARK
		stone.Material    = MAT_SLATE
		stone.Parent      = room
	end

	-- Crossed logs in the center.
	local function makeLog(name: string, cf: CFrame)
		local log         = Instance.new("Part")
		log.Name          = name
		log.Shape         = Enum.PartType.Cylinder
		log.Size          = Vector3.new(4, 0.9, 0.9)
		log.CFrame        = cf
		log.Anchored      = true
		log.BrickColor    = COL_BROWN
		log.Material      = MAT_WOOD
		log.Parent        = room
		return log
	end

	makeLog("CampfireLog1",
		CFrame.new(CAMPFIRE_POS + Vector3.new(0, 0.7, 0))
			* CFrame.Angles(0, math.rad(30), 0))
	makeLog("CampfireLog2",
		CFrame.new(CAMPFIRE_POS + Vector3.new(0, 0.7, 0))
			* CFrame.Angles(0, math.rad(-50), 0))
	makeLog("CampfireLog3",
		CFrame.new(CAMPFIRE_POS + Vector3.new(0, 1.2, 0))
			* CFrame.Angles(0, math.rad(85), 0))

	-- Glowing ember core so the fire reads even at a distance.
	local ember         = Instance.new("Part")
	ember.Name          = "CampfireEmber"
	ember.Shape         = Enum.PartType.Ball
	ember.Size          = Vector3.new(1.6, 1.6, 1.6)
	ember.CFrame        = CFrame.new(CAMPFIRE_POS + Vector3.new(0, 1.4, 0))
	ember.Anchored      = true
	ember.CanCollide    = false
	ember.Color         = Color3.fromRGB(255, 140, 30)
	ember.Material      = Enum.Material.Neon
	ember.Parent        = room

	local pl            = Instance.new("PointLight")
	pl.Brightness       = 2
	pl.Range            = 60
	pl.Color            = Color3.fromRGB(255, 160, 60)
	pl.Shadows          = true
	pl.Parent           = ember

	local fire              = Instance.new("Fire")
	fire.Size               = 8
	fire.Heat               = 16
	fire.Color              = Color3.fromRGB(255, 130, 30)
	fire.SecondaryColor     = Color3.fromRGB(255, 50, 0)
	fire.Parent             = ember
end

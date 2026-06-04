--!strict
-- LobbyStash.server.luau
-- Builds the STASH nook — a cosy vault area in the SE corner of the plaza where
-- players store loot and coins between dungeon runs. Mirrors the vendor stalls
-- but warmer (wood frame, rug, couch, crates, treasure chest, weapon rack with
-- the real weapon meshes, staves, armour, lantern, STASH sign).
--
-- Everything is built in LOCAL space relative to `baseCF`, so the whole structure
-- can be positioned and rotated by changing one CFrame. Front of the building is
-- local +Z. Prop groups are wrapped in `try` so a single failure can't leave an
-- empty hut and the offending group is reported via warn.
--
-- The front counter is tagged "StashCounter" for StashManager's ProximityPrompt.

local CollectionService = game:GetService("CollectionService")
local Workspace         = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LobbyShared = ReplicatedStorage:WaitForChild("LobbyShared")
local ShopCatalog = require(LobbyShared:WaitForChild("ShopCatalog"))

local room = Workspace:WaitForChild("LobbyRoom")

-- All generated parts are parented here. buildStash points this at a single
-- "Stash" folder so the whole structure can be baked (copied into the saved
-- place) and hand-arranged as one unit.
local container: Instance = room

local COL_DARK  = BrickColor.new("Dark stone grey")
local COL_BROWN = BrickColor.new("Reddish brown")
local COL_WOOD2 = BrickColor.new("Brown")
local COL_GOLD  = BrickColor.new("Br. yellowish orange")
local COL_RED   = BrickColor.new("Crimson")
local COL_BLUE  = BrickColor.new("Bright blue")
local COL_SILVER_RGB = Color3.fromRGB(170, 175, 185)
local MAT_WOOD   = Enum.Material.WoodPlanks
local MAT_SLATE  = Enum.Material.Slate
local MAT_METAL  = Enum.Material.Metal
local MAT_FABRIC = Enum.Material.Fabric
local MAT_NEON   = Enum.Material.Neon

-- ── Base transform (position + rotation of the whole stash) ──────────────────
-- SE corner, rotated 90° so the open front faces west (9 o'clock), toward the plaza.
local baseCF = CFrame.new(35, 0, 30) * CFrame.Angles(0, math.rad(-90), 0)

-- ── Local-space part helpers (CFrame given relative to baseCF) ───────────────
local function part(name: string, size: Vector3, lcf: CFrame, col: BrickColor, mat: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name; p.Size = size; p.CFrame = baseCF * lcf; p.Anchored = true
	p.BrickColor = col; p.Material = mat; p.Parent = container
	return p
end
local function colorPart(name: string, size: Vector3, lcf: CFrame, color: Color3, mat: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name; p.Size = size; p.CFrame = baseCF * lcf; p.Anchored = true
	p.Color = color; p.Material = mat; p.Parent = container
	return p
end
local function sphere(name: string, size: Vector3, lcf: CFrame, col: BrickColor, mat: Enum.Material): Part
	local p = part(name, size, lcf, col, mat); p.Shape = Enum.PartType.Ball; return p
end
local function cylinder(name: string, size: Vector3, lcf: CFrame, col: BrickColor, mat: Enum.Material): Part
	local p = part(name, size, lcf, col, mat); p.Shape = Enum.PartType.Cylinder; return p
end
local function meshProp(name: string, meshId: string, textureId: string?, scale: Vector3, lcf: CFrame)
	local p = Instance.new("Part")
	p.Name = name; p.Size = Vector3.new(1, 1, 1); p.CFrame = baseCF * lcf; p.Anchored = true
	p.CanCollide = false; p.Color = COL_SILVER_RGB; p.Material = MAT_METAL; p.Parent = container
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.FileMesh; mesh.MeshId = meshId
	if textureId then mesh.TextureId = textureId end
	mesh.Scale = scale; mesh.Parent = p
	return p
end

local function try(label: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then warn("[LobbyStash] '" .. label .. "' failed: " .. tostring(err)) end
end

-- Weld every part of a model to its PrimaryPart with WeldConstraints so the prop
-- stays rigid, and set the PrimaryPart so it can be moved/pivoted as one unit.
local function weldGroup(model: Model)
	local primary = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if not primary then return end
	model.PrimaryPart = primary
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p ~= primary then
			local wc = Instance.new("WeldConstraint")
			wc.Part0 = primary
			wc.Part1 = p
			wc.Parent = primary
		end
	end
end

-- Build a named sub-model: parts created inside `fn` land in the model (via the
-- `container` redirect), then the whole thing is welded together. Each prop —
-- chest, couch, crates… — becomes one Model you can drag as a unit in Studio.
local function group(name: string, fn: () -> ())
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = container
	local prev = container
	container = m
	fn()
	container = prev
	weldGroup(m)
end

local function makeSurfaceSign(parent: BasePart, text: string)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back; gui.CanvasSize = Vector2.new(400, 120); gui.LightInfluence = 0
	gui.Parent = parent
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0); label.BackgroundTransparency = 1; label.Text = text
	label.Font = Enum.Font.GothamBold; label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(240, 220, 150)
	label.TextStrokeColor3 = Color3.new(0, 0, 0); label.TextStrokeTransparency = 0.3
	label.Parent = gui
end

-- ── Prop builders (all take a LOCAL CFrame `c`) ──────────────────────────────

local function buildChest(c: CFrame)
	colorPart("StashChestBody", Vector3.new(4.5, 2.4, 2.8), c * CFrame.new(0, 1.2, 0),
		Color3.fromRGB(110, 75, 45), MAT_WOOD)
	colorPart("StashChestLid", Vector3.new(4.6, 0.9, 2.9), c * CFrame.new(0, 2.6, 0),
		Color3.fromRGB(95, 64, 38), MAT_WOOD)
	for i, dx in ipairs({ -1.5, 1.5 }) do
		colorPart("StashChestBand" .. i, Vector3.new(0.4, 3.2, 3.0), c * CFrame.new(dx, 1.6, 0),
			Color3.fromRGB(60, 60, 70), MAT_METAL)
	end
	colorPart("StashChestLock", Vector3.new(0.8, 0.9, 0.4), c * CFrame.new(0, 1.6, 1.45),
		Color3.fromRGB(220, 180, 70), MAT_METAL)
	for i = 1, 5 do
		local a = (i / 5) * math.pi * 2
		sphere("StashChestCoin" .. i, Vector3.new(0.5, 0.18, 0.5),
			c * CFrame.new(math.cos(a) * 1.6, 0.15, 2.0 + math.sin(a) * 0.6), COL_GOLD, MAT_METAL)
	end
end

local function buildCrate(name: string, c: CFrame, s: number)
	colorPart(name, Vector3.new(s, s, s), c, Color3.fromRGB(120, 85, 50), MAT_WOOD)
	colorPart(name .. "BandH", Vector3.new(s + 0.05, s * 0.18, s + 0.05), c, Color3.fromRGB(90, 62, 36), MAT_WOOD)
	colorPart(name .. "BandV", Vector3.new(s * 0.18, s + 0.05, s + 0.05), c, Color3.fromRGB(90, 62, 36), MAT_WOOD)
end

local function buildCouch(c: CFrame, fabric: Color3)
	colorPart("StashCouchBase", Vector3.new(6, 1.4, 2.6), c * CFrame.new(0, 0.7, 0), fabric, MAT_FABRIC)
	colorPart("StashCouchBack", Vector3.new(6, 2.2, 0.6), c * CFrame.new(0, 1.7, -1.0), fabric, MAT_FABRIC)
	colorPart("StashCouchArmL", Vector3.new(0.6, 1.8, 2.6), c * CFrame.new(-2.7, 1.1, 0), fabric, MAT_FABRIC)
	colorPart("StashCouchArmR", Vector3.new(0.6, 1.8, 2.6), c * CFrame.new(2.7, 1.1, 0), fabric, MAT_FABRIC)
	local cushion = fabric:Lerp(Color3.new(1, 1, 1), 0.12)
	colorPart("StashCouchCushion1", Vector3.new(2.6, 0.5, 2.2), c * CFrame.new(-1.4, 1.55, 0.1), cushion, MAT_FABRIC)
	colorPart("StashCouchCushion2", Vector3.new(2.6, 0.5, 2.2), c * CFrame.new(1.4, 1.55, 0.1), cushion, MAT_FABRIC)
end

local function buildStaff(name: string, c: CFrame, crystal: BrickColor)
	-- c is the base of the staff; lean it slightly and put a crystal at the tip.
	local poleCF = c * CFrame.new(0, 3, 0) * CFrame.Angles(0, 0, math.rad(-12))
	part(name .. "Pole", Vector3.new(0.3, 6, 0.3), poleCF, COL_BROWN, MAT_WOOD)
	sphere(name .. "Crystal", Vector3.new(0.7, 0.7, 0.7), poleCF * CFrame.new(0, 3.2, 0), crystal, MAT_NEON)
end

local function buildBarrel(name: string, c: CFrame)
	cylinder(name, Vector3.new(2.8, 2.2, 2.2), c * CFrame.Angles(0, 0, math.rad(90)), COL_BROWN, MAT_WOOD)
end

-- ── Build ────────────────────────────────────────────────────────────────────

local W, D, H = 24, 14, 12

local function buildStash()
	-- Skip if a Stash already exists in the place. Once you've baked it (saved the
	-- generated "Stash" folder into the place) or hand-arranged it, this guard stops
	-- the script from rebuilding and overwriting your layout. Delete the "Stash"
	-- model from Workspace and re-play to regenerate from code.
	-- Parented to Workspace (not the runtime-built LobbyRoom) so it persists in edit
	-- mode and can be hand-edited; the parts are world-positioned so the parent
	-- doesn't affect where they sit.
	if Workspace:FindFirstChild("Stash") then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "Stash"
	folder.Parent = Workspace
	container = folder

	local backZ  = -D / 2 + 0.5
	local leftX  = -W / 2 + 0.5
	local rightX =  W / 2 - 0.5

	-- Building shell (walls/roof/rug/counter/sign) welded as one "Frame" unit.
	try("frame", function()
		group("Frame", function()
			part("StashBack",      Vector3.new(W, H, 1), CFrame.new(0, H / 2, -D / 2), COL_WOOD2, MAT_WOOD)
			part("StashLeftWall",  Vector3.new(1, H, D), CFrame.new(-W / 2, H / 2, 0), COL_WOOD2, MAT_WOOD)
			part("StashRightWall", Vector3.new(1, H, D), CFrame.new(W / 2, H / 2, 0), COL_WOOD2, MAT_WOOD)
			part("StashRoof",      Vector3.new(W + 2, 0.5, D + 2), CFrame.new(0, H + 0.5, 0), COL_BROWN, MAT_WOOD)
			colorPart("StashRug",  Vector3.new(W - 6, 0.1, D - 4), CFrame.new(0, 0.06, 1), Color3.fromRGB(120, 40, 45), MAT_FABRIC)
			local counter = part("StashCounter", Vector3.new(W - 2, 3, 2), CFrame.new(0, 1.5, D / 2 - 1.5), COL_WOOD2, MAT_WOOD)
			CollectionService:AddTag(counter, "StashCounter")
			local signH = 4
			local signY = H + 1 + signH / 2
			part("StashSignTrim", Vector3.new(W - 0.4, signH + 0.6, 0.4), CFrame.new(0, signY, D / 2 - 0.5), COL_DARK, MAT_SLATE)
			local board = colorPart("StashSign", Vector3.new(W - 1, signH, 0.4), CFrame.new(0, signY, D / 2 - 0.25), Color3.fromRGB(90, 62, 36), MAT_WOOD)
			makeSurfaceSign(board, "STASH")
		end)
	end)

	-- Treasure-chest vault, centre-back.
	try("chest", function()
		group("Chest", function()
			buildChest(CFrame.new(0, 0, backZ + 2.4))
		end)
	end)

	-- Stacked crates, back-right corner.
	try("crates", function()
		group("Crates", function()
			buildCrate("StashCrate1", CFrame.new(rightX - 2.5, 1.5, backZ + 2.0) * CFrame.Angles(0, math.rad(8), 0), 3)
			buildCrate("StashCrate2", CFrame.new(rightX - 2.5, 4.2, backZ + 2.0) * CFrame.Angles(0, math.rad(-6), 0), 2.2)
			buildCrate("StashCrate3", CFrame.new(rightX - 5.2, 1.2, backZ + 2.2), 2.4)
		end)
	end)

	-- Couch in the front-left, angled toward the chest.
	try("couch", function()
		group("Couch", function()
			buildCouch(CFrame.new(-6, 0, 3) * CFrame.Angles(0, math.rad(35), 0), Color3.fromRGB(70, 55, 90))
		end)
	end)

	-- Weapon rack on the left wall with the real weapon meshes.
	try("weapon-rack", function()
		group("WeaponRack", function()
			part("StashRackBar", Vector3.new(0.4, 0.4, 7), CFrame.new(leftX + 0.5, 7.5, -1), COL_DARK, MAT_METAL)
			local gs = ShopCatalog.byId["greatsword"]
			local st = ShopCatalog.byId["stiletto"]
			if gs and gs.weaponStats and gs.weaponStats.meshId then
				meshProp("StashGreatsword", gs.weaponStats.meshId, nil, Vector3.new(2.2, 2.2, 2.2),
					CFrame.new(leftX + 1.2, 5.5, -3) * CFrame.Angles(0, math.rad(90), math.rad(90)))
			end
			if st and st.weaponStats and st.weaponStats.meshId then
				meshProp("StashStiletto", st.weaponStats.meshId, st.weaponStats.textureId, Vector3.new(1.6, 1.6, 1.6),
					CFrame.new(leftX + 1.2, 5.5, 1) * CFrame.Angles(0, math.rad(90), math.rad(90)))
			end
		end)
	end)

	-- Staves leaning against the right wall.
	try("staves", function()
		group("Staves", function()
			buildStaff("StashStaff1", CFrame.new(rightX - 0.8, 0, 3.5), COL_BLUE)
			buildStaff("StashStaff2", CFrame.new(rightX - 0.8, 0, 5.2), COL_RED)
		end)
	end)

	-- Armour piece on a stand near the chest.
	try("armour", function()
		group("Armour", function()
			part("StashArmourPost", Vector3.new(0.5, 4, 0.5), CFrame.new(6, 2, backZ + 2.0), COL_DARK, MAT_METAL)
			colorPart("StashArmourChest", Vector3.new(2.6, 2.8, 1.4), CFrame.new(6, 4.6, backZ + 2.0), COL_SILVER_RGB, MAT_METAL)
			colorPart("StashArmourRidge", Vector3.new(0.35, 2.6, 1.6), CFrame.new(6, 4.7, backZ + 2.0), Color3.fromRGB(205, 205, 220), MAT_METAL)
		end)
	end)

	-- A couple of barrels near the front for clutter.
	try("barrels", function()
		group("Barrels", function()
			buildBarrel("StashBarrel1", CFrame.new(-W / 2 + 3, 1.1, D / 2 - 4))
			buildBarrel("StashBarrel2", CFrame.new(-W / 2 + 5.4, 1.1, D / 2 - 4))
		end)
	end)

	-- Warm hanging lantern (cosy glow).
	try("lantern", function()
		group("Lantern", function()
			local lc = CFrame.new(0, H - 2, 1)
			part("StashLanternChain", Vector3.new(0.15, 2, 0.15), lc * CFrame.new(0, 1.2, 0), COL_DARK, MAT_METAL)
			colorPart("StashLanternBody", Vector3.new(1, 1.4, 1), lc, Color3.fromRGB(60, 45, 25), MAT_METAL)
			local glow = sphere("StashLanternGlow", Vector3.new(0.7, 0.7, 0.7), lc, COL_GOLD, MAT_NEON)
			local lt = Instance.new("PointLight")
			lt.Color = Color3.fromRGB(255, 210, 140); lt.Range = 20; lt.Brightness = 1.6; lt.Parent = glow
		end)
	end)
end

buildStash()

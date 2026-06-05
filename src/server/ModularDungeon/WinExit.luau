--!strict
-- WinExit.luau (ModuleScript)
-- Ports the classic escape sequence into the modular dungeon: a hatch in the
-- centre of a chosen room, a shaft with a ladder + hanging chain down to a small
-- sewer, and a grate you hold E on to "Enter the Sewers" → teleported back to the
-- lobby.
--
-- The hatch/grate are tagged WinHatch / WinGrate exactly like the old generator,
-- so GameManager.hookWinSequence drives them when this is wired into the run loop.
-- For the current Standalone View, WinExit.hookStandalone() provides a
-- self-contained handler (open hatch, hold grate → teleport to lobby).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local Config = require(script.Parent.DungeonConfig)

local WinExit = {}

local WIN_HATCH_TAG = "WinHatch"
local WIN_GRATE_TAG = "WinGrate"

local HATCH_SIZE = 6        -- hatch / shaft opening (studs square)
local SEWER_Y = -24         -- world Y of the sewer floor top
local FT = Config.FLOOR_THICKNESS
local WT = Config.WALL_THICKNESS

local FLOOR_COLOR = Color3.fromRGB(42, 32, 24)

-- Anchored part helper.
local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, canCollide: boolean): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = canCollide
	p.Material = material
	p.Color = color
	p.Parent = parent
	return p
end

-- A slate floor slab (used to rebuild the carved floor around the hatch hole).
local function floorSlab(parent: Instance, cx: number, cz: number, sx: number, sz: number)
	makePart(parent, "Floor", Vector3.new(sx, FT, sz), CFrame.new(cx, -FT / 2, cz), FLOOR_COLOR, Enum.Material.Slate, true)
end

-- Build the full escape sequence in the room whose floor centre is `center`
-- (Y is the floor top = 0). Carves a hole in `roomModel`'s floor and drops the
-- shaft/sewer/grate beneath it. Everything is parented under roomModel.
-- params: roomModel (the placed room Model), center (Vector3, floor centre)
-- returns: the hatch BasePart (its position is a good darkness target)
function WinExit.build(roomModel: Model, center: Vector3): BasePart
	local cx, cz = center.X, center.Z
	local RS = Config.ROOM_SIZE
	local h = HATCH_SIZE / 2

	-- Clear furniture/debris from the room centre so the hatch is unobstructed.
	-- Keep the structural shell (walls/floor/ceiling/anchor/ceiling light).
	local keep = { Wall = true, Floor = true, Ceiling = true, CeilingLight = true, [Config.ANCHOR_NAME] = true }
	local clearR = HATCH_SIZE / 2 + 4
	for _, d in roomModel:GetDescendants() do
		if d:IsA("BasePart") and not keep[d.Name] then
			local dx, dz = d.Position.X - cx, d.Position.Z - cz
			if dx * dx + dz * dz <= clearR * clearR then
				d:Destroy()
			end
		end
	end

	-- Replace the room's solid floor with four slabs leaving a HATCH_SIZE hole.
	local oldFloor = roomModel:FindFirstChild("Floor")
	if oldFloor and oldFloor:IsA("BasePart") then
		oldFloor:Destroy()
	end
	local outerHalf = RS / 2
	local sideLen = outerHalf - h
	floorSlab(roomModel, cx, cz - (h + sideLen / 2), RS, sideLen) -- south strip (full width)
	floorSlab(roomModel, cx, cz + (h + sideLen / 2), RS, sideLen) -- north strip
	floorSlab(roomModel, cx - (h + sideLen / 2), cz, sideLen, h * 2) -- west middle
	floorSlab(roomModel, cx + (h + sideLen / 2), cz, sideLen, h * 2) -- east middle

	-- ── Shaft from the floor underside down to the sewer floor ────────────────
	local shaftTop = -FT
	local shaftHeight = shaftTop - SEWER_Y
	local shaftMidY = (SEWER_Y + shaftTop) / 2
	local shaftHalf = HATCH_SIZE / 2 + WT / 2

	-- Sewer floor pad.
	makePart(roomModel, "SewerFloor", Vector3.new(HATCH_SIZE + WT * 2, FT, HATCH_SIZE + WT * 2), CFrame.new(cx, SEWER_Y - FT / 2, cz), Color3.fromRGB(50, 55, 50), Enum.Material.Concrete, true)

	-- Four shaft walls.
	local wallColor = Color3.fromRGB(60, 60, 66)
	makePart(roomModel, "ShaftWall", Vector3.new(HATCH_SIZE + WT * 2, shaftHeight, WT), CFrame.new(cx, shaftMidY, cz + shaftHalf), wallColor, Enum.Material.Slate, true)
	makePart(roomModel, "ShaftWall", Vector3.new(HATCH_SIZE + WT * 2, shaftHeight, WT), CFrame.new(cx, shaftMidY, cz - shaftHalf), wallColor, Enum.Material.Slate, true)
	makePart(roomModel, "ShaftWall", Vector3.new(WT, shaftHeight, HATCH_SIZE), CFrame.new(cx + shaftHalf, shaftMidY, cz), wallColor, Enum.Material.Slate, true)
	makePart(roomModel, "ShaftWall", Vector3.new(WT, shaftHeight, HATCH_SIZE), CFrame.new(cx - shaftHalf, shaftMidY, cz), wallColor, Enum.Material.Slate, true)

	-- Eerie green light at the shaft bottom.
	local lightPart = makePart(roomModel, "SewerGlow", Vector3.new(0.5, 0.2, 0.5), CFrame.new(cx, SEWER_Y + 3, cz), Color3.fromRGB(80, 200, 80), Enum.Material.Neon, false)
	lightPart.Transparency = 0.4
	local sewerLight = Instance.new("PointLight")
	sewerLight.Range = shaftHeight
	sewerLight.Brightness = 2
	sewerLight.Color = Color3.fromRGB(80, 200, 80)
	sewerLight.Parent = lightPart

	-- Invisible TrussPart ladder embedded in the +Z wall (walk to it to climb).
	local ladder = Instance.new("TrussPart")
	ladder.Name = "ShaftLadder"
	ladder.Size = Vector3.new(1, shaftHeight, WT)
	ladder.CFrame = CFrame.new(cx, shaftMidY, cz + shaftHalf)
	ladder.Anchored = true
	ladder.Transparency = 1
	ladder.Parent = roomModel

	-- Decorative chain hanging down the shaft (the "chain you climb down").
	local chain = Instance.new("Part")
	chain.Name = "Chain"
	chain.Size = Vector3.new(1, 1, 1)
	chain.CFrame = CFrame.new(cx, shaftMidY, cz + shaftHalf - WT)
	chain.Anchored = true
	chain.CanCollide = false
	chain.Color = Color3.fromRGB(80, 75, 65)
	chain.Material = Enum.Material.Metal
	chain.Parent = roomModel
	local chainMesh = Instance.new("SpecialMesh")
	chainMesh.MeshType = Enum.MeshType.FileMesh
	chainMesh.MeshId = "rbxassetid://120295872934193" -- uploaded assets/Decor/ChainLink
	chainMesh.Scale = Vector3.new(0.4, 0.4, 0.4) -- uniform, like the old generator (no stretch)
	chainMesh.Parent = chain

	-- ── Sewer grate (hold E → win / lobby) ───────────────────────────────────
	local grate = makePart(roomModel, "WinGrate", Vector3.new(3, 0.2, 3), CFrame.new(cx, SEWER_Y + 0.1, cz), Color3.fromRGB(80, 90, 80), Enum.Material.Metal, false)
	grate.Transparency = 0.3
	local gratePrompt = Instance.new("ProximityPrompt")
	gratePrompt.ObjectText = "Sewer Grate"
	gratePrompt.ActionText = "Enter the Sewers"
	gratePrompt.KeyboardKeyCode = Enum.KeyCode.E
	gratePrompt.MaxActivationDistance = 6
	gratePrompt.HoldDuration = 2.5
	gratePrompt.RequiresLineOfSight = false
	gratePrompt.Parent = grate
	CollectionService:AddTag(grate, WIN_GRATE_TAG)

	-- ── Hatch on the floor (press E to open) ──────────────────────────────────
	local hatch = makePart(roomModel, "WinHatch", Vector3.new(HATCH_SIZE, 0.4, HATCH_SIZE), CFrame.new(cx, 0.2, cz), Color3.fromRGB(55, 40, 20), Enum.Material.Metal, true)
	local hatchPrompt = Instance.new("ProximityPrompt")
	hatchPrompt.ObjectText = "Hatch"
	hatchPrompt.ActionText = "Open"
	hatchPrompt.KeyboardKeyCode = Enum.KeyCode.E
	hatchPrompt.MaxActivationDistance = 6
	hatchPrompt.HoldDuration = 0
	hatchPrompt.RequiresLineOfSight = false
	hatchPrompt.Parent = hatch
	CollectionService:AddTag(hatch, WIN_HATCH_TAG)

	return hatch
end

-- Look up the lobby PlaceId from the shared Config (0 if unavailable).
local function getLobbyPlaceId(): number
	local ok, shared = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
	end)
	if ok and type(shared) == "table" and shared.PLACE_IDS then
		return shared.PLACE_IDS.LOBBY or 0
	end
	return 0
end

-- Self-contained interaction handler for Standalone View (when GameManager's run
-- loop isn't driving the win sequence). Opens the hatch on E and, on the grate
-- hold, teleports the player back to the lobby.
function WinExit.hookStandalone()
	local lobbyPlaceId = getLobbyPlaceId()

	-- Hatch: swing it down into the shaft on use.
	for _, hatch in CollectionService:GetTagged(WIN_HATCH_TAG) do
		if hatch:IsA("BasePart") then
			local prompt = hatch:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				prompt.Triggered:Connect(function()
					prompt.Enabled = false
					hatch.CanCollide = false
					-- Pivot around the +Z edge so the free edge swings down.
					local hingeOff = CFrame.new(0, 0, hatch.Size.Z / 2)
					hatch.CFrame = hatch.CFrame * hingeOff * CFrame.Angles(-math.pi / 2, 0, 0) * hingeOff:Inverse()
				end)
			end
		end
	end

	-- Grate: hold E → teleport to the lobby place.
	for _, grate in CollectionService:GetTagged(WIN_GRATE_TAG) do
		local prompt = grate:FindFirstChildOfClass("ProximityPrompt")
		if prompt then
			prompt.Triggered:Connect(function(player: Player)
				local teleported = false
				if lobbyPlaceId ~= 0 then
					teleported = pcall(function()
						TeleportService:TeleportAsync(lobbyPlaceId, { player })
					end)
				end
				if not teleported then
					warn(string.format(
						"[ModularDungeon] %s reached the exit — TeleportAsync to lobby unavailable "
							.. "(Studio test or LOBBY PlaceId unset). In a published game this returns to the lobby.",
						player.Name
					))
				end
			end)
		end
	end
end

return WinExit

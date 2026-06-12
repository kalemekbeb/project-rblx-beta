--!strict
-- ExtractionPortal.luau (ModuleScript)
-- The final-zone EXTRACTION mechanic. When the battle-royale zone reaches its
-- FINAL phase, ZoneController calls ExtractionPortal.spawn(center): a blue-black
-- pillar laced with glowing blue cracks rises out of the floor. Press E on it to
-- "Open Portal" → an oval, bright-blue light portal blooms beside it. Walk into
-- the portal and you EXTRACT: your screen fades to black with "EXTRACTION
-- SUCCESSFUL", and you (alone — solo extract) are teleported back to the lobby
-- carrying ALL your loot + gold (serialised into TeleportData).
--
-- Everything here is server-authoritative; the client only plays the fade/text
-- it's told to (ExtractionStarted remote). Public surface:
--   ExtractionPortal.spawn(center: Vector3)  — raise the pillar (idempotent)
--   ExtractionPortal.despawn()               — tear it all down (run cleanup)

local Players          = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage    = game:GetService("ServerStorage")
local TeleportService   = game:GetService("TeleportService")
local TweenService      = game:GetService("TweenService")
local RunService        = game:GetService("RunService")

local Shared  = ReplicatedStorage:WaitForChild("Shared")
local Config  = require(Shared:WaitForChild("Config"))

local ExtractionPortal = {}

-- ── Tunables ──────────────────────────────────────────────────────────────────
local PILLAR_HEIGHT  = 3.5               -- slim rectangular pillar, a tad taller than half-height
local PILLAR_WIDTH   = 1.5               -- slim footprint (taller-than-wide silhouette)
local EMERGE_TIME    = 1.4               -- seconds for the pillar to rise from the floor
-- Sit the portal flush against the pillar's front (-Z) face rather than floating
-- away from it: pillar half-width (PILLAR_WIDTH/2 = 0.75) + portal disc half-
-- thickness (mesh Z scale 1.4 / 2 = 0.7) ≈ 1.45, so the disc's back just meets
-- the side of the pillar.
local PORTAL_FORWARD = 1.45              -- studs from pillar centre → portal flush with its side
local PORTAL_HEIGHT  = 2.7               -- centre height of the upright oval (bottom sits ~floor level)
local PILLAR_DARK    = Color3.fromRGB(12, 14, 30)   -- blue-black stone
local CRACK_BLUE     = Color3.fromRGB(45, 150, 255)  -- glowing crack veins
local PORTAL_BLUE    = Color3.fromRGB(60, 175, 255)  -- bright-blue portal light

-- How long the client fade + "EXTRACTION SUCCESSFUL" text plays before the actual
-- teleport fires (kept in shared Config so the client times its animation to match).
local FADE_TOTAL = (Config.EXTRACTION and (Config.EXTRACTION.FADE_TIME + Config.EXTRACTION.HOLD_TIME)) or 2.6

-- ── Module state (one portal per run) ─────────────────────────────────────────
local pillarModel: Model? = nil
local portalPart: BasePart? = nil
local portalOpen = false
local extracting: { [Player]: boolean } = {}

-- ── Remote (client plays the fade + text on this) ─────────────────────────────
local function ensureRemote(name: string): RemoteEvent
	local existing = Shared:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local ev = Instance.new("RemoteEvent")
	ev.Name = name
	ev.Parent = Shared
	return ev
end
local ExtractionStarted = ensureRemote("ExtractionStarted")

-- ── Helpers ──────────────────────────────────────────────────────────────────
-- Anchored part helper.
local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, canCollide: boolean): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = canCollide
	p.CastShadow = false
	p.Material = material
	p.Color = color
	p.Parent = parent
	return p
end

-- Raycast down to find the floor Y under (x, z); falls back to 0 (dungeon floor
-- convention) when nothing is hit. Excludes player characters.
-- IMPORTANT: the ray starts just ABOVE the play plane (fromY), not way above it.
-- Starting high (e.g. fromY+30) lands above a normal room's CEILING, so the first
-- downward hit is the roof — which put the pillar on the ceiling. Boss rooms have
-- a taller ceiling so the old ray cleared it and hit the floor, which is why only
-- boss rooms worked. Starting low (below the ceiling) always finds the floor.
local function floorY(x: number, z: number, fromY: number): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local chars: { Instance } = {}
	for _, pl in Players:GetPlayers() do
		if pl.Character then
			table.insert(chars, pl.Character)
		end
	end
	params.FilterDescendantsInstances = chars
	-- Origin sits a couple studs above the zone plane (player height), comfortably
	-- under the ceiling; cast far enough down to pass the floor.
	local result = workspace:Raycast(Vector3.new(x, fromY + 2, z), Vector3.new(0, -(fromY + 100), 0), params)
	return result and result.Position.Y or 0
end

-- The world container the dungeon lives under (so teardown removes the portal too).
local function dungeonParent(): Instance
	return workspace:FindFirstChild("Dungeon") or workspace
end

-- Pull a player's full carried loot from the InventoryManager (server-only
-- BindableFunction). Returns a JSON-safe { gold, items } for TeleportData.
local function snapshotLoot(player: Player): { gold: number, items: { { defId: string, count: number } } }
	local f = ServerStorage:FindFirstChild("InventorySnapshot")
	if f and f:IsA("BindableFunction") then
		local ok, snap = pcall(function()
			return f:Invoke(player)
		end)
		if ok and type(snap) == "table" then
			return {
				gold = (type(snap.gold) == "number") and snap.gold or 0,
				items = (type(snap.items) == "table") and snap.items or {},
			}
		end
	end
	return { gold = 0, items = {} }
end

-- ── Extraction ────────────────────────────────────────────────────────────────
-- Extract ONE player (solo): snapshot loot, play their fade/text, then teleport
-- just them to the lobby carrying the loot. Idempotent per player.
local function extract(player: Player)
	if extracting[player] then
		return
	end
	extracting[player] = true

	local loot = snapshotLoot(player)
	ExtractionStarted:FireClient(player)

	task.delay(FADE_TOTAL, function()
		if not player.Parent then
			return
		end
		if Config.PLACE_IDS.LOBBY ~= 0 then
			local opts = Instance.new("TeleportOptions")
			opts:SetTeleportData({
				-- Note: NOT fromDungeon — the lobby's ResultsHandler (kills-based
				-- coins + run banner) should ignore extraction arrivals; the
				-- ExtractionIngest handler deposits the carried loot instead.
				extraction = true,
				won        = true,
				loot       = loot,
			})
			local ok = pcall(function()
				TeleportService:TeleportAsync(Config.PLACE_IDS.LOBBY, { player }, opts)
			end)
			if not ok then
				warn(string.format(
					"[ExtractionPortal] %s extracted — TeleportAsync unavailable (Studio test "
						.. "or LOBBY PlaceId unset). In a published game this returns to the lobby with loot.",
					player.Name
				))
				extracting[player] = nil -- allow a retry in Studio
			end
		else
			warn("[ExtractionPortal] LOBBY PlaceId unset — cannot teleport " .. player.Name)
			extracting[player] = nil
		end
	end)
end

-- A character part touched the open portal → resolve its owning player and extract.
local function onPortalTouched(hit: BasePart)
	if not portalOpen then
		return
	end
	local character = hit.Parent
	if not character then
		return
	end
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	local humanoid = (character :: Instance):FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	extract(player)
end

-- ── Portal (oval bright-blue light) ───────────────────────────────────────────
-- Bloom the walk-through portal in front of the pillar. Called once, on prompt.
local function openPortal(basePos: Vector3, facing: CFrame)
	if portalOpen then
		return
	end
	portalOpen = true

	-- Centre the oval in front of the pillar at walk height.
	local portalCF = facing * CFrame.new(0, PORTAL_HEIGHT, -PORTAL_FORWARD)
	local portal = makePart(dungeonParent(), "ExtractionPortal", Vector3.new(1, 1, 1), portalCF, PORTAL_BLUE, Enum.Material.Neon, false)
	portal.Transparency = 0.15

	-- Sphere mesh scaled into a flat, tall oval disc (thin on local Z = the face
	-- you walk through).
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(3.4, 5.2, 1.4) -- upright oval: taller than wide, ~character height
	mesh.Parent = portal

	local glow = Instance.new("PointLight")
	glow.Color = PORTAL_BLUE
	glow.Brightness = 5
	glow.Range = 22
	glow.Parent = portal

	-- Swirling sparkle to sell the "active portal" read.
	local att = Instance.new("Attachment")
	att.Parent = portal
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Color = ColorSequence.new(PORTAL_BLUE)
	sparkle.Lifetime = NumberRange.new(0.6, 1.1)
	sparkle.Rate = 60
	sparkle.Speed = NumberRange.new(1, 3)
	sparkle.SpreadAngle = Vector2.new(60, 60)
	sparkle.Size = NumberSequence.new(0.5)
	sparkle.Transparency = NumberSequence.new(0.3)
	sparkle.Parent = att

	-- Bloom in: grow from nothing.
	portal.Size = Vector3.new(0.2, 0.2, 0.2)
	TweenService:Create(portal, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = Vector3.new(1, 1, 1),
	}):Play()

	portal.Touched:Connect(onPortalTouched)
	portalPart = portal
end

-- ── Pillar (blue-black with glowing blue cracks) ──────────────────────────────
-- Add a few thin neon "crack" veins to the pillar faces. Anchored children of the
-- model so they rise with it during the emerge tween.
local function addCracks(model: Model, body: BasePart)
	local h = PILLAR_HEIGHT
	local faceOff = PILLAR_WIDTH / 2 + 0.02
	-- {localOffset, size, tilt} crack strips on the +X / -X / +Z faces.
	local veins = {
		{ Vector3.new(faceOff, 1.5, 0.4), Vector3.new(0.08, h * 0.55, 0.5), 0.18 },
		{ Vector3.new(faceOff, -2.5, -0.6), Vector3.new(0.08, h * 0.35, 0.4), -0.25 },
		{ Vector3.new(-faceOff, 0.5, 0.2), Vector3.new(0.08, h * 0.6, 0.5), -0.15 },
		{ Vector3.new(0.3, 2.0, faceOff), Vector3.new(0.45, h * 0.5, 0.08), 0.2 },
		{ Vector3.new(-0.5, -3.0, faceOff), Vector3.new(0.4, h * 0.3, 0.08), -0.3 },
	}
	for i, v in veins do
		local crack = makePart(model, "Crack", v[2], body.CFrame * CFrame.new(v[1]) * CFrame.Angles(0, 0, v[3]), CRACK_BLUE, Enum.Material.Neon, false)
		crack.Transparency = 0.05
		crack.Name = "Crack" .. i
	end
end

-- Raise the pillar at `center` (XZ). Idempotent — a second call while one is up is
-- a no-op. Returns nothing.
function ExtractionPortal.spawn(center: Vector3)
	if pillarModel then
		return
	end
	portalOpen = false
	local x, z = center.X, center.Z
	local groundY = floorY(x, z, center.Y)

	local model = Instance.new("Model")
	model.Name = "ExtractionPillar"

	local bodyCF = CFrame.new(x, groundY + PILLAR_HEIGHT / 2, z)
	local body = makePart(model, "Pillar", Vector3.new(PILLAR_WIDTH, PILLAR_HEIGHT, PILLAR_WIDTH), bodyCF, PILLAR_DARK, Enum.Material.Slate, true)
	model.PrimaryPart = body
	addCracks(model, body)

	local coreLight = Instance.new("PointLight")
	coreLight.Color = CRACK_BLUE
	coreLight.Brightness = 2
	coreLight.Range = 16
	coreLight.Parent = body

	-- Press E → open the portal. Face the prompt-opener's approach: the portal
	-- blooms on the pillar's -Z side (PORTAL_FORWARD). facing = the pillar CFrame.
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Extraction Pillar"
	prompt.ActionText = "Open Portal"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = body
	prompt.Triggered:Connect(function()
		prompt.Enabled = false
		openPortal(Vector3.new(x, groundY, z), CFrame.new(x, groundY, z))
	end)

	model.Parent = dungeonParent()
	pillarModel = model

	-- Emerge from the floor: start fully sunk, rise to rest over EMERGE_TIME.
	local restCF = model:GetPivot()
	local sunkCF = restCF * CFrame.new(0, -(PILLAR_HEIGHT + 2), 0)
	model:PivotTo(sunkCF)
	task.spawn(function()
		local t0 = os.clock()
		while pillarModel == model do
			local a = (os.clock() - t0) / EMERGE_TIME
			if a >= 1 then
				model:PivotTo(restCF)
				break
			end
			-- ease-out so it slams up then settles
			local eased = 1 - (1 - a) * (1 - a)
			model:PivotTo(sunkCF:Lerp(restCF, eased))
			RunService.Heartbeat:Wait()
		end
	end)

	print(string.format("[ExtractionPortal] Pillar risen at (%.1f, %.1f, %.1f).", x, groundY, z))
end

-- Tear down the portal + pillar and reset state (called on run cleanup / stop).
function ExtractionPortal.despawn()
	if pillarModel then
		pillarModel:Destroy()
		pillarModel = nil
	end
	if portalPart then
		portalPart:Destroy()
		portalPart = nil
	end
	portalOpen = false
	extracting = {}
end

return ExtractionPortal

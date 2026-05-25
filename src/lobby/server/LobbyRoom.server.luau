--!strict
-- LobbyRoom.server.luau
-- Builds the core lobby plaza: cobblestone floor, perimeter border, night
-- lighting + starry sky, the SpawnLocation, and the three party-circle discs
-- that drive lobby joining.
--
-- Sibling scripts:
--   LobbyDecor.server.luau   — castle silhouettes, ruins, perimeter torches
--   LobbyVendors.server.luau — Armour / Weapons / Training stalls, leaderboard

local CollectionService = game:GetService("CollectionService")
local Lighting          = game:GetService("Lighting")
local Workspace         = game:GetService("Workspace")

local FLOOR_SIZE = 120
local HALF       = FLOOR_SIZE / 2

local COL_STONE  = BrickColor.new("Medium stone grey")
local COL_DARK   = BrickColor.new("Dark stone grey")
local MAT_SLATE  = Enum.Material.Slate
local MAT_STONE  = Enum.Material.Cobblestone
local MAT_SMOOTH = Enum.Material.SmoothPlastic

local room      = Instance.new("Model")
room.Name       = "LobbyRoom"
room.Parent     = Workspace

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

-- ── Lighting + Sky ───────────────────────────────────────────────────────────
-- Open starry night. These overrides win over the sync-time defaults in
-- lobby.project.json once the place is running.

Lighting.ClockTime           = 0          -- midnight: full stars, moon high
Lighting.GeographicLatitude  = 41
Lighting.Ambient             = Color3.fromRGB(25, 25, 45)
Lighting.OutdoorAmbient      = Color3.fromRGB(35, 35, 60)
Lighting.Brightness          = 1.5
Lighting.GlobalShadows       = true
Lighting.FogColor            = Color3.fromRGB(18, 18, 32)
Lighting.FogStart            = 140
Lighting.FogEnd              = 440

-- Strip any prior Sky so repeated Play sessions don't stack instances.
for _, c in ipairs(Lighting:GetChildren()) do
	if c:IsA("Sky") then c:Destroy() end
end
local sky                = Instance.new("Sky")
sky.Name                 = "NightSky"
sky.StarCount            = 6000
sky.SunAngularSize       = 0
sky.MoonAngularSize      = 11
sky.Parent               = Lighting

-- ── Floor + outer border ─────────────────────────────────────────────────────

part("Floor",
	Vector3.new(FLOOR_SIZE, 1, FLOOR_SIZE),
	CFrame.new(0, -0.5, 0),
	COL_STONE, MAT_STONE)

part("BorderN", Vector3.new(FLOOR_SIZE + 4, 1, 2), CFrame.new(0, 0, -HALF - 1), COL_DARK, MAT_SLATE)
part("BorderS", Vector3.new(FLOOR_SIZE + 4, 1, 2), CFrame.new(0, 0,  HALF + 1), COL_DARK, MAT_SLATE)
part("BorderE", Vector3.new(2, 1, FLOOR_SIZE + 4), CFrame.new( HALF + 1, 0, 0), COL_DARK, MAT_SLATE)
part("BorderW", Vector3.new(2, 1, FLOOR_SIZE + 4), CFrame.new(-HALF - 1, 0, 0), COL_DARK, MAT_SLATE)

-- ── Spawn ────────────────────────────────────────────────────────────────────

local spawn       = Instance.new("SpawnLocation")
spawn.Name        = "LobbySpawn"
spawn.Size        = Vector3.new(8, 1, 8)
spawn.CFrame      = CFrame.new(0, 0.5, 15)
spawn.Anchored    = true
spawn.BrickColor  = COL_DARK
spawn.Material    = MAT_SMOOTH
spawn.Neutral     = true
spawn.TeamColor   = BrickColor.new("White")
spawn.Duration    = 0
spawn.Parent      = room

-- ── Party circles (south edge of the plaza) ──────────────────────────────────
-- Three large translucent green discs. Walking onto one opens the party popup
-- (LobbyUI client) and registers the player into that circle's lobby
-- (LobbyManager server polling). The BillboardGui above each disc shows the
-- current player count at a glance for players standing across the plaza.

local PARTY_CIRCLE_TAG = "PartyCircle"
local COL_GREEN_GLOW   = Color3.fromRGB(40, 220, 70)

local circlePositions = {
	Vector3.new(-30, 0.25, 50),
	Vector3.new(  0, 0.25, 50),
	Vector3.new( 30, 0.25, 50),
}

local function createPartyCircle(index: number, pos: Vector3)
	local disc        = Instance.new("Part")
	disc.Name         = "PartyCircle" .. index
	disc.Shape        = Enum.PartType.Cylinder
	disc.Size         = Vector3.new(0.4, 12, 12)
	disc.CFrame       = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
	disc.Anchored     = true
	disc.CanCollide   = false
	disc.Color        = COL_GREEN_GLOW
	disc.Material     = Enum.Material.Neon
	disc.Transparency = 0.55
	disc:SetAttribute("CircleId", index)
	CollectionService:AddTag(disc, PARTY_CIRCLE_TAG)
	disc.Parent       = room

	local glow         = Instance.new("PointLight")
	glow.Brightness    = 2.5
	glow.Color         = COL_GREEN_GLOW
	glow.Range         = 20
	glow.Parent        = disc

	local anchor       = Instance.new("Part")
	anchor.Name        = "BillboardAnchor"
	anchor.Size        = Vector3.new(0.1, 0.1, 0.1)
	anchor.CFrame      = CFrame.new(pos.X, 14, pos.Z)
	anchor.Anchored    = true
	anchor.CanCollide  = false
	anchor.CanTouch    = false
	anchor.CanQuery    = false
	anchor.Transparency = 1
	anchor.CastShadow  = false
	anchor.Parent      = room

	local billboard           = Instance.new("BillboardGui")
	billboard.Name            = "PartyInfo"
	billboard.Size            = UDim2.new(0, 320, 0, 170)
	billboard.AlwaysOnTop     = true
	billboard.LightInfluence  = 0
	billboard.Parent          = anchor

	local link    = Instance.new("ObjectValue")
	link.Name     = "PartyInfo"
	link.Value    = billboard
	link.Parent   = disc

	local statusLabel                  = Instance.new("TextLabel")
	statusLabel.Name                   = "Status"
	statusLabel.Size                   = UDim2.new(1, 0, 0.35, 0)
	statusLabel.Position               = UDim2.new(0, 0, 0, 0)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Text                   = "Waiting for players..."
	statusLabel.Font                   = Enum.Font.Gotham
	statusLabel.TextScaled             = true
	statusLabel.TextColor3             = Color3.fromRGB(220, 220, 220)
	statusLabel.TextStrokeColor3       = Color3.new(0, 0, 0)
	statusLabel.TextStrokeTransparency = 0.4
	statusLabel.Parent                 = billboard

	local countLabel                  = Instance.new("TextLabel")
	countLabel.Name                   = "Count"
	-- Half the previous height (0.65 -> 0.325), centered in its old slot, so
	-- the TextScaled count reads at roughly half its previous size.
	countLabel.Size                   = UDim2.new(1, 0, 0.325, 0)
	countLabel.Position               = UDim2.new(0, 0, 0.5125, 0)
	countLabel.BackgroundTransparency = 1
	countLabel.Text                   = "0/2"
	countLabel.Font                   = Enum.Font.GothamBold
	countLabel.TextScaled             = true
	countLabel.TextColor3             = Color3.new(1, 1, 1)
	countLabel.TextStrokeColor3       = Color3.new(0, 0, 0)
	countLabel.TextStrokeTransparency = 0.3
	countLabel.Parent                 = billboard
end

for i, pos in ipairs(circlePositions) do
	createPartyCircle(i, pos)
end

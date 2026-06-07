--!strict
-- BonePile.luau (ModuleScript)
-- The two physical halves of a bone-pile enemy:
--   • build()    — a DORMANT pile: a small heap of bones + a skull, plus a hidden
--                  rattle sound and dust emitter used for the wake telegraph. It
--                  has no Humanoid and does no damage; it just sits there, tagged
--                  "BonePile" so the BonePileManager finds and watches it.
--   • assemble() — turns a pile's spot into a LIVE skeleton NPC (built by
--                  MonsterFactory from the variant's stats). The skeleton is left
--                  UNTAGGED by "Skeleton" on purpose so only the BonePileManager's
--                  AI drives it (not the legacy tag loop).
--
-- No proximity / waking / AI logic lives here — that's the BonePileManager. This
-- module is just construction, so it stays easy to read and to restyle later when
-- the real Blender skeleton model drops in.

local CollectionService = game:GetService("CollectionService")

local MonsterFactory = require(script.Parent.MonsterFactory)
local SkeletonTypes = require(script.Parent.SkeletonTypes)

local BonePile = {}

-- The CollectionService tag the BonePileManager watches for. Exposed so callers
-- can tag at the right moment (see the autoTag note on build).
BonePile.TAG = "BonePile"

local BONE_COLOR = Color3.fromRGB(208, 196, 170)

-- Bone-rattle telegraph sound. Empty by default so nothing errors out of the box
-- (the dust emitter still telegraphs the wake). Drop a real Sound asset id here to
-- add audio — anything else logs "Asset type does not match requested type".
local RATTLE_SOUND_ID = ""

-- A small anchored, non-colliding decorative part.
-- params: parent, name, size, cf, color, material
-- returns: Part
local function deco(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = false
	p.CastShadow = false
	p.Material = material
	p.Color = color
	p.Parent = parent
	return p
end

-- Build a DORMANT bone pile at `cf` (floor level). Deterministic-looking scatter
-- seeded off the position so the same spot always heaps the same way.
-- params: parent (Instance), cf (CFrame, floor centre), typeName (string?),
--         autoTag (boolean?) — apply the BonePile tag now (default true). The
--         manager passes false on reforms so it can register the pile BEFORE the
--         tag-added signal can fire, avoiding a duplicate entry under Immediate
--         signal behaviour; it then tags via CollectionService:AddTag(pile, TAG).
-- returns: the pile Model (PrimaryPart = invisible Origin)
function BonePile.build(parent: Instance, cf: CFrame, typeName: string?, autoTag: boolean?): Model
	local resolved = if typeof(typeName) == "string" and SkeletonTypes.variants[typeName]
		then typeName
		else SkeletonTypes.DEFAULT

	local model = Instance.new("Model")
	model.Name = "BonePile"

	-- Invisible floor-centre anchor → PrimaryPart. Its CFrame is the spawn origin
	-- the manager reads, and it hosts the telegraph sound/particles.
	local origin = deco(model, "Origin", Vector3.new(1, 0.2, 1), cf, BONE_COLOR, Enum.Material.SmoothPlastic)
	origin.Transparency = 1
	model.PrimaryPart = origin

	-- A stable per-pile RNG so the heap looks the same on the same seed/spot.
	local p = cf.Position
	local seed = math.floor((p.X * 73 + p.Z * 31 + p.Y) % 2147483646) + 1
	local rng = Random.new(seed)

	for _ = 1, rng:NextInteger(6, 10) do
		local ox = (rng:NextNumber() - 0.5) * 2.6
		local oz = (rng:NextNumber() - 0.5) * 2.6
		deco(
			model,
			"Bone",
			Vector3.new(0.3, 0.25, rng:NextNumber() * 1.6 + 0.5),
			cf * CFrame.new(ox, 0.18, oz) * CFrame.Angles(rng:NextNumber() * 0.4, rng:NextNumber() * math.pi * 2, rng:NextNumber() * 0.4),
			BONE_COLOR,
			Enum.Material.SmoothPlastic
		)
	end
	local skull = deco(model, "Skull", Vector3.new(0.95, 0.95, 1.15), cf * CFrame.new(0, 0.5, 0), BONE_COLOR, Enum.Material.SmoothPlastic)
	skull.Shape = Enum.PartType.Ball

	-- Telegraph kit (silent / off until playTelegraph). A dust emitter at the heap
	-- plus a rattle sound, both hosted on the origin.
	local attachment = Instance.new("Attachment")
	attachment.Name = "TelegraphFx"
	attachment.Position = Vector3.new(0, 0.6, 0)
	attachment.Parent = origin

	local dust = Instance.new("ParticleEmitter")
	dust.Name = "WakeDust"
	dust.Enabled = false
	dust.Rate = 40
	dust.Lifetime = NumberRange.new(0.4, 0.8)
	dust.Speed = NumberRange.new(2, 5)
	dust.SpreadAngle = Vector2.new(40, 40)
	dust.Color = ColorSequence.new(BONE_COLOR)
	dust.Size = NumberSequence.new(0.3)
	dust.Transparency = NumberSequence.new(0.4)
	dust.Parent = attachment

	-- Only create the Sound when a real id is configured; an empty/invalid id
	-- otherwise spams "Failed to load sound" the moment it parents in.
	if RATTLE_SOUND_ID ~= "" then
		local rattle = Instance.new("Sound")
		rattle.Name = "Rattle"
		rattle.SoundId = RATTLE_SOUND_ID
		rattle.Volume = 1.2
		rattle.RollOffMaxDistance = 60
		rattle.Parent = origin
	end

	model:SetAttribute("EnemyType", resolved)
	model.Parent = parent
	if autoTag ~= false then
		CollectionService:AddTag(model, BonePile.TAG)
	end
	return model
end

-- Run the wake telegraph on a pile: emit dust and play the rattle. Caller waits
-- def.WakeTime, then assembles the skeleton (which destroys this pile).
-- params: pile (Model)
-- returns: nothing
function BonePile.playTelegraph(pile: Model)
	local origin = pile.PrimaryPart
	if not origin then
		return
	end
	local fx = origin:FindFirstChild("TelegraphFx")
	local dust = fx and fx:FindFirstChildOfClass("ParticleEmitter")
	if dust then
		(dust :: ParticleEmitter).Enabled = true
	end
	local rattle = origin:FindFirstChild("Rattle")
	if rattle and rattle:IsA("Sound") then
		rattle.Looped = true
		rattle:Play()
	end
end

-- Assemble a LIVE skeleton for `typeName` at `cf`. Untagged by "Skeleton" so the
-- BonePileManager is its sole driver.
-- params: parent (Instance), cf (CFrame, floor centre), typeName (string?)
-- returns: the skeleton Model
function BonePile.assemble(parent: Instance, cf: CFrame, typeName: string?): Model
	local def = SkeletonTypes.get(typeName)
	local spec = {
		name = def.DisplayName,
		health = def.Health,
		speed = def.WalkSpeed,
		damage = def.Damage,
		color = def.Color,
	}
	-- "" → no CollectionService tag (see MonsterFactory.build).
	local skel = MonsterFactory.build(parent, cf.Position, spec, "")
	skel:SetAttribute("EnemyType", if typeof(typeName) == "string" then typeName else SkeletonTypes.DEFAULT)
	return skel
end

return BonePile

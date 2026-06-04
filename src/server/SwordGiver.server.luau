--!strict
-- SwordGiver.server.luau
-- Builds a sword Tool and gives it to every player on each spawn.
-- Visual: Sword.fbx mesh (rbxassetid://85189930607665) on an invisible Handle.
-- Three invisible HitSegment parts are welded along the blade and tagged for SwordHitbox raycasts.
-- The sword is re-given on CharacterAdded so respawns always start armed.
--
-- Per-player weapon stats (damage multiplier, reach multiplier, cooldown
-- multiplier, handle tint) come from PlayerLoadout. We bake the multipliers
-- onto the Tool itself as attributes so SwordHitbox can read them without a
-- second module lookup per swing.

local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerLoadout = require(script.Parent:WaitForChild("Modules"):WaitForChild("PlayerLoadout"))
local ShopCatalog   = require(ReplicatedStorage:WaitForChild("LobbyShared"):WaitForChild("ShopCatalog"))

type WeaponStats = ShopCatalog.WeaponStats

local HIT_SEGMENT_TAG = "HitSegment"
local SEGMENT_TYPE_ATTR = "SegmentType"

-- Build and return a fresh sword Tool (not yet parented) tinted/sized to the
-- given weapon stats. Multipliers are stored on the Tool as attributes (read
-- by SwordHitbox) so the hitbox stays a single function regardless of weapon.
local function createSword(stats: WeaponStats): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Sword"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	-- Blade pointing straight up, hand gripping the hilt at the base.
	-- Sword.fbx mesh has the blade along the Handle's +Y axis (FBX Y-up export),
	-- with the blade's flat side along the Handle's +X axis. Grip rotates Handle
	-- 90° around its +Y (blade axis) so the flat faces left/right and the edge
	-- faces forward — standard sword grip. GripPos is at origin so the hand grips
	-- exactly at the bottom of the mesh hilt (mesh y=0).
	if stats.grip then
		-- Per-weapon grip override (e.g. greatsword's downward tilt).
		tool.Grip = stats.grip
	else
		tool.GripPos     = Vector3.new(-0.5, -1.75, 0)
		tool.GripForward = Vector3.new(-1, 0, 0)
		tool.GripRight   = Vector3.new(0, 0, -1)
		tool.GripUp      = Vector3.new(0, 1, 0)
	end

	-- SwordHitbox reads these to derive per-swing damage / reach / cooldown.
	tool:SetAttribute("DamageMultiplier",   stats.damage)
	tool:SetAttribute("ReachMultiplier",    stats.reach)
	tool:SetAttribute("CooldownMultiplier", stats.cooldown)
	-- SwordClient reads this to pick the right first-person attack animation.
	tool:SetAttribute("AttackStyle",        stats.attackStyle or "swing")
	-- Combo (greatsword): SwordHitbox reads these to chain a heavier 2nd hit.
	-- 0 window = no combo, so non-combo weapons are unaffected.
	tool:SetAttribute("ComboWindow",        stats.comboWindow or 0)
	tool:SetAttribute("Attack2Damage",      stats.attack2Damage or 1)

	-- Handle Part holds the SpecialMesh — Part transparency applies to the mesh too,
	-- so this must stay visible. Color/Material here tint the mesh.
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, 0.3, 1)
	handle.Transparency = 0
	handle.CanCollide = false
	handle.Color = stats.color
	handle.Material = Enum.Material.Metal
	handle.Reflectance = 0.1
	handle.Parent = tool

	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.FileMesh
	-- Use per-weapon mesh if defined, otherwise fall back to the default sword.
	mesh.MeshId   = if stats.meshId then stats.meshId else "rbxassetid://85189930607665"
	mesh.Scale    = if stats.meshScale then stats.meshScale else Vector3.new(0.1, 0.1, 0.1)
	-- Baked color texture (UV-mapped materials from Blender). When present, this
	-- overrides the Part.Color tint and shows the real multi-material colors.
	if stats.textureId then
		mesh.TextureId = stats.textureId
	end
	mesh.Parent   = handle

	-- Three invisible hit-segment Parts welded along the blade length.
	-- Blade extends along Handle's +Y axis (matching the Sword.fbx mesh orientation),
	-- so segments are offset in +Y. base → mid → tip from hilt outward.
	local segDefs = {
		{ name = "BaseSegment", segType = "base", yOffset = 1.5 },
		{ name = "MidSegment",  segType = "mid",  yOffset = 2.8 },
		{ name = "TipSegment",  segType = "tip",  yOffset = 4.1 },
	}

	local segByType: { [string]: Part } = {}
	for _, def in ipairs(segDefs) do
		local seg = Instance.new("Part")
		seg.Name = def.name
		seg.Size = Vector3.new(0.2, 0.2, 0.2)
		seg.Transparency = 1
		seg.CanCollide = false
		seg:SetAttribute(SEGMENT_TYPE_ATTR, def.segType)
		CollectionService:AddTag(seg, HIT_SEGMENT_TAG)
		seg.Parent = tool
		segByType[def.segType] = seg

		local weld = Instance.new("Weld")
		weld.Part0 = handle
		weld.Part1 = seg
		weld.C0 = CFrame.new(0, def.yOffset, 0)
		weld.Parent = handle
	end

	-- Third-person blade trail for the greatsword (co-op partners see the streak).
	-- Anchored between the tip and mid segments so the ribbon lives in the upper
	-- blade and tapers to nothing at the handle. Always enabled but short-lived,
	-- so it only streaks visibly when the blade is moving fast (i.e. mid-swing).
	if (stats.attackStyle or "swing") == "greatsword" and segByType.tip and segByType.mid then
		local a0 = Instance.new("Attachment")
		a0.Name = "TrailTip"
		a0.Parent = segByType.tip
		local a1 = Instance.new("Attachment")
		a1.Name = "TrailMid"
		a1.Parent = segByType.mid

		local trail = Instance.new("Trail")
		trail.Name        = "BladeTrail"
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Lifetime    = 0.18           -- short: only fast motion leaves a streak
		trail.MinLength    = 0.05
		trail.FaceCamera  = true
		trail.LightEmission = 0.6
		trail.LightInfluence = 0
		trail.Color = ColorSequence.new(Color3.fromRGB(220, 230, 255), Color3.fromRGB(150, 170, 210))
		-- Comet taper: full at the leading (blade) edge, thinning to nothing as it ages.
		trail.WidthScale = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.0),
			NumberSequenceKeypoint.new(0.4, 0.55),
			NumberSequenceKeypoint.new(1, 0.0),
		})
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		trail.Parent = handle
	end

	return tool
end

local function giveSword(player: Player)
	-- Brief wait so the character model is fully loaded before we access Backpack.
	task.wait(0.1)
	if not player or not player.Parent then
		return
	end
	local stats = PlayerLoadout.getWeaponStats(player)
	local sword = createSword(stats)

	local leftGrip: Weld? = nil
	sword.Equipped:Connect(function()
		local char = player.Character
		if not char then return end
		local handle  = sword:FindFirstChild("Handle") :: BasePart?
		local leftArm = char:FindFirstChild("Left Arm") :: BasePart?
		if not handle or not leftArm then return end
		local weld = Instance.new("Weld")
		weld.Name   = "LeftGrip"
		weld.Part0  = handle   -- handle is the anchor (already positioned by RightGrip)
		weld.Part1  = leftArm  -- left arm is pulled to follow
		weld.C0 = CFrame.new(0, 0, 0.3)
		weld.C1 = CFrame.new(0, -1, 0) * CFrame.Angles(0, 0, math.rad(-30))
		weld.Parent = handle
		leftGrip = weld
	end)
	sword.Unequipped:Connect(function()
		if leftGrip then
			leftGrip:Destroy()
			leftGrip = nil
		end
	end)

	sword.Parent = player.Backpack
end

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(_char)
		giveSword(player)
	end)
	-- Handle the case where the character is already loaded when this script runs.
	if player.Character then
		giveSword(player)
	end
end)

-- Handle players who were already in-game when the script loaded.
for _, player in ipairs(Players:GetPlayers()) do
	player.CharacterAdded:Connect(function(_char)
		giveSword(player)
	end)
	if player.Character then
		giveSword(player)
	end
end

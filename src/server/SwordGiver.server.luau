--!strict
-- SwordGiver.server.luau
-- Builds the held weapon Tool, driven by the INVENTORY weapon slots: keys 1/2
-- select slot Weapon1/Weapon2 and the Tool mirrors whatever item sits there
-- (empty slot = bare hands). InventoryManager fires the server-only WeaponSync
-- BindableEvent (player, defId | nil) whenever the active slot's content may
-- have changed; this script builds/equips/removes the Tool to match.
--
-- Visual: Sword.fbx mesh on an invisible Handle, three HitSegment parts welded
-- along the blade for SwordHitbox raycasts. Damage scales off the item's wiki
-- physicalBaseDamage (ItemData); style/reach/cooldown are tuning by weapon class.

local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")

local ShopCatalog = require(ReplicatedStorage:WaitForChild("LobbyShared"):WaitForChild("ShopCatalog"))
local ItemData    = require(ReplicatedStorage:WaitForChild("ItemData"))
local GameConfig  = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
-- Part-based item models (same archetypes as ground loot) for held consumables.
local ItemModels  = require(script.Parent:WaitForChild("ModularDungeon"):WaitForChild("ItemModels"))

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

-- ── Inventory → WeaponStats mapping ──────────────────────────────────────────
-- Damage anchors to the Arming Sword (wiki 27 = 1.0x, i.e. today's baseline);
-- every weapon scales wiki-proportionally from there. Style/reach/cooldown are
-- TUNING by weapon class: daggers jab fast/short, two-handers swing heavy/slow.
local WEAPON_DAMAGE_BASELINE = 27

local function statsForItem(def: any): WeaponStats
	local w = (def.weapon or {}) :: any
	local raw = w.physicalBaseDamage or w.gearMagicalDamage or 0
	local twoH = w.handType == "Two Handed"
	local sub = def.subtype
	local style, reach, cooldown = "swing", 1.0, 1.0
	if sub == "Dagger" or sub == "Throwable" then
		style, reach, cooldown = "jab", 0.85, 0.8
	elseif twoH then
		style, reach, cooldown = "greatsword", 1.3, 1.5
	end
	local stats = {
		damage = math.max(raw / WEAPON_DAMAGE_BASELINE, 0),
		reach = reach,
		cooldown = cooldown,
		color = Color3.fromRGB(170, 175, 185),
		attackStyle = style,
	} :: any
	if style == "greatsword" then
		stats.comboWindow = 2.0
		stats.attack2Damage = 1.5
	end
	return stats :: WeaponStats
end

-- ── Held consumable tool ─────────────────────────────────────────────────────
-- A combat-inert Tool (name "HeldItem" — SwordClient/SwordHitbox only react to
-- "Sword") showing the item's Part-based model in the hand. Mouse1 use is driven
-- by InventoryUI's useActive flow, not Tool.Activated.
local function buildHeldItem(def: any): Tool
	local tool = Instance.new("Tool")
	tool.Name = "HeldItem"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool.ToolTip = def.displayName
	tool.GripPos = Vector3.new(0, -0.2, 0)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.4, 0.4, 0.4)
	handle.Transparency = 1
	handle.CanCollide = false
	handle.Massless = true
	handle.CFrame = CFrame.new()
	handle.Parent = tool

	-- Weld the item model around the handle (parts must be unanchored in a Tool).
	local model = ItemModels.build(def)
	model:ScaleTo(0.8)
	model:PivotTo(CFrame.new(0, 0.35, 0))
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.Massless = true
			d.CanCollide = false
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = d
			weld.Parent = handle
		end
	end
	model.Parent = tool

	-- A held torch LIGHTS the area around you for as long as it's drawn (the
	-- model's flame part hosts the light, so it travels with the hand).
	if def.id == "torch" then
		local flame = model:FindFirstChild("Flame", true)
		if flame and flame:IsA("BasePart") then
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 170, 80)
			light.Brightness = GameConfig.CONSUMABLES.TORCH_BRIGHTNESS
			light.Range = GameConfig.CONSUMABLES.TORCH_RANGE
			light.Shadows = false
			light.Parent = flame
		end
	end
	return tool
end

-- ── Equip / remove driven by HeldItemSync ────────────────────────────────────
-- key = "<kind>:<defId>" of what's currently given ("" = bare hands).
local heldKey: { [Player]: string } = {}

local function removeTools(player: Player)
	for _, container in { player:FindFirstChild("Backpack") :: Instance?, player.Character :: Instance? } do
		if container then
			for _, child in container:GetChildren() do
				if child:IsA("Tool") and (child.Name == "Sword" or child.Name == "HeldItem") then
					child:Destroy()
				end
			end
		end
	end
end

local function equipFromInventory(player: Player, kind: string?, defId: string?)
	if not player.Parent then
		return
	end
	local key = (kind or "") .. ":" .. (defId or "")
	if heldKey[player] == key then
		-- Same held item as before: only rebuild when the tool went missing
		-- (e.g. a fresh character) — otherwise this sync is a no-op.
		local char = player.Character
		local backpack = player:FindFirstChild("Backpack")
		local existing = (char and (char:FindFirstChild("Sword") or char:FindFirstChild("HeldItem")))
			or (backpack and (backpack:FindFirstChild("Sword") or backpack:FindFirstChild("HeldItem")))
		if existing or not kind then
			return
		end
	end
	heldKey[player] = key
	removeTools(player)
	if not kind or not defId then
		return -- bare hands (empty slot or holstered)
	end
	local def = ItemData.getItem(defId)
	if not def then
		return
	end

	local tool: Tool
	if kind == "weapon" then
		tool = createSword(statsForItem(def))
		tool.ToolTip = def.displayName

		local leftGrip: Weld? = nil
		tool.Equipped:Connect(function()
			local char = player.Character
			if not char then return end
			local handle  = tool:FindFirstChild("Handle") :: BasePart?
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
		tool.Unequipped:Connect(function()
			if leftGrip then
				leftGrip:Destroy()
				leftGrip = nil
			end
		end)
	else
		tool = buildHeldItem(def)
	end

	local backpack = player:FindFirstChild("Backpack")
	if not backpack then
		return
	end
	tool.Parent = backpack
	-- No hotbar: equip the tool straight into the hands.
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		hum:EquipTool(tool)
	end
end

-- InventoryManager creates this on startup; WaitForChild bridges the script
-- load-order race.
local HeldItemSync = ServerStorage:WaitForChild("HeldItemSync") :: BindableEvent
HeldItemSync.Event:Connect(equipFromInventory)

Players.PlayerRemoving:Connect(function(player)
	heldKey[player] = nil :: any
end)

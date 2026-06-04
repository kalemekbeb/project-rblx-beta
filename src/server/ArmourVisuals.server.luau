--!strict
-- ArmourVisuals.server.luau (dungeon place)
-- Renders equipped armour on the R6 character so it's visible in third person
-- (and in the stat panel's viewport, which clones the character). For now each
-- piece is a simple coloured overlay welded to the matching body part — a clean
-- placeholder that the Blender-modelled armour meshes can drop into later (swap
-- the overlay build for a MeshPart keyed off the item's meshId).
--
-- Driven by the inventory: reads equipped item ids via InventoryManager's
-- ServerStorage.GetEquipItems, and rebuilds on character spawn + whenever the
-- loadout changes (ServerStorage.RecomputeStats, fired by InventoryManager).

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")

local LobbyShared     = ReplicatedStorage:WaitForChild("LobbyShared")
local InventoryConfig = require(LobbyShared:WaitForChild("InventoryConfig"))

local VIS_TAG = "ArmourVis"

-- Overlay geometry per equip slot: which body part(s) it sits on, the overlay
-- size, and a local offset CFrame from the body part's centre. R6 body parts:
-- Head (2,1,1 part), Torso (2,2,1), Left/Right Arm (1,2,1), Left/Right Leg (1,2,1).
type Overlay = { part: string, size: Vector3, offset: CFrame }
local SLOT_OVERLAYS: { [string]: { Overlay } } = {
	Helmet     = { { part = "Head",      size = Vector3.new(1.5, 1.05, 1.3), offset = CFrame.new(0, 0.35, 0) } },
	Chestplate = { { part = "Torso",     size = Vector3.new(2.15, 2.1, 1.15), offset = CFrame.new(0, 0, 0) } },
	Gloves     = {
		{ part = "Left Arm",  size = Vector3.new(1.12, 0.7, 1.12), offset = CFrame.new(0, -0.65, 0) },
		{ part = "Right Arm", size = Vector3.new(1.12, 0.7, 1.12), offset = CFrame.new(0, -0.65, 0) },
	},
	Pants = {
		{ part = "Left Leg",  size = Vector3.new(1.12, 1.1, 1.12), offset = CFrame.new(0, 0.45, 0) },
		{ part = "Right Leg", size = Vector3.new(1.12, 1.1, 1.12), offset = CFrame.new(0, 0.45, 0) },
	},
	Boots = {
		{ part = "Left Leg",  size = Vector3.new(1.14, 0.8, 1.14), offset = CFrame.new(0, -0.6, 0) },
		{ part = "Right Leg", size = Vector3.new(1.14, 0.8, 1.14), offset = CFrame.new(0, -0.6, 0) },
	},
}

local function clearVisuals(char: Model)
	for _, d in ipairs(char:GetChildren()) do
		if d:IsA("BasePart") and d:GetAttribute("ArmourVis") then
			d:Destroy()
		end
	end
end

local function buildOverlay(char: Model, slotId: string, color: Color3, material: Enum.Material)
	local specs = SLOT_OVERLAYS[slotId]
	if not specs then return end
	for i, spec in ipairs(specs) do
		local bodyPart = char:FindFirstChild(spec.part) :: BasePart?
		if bodyPart then
			local p = Instance.new("Part")
			p.Name = "ArmourVis_" .. slotId .. "_" .. i
			p.Size = spec.size
			p.Color = color
			p.Material = material
			p.CanCollide = false
			p.CastShadow = false
			p.Massless = true
			p:SetAttribute("ArmourVis", true)
			p.CFrame = bodyPart.CFrame * spec.offset
			p.Parent = char
			local wc = Instance.new("WeldConstraint")
			wc.Part0 = bodyPart
			wc.Part1 = p
			wc.Parent = p
		end
	end
end

local function materialFor(color: Color3): Enum.Material
	-- Metallic look for grey/plate tones, cloth/leather otherwise (rough heuristic).
	local _, s, v = Color3.toHSV(color)
	if s < 0.25 and v > 0.45 then return Enum.Material.Metal end
	return Enum.Material.SmoothPlastic
end

local getEquipItems: BindableFunction? = nil

local function rebuild(player: Player)
	local char = player.Character
	if not char then return end
	clearVisuals(char)
	if not getEquipItems then
		getEquipItems = ServerStorage:FindFirstChild("GetEquipItems") :: BindableFunction?
	end
	if not getEquipItems then return end
	local ok, equipped = pcall(function() return getEquipItems:Invoke(player) end)
	if not ok or type(equipped) ~= "table" then return end
	for slotId, defId in pairs(equipped) do
		if SLOT_OVERLAYS[slotId] then
			local def = InventoryConfig.byId[defId]
			if def then
				buildOverlay(char, slotId, def.color, materialFor(def.color))
			end
		end
	end
end

-- ── Triggers ─────────────────────────────────────────────────────────────────
local function onPlayerAdded(player: Player)
	player.CharacterAppearanceLoaded:Connect(function()
		task.wait(0.2)
		rebuild(player)
	end)
	if player.Character then rebuild(player) end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, p)
end

-- Loadout changed (InventoryManager fires this on every equip change).
task.spawn(function()
	local rc = ServerStorage:WaitForChild("RecomputeStats", 20)
	if rc and rc:IsA("BindableEvent") then
		rc.Event:Connect(function(player: any)
			if typeof(player) == "Instance" and player:IsA("Player") then
				rebuild(player)
			end
		end)
	end
end)

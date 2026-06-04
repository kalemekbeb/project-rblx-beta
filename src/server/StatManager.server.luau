--!strict
-- StatManager.server.luau (dungeon place)
-- Server-authoritative per-player stat block. Computes the full derived stat block
-- from the player's class base attributes + equipped-gear contributions via the
-- shared StatEngine, and replicates it to the owning client for the inventory stat
-- panel (display only — combat reads the server value, never the client).
--
-- Sources fed into the engine (application order step 1):
--   • Class base attributes (from the player's "Class" attribute; default Fighter
--     until the Part-1 class system sets it).
--   • Equipped armour: maxHealthBonus is already applied to the Humanoid by
--     PlayerLoadout; here we surface armour as Armor Rating + attribute mods once
--     items carry them. (ShopCatalog armour has no attribute/AR fields yet, so the
--     gear contribution is 0 for now — wired as a clear extension point.)
--
-- This is the replication + aggregation layer. The curves/engine live in
-- ReplicatedStorage.Shared (StatConfig / StatEngine) and are fully tested there.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared      = ReplicatedStorage:WaitForChild("Shared")
local StatEngine  = require(Shared:WaitForChild("StatEngine"))
local StatConfig  = require(Shared:WaitForChild("StatConfig"))

local ServerScriptService = game:GetService("ServerScriptService")
local PlayerLoadout = require(ServerScriptService:WaitForChild("Server"):WaitForChild("Modules"):WaitForChild("PlayerLoadout"))

-- ── Remote ───────────────────────────────────────────────────────────────────
local StatSync: RemoteEvent = Instance.new("RemoteEvent")
StatSync.Name   = "StatSync"
StatSync.Parent = Shared

-- ── Per-player gear contribution ─────────────────────────────────────────────
-- Returns the flat attribute additions and AR contributed by a player's equipped
-- gear. ShopCatalog items don't carry attribute/AR fields yet, so this is the
-- single place to wire them in later (read item.armourStats.attributeMods / .armorRating).
local function addMods(flat: { [string]: number }, mods: { [string]: number }?)
	if not mods then return end
	for a, v in pairs(mods) do flat[a] = (flat[a] or 0) + v end
end

local ServerStorage = game:GetService("ServerStorage")

local function gearContribution(player: Player): ({ [string]: number }, StatEngine.ComputeOpts, { [string]: number })
	local flat: { [string]: number } = {}
	local bonus: { [string]: number } = {}
	local itemAR = 0

	-- Primary source: the live dungeon inventory (InventoryManager.GetEquipStats),
	-- so equipping/removing gear in the panel updates derived stats immediately.
	local getEquip = ServerStorage:FindFirstChild("GetEquipStats")
	if getEquip and getEquip:IsA("BindableFunction") then
		local ok, res = pcall(function() return getEquip:Invoke(player) end)
		if ok and type(res) == "table" then
			itemAR += res.armorRating or 0
			addMods(flat, res.attributeMods)
			addMods(bonus, res.attributeBonus)
			return flat, { itemArmorRating = itemAR }, bonus
		end
	end

	-- Fallback: the teleport-time loadout (ShopCatalog gear).
	local armour = PlayerLoadout.getArmourStats(player)
	if armour then
		itemAR += armour.armorRating or 0
		addMods(flat, armour.attributeMods)
	end
	local weapon = PlayerLoadout.getWeaponStats(player)
	if weapon then
		addMods(flat, weapon.attributeMods)
	end
	return flat, { itemArmorRating = itemAR }, bonus
end

-- ── Class resolution ─────────────────────────────────────────────────────────
local function classOf(player: Player): string
	local c = player:GetAttribute("Class")
	if type(c) == "string" and StatConfig.CLASS_BASE[c] then
		return c
	end
	return "Fighter"  -- default until the class system assigns one
end

-- ── Compute + replicate ──────────────────────────────────────────────────────
local function computeBlock(player: Player): { [string]: number }
	local className = classOf(player)
	local base = StatConfig.CLASS_BASE[className]

	-- Step 1: sum flat attribute sources (class base + gear).
	local flat: { [string]: number } = {}
	for _, a in ipairs(StatConfig.ATTRIBUTES) do flat[a] = base[a] end
	local gearFlat, opts, attrBonus = gearContribution(player)
	for a, v in pairs(gearFlat) do flat[a] = (flat[a] or 0) + v end

	-- Steps 2-6 in the engine (attribute bonus applied multiplicatively).
	local attrs = StatEngine.finalAttributes(flat, attrBonus)
	local block = StatEngine.compute(attrs, opts)
	block.Class = className :: any  -- carried for the panel header (stringified field)
	return block
end

local function sync(player: Player)
	if not player.Parent then return end
	StatSync:FireClient(player, computeBlock(player))
end

-- Public recompute hook so other systems (loadout/class/perk changes) can refresh.
local recompute: BindableEvent = Instance.new("BindableEvent")
recompute.Name = "RecomputeStats"
recompute.Parent = game:GetService("ServerStorage")
recompute.Event:Connect(function(player: any)
	if typeof(player) == "Instance" and player:IsA("Player") then sync(player) end
end)

-- ── Lifecycle ────────────────────────────────────────────────────────────────
local function onPlayerAdded(player: Player)
	-- Class arrives from the lobby via TeleportData.classes[userId]; set the
	-- attribute the stat system reads (a class-selection UI can also set it).
	local jd = player:GetJoinData()
	local td = jd and jd.TeleportData
	if type(td) == "table" and type(td.classes) == "table" then
		local c = td.classes[tostring(player.UserId)]
		if type(c) == "string" and StatConfig.CLASS_BASE[c] then
			player:SetAttribute("Class", c)
		end
	end
	player:GetAttributeChangedSignal("Class"):Connect(function() sync(player) end)
	player.CharacterAdded:Connect(function() task.wait(0.5); sync(player) end)
	if player.Character then sync(player) end
	sync(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

--!strict
-- GroundLoot.luau (ModuleScript)
-- Spawns a ground treasure pickup, SERVER-SIDE. Replaces the old yellow glowing
-- orb: now it's a dark pedestal with the REAL treasure item's icon (from
-- ReplicatedStorage.ItemData) floating above it. Which treasure appears is
-- deterministic per floor-spot (seeded off the position), so a given dungeon seed
-- always drops the same treasure in the same place. Picking it up grants its
-- gold value (treasure is sold to The Collector for coins).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ItemData = require(ReplicatedStorage:WaitForChild("ItemData"))
local ItemModels = require(script.Parent.ItemModels)

local GroundLoot = {}

-- Curated pickup pool: every Treasure item that has a gold value. Built once,
-- stable order so the per-spot seed is reproducible.
local TREASURE_POOL: { any } = {}
for _, def in ItemData.getByCategory("Treasure") do
	if def.sellPrice and def.sellPrice > 0 then
		table.insert(TREASURE_POOL, def)
	end
end
table.sort(TREASURE_POOL, function(a, b)
	return a.id < b.id
end)

-- Add the treasure ITEM to a player's inventory via the InventoryManager bridge.
-- Returns how many were actually added (0 = inventory full).
local function invAddItem(player: Player, defId: string, count: number): number
	local f = ServerStorage:FindFirstChild("InventoryAddItem")
	if f and f:IsA("BindableFunction") then
		local ok, added = pcall(function()
			return f:Invoke(player, defId, count)
		end)
		if ok and type(added) == "number" then
			return added
		end
	end
	return 0
end

-- Fire the existing LootAwarded toast (created by Rewards) so the client shows a
-- pickup notice. No-op if the remote doesn't exist.
local function notify(player: Player, defId: string, quantity: number)
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local ev = shared and shared:FindFirstChild("LootAwarded")
	if ev and ev:IsA("RemoteEvent") then
		(ev :: RemoteEvent):FireClient(player, defId, quantity)
	end
end

-- Spawn a treasure pickup at `cf` (floor level). `_drop` is accepted for call-site
-- compatibility but ignored — the treasure is chosen from ItemData per-spot.
-- params: parent (Instance), cf (CFrame, floor centre), _drop (legacy, optional)
-- returns: the loot Model
function GroundLoot.spawn(parent: Instance, cf: CFrame, _drop: { id: string, quantity: number }?): Model
	local model = Instance.new("Model")

	-- Deterministic treasure pick from the spot (same seed scheme as BonePile).
	local p = cf.Position
	local seed = math.floor((p.X * 73 + p.Z * 31 + p.Y) % 2147483646) + 1
	local rng = Random.new(seed)
	local def = (#TREASURE_POOL > 0) and TREASURE_POOL[rng:NextInteger(1, #TREASURE_POOL)] or nil

	model.Name = "Loot_" .. (def and def.id or "treasure")

	-- Flat dark pedestal (no glow); the treasure icon floats above it.
	local pedestal = Instance.new("Part")
	pedestal.Name = "Pedestal"
	pedestal.Shape = Enum.PartType.Cylinder
	pedestal.Size = Vector3.new(0.6, 1.6, 1.6)
	pedestal.CFrame = cf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90))
	pedestal.Anchored = true
	pedestal.CanCollide = false
	pedestal.Material = Enum.Material.Slate
	pedestal.Color = Color3.fromRGB(28, 28, 32)
	pedestal.Parent = model
	model.PrimaryPart = pedestal

	-- Real 3D item model (Part-based) hovering above the pedestal.
	if def then
		local itemModel = ItemModels.build(def)
		itemModel:ScaleTo(0.9)
		itemModel:PivotTo(cf * CFrame.new(0, 1.7, 0))
		itemModel.Parent = model
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = def and def.displayName or "Treasure"
	prompt.ActionText = "Take"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = pedestal

	local taken = false
	prompt.Triggered:Connect(function(player: Player)
		if taken or not def then
			return
		end
		-- The treasure goes into the INVENTORY as an item (sell it later at the
		-- lobby / stash it). If the bag has no room, the pedestal stays.
		local added = invAddItem(player, def.id, 1)
		if added <= 0 then
			return -- inventory full; leave the treasure for later
		end
		taken = true
		notify(player, def.id, 1)
		model:Destroy()
	end)

	model.Parent = parent
	return model
end

return GroundLoot

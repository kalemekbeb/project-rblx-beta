--!strict
-- Rewards.luau (ModuleScript)
-- Awards loot to a player, SERVER-SIDE, by routing into the inventory:
--   coin ids (ending "_coins") -> InventoryAddGold (the inventory's gold)
--   everything else            -> InventoryAddItem (a grid slot)
-- Also fires a "LootAwarded" RemoteEvent so the client can show a pickup toast.
-- Used by GroundLoot pickups (chests go through ChestService instead).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Rewards = {}

-- Lazily get/create the LootAwarded RemoteEvent under ReplicatedStorage.Shared.
local function lootRemote(): RemoteEvent
	local shared = ReplicatedStorage:WaitForChild("Shared")
	local ev = shared:FindFirstChild("LootAwarded")
	if ev and ev:IsA("RemoteEvent") then
		return ev
	end
	local newEv = Instance.new("RemoteEvent")
	newEv.Name = "LootAwarded"
	newEv.Parent = shared
	return newEv
end

-- InventoryManager bridges.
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
local function invAddGold(player: Player, amount: number)
	local f = ServerStorage:FindFirstChild("InventoryAddGold")
	if f and f:IsA("BindableFunction") then
		pcall(function()
			f:Invoke(player, amount)
		end)
	end
end

-- Award one drop. ids ending "_coins" are currency (quantity = gold amount).
-- params: player, id (string), quantity (number)
function Rewards.give(player: Player, id: string, quantity: number)
	if string.sub(id, -6) == "_coins" then
		invAddGold(player, quantity)
	else
		invAddItem(player, id, quantity)
	end
	lootRemote():FireClient(player, id, quantity)
end

-- Award a list of drops ({ {id, quantity}, … }).
function Rewards.giveAll(player: Player, drops: { { id: string, quantity: number } })
	for _, d in drops do
		Rewards.give(player, d.id, d.quantity)
	end
end

return Rewards

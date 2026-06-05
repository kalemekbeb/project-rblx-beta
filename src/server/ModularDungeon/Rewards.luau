--!strict
-- Rewards.luau (ModuleScript)
-- Awards loot to a player, SERVER-SIDE. Coin-type ids (ending "_coins") bump a
-- leaderstats.Gold IntValue (visible feedback); every drop also fires a
-- "LootAwarded" RemoteEvent so the client can show a pickup toast / inventory can
-- ingest it later. This is the single place loot becomes "real" — placeholder.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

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

-- Ensure leaderstats.Gold exists, then add to it.
local function addGold(player: Player, amount: number)
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		local folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = player
		ls = folder
	end
	local gold = ls:FindFirstChild("Gold")
	if not (gold and gold:IsA("IntValue")) then
		local g = Instance.new("IntValue")
		g.Name = "Gold"
		g.Parent = ls
		gold = g
	end
	(gold :: IntValue).Value += amount
end

-- Award one drop. ids ending "_coins" are currency (quantity = coin count).
-- params: player, id (string), quantity (number)
function Rewards.give(player: Player, id: string, quantity: number)
	if string.sub(id, -6) == "_coins" then
		addGold(player, quantity)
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

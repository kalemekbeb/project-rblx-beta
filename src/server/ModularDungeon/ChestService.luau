--!strict
-- ChestService.luau (ModuleScript)
-- Server-authoritative chest containers. Each spawned chest registers its
-- pre-rolled loot here (split into takeable items + coins). Opening a chest auto-
-- collects its coins into the player's gold and shows the items in the chest menu.
-- Players take items one at a time (or all at once); the server validates range,
-- moves the item into the inventory (InventoryManager), and broadcasts the new
-- chest contents to anyone viewing it.
--
-- Remotes (under ReplicatedStorage.Shared):
--   ChestOpened (server -> client)  key, tier, items
--   ChestUpdated(server -> client)  key, items        (after a take)
--   ChestAction (RemoteFunction)    { type = "take"|"takeAll"|"close", key, index? }

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ChestService = {}

-- Studs; you must be near the chest to open / take. Matches the client's chest
-- auto-close distance (InventoryUI.client.luau) so the menu and the server's take
-- range agree — no "menu open but takes silently fail" dead zone.
local OPEN_RANGE = 22

type ChestItem = { defId: string, count: number }
type Entry = {
	model: Model,
	tier: string,
	items: { ChestItem },
	coins: number,
	viewers: { [Player]: boolean },
	unlocked: boolean, -- server-authoritative lock gate (lockpicked via unlock())
}

local registry: { [string]: Entry } = {}
local nextKey = 0

-- ── Remotes ──────────────────────────────────────────────────────────────────
local Shared = ReplicatedStorage:WaitForChild("Shared")
local function ensureRemote(name: string, className: string): Instance
	local existing = Shared:FindFirstChild(name)
	if existing then
		return existing
	end
	local r = Instance.new(className)
	r.Name = name
	r.Parent = Shared
	return r
end
local ChestOpened = ensureRemote("ChestOpened", "RemoteEvent") :: RemoteEvent
local ChestUpdated = ensureRemote("ChestUpdated", "RemoteEvent") :: RemoteEvent
local ChestAction = ensureRemote("ChestAction", "RemoteFunction") :: RemoteFunction

-- ── Inventory bridge (InventoryManager BindableFunctions) ────────────────────
local function invAddItem(player: Player, defId: string, count: number, targetIndex: number?): number
	local f = ServerStorage:FindFirstChild("InventoryAddItem")
	if f and f:IsA("BindableFunction") then
		local ok, added = pcall(function()
			return f:Invoke(player, defId, count, targetIndex)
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

-- ── Helpers ──────────────────────────────────────────────────────────────────
local function near(player: Player, model: Model): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local prim = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if not (hrp and hrp:IsA("BasePart") and prim) then
		return false
	end
	return (hrp.Position - prim.Position).Magnitude <= OPEN_RANGE
end

local function snapshot(entry: Entry): { ChestItem }
	local out = {}
	for i, it in entry.items do
		out[i] = { defId = it.defId, count = it.count }
	end
	return out
end

local function broadcast(key: string, entry: Entry)
	for viewer in entry.viewers do
		if viewer.Parent then
			ChestUpdated:FireClient(viewer, key, snapshot(entry))
		end
	end
end

-- Take one item index into the player's inventory (optionally into a specific
-- grid slot). Returns true if any was taken.
local function takeIndex(player: Player, entry: Entry, index: number, targetIndex: number?): boolean
	local item = entry.items[index]
	if not item then
		return false
	end
	local added = invAddItem(player, item.defId, item.count, targetIndex)
	if added <= 0 then
		return false -- inventory full
	end
	if added >= item.count then
		table.remove(entry.items, index)
	else
		item.count -= added
	end
	return true
end

-- ── Public API ───────────────────────────────────────────────────────────────

-- Register a chest's pre-rolled loot. Coins (ids ending "_coins") are summed for
-- auto-collection; everything else becomes a takeable item. `locked` chests stay
-- sealed server-side until unlock() is called (the lock isn't trusted to the
-- client prompt). Returns the chest key.
function ChestService.register(model: Model, tier: string, loot: { { id: string, quantity: number } }, locked: boolean?): string
	nextKey += 1
	local key = "chest_" .. nextKey
	local items: { ChestItem } = {}
	local coins = 0
	for _, d in loot do
		if string.sub(d.id, -6) == "_coins" then
			coins += d.quantity
		else
			table.insert(items, { defId = d.id, count = d.quantity })
		end
	end
	registry[key] = { model = model, tier = tier, items = items, coins = coins, viewers = {}, unlocked = not locked }
	model:SetAttribute("ChestKey", key)
	model.Destroying:Connect(function()
		registry[key] = nil
	end)
	return key
end

-- Mark a chest as unlocked (called server-side once the lockpick completes). After
-- this the chest can be opened and looted. No-op for an unknown key.
function ChestService.unlock(key: string)
	local entry = registry[key]
	if entry then
		entry.unlocked = true
	end
end

-- Open a chest for a player: collect its coins once, then show the menu.
function ChestService.open(player: Player, key: string)
	local entry = registry[key]
	if not entry or not entry.model.Parent then
		return
	end
	if not entry.unlocked then
		return -- still locked; must be lockpicked first
	end
	if not near(player, entry.model) then
		return
	end
	if entry.coins > 0 then
		invAddGold(player, entry.coins)
		entry.coins = 0
	end
	entry.viewers[player] = true
	local prim = entry.model.PrimaryPart or entry.model:FindFirstChildWhichIsA("BasePart")
	local pos = prim and prim.Position or Vector3.zero
	ChestOpened:FireClient(player, key, entry.tier, snapshot(entry), pos)
end

-- ── Action handler ───────────────────────────────────────────────────────────
ChestAction.OnServerInvoke = function(player: Player, action: any)
	if type(action) ~= "table" or type(action.type) ~= "string" or type(action.key) ~= "string" then
		return false
	end
	local entry = registry[action.key]
	if not entry or not entry.model.Parent then
		return false
	end

	if action.type == "close" then
		entry.viewers[player] = nil
		return true
	end

	-- Locked chests can't be looted by a crafted ChestAction (keys are guessable);
	-- the lock is enforced here, not just in the client prompt.
	if not entry.unlocked then
		return false
	end

	if not near(player, entry.model) then
		return false
	end

	if action.type == "take" then
		if type(action.index) ~= "number" then
			return false
		end
		local target = (type(action.targetIndex) == "number") and action.targetIndex or nil
		local ok = takeIndex(player, entry, action.index, target)
		if ok then
			broadcast(action.key, entry)
		end
		return ok
	elseif action.type == "takeAll" then
		local took = false
		-- Iterate from the end so table.remove on taken items doesn't shift
		-- the indices we haven't visited yet.
		for i = #entry.items, 1, -1 do
			if takeIndex(player, entry, i) then
				took = true
			end
		end
		if took then
			broadcast(action.key, entry)
		end
		return took
	end
	return false
end

Players.PlayerRemoving:Connect(function(player)
	for _, entry in registry do
		entry.viewers[player] = nil
	end
end)

return ChestService

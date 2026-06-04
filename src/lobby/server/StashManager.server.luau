--!strict
-- StashManager.server.luau (lobby place)
-- The STASH vault: per-player persistent storage for loot brought back from
-- dungeon runs, plus a coin readout with a holding cap (e.g. 1000). Opened by a
-- ProximityPrompt on the "StashCounter" built by LobbyStash — the same pattern
-- ShopManager uses for the shop stalls.
--
-- Scope note: this is the lobby-side store + UI. The deposit/withdraw flow with
-- the player's carried inventory (which now lives in the dungeon) and pulling
-- real run loot will be wired once dungeon→lobby loot transfer exists. For now
-- the vault holds items, lets you rearrange them, and shows coins X/CAP. State is
-- in-memory (mirror ShopManager's DataStore pattern later).
--
-- Remotes (ReplicatedStorage.Shared):
--   OpenStash  (server -> client) — { state = StashPayload }, on prompt trigger.
--   StashState (server -> client) — StashPayload, after any change.
--   StashAction(RemoteFunction client -> server) — { type = "move", from, to }
--                where from/to are grid indices. Returns (ok, err?).

local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")

local LobbyShared     = ReplicatedStorage:WaitForChild("LobbyShared")
local InventoryConfig = require(LobbyShared:WaitForChild("InventoryConfig"))
local Shared          = ReplicatedStorage:WaitForChild("Shared")

type ItemStack = InventoryConfig.ItemStack

local STASH_COUNTER_TAG = "StashCounter"
local STASH_W, STASH_H  = 10, 6
local STASH_SLOTS       = STASH_W * STASH_H   -- 60
local COIN_CAP          = 10000               -- stash holding limit, shown X / CAP

-- ── State ────────────────────────────────────────────────────────────────────
-- The stash holds its OWN coin pool (cap 10,000), separate from the character's
-- carried coins (capped at 1,000 in ShopManager). Deposit/withdraw between the
-- two will be wired with the dungeon loot flow.
type StashState = { grid: { ItemStack? }, coins: number }
local state: { [Player]: StashState } = {}

-- ── Remotes ──────────────────────────────────────────────────────────────────
local OpenStash: RemoteEvent = Instance.new("RemoteEvent")
OpenStash.Name = "OpenStash"; OpenStash.Parent = Shared

local StashStateEv: RemoteEvent = Instance.new("RemoteEvent")
StashStateEv.Name = "StashState"; StashStateEv.Parent = Shared

local StashAction: RemoteFunction = Instance.new("RemoteFunction")
StashAction.Name = "StashAction"; StashAction.Parent = Shared

-- ── Helpers ──────────────────────────────────────────────────────────────────
local function stack(defId: string, count: number?): ItemStack
	return { defId = defId, count = count or 1 }
end

-- Demo vault contents so the stash isn't empty before run-loot transfer exists.
local function freshState(): StashState
	local s: StashState = { grid = {}, coins = 2500 }  -- demo coins out of 10,000
	s.grid[1]  = stack("iron_sword")
	s.grid[2]  = stack("knight_helm")
	s.grid[3]  = stack("ruby_ring")
	s.grid[11] = stack("health_potion", 40)
	s.grid[12] = stack("bandage", 25)
	s.grid[13] = stack("throwing_knife", 60)
	s.grid[21] = stack("gold_pendant")
	return s
end

local function getOrCreate(player: Player): StashState
	local existing = state[player]
	if existing then return existing end
	local s = freshState(); state[player] = s; return s
end

-- ── Move within the vault grid (swap or stack-merge) ─────────────────────────
local function doMove(s: StashState, from: number, to: number): (boolean, string?)
	if from == to then return false, "Same slot" end
	if type(from) ~= "number" or type(to) ~= "number" then return false, "Bad index" end
	if from < 1 or from > STASH_SLOTS or to < 1 or to > STASH_SLOTS then return false, "Out of range" end
	local src = s.grid[from]
	if not src then return false, "Nothing to move" end
	local dst = s.grid[to]
	if dst and dst.defId == src.defId then
		local def = InventoryConfig.byId[src.defId]
		if def and def.stackable then
			local space = (def.maxStack or math.huge) - dst.count
			if space <= 0 then return false, "Stack full" end
			local moved = math.min(space, src.count)
			dst.count += moved; src.count -= moved
			if src.count <= 0 then s.grid[from] = nil end
			return true
		end
	end
	s.grid[to], s.grid[from] = src, dst
	return true
end

-- ── Sync ─────────────────────────────────────────────────────────────────────
local function buildPayload(player: Player)
	local s = getOrCreate(player)
	-- Dense array (false = empty) so RemoteEvent replication doesn't drop cells
	-- after a gap — a sparse array truncates at the first nil over the wire.
	local grid = {}
	for i = 1, STASH_SLOTS do
		local it = s.grid[i]
		grid[i] = it and { defId = it.defId, count = it.count } or false
	end
	return {
		grid    = grid,
		width   = STASH_W,
		height  = STASH_H,
		coins   = math.min(s.coins, COIN_CAP),
		coinCap = COIN_CAP,
	}
end

local function broadcast(player: Player)
	if not player.Parent then return end
	StashStateEv:FireClient(player, buildPayload(player))
end

-- ── Action dispatch ──────────────────────────────────────────────────────────
StashAction.OnServerInvoke = function(player: Player, action: any): (boolean, string?)
	if type(action) ~= "table" then return false, "Bad action" end
	local s = getOrCreate(player)
	if action.type == "move" then
		local ok, err = doMove(s, action.from, action.to)
		if ok then broadcast(player) end
		return ok, err
	end
	return false, "Unknown action"
end

-- ── Counter prompt ───────────────────────────────────────────────────────────
local function onCounterAdded(counter: Instance)
	if not counter:IsA("BasePart") then return end
	for _, c in ipairs(counter:GetChildren()) do
		if c:IsA("ProximityPrompt") then c:Destroy() end
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText            = "Open"
	prompt.ObjectText            = "Stash"
	prompt.KeyboardKeyCode       = Enum.KeyCode.E
	prompt.HoldDuration          = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight   = false
	prompt.Parent                = counter
	prompt.Triggered:Connect(function(player: Player)
		OpenStash:FireClient(player, { state = buildPayload(player) })
	end)
end

CollectionService:GetInstanceAddedSignal(STASH_COUNTER_TAG):Connect(onCounterAdded)
for _, c in ipairs(CollectionService:GetTagged(STASH_COUNTER_TAG)) do
	onCounterAdded(c)
end

-- ── Lifecycle ────────────────────────────────────────────────────────────────
Players.PlayerAdded:Connect(function(player) getOrCreate(player) end)
Players.PlayerRemoving:Connect(function(player) state[player] = nil end)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(getOrCreate, player)
end

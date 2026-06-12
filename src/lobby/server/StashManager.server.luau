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

-- Demo vault contents so the stash isn't empty before the first extraction.
-- Real ItemData ids; stack counts respect the wiki stack sizes (heals cap at 3).
local function freshState(): StashState
	local s: StashState = { grid = {}, coins = 2500 }  -- demo coins out of 10,000
	s.grid[1]  = stack("arming_sword")
	s.grid[2]  = stack("kettle_hat")
	s.grid[3]  = stack("ruby")
	s.grid[11] = stack("potion_of_healing", 3)
	s.grid[12] = stack("bandage", 3)
	s.grid[13] = stack("throwing_knife", 2)
	s.grid[21] = stack("gem_necklace")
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

-- ── Deposit (incoming run loot) ──────────────────────────────────────────────
-- Add one item into the vault: top up matching stackables first, then drop the
-- remainder into empty slots. Returns the amount that didn't fit (0 = all stored).
local function addToStash(s: StashState, defId: string, count: number): number
	local def = InventoryConfig.byId[defId]
	if not def or count <= 0 then
		return count
	end
	local remaining = count
	local cap = (def.stackable and (def.maxStack or 99)) or 1

	if def.stackable then
		for i = 1, STASH_SLOTS do
			if remaining <= 0 then break end
			local cell = s.grid[i]
			if cell and cell.defId == defId and cell.count < cap then
				local moved = math.min(cap - cell.count, remaining)
				cell.count += moved
				remaining -= moved
			end
		end
	end

	for i = 1, STASH_SLOTS do
		if remaining <= 0 then break end
		if s.grid[i] == nil then
			local moved = math.min(cap, remaining)
			s.grid[i] = stack(defId, moved)
			remaining -= moved
		end
	end
	return remaining
end

-- Server-only BindableFunction: deposit a player's extracted run loot into their
-- vault. `loot` = { items = { {defId, count}, ... }, coins = number? }. Items fill
-- the grid; `coins` (the wallet OVERFLOW that didn't fit in carried coins) lands in
-- the stash coin pool (capped). The bulk of the gold is credited to spendable
-- carried coins separately by ExtractionIngest; only overflow comes here.
local StashDeposit: BindableFunction = Instance.new("BindableFunction")
StashDeposit.Name = "StashDeposit"
StashDeposit.Parent = ServerStorage
StashDeposit.OnInvoke = function(player: any, loot: any): boolean
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return false
	end
	if type(loot) ~= "table" then
		return false
	end
	local s = getOrCreate(player)
	if type(loot.coins) == "number" then
		s.coins = math.min(COIN_CAP, s.coins + math.max(0, math.floor(loot.coins)))
	end
	if type(loot.items) == "table" then
		for _, it in ipairs(loot.items) do
			if type(it) == "table" and type(it.defId) == "string" then
				local c = (type(it.count) == "number") and math.max(1, math.floor(it.count)) or 1
				local leftover = addToStash(s, it.defId, c)
				if leftover > 0 then
					warn(string.format("[StashManager] vault full — dropped %d x %s for %s", leftover, it.defId, player.Name))
				end
			end
		end
	end
	broadcast(player)
	return true
end

-- ── Coin transfer (wallet ⇄ stash) ───────────────────────────────────────────
-- The carried-coin wallet lives in ShopManager; the stash coin pool lives here.
-- We bridge through ShopManager's server-only BindableFunctions.
local function shopBindable(name: string): BindableFunction?
	local f = ServerStorage:FindFirstChild(name)
	if not f then
		f = ServerStorage:WaitForChild(name, 5)
	end
	return (f and f:IsA("BindableFunction")) and f or nil
end

-- Returns { coins, cap } for the player's carried wallet, or nil if unavailable.
local function walletInfo(player: Player): { coins: number, cap: number }?
	local f = shopBindable("GetCoinInfo")
	if f then
		local ok, r = pcall(function() return f:Invoke(player) end)
		if ok and type(r) == "table" and type(r.coins) == "number" then
			return r
		end
	end
	return nil
end

-- Move coins WALLET → STASH. `amount` nil/<=0 means "all that fits". Returns (ok, err).
local function depositCoins(player: Player, s: StashState, amount: any): (boolean, string?)
	local info = walletInfo(player)
	if not info then return false, "Wallet unavailable" end
	local req = (type(amount) == "number" and amount > 0) and math.floor(amount) or info.coins
	local moveable = math.min(req, info.coins, COIN_CAP - s.coins)
	if moveable <= 0 then
		if s.coins >= COIN_CAP then return false, "Stash full" end
		return false, "No coins to deposit"
	end
	local f = shopBindable("SpendCoins")
	if not f then return false, "Wallet unavailable" end
	local ok = false
	pcall(function() ok = f:Invoke(player, moveable) == true end)
	if not ok then return false, "Deposit failed" end
	s.coins += moveable
	return true
end

-- Move coins STASH → WALLET. `amount` nil/<=0 means "all that fits". Returns (ok, err).
local function withdrawCoins(player: Player, s: StashState, amount: any): (boolean, string?)
	local info = walletInfo(player)
	if not info then return false, "Wallet unavailable" end
	local space = info.cap - info.coins
	local req = (type(amount) == "number" and amount > 0) and math.floor(amount) or s.coins
	local moveable = math.min(req, s.coins, space)
	if moveable <= 0 then
		if space <= 0 then return false, "Wallet full" end
		return false, "Stash empty"
	end
	local f = shopBindable("AwardCoins")
	if not f then return false, "Wallet unavailable" end
	local ok = false
	pcall(function() ok = f:Invoke(player, moveable) ~= nil end)
	if not ok then return false, "Withdraw failed" end
	s.coins -= moveable
	return true
end

-- ── Action dispatch ──────────────────────────────────────────────────────────
StashAction.OnServerInvoke = function(player: Player, action: any): (boolean, string?)
	if type(action) ~= "table" then return false, "Bad action" end
	local s = getOrCreate(player)
	if action.type == "move" then
		local ok, err = doMove(s, action.from, action.to)
		if ok then broadcast(player) end
		return ok, err
	elseif action.type == "depositCoins" then
		local ok, err = depositCoins(player, s, action.amount)
		if ok then broadcast(player) end
		return ok, err
	elseif action.type == "withdrawCoins" then
		local ok, err = withdrawCoins(player, s, action.amount)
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
-- Push the stash state on join (deferred so the client's listener has bound) so
-- the persistent lobby coin HUD shows the stash balance without opening the vault.
local function onJoin(player: Player)
	getOrCreate(player)
	task.defer(function()
		broadcast(player)
	end)
end
Players.PlayerAdded:Connect(onJoin)
Players.PlayerRemoving:Connect(function(player) state[player] = nil end)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onJoin, player)
end

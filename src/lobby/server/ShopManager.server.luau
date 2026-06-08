--!strict
-- ShopManager.server.luau (lobby place)
-- Per-player coins / owned items / equipped items / class, plus ProximityPrompts
-- on the shop counters built by LobbyVendors. Counters are discovered by the
-- "ShopCounter" CollectionService tag with a "ShopType" attribute ("Armour" /
-- "Weapons").
--
-- Persistence: separate DataStore `LobbyConfig.SHOP_STORE_NAME`, key
-- `pshop_<userId>`. Load on PlayerAdded (yields), save on PlayerRemoving and
-- BindToClose. DataStore handle is optional — if API services are off, the
-- shop still runs in-memory for the session.
--
-- RemoteEvent surface:
--   OpenShop    (server -> client) — payload: { shopType: string, state: ShopStatePayload }
--                                     Fires when the player triggers a counter prompt.
--   ShopState   (server -> client) — payload: ShopStatePayload, fired after any
--                                     change (purchase / equip) and on join.
--   BuyItem     (RemoteFunction, client -> server) — payload: itemId; returns ok, errMsg?
--   EquipItem   (RemoteFunction, client -> server) — payload: itemId; returns ok, errMsg?

local CollectionService = game:GetService("CollectionService")
local DataStoreService  = game:GetService("DataStoreService")
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")

local LobbyShared  = ReplicatedStorage:WaitForChild("LobbyShared")
local LobbyConfig  = require(LobbyShared:WaitForChild("LobbyConfig"))
local ShopCatalog  = require(LobbyShared:WaitForChild("ShopCatalog"))
local Shared       = ReplicatedStorage:WaitForChild("Shared")

local SHOP_COUNTER_TAG = "ShopCounter"
local STARTER_COINS    = 100   -- production default; keep BELOW the cap so withdraw from the stash has headroom
local CHARACTER_COIN_CAP = 5000  -- carried-coin holding limit (excess lives in the Stash, cap 10,000)

-- ── DataStore ────────────────────────────────────────────────────────────────
-- Optional handle: GetDataStore throws in Studio without API services enabled,
-- which would kill the whole script. Guard with pcall so the shop still works
-- (in memory only) when persistence isn't available.
local shopStore: DataStore? = nil
do
	local ok, s = pcall(function()
		return DataStoreService:GetDataStore(LobbyConfig.SHOP_STORE_NAME)
	end)
	if ok then
		shopStore = s
	else
		warn("[ShopManager] DataStore unavailable — shop progress will not persist this session.")
	end
end

-- ── Types ────────────────────────────────────────────────────────────────────

type PlayerShopState = {
	coins    : number,
	owned    : { [string]: boolean },
	equipped : { Weapon: string?, Armour: string? },
	class    : string,
}

type ShopStatePayload = {
	coins    : number,
	owned    : { [string]: boolean },
	equipped : { Weapon: string?, Armour: string? },
	class    : string,
}

-- ── State ────────────────────────────────────────────────────────────────────

local state: { [Player]: PlayerShopState } = {}

-- Tracks whether the player's persisted state was loaded successfully. False
-- when GetAsync failed (transient network blip) — in that case we MUST NOT
-- saveState on leave, because we'd overwrite their real saved data with the
-- fresh-fallback record. Stays true for first-time players (GetAsync ok, no
-- data) and for DataStore-disabled sessions (nothing to overwrite).
local loadOk: { [Player]: boolean } = {}

-- ── Remotes ──────────────────────────────────────────────────────────────────

local OpenShop: RemoteEvent = Instance.new("RemoteEvent")
OpenShop.Name   = "OpenShop"
OpenShop.Parent = Shared

local ShopStateEv: RemoteEvent = Instance.new("RemoteEvent")
ShopStateEv.Name   = "ShopState"
ShopStateEv.Parent = Shared

local BuyItem: RemoteFunction = Instance.new("RemoteFunction")
BuyItem.Name   = "BuyItem"
BuyItem.Parent = Shared

local EquipItem: RemoteFunction = Instance.new("RemoteFunction")
EquipItem.Name   = "EquipItem"
EquipItem.Parent = Shared

local RequestShop: RemoteEvent = Instance.new("RemoteEvent")
RequestShop.Name   = "RequestShop"
RequestShop.Parent = Shared

-- Server-only BindableFunction so sibling scripts (notably LobbyManager) can
-- read a player's equipped loadout without a roundtrip through Shared/Players.
-- Parented to ServerStorage so it never replicates.
local GetShopState: BindableFunction = Instance.new("BindableFunction")
GetShopState.Name   = "GetShopState"
GetShopState.Parent = ServerStorage

-- Server-only BindableFunction used by ResultsHandler to credit coins earned
-- in a dungeon run. Returns the new coin balance on success, nil on failure
-- (bad args or player not present). Broadcasts ShopState so any open shop UI
-- updates immediately.
local AwardCoins: BindableFunction = Instance.new("BindableFunction")
AwardCoins.Name   = "AwardCoins"
AwardCoins.Parent = ServerStorage

-- Server-only BindableFunctions for the Stash's coin deposit/withdraw flow:
--   GetCoinInfo(player) -> { coins, cap }   read the carried balance + carry cap
--   SpendCoins(player, amount) -> boolean   deduct from carried coins (deposit)
local GetCoinInfo: BindableFunction = Instance.new("BindableFunction")
GetCoinInfo.Name   = "GetCoinInfo"
GetCoinInfo.Parent = ServerStorage

local SpendCoins: BindableFunction = Instance.new("BindableFunction")
SpendCoins.Name   = "SpendCoins"
SpendCoins.Parent = ServerStorage

-- ── State helpers ────────────────────────────────────────────────────────────

local function freshState(): PlayerShopState
	local s: PlayerShopState = {
		coins    = math.min(STARTER_COINS, CHARACTER_COIN_CAP),
		owned    = {},
		equipped = { Weapon = nil :: string?, Armour = nil :: string? },
		class    = "Fighter",
	}
	for _, itemId in ipairs(ShopCatalog.STARTER_ITEMS) do
		s.owned[itemId] = true
		local item = ShopCatalog.byId[itemId]
		if item then
			s.equipped[item.slot] = itemId
		end
	end
	return s
end

local function getOrCreateState(player: Player): PlayerShopState
	local existing = state[player]
	if existing then return existing end
	local s = freshState()
	state[player] = s
	return s
end

-- ── DataStore load / save ────────────────────────────────────────────────────

-- Load a player's persisted shop state if available, otherwise fall back to
-- fresh starter state. Always granted: starter items are forced into the owned
-- set on every load so catalog changes (new STARTER_ITEMS) propagate to
-- existing accounts without losing other progress.
local function loadState(player: Player)
	-- Idempotent: the initial Players:GetPlayers() sweep and PlayerAdded can
	-- race for the same player; second call would silently overwrite the first.
	if loadOk[player] ~= nil then return end
	if not shopStore then
		getOrCreateState(player)
		loadOk[player] = true
		return
	end
	local key  = "pshop_" .. player.UserId
	local ok, data = pcall(function()
		return (shopStore :: DataStore):GetAsync(key)
	end)
	if not ok then
		warn(string.format("[ShopManager] GetAsync failed for %s: %s — shop progress will NOT save this session", player.Name, tostring(data)))
		getOrCreateState(player)
		loadOk[player] = false
		return
	end
	if type(data) ~= "table" then
		-- Never saved before; first connect.
		getOrCreateState(player)
		loadOk[player] = true
		return
	end
	local s: PlayerShopState = {
		coins    = (type(data.coins) == "number") and data.coins or STARTER_COINS,
		owned    = (type(data.owned) == "table") and data.owned or {},
		equipped = {
			Weapon = (type(data.equipped) == "table") and data.equipped.Weapon or nil,
			Armour = (type(data.equipped) == "table") and data.equipped.Armour or nil,
		},
		class    = (type(data.class) == "string") and data.class or "Fighter",
	}
	-- Re-grant starter items (in case STARTER_ITEMS expanded since last save).
	for _, itemId in ipairs(ShopCatalog.STARTER_ITEMS) do
		s.owned[itemId] = true
		local item = ShopCatalog.byId[itemId]
		if item and not s.equipped[item.slot] then
			s.equipped[item.slot] = itemId
		end
	end
	s.coins = math.min(s.coins, CHARACTER_COIN_CAP)  -- enforce carry cap on load
	state[player] = s
	loadOk[player] = true
end

local function saveState(player: Player)
	if not shopStore then return end
	if not loadOk[player] then return end  -- never overwrite real data with fallback
	local s = state[player]
	if not s then return end
	local key     = "pshop_" .. player.UserId
	local payload = {
		coins    = s.coins,
		owned    = s.owned,
		equipped = s.equipped,
		class    = s.class,
	}
	local ok, err = pcall(function()
		(shopStore :: DataStore):SetAsync(key, payload)
	end)
	if not ok then
		warn(string.format("[ShopManager] SetAsync failed for %s: %s", player.Name, tostring(err)))
	end
end

local function buildPayload(player: Player): ShopStatePayload
	local s = getOrCreateState(player)
	return {
		coins    = s.coins,
		owned    = s.owned,
		equipped = s.equipped,
		class    = s.class,
	}
end

local function broadcastState(player: Player)
	if not player.Parent then return end
	ShopStateEv:FireClient(player, buildPayload(player))
end

-- Sibling-script accessor. Returns the payload for `player`, or nil if the
-- argument isn't a Player still in the game. LobbyManager invokes this at
-- teleport time to bundle equipped ids into TeleportData.
GetShopState.OnInvoke = function(player: any): ShopStatePayload?
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return nil end
	if not player.Parent then return nil end
	return buildPayload(player)
end

-- Credit `amount` coins to `player`. Returns the new balance on success.
-- Skips negative or non-numeric amounts (callers shouldn't subtract via this
-- BindableFunction — purchases go through the validated BuyItem RemoteFunction).
-- Waits for DataStore load to complete before adding so a racing loadState
-- can't overwrite the awarded coins with the persisted value.
AwardCoins.OnInvoke = function(player: any, amount: any): number?
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return nil end
	if not player.Parent then return nil end
	if type(amount) ~= "number" or amount <= 0 then return nil end
	local deadline = os.clock() + 10
	while loadOk[player] == nil and os.clock() < deadline do
		task.wait(0.1)
		if not player.Parent then return nil end
	end
	local s = getOrCreateState(player)
	s.coins = math.min(s.coins + math.floor(amount), CHARACTER_COIN_CAP)  -- enforce carry cap
	broadcastState(player)
	return s.coins
end

-- Read the player's carried coins + the carry cap (for the Stash transfer maths).
GetCoinInfo.OnInvoke = function(player: any): { coins: number, cap: number }?
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return nil end
	if not player.Parent then return nil end
	local s = getOrCreateState(player)
	return { coins = s.coins, cap = CHARACTER_COIN_CAP }
end

-- Deduct `amount` carried coins (used when depositing wallet coins into the Stash).
-- Returns true only if the player had enough; never drives coins below zero.
SpendCoins.OnInvoke = function(player: any, amount: any): boolean
	if typeof(player) ~= "Instance" or not player:IsA("Player") then return false end
	if not player.Parent then return false end
	if type(amount) ~= "number" or amount <= 0 then return false end
	local s = getOrCreateState(player)
	local amt = math.floor(amount)
	if s.coins < amt then return false end
	s.coins -= amt
	broadcastState(player)
	return true
end

-- ── Shop-counter ProximityPrompts ────────────────────────────────────────────
-- LobbyVendors tags each shop counter with "ShopCounter" and sets a "ShopType"
-- attribute. We listen for both the initial scan and tag-added so load order
-- between sibling server scripts doesn't matter.

local function onCounterAdded(counter: Instance)
	if not counter:IsA("BasePart") then return end
	local shopType = counter:GetAttribute("ShopType")
	if not shopType then return end

	-- Idempotent: clear any pre-existing prompt before parenting a new one.
	for _, c in ipairs(counter:GetChildren()) do
		if c:IsA("ProximityPrompt") then c:Destroy() end
	end

	local prompt                  = Instance.new("ProximityPrompt")
	prompt.ActionText             = "Open"
	prompt.ObjectText             = tostring(shopType)
	prompt.KeyboardKeyCode        = Enum.KeyCode.E
	prompt.HoldDuration           = 0
	prompt.MaxActivationDistance  = 10
	prompt.RequiresLineOfSight    = false
	prompt.Parent                 = counter

	prompt.Triggered:Connect(function(player: Player)
		-- Send the latest state bundled with the open command so the client
		-- can render immediately without a follow-up round trip.
		OpenShop:FireClient(player, {
			shopType = tostring(shopType),
			state    = buildPayload(player),
		})
	end)
end

CollectionService:GetInstanceAddedSignal(SHOP_COUNTER_TAG):Connect(onCounterAdded)
for _, c in ipairs(CollectionService:GetTagged(SHOP_COUNTER_TAG)) do
	onCounterAdded(c)
end

-- ── RequestShop (sidebar button) ────────────────────────────────────────────
-- Client fires with shopType. Server teleports the character in front of the
-- matching counter and fires OpenShop exactly like a ProximityPrompt trigger.

local SHOP_TELEPORT_POSITIONS: { [string]: CFrame } = {
	-- Stand 5 studs south of the counter, facing north toward it.
	-- Armour origin (-35, 0, -35), counter Z = -29.5
	Armour  = CFrame.new(-35, 3, -24.5) * CFrame.Angles(0, math.rad(180), 0),
	-- Weapons origin (35, 0, -35), counter Z = -29.5
	Weapons = CFrame.new(35, 3, -24.5)  * CFrame.Angles(0, math.rad(180), 0),
}

RequestShop.OnServerEvent:Connect(function(player: Player, shopType: any)
	if type(shopType) ~= "string" then return end
	local targetCF = SHOP_TELEPORT_POSITIONS[shopType]
	if not targetCF then return end

	local character = player.Character
	if not character then return end
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then return end

	rootPart.CFrame = targetCF

	OpenShop:FireClient(player, {
		shopType = shopType,
		state    = buildPayload(player),
	})
end)

-- ── Buy / Equip handlers ─────────────────────────────────────────────────────

BuyItem.OnServerInvoke = function(player: Player, itemId: any)
	if type(itemId) ~= "string" then return false, "Invalid item" end
	local item = ShopCatalog.byId[itemId]
	if not item then return false, "Unknown item" end
	local s = getOrCreateState(player)
	if s.owned[itemId] then return false, "Already owned" end
	if item.class and item.class ~= s.class then return false, "Wrong class" end
	if s.coins < item.price then return false, "Not enough coins" end
	s.coins        -= item.price
	s.owned[itemId] = true
	broadcastState(player)
	return true
end

EquipItem.OnServerInvoke = function(player: Player, itemId: any)
	if type(itemId) ~= "string" then return false, "Invalid item" end
	local item = ShopCatalog.byId[itemId]
	if not item then return false, "Unknown item" end
	local s = getOrCreateState(player)
	if not s.owned[itemId] then return false, "Not owned" end
	if item.class and item.class ~= s.class then return false, "Wrong class" end
	if s.equipped[item.slot] == itemId then return false, "Already equipped" end
	s.equipped[item.slot] = itemId
	broadcastState(player)
	return true
end

-- ── Class selection ──────────────────────────────────────────────────────────
-- Server endpoint for the class-selection UI. Validates against the four classes,
-- sets the player's class, and broadcasts ShopState (so the open shop re-filters
-- and the stat system, via TeleportData.classes at run start, uses it).
local VALID_CLASSES = { Fighter = true, Ranger = true, Rogue = true, Wizard = true }

local SetClass: RemoteFunction = Instance.new("RemoteFunction")
SetClass.Name   = "SetClass"
SetClass.Parent = Shared
SetClass.OnServerInvoke = function(player: Player, className: any)
	if type(className) ~= "string" or not VALID_CLASSES[className] then
		return false, "Unknown class"
	end
	local s = getOrCreateState(player)
	if s.class == className then return false, "Already selected" end
	s.class = className
	broadcastState(player)
	return true
end

-- ── Player lifecycle ─────────────────────────────────────────────────────────
-- Load persisted state on join (yields on GetAsync), then broadcast once the
-- client is up. Save on leave and on server shutdown.

Players.PlayerAdded:Connect(function(player)
	loadState(player)  -- yields; state[player] populated by return
	if player.Character then
		broadcastState(player)
	else
		local conn: RBXScriptConnection? = nil
		conn = player.CharacterAdded:Connect(function()
			broadcastState(player)
			if conn then
				conn:Disconnect()
				conn = nil
			end
		end)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	saveState(player)
	state[player]  = nil
	loadOk[player] = nil
end)

-- Cover players already present when this script starts (rare race: the lobby
-- place can begin running scripts after PlayerAdded has already fired for the
-- first joiner). task.spawn each one so loads don't serialise on the script
-- thread.
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(function()
		loadState(player)
		broadcastState(player)
	end)
end

-- Periodic save — protects against server crashes (BindToClose only runs on a
-- clean shutdown). DataStore budget is 1 SetAsync per 6s per key, so saving
-- every player every ~120s is far inside budget even when nothing changed.
local SAVE_INTERVAL = 120
task.spawn(function()
	while true do
		task.wait(SAVE_INTERVAL)
		for player, _ in pairs(state) do
			if loadOk[player] then
				saveState(player)
				task.wait(0.2)  -- stagger to keep the DataStore queue shallow
			end
		end
	end
end)

-- Server shutdown: save anyone still in. BindToClose has a 30s budget, so
-- parallelise the saves and wait until all have finished.
game:BindToClose(function()
	local players: { Player } = {}
	for player, _ in pairs(state) do
		table.insert(players, player)
	end
	if #players == 0 then return end

	local remaining = #players
	local done      = Instance.new("BindableEvent")
	for _, player in ipairs(players) do
		task.spawn(function()
			saveState(player)
			remaining -= 1
			if remaining == 0 then
				done:Fire()
			end
		end)
	end
	done.Event:Wait()
end)

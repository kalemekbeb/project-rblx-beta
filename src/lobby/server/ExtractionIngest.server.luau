--!strict
-- ExtractionIngest.server.luau (lobby place)
-- Receives players who EXTRACTED from a dungeon run. The dungeon's ExtractionPortal
-- packs the player's carried haul into TeleportData as
--   { extraction = true, won = true, loot = { gold = number, items = {{defId,count}...} } }
-- On arrival we split it:
--   • gold  → spendable carried coins via ShopManager.AwardCoins, UP TO the carry
--             cap. Any overflow that won't fit the wallet is stored in the Stash
--             coin pool instead (never lost) and the player is shown a banner
--             telling them their wallet is full — empty it into the stash.
--   • items → their Stash vault via StashManager.StashDeposit
--
-- Extraction arrivals deliberately set `extraction` (not `fromDungeon`), so the
-- kills-based ResultsHandler ignores them and only this handler runs — no double
-- reward, no conflicting banner.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage     = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")

-- Banner channel reused by LobbyUI.showBanner (created here if absent).
local function ensureRemote(name: string): RemoteEvent
	local existing = Shared:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local ev = Instance.new("RemoteEvent")
	ev.Name = name
	ev.Parent = Shared
	return ev
end
local LobbyNotice = ensureRemote("LobbyNotice")

-- Resolve a sibling-script BindableFunction (created elsewhere in the lobby), with
-- a short wait in case this script runs before that script's init.
local function getBindable(name: string): BindableFunction?
	local f = ServerStorage:FindFirstChild(name)
	if not f then
		f = ServerStorage:WaitForChild(name, 5)
	end
	if f and f:IsA("BindableFunction") then
		return f
	end
	return nil
end

-- Read the player's current carried-coin balance (0 if unavailable).
local function walletCoins(player: Player): number
	local f = getBindable("GetCoinInfo")
	if f then
		local ok, r = pcall(function() return f:Invoke(player) end)
		if ok and type(r) == "table" and type(r.coins) == "number" then
			return r.coins
		end
	end
	return 0
end

-- Deposit one arriving player's extracted loot (if they came via the portal).
local function ingest(player: Player)
	local joinData = player:GetJoinData()
	local td = joinData and joinData.TeleportData
	if type(td) ~= "table" or td.extraction ~= true then
		return
	end
	local loot = td.loot
	if type(loot) ~= "table" then
		return
	end

	-- Gold → carried coins up to the cap; measure how much actually fit.
	local gold = (type(loot.gold) == "number") and math.max(0, math.floor(loot.gold)) or 0
	local credited = 0
	if gold > 0 then
		local award = getBindable("AwardCoins")
		if award then
			local before = walletCoins(player)
			pcall(function()
				award:Invoke(player, gold)
			end)
			credited = math.max(0, walletCoins(player) - before)
		end
	end
	local overflow = gold - credited

	-- Items (always) + any wallet overflow coins → the Stash vault.
	local deposit = getBindable("StashDeposit")
	if deposit then
		pcall(function()
			deposit:Invoke(player, { items = loot.items, coins = overflow })
		end)
	end

	-- Tell the player when their wallet capped out and the rest went to the stash.
	if overflow > 0 then
		LobbyNotice:FireClient(
			player,
			string.format("Coins maxed! %d extra stored in your Stash — empty your wallet into the stash to make room.", overflow),
			"warn"
		)
	end

	print(string.format("[ExtractionIngest] %s extracted: +%d coins (overflow %d to stash), items to stash.", player.Name, credited, overflow))
end

Players.PlayerAdded:Connect(ingest)

-- Players already present when this script starts (possible on a fresh lobby server).
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(ingest, player)
end

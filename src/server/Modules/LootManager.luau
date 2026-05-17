--!strict
-- LootManager.luau (ModuleScript)
-- Spawns coin and health pickups when called. Pickup detection and stat
-- changes are server-authoritative. Gold is tracked via leaderstats so it
-- appears on the Roblox leaderboard automatically.
-- Public surface: LootManager.init(), LootManager.dropLoot(position)

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local LootManager = {}

-- Return the player's Gold IntValue, creating leaderstats if needed.
-- params: player
-- returns: IntValue
local function getOrCreateGold(player: Player): IntValue
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		ls.Parent = player
	end
	local gold = ls:FindFirstChild("Gold")
	if not gold or not gold:IsA("IntValue") then
		local g = Instance.new("IntValue")
		g.Name = "Gold"
		g.Value = 0
		g.Parent = ls
		return g
	end
	return gold :: IntValue
end

-- Spawn a single pickup sphere at pos. Fires onPickup(player) exactly once
-- when a player character touches it, then destroys itself. Despawns after
-- Config.LOOT.DESPAWN_TIME seconds if never collected.
-- params: pos, color, size, onPickup
-- returns: nothing
local function spawnPickup(pos: Vector3, color: Color3, size: number, onPickup: (Player) -> ())
	local p          = Instance.new("Part")
	p.Shape          = Enum.PartType.Ball
	p.Size           = Vector3.new(size, size, size)
	p.Color          = color
	p.Material       = Enum.Material.Neon
	p.Anchored       = true
	p.CanCollide     = false
	p.CFrame         = CFrame.new(pos + Vector3.new(0, 1, 0))
	p.Parent         = workspace

	local picked = false

	p.Touched:Connect(function(hit: BasePart)
		if picked then return end
		local char = hit.Parent
		if not char or not char:IsA("Model") then return end
		local player = Players:GetPlayerFromCharacter(char :: Model)
		if not player then return end
		picked = true
		p:Destroy()
		onPickup(player)
	end)

	task.delay(Config.LOOT.DESPAWN_TIME, function()
		if p and p.Parent then
			p:Destroy()
		end
	end)
end

-- Drop coins and a chance at a health orb at the given world position.
-- Call this from SkeletonAI on humanoid.Died.
-- params: pos (Vector3)
-- returns: nothing
function LootManager.dropLoot(pos: Vector3)
	for _ = 1, Config.LOOT.COIN_COUNT do
		local offset = Vector3.new(
			(math.random() - 0.5) * 4,
			0,
			(math.random() - 0.5) * 4
		)
		spawnPickup(pos + offset, Color3.fromRGB(255, 200, 0), 1, function(player: Player)
			local gold = getOrCreateGold(player)
			gold.Value += Config.LOOT.COIN_VALUE
		end)
	end

	if math.random() < Config.LOOT.HEALTH_DROP_CHANCE then
		spawnPickup(pos, Color3.fromRGB(220, 50, 50), 1.5, function(player: Player)
			local char = player.Character
			local hum  = char and char:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				hum.Health = math.min(hum.Health + Config.LOOT.HEALTH_RESTORE, hum.MaxHealth)
			end
		end)
	end
end

-- Set up leaderstats for all current and future players.
-- params: none
-- returns: nothing
function LootManager.init()
	for _, player in ipairs(Players:GetPlayers()) do
		getOrCreateGold(player)
	end
	Players.PlayerAdded:Connect(function(player: Player)
		getOrCreateGold(player)
	end)
end

return LootManager

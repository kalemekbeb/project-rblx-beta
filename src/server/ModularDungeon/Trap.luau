--!strict
-- Trap.luau (ModuleScript)
-- Spawns a trap and runs its detection + damage loop, SERVER-SIDE. A trap arms,
-- watches for a player within its `range` (pressure traps use a small range,
-- proximity traps a larger one), telegraphs for `telegraph` seconds, deals
-- server-side damage to anyone still in range, then waits out its `cooldown`.

local Players = game:GetService("Players")

local Trap = {}

-- Armour-aware damage (matches skeletons/darkness). Required lazily so a missing
-- module never breaks generation.
local PlayerLoadout: any = nil
do
	local server = script.Parent.Parent -- ServerScriptService.Server
	local ok, mod = pcall(function()
		return require((server :: any):WaitForChild("Modules"):WaitForChild("PlayerLoadout"))
	end)
	if ok then
		PlayerLoadout = mod
	end
end

local function applyDamage(humanoid: Humanoid, amount: number)
	if PlayerLoadout and type(PlayerLoadout.applyDamage) == "function" then
		PlayerLoadout.applyDamage(humanoid, amount)
	else
		humanoid:TakeDamage(amount)
	end
end

-- Living players whose root is within `range` studs of `pos`.
local function playersWithin(pos: Vector3, range: number): { Player }
	local found: { Player } = {}
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hrp and hrp:IsA("BasePart") and hum and hum.Health > 0 then
			if (hrp.Position - pos).Magnitude <= range then
				table.insert(found, player)
			end
		end
	end
	return found
end

-- Spawn a trap at `cf` (floor level).
-- params: parent, cf (CFrame), archName (string), arch (TrapTypes entry)
-- returns: the trap Model
function Trap.spawn(parent: Instance, cf: CFrame, archName: string, arch: any): Model
	local model = Instance.new("Model")
	model.Name = "Trap_" .. archName

	local plateSize = math.max(2, arch.range)
	local plate = Instance.new("Part")
	plate.Name = "Plate"
	plate.Size = Vector3.new(plateSize, 0.3, plateSize)
	plate.CFrame = cf * CFrame.new(0, 0.15, 0)
	plate.Anchored = true
	plate.CanCollide = false
	plate.Material = Enum.Material.Metal
	plate.Color = arch.color
	plate.Parent = model
	model.PrimaryPart = plate

	local baseColor = arch.color :: Color3
	local center = cf.Position
	local armed = true

	task.spawn(function()
		while model.Parent do
			task.wait(0.15)
			if not armed then
				continue
			end
			if #playersWithin(center, arch.range) == 0 then
				continue
			end

			-- Telegraph: flash a warning so players can react.
			armed = false
			plate.Color = Color3.fromRGB(225, 60, 60)
			task.wait(arch.telegraph)
			if not model.Parent then
				break
			end

			-- Strike: damage everyone still in range (slightly forgiving radius).
			for _, player in playersWithin(center, arch.range * 1.2) do
				local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health > 0 then
					applyDamage(hum, arch.damage)
				end
			end

			plate.Color = baseColor
			task.wait(arch.cooldown)
			armed = true
		end
	end)

	model.Parent = parent
	return model
end

return Trap

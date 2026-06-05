--!strict
-- GroundLoot.luau (ModuleScript)
-- Spawns a single ground item the player can pick up, SERVER-SIDE. The drop is
-- PRE-ROLLED during generation (seed-deterministic) and awarded on pickup.

local Rewards = require(script.Parent.Rewards)

local GroundLoot = {}

-- Spawn a pickup at `cf` (floor level) holding the pre-rolled `drop`.
-- params: parent, cf (CFrame), drop ({ id, quantity })
-- returns: the loot Model
function GroundLoot.spawn(parent: Instance, cf: CFrame, drop: { id: string, quantity: number }): Model
	local model = Instance.new("Model")
	model.Name = "Loot_" .. drop.id

	-- A small glowing gem hovering just above the floor.
	local gem = Instance.new("Part")
	gem.Name = "Gem"
	gem.Size = Vector3.new(1, 1, 1)
	gem.CFrame = cf * CFrame.new(0, 1.2, 0) * CFrame.Angles(0, 0, math.rad(45))
	gem.Anchored = true
	gem.CanCollide = false
	gem.Material = Enum.Material.Neon
	gem.Color = Color3.fromRGB(235, 215, 120)
	gem.Parent = model
	model.PrimaryPart = gem
	-- Neon already glows; no PointLight (keeps the dungeon's dynamic-light count down).

	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Loot"
	prompt.ActionText = "Pick Up"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = gem

	local taken = false
	prompt.Triggered:Connect(function(player: Player)
		if taken then
			return
		end
		taken = true
		Rewards.give(player, drop.id, drop.quantity)
		model:Destroy()
	end)

	model.Parent = parent
	return model
end

return GroundLoot

--!strict
-- Shrine.luau (ModuleScript)
-- Spawns an interactable shrine and wires its activation, SERVER-SIDE. On use it
-- applies the archetype's buff via BuffManager, then respects single-use (spent)
-- or cooldown (reusable after a delay).

local BuffManager = require(script.Parent.BuffManager)

local Shrine = {}

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = true
	p.Material = material
	p.Color = color
	p.Parent = parent
	return p
end

-- Spawn a shrine at `cf` (floor level).
-- params: parent, cf (CFrame), archName (string), arch (ShrineTypes entry)
-- returns: the shrine Model
function Shrine.spawn(parent: Instance, cf: CFrame, archName: string, arch: any): Model
	local model = Instance.new("Model")
	model.Name = "Shrine_" .. archName

	-- Stone pedestal + glowing orb tinted by buff.
	part(model, "Pedestal", Vector3.new(2.2, 3, 2.2), cf * CFrame.new(0, 1.5, 0), Color3.fromRGB(95, 95, 105), Enum.Material.Slate)
	local orb = part(model, "Orb", Vector3.new(1.6, 1.6, 1.6), cf * CFrame.new(0, 3.8, 0), arch.color, Enum.Material.Neon)
	orb.Shape = Enum.PartType.Ball
	orb.CanCollide = false
	local light = Instance.new("PointLight")
	light.Color = arch.color
	light.Range = 14
	light.Brightness = 2
	light.Parent = orb
	model.PrimaryPart = orb

	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = archName .. " Shrine"
	prompt.ActionText = "Pray"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = orb

	local onCooldown = false

	-- Dim the orb to show the shrine is spent/recharging.
	local function setSpent(spent: boolean)
		orb.Material = spent and Enum.Material.Glass or Enum.Material.Neon
		light.Brightness = spent and 0.2 or 2
	end

	prompt.Triggered:Connect(function(player: Player)
		if onCooldown then
			return
		end
		BuffManager.applyBuff(player, arch)

		if arch.mode == "cooldown" then
			onCooldown = true
			setSpent(true)
			task.delay(arch.cooldown or 30, function()
				onCooldown = false
				setSpent(false)
			end)
		else
			-- single-use: spent for good
			onCooldown = true
			prompt.Enabled = false
			setSpent(true)
		end
	end)

	model.Parent = parent
	return model
end

return Shrine

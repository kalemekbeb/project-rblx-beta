--!strict
-- Chest.luau (ModuleScript)
-- Spawns an interactable chest, SERVER-SIDE. The loot is PRE-ROLLED during
-- generation (seed-deterministic) and registered with ChestService. Opening the
-- chest pops the chest menu (handled by ChestService + the client) rather than
-- dumping loot straight into the bag. Locked chests need a held "Pick Lock" first.

local TweenService = game:GetService("TweenService")

local ChestTypes = require(script.Parent.ChestTypes)
local ChestService = require(script.Parent.ChestService)

local Chest = {}

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = true
	p.Material = Enum.Material.Wood
	p.Color = color
	p.Parent = parent
	return p
end

-- Spawn a chest at `cf` (floor level) holding pre-rolled `loot`.
-- params: parent, cf (CFrame), tierName (string), tierData (ChestTypes entry), loot ({drop})
-- returns: the chest Model
function Chest.spawn(parent: Instance, cf: CFrame, tierName: string, tierData: any, loot: { { id: string, quantity: number } }): Model
	local model = Instance.new("Model")
	model.Name = "Chest_" .. tierName

	local size = tierData.size :: Vector3
	local color = tierData.color :: Color3
	-- Base sits on the floor; lid rests on top and swings open.
	local base = part(model, "Base", Vector3.new(size.X, size.Y * 0.7, size.Z), cf * CFrame.new(0, size.Y * 0.35, 0), color)
	local lidThickness = size.Y * 0.3
	local lidY = size.Y * 0.7 + lidThickness / 2
	local lid = part(model, "Lid", Vector3.new(size.X, lidThickness, size.Z), cf * CFrame.new(0, lidY, 0), color)
	-- A metal band so tiers read at a glance.
	local band = part(model, "Band", Vector3.new(size.X + 0.1, 0.3, size.Z + 0.1), cf * CFrame.new(0, size.Y * 0.5, 0), Color3.fromRGB(60, 55, 45))
	band.Material = Enum.Material.Metal
	band.CanCollide = false
	model.PrimaryPart = base

	-- Register the loot; the service owns the contents (and the lock gate) from here.
	local key = ChestService.register(model, tierName, loot, tierData.locked)

	local unlocked = not tierData.locked
	local lidOpened = false

	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = tierName .. " Chest"
	prompt.ActionText = unlocked and "Open" or "Pick Lock"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = unlocked and 0 or ChestTypes.LOCKPICK_TIME
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = base

	prompt.Triggered:Connect(function(player: Player)
		-- First interaction on a locked chest just picks the lock.
		if not unlocked then
			unlocked = true
			ChestService.unlock(key) -- lift the server-side lock gate too
			prompt.ActionText = "Open"
			prompt.HoldDuration = 0
			return
		end
		-- Swing the lid open once (cosmetic); the menu can be reopened freely.
		if not lidOpened then
			lidOpened = true
			local hinge = cf * CFrame.new(0, size.Y * 0.7, -size.Z / 2)
			local localLid = hinge:ToObjectSpace(lid.CFrame)
			local openCFrame = hinge * CFrame.Angles(-math.rad(100), 0, 0) * localLid
			TweenService:Create(lid, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = openCFrame }):Play()
		end
		ChestService.open(player, key)
	end)

	model.Parent = parent
	return model
end

return Chest

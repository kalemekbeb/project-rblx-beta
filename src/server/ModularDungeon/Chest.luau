--!strict
-- Chest.luau (ModuleScript)
-- Spawns an interactable chest and wires its open behaviour, SERVER-SIDE. The
-- loot is PRE-ROLLED during generation (so it's seed-deterministic) and passed
-- in; opening just awards it. Locked chests require a held "Pick Lock" first.

local TweenService = game:GetService("TweenService")

local ChestTypes = require(script.Parent.ChestTypes)
local Rewards = require(script.Parent.Rewards)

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

	local opened = false
	local unlocked = not tierData.locked

	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = tierName .. " Chest"
	prompt.ActionText = unlocked and "Open" or "Pick Lock"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = unlocked and 0 or ChestTypes.LOCKPICK_TIME
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = base

	prompt.Triggered:Connect(function(player: Player)
		if opened then
			return
		end
		-- First interaction on a locked chest just picks the lock.
		if not unlocked then
			unlocked = true
			prompt.ActionText = "Open"
			prompt.HoldDuration = 0
			return
		end
		opened = true
		prompt.Enabled = false

		-- Swing the lid open (hinge on the back edge).
		local hinge = cf * CFrame.new(0, size.Y * 0.7, -size.Z / 2)
		local localLid = hinge:ToObjectSpace(lid.CFrame)
		local openCFrame = hinge * CFrame.Angles(-math.rad(100), 0, 0) * localLid
		TweenService:Create(lid, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = openCFrame }):Play()

		-- Award the pre-rolled loot (server-authoritative).
		Rewards.giveAll(player, loot)
	end)

	model.Parent = parent
	return model
end

return Chest

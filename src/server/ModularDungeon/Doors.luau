--!strict
-- Doors.luau (ModuleScript)
-- Builds an interactable wooden door that fills the doorway between two rooms.
-- Walk up and press E to swing it open (and again to close). The door is hinged
-- on one side and tweened on the server, so all players see it move.
--
-- Doors are placed ONCE per shared edge by the Generator (not per room), so two
-- adjacent rooms share a single door rather than stacking two.

local TweenService = game:GetService("TweenService")

local Config = require(script.Parent.DungeonConfig)

local Doors = {}

local DOOR_THICKNESS = 0.6
local OPEN_ANGLE = math.rad(95) -- swings just past 90° so it's clearly open
local TWEEN_INFO = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local DARK_WOOD = Color3.fromRGB(58, 36, 18)
local IRON = Color3.fromRGB(70, 72, 78)

-- Build one door.
-- params:
--   parent  — folder to hold the door
--   center  — Vector3 world centre of the doorway opening AT FLOOR LEVEL (y = floor top)
--   passAxis — "X" if the passage runs east–west (door spans Z),
--              "Z" if the passage runs north–south (door spans X)
-- returns: the door Model
function Doors.build(parent: Instance, center: Vector3, passAxis: string): Model
	local width = Config.DOOR_WIDTH - 0.4 -- slightly under the gap so it swings freely
	local height = math.min(Config.DOOR_HEIGHT, Config.WALL_HEIGHT_MIN - 1)

	-- The slab's thin axis is the passage axis; it's wide along the span axis.
	local slabSize, spanDir
	if passAxis == "X" then
		slabSize = Vector3.new(DOOR_THICKNESS, height, width)
		spanDir = Vector3.new(0, 0, 1) -- spans Z
	else
		slabSize = Vector3.new(width, height, DOOR_THICKNESS)
		spanDir = Vector3.new(1, 0, 0) -- spans X
	end

	-- Hinge at one end of the opening; the slab's centre sits half a width away.
	local hingePoint = center - spanDir * (width / 2)
	local localOffset = CFrame.new(spanDir.X * (width / 2), height / 2, spanDir.Z * (width / 2))
	local closedCFrame = CFrame.new(hingePoint) * localOffset
	local openCFrame = CFrame.new(hingePoint) * CFrame.Angles(0, OPEN_ANGLE, 0) * localOffset

	local model = Instance.new("Model")
	model.Name = "Door"
	model.Parent = parent

	local slab = Instance.new("Part")
	slab.Name = "Slab"
	slab.Size = slabSize
	slab.CFrame = closedCFrame
	slab.Anchored = true
	slab.CanCollide = true
	slab.Material = Enum.Material.WoodPlanks
	slab.Color = DARK_WOOD
	slab.Parent = model
	model.PrimaryPart = slab

	-- Two iron bands, welded so they follow the slab as it swings.
	for _, frac in { -0.28, 0.28 } do
		local band = Instance.new("Part")
		band.Name = "Band"
		band.Anchored = false
		band.CanCollide = false
		band.CastShadow = false
		band.Material = Enum.Material.Metal
		band.Color = IRON
		band.Size = if passAxis == "X"
			then Vector3.new(DOOR_THICKNESS + 0.2, 0.6, width)
			else Vector3.new(width, 0.6, DOOR_THICKNESS + 0.2)
		band.CFrame = closedCFrame * CFrame.new(0, frac * height, 0)
		band.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = slab
		weld.Part1 = band
		weld.Parent = slab
	end

	-- Interaction: press E to toggle. State + tween live in this closure.
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Door"
	prompt.ActionText = "Open"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = slab

	local isOpen = false
	local busy = false
	prompt.Triggered:Connect(function()
		if busy then
			return
		end
		busy = true
		isOpen = not isOpen
		prompt.ActionText = if isOpen then "Close" else "Open"
		local tween = TweenService:Create(slab, TWEEN_INFO, { CFrame = if isOpen then openCFrame else closedCFrame })
		tween.Completed:Once(function()
			busy = false
		end)
		tween:Play()
	end)

	return model
end

return Doors

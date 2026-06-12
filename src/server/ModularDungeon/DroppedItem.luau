--!strict
-- DroppedItem.luau (ModuleScript)
-- Spawns a player-DROPPED item pickup on the dungeon floor (shift+RMB in the
-- inventory). Looks exactly like a treasure pickup — a dark pedestal with the
-- real 3D item model floating above it and an E "Take" prompt — but carries a
-- SPECIFIC item + count (not GroundLoot's deterministic treasure roll) and
-- returns that exact stack to whoever picks it up.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ItemData = require(ReplicatedStorage:WaitForChild("ItemData"))
local ItemModels = require(script.Parent.ItemModels)

local DroppedItem = {}

-- Add the stack back to a player's inventory via the InventoryManager bridge.
-- Returns how many were actually added (0 = inventory full).
local function invAddItem(player: Player, defId: string, count: number): number
	local f = ServerStorage:FindFirstChild("InventoryAddItem")
	if f and f:IsA("BindableFunction") then
		local ok, added = pcall(function()
			return f:Invoke(player, defId, count)
		end)
		if ok and type(added) == "number" then
			return added
		end
	end
	return 0
end

-- Reuse the existing LootAwarded toast so picking a dropped item back up reads
-- the same as any other pickup. No-op if the remote doesn't exist.
local function notify(player: Player, defId: string, quantity: number)
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local ev = shared and shared:FindFirstChild("LootAwarded")
	if ev and ev:IsA("RemoteEvent") then
		(ev :: RemoteEvent):FireClient(player, defId, quantity)
	end
end

-- Spawn a dropped-item pickup at `cf` (floor centre) carrying `count` of `defId`.
-- params: parent (Instance), cf (CFrame, floor level), defId (string), count (number)
-- returns: the pickup Model, or nil if the item id is unknown
function DroppedItem.spawn(parent: Instance, cf: CFrame, defId: string, count: number): Model?
	local def = ItemData.getItem(defId)
	if not def then
		return nil
	end
	count = math.max(1, math.floor(count))

	local model = Instance.new("Model")
	model.Name = "Dropped_" .. defId

	-- Flat dark pedestal (matches GroundLoot's treasure look).
	local pedestal = Instance.new("Part")
	pedestal.Name = "Pedestal"
	pedestal.Shape = Enum.PartType.Cylinder
	pedestal.Size = Vector3.new(0.6, 1.6, 1.6)
	pedestal.CFrame = cf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90))
	pedestal.Anchored = true
	pedestal.CanCollide = false
	pedestal.Material = Enum.Material.Slate
	pedestal.Color = Color3.fromRGB(28, 28, 32)
	pedestal.Parent = model
	model.PrimaryPart = pedestal

	-- Real 3D item model hovering above the pedestal (the floating "icon").
	local itemModel = ItemModels.build(def)
	itemModel:ScaleTo(0.9)
	itemModel:PivotTo(cf * CFrame.new(0, 1.7, 0))
	itemModel.Parent = model

	-- Stack-count badge when more than one was dropped.
	if count > 1 then
		local tag = Instance.new("Part")
		tag.Name = "CountTag"
		tag.Size = Vector3.new(0.2, 0.2, 0.2)
		tag.Transparency = 1
		tag.Anchored = true
		tag.CanCollide = false
		tag.CFrame = cf * CFrame.new(0, 2.7, 0)
		tag.Parent = model
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(48, 26)
		bb.AlwaysOnTop = true
		bb.Parent = tag
		local lbl = Instance.new("TextLabel")
		lbl.BackgroundTransparency = 1
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.Font = Enum.Font.GothamBold
		lbl.TextScaled = true
		lbl.Text = "x" .. count
		lbl.TextColor3 = Color3.fromRGB(235, 235, 240)
		lbl.TextStrokeTransparency = 0.4
		lbl.Parent = bb
	end

	local remaining = count
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = def.displayName
	prompt.ActionText = "Take"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = pedestal

	prompt.Triggered:Connect(function(player: Player)
		if remaining <= 0 then
			return
		end
		-- Bag may be partially full: take what fits, leave the rest on the floor.
		local added = invAddItem(player, defId, remaining)
		if added <= 0 then
			return
		end
		remaining -= added
		notify(player, defId, added)
		if remaining <= 0 then
			model:Destroy()
		end
	end)

	model.Parent = parent
	return model
end

return DroppedItem

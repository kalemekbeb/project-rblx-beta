--!strict
-- TestDummy.server.luau  ⚠️  TESTING ONLY — remove before ship
-- Spawns an anchored dummy with a live HP billboard near the player spawn.

local function spawnDummy(position: Vector3)
	local model = Instance.new("Model")
	model.Name = "Dummy"

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 4, 1)
	root.CFrame = CFrame.new(position)
	root.Anchored = true
	root.BrickColor = BrickColor.new("Bright red")
	root.Material = Enum.Material.SmoothPlastic
	root.Parent = model
	model.PrimaryPart = root

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(2, 2, 2)
	head.CFrame = CFrame.new(position + Vector3.new(0, 3, 0))
	head.Anchored = true
	head.BrickColor = BrickColor.new("Bright yellow")
	head.Material = Enum.Material.SmoothPlastic
	head.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = 100
	humanoid.Health = 100
	humanoid.Parent = model

	-- Respawn the dummy 3 seconds after it dies
	humanoid.Died:Connect(function()
		task.wait(3)
		model:Destroy()
		spawnDummy(position)
	end)

	-- Live HP billboard above the head
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.new(0, 120, 0, 40)
	billboard.StudsOffset = Vector3.new(0, 1.5, 0)
	billboard.AlwaysOnTop = true
	billboard.Parent = head

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Text = "100 HP"
	label.Parent = billboard

	humanoid.HealthChanged:Connect(function(health: number)
		label.Text = math.ceil(health) .. " HP"
	end)

	model.Parent = workspace
end

-- Hatch is at world (40, 0.7, 0) — stride=40 (TILE_SIZE 30 + CORRIDOR_LENGTH 10), col=1, row=1.
-- Dummy stands 6 studs east of the hatch edge, clear of the drop hole.
spawnDummy(Vector3.new(46, 3, 0))

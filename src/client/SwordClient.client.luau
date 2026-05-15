--!strict
-- SwordClient.client.luau
-- Fires SwordSwingEvent on left-click when the player has the Sword equipped.
-- Uses UserInputService.InputBegan instead of Tool.Activated for reliability.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
print("[SwordClient] script started")

local Shared = ReplicatedStorage:WaitForChild("Shared")

local SwordSwingEvent: RemoteEvent? = nil
task.spawn(function()
	print("[SwordClient] waiting for SwordSwingEvent...")
	local event = Shared:WaitForChild("SwordSwingEvent", 30)
	if not event then
		warn("[SwordClient] SwordSwingEvent not found — SwordHitbox may have errored")
		return
	end
	SwordSwingEvent = event :: RemoteEvent
	print("[SwordClient] SwordSwingEvent ready")
end)

local function hasSwordEquipped(): boolean
	local char = player.Character
	if not char then
		return false
	end
	for _, child in ipairs(char:GetChildren()) do
		if child:IsA("Tool") and child.Name == "Sword" then
			return true
		end
	end
	return false
end

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	if not hasSwordEquipped() then
		return
	end
	print("[SwordClient] left-click with Sword equipped — firing server event")
	if SwordSwingEvent then
		SwordSwingEvent:FireServer()
	else
		warn("[SwordClient] swing ignored — SwordSwingEvent not ready yet")
	end
end)

print("[SwordClient] setup complete")

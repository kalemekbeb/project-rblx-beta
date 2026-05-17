--!strict
-- LootManager.server.luau (Script)
-- Bootstrap: initializes the LootManager system.
-- All logic lives in Modules/LootManager.luau.

local LootManager = require(script.Parent:WaitForChild("Modules"):WaitForChild("LootManager"))
LootManager.init()

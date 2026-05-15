--!strict
-- GameManager.server.luau (bootstrap Script)
-- Thin entry point: requires the GameManager ModuleScript and calls init().
-- All run-loop logic lives in Modules/GameManager.luau.

local GameManager = require(script.Parent:WaitForChild("Modules"):WaitForChild("GameManager"))
GameManager.init()

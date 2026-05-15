--!strict
-- DarknessManager.server.luau (bootstrap Script)
-- Preload only — DarknessManager exposes start()/stop() that GameManager calls
-- via tryRequireSibling. There is no init() to invoke here.

require(script.Parent:WaitForChild("Modules"):WaitForChild("DarknessManager"))

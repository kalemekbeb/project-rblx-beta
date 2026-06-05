--!strict
-- init.server.luau  → becomes a Script named "ModularDungeon" in
-- ServerScriptService/Server. Its sibling .luau files are this Script's
-- ModuleScript children (script.DungeonConfig, script.Generator, …).
--
-- Entry point. Behaviour depends on Config.MODULAR_DUNGEON.MODE:
--   "runs"       — do nothing here; GameManager builds the dungeon each run and
--                  drives the full loop (it requires script.Generator directly).
--   "standalone" — build one dungeon now and let players free-roam it.
--   "off"        — do nothing (legacy 3×3 generator is used instead).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- Read the shared mode flag (GameManager reads the same one).
local function getMode(): string
	local sharedConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
	if sharedConfig.MODULAR_DUNGEON then
		return sharedConfig.MODULAR_DUNGEON.MODE or "off"
	end
	return "off"
end

if getMode() == "standalone" then
	local Generator = require(script.Generator)
	local WinExit = require(script.WinExit)

	local result = Generator.build()
	-- Publish the entrance spawn so GameManager's standalone free-roam can use it.
	Workspace:SetAttribute("ModularDungeonSpawn", result.spawnCFrame)
	Generator.applyLighting()
	-- GameManager isn't driving the win sequence in this mode — wire it ourselves.
	WinExit.hookStandalone()
end

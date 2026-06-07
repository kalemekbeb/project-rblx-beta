--!strict
-- BonePileManager.server.luau (Script)
-- Bootstrap: starts the bone-pile enemy system. All logic lives in
-- ServerScriptService/Server/ModularDungeon/BonePileManager.luau. It watches for
-- "BonePile"-tagged models (built by the dungeon Spawner) and drives their wake /
-- chase / leash / reform lifecycle on the server.

local ServerScriptService = game:GetService("ServerScriptService")

local modular = ServerScriptService:WaitForChild("Server"):WaitForChild("ModularDungeon")
local BonePileManager = require(modular:WaitForChild("BonePileManager"))
BonePileManager.init()

--!strict
-- PlayerLoadout.server.luau (bootstrap Script)
-- Thin entry point: requires the PlayerLoadout ModuleScript and calls init().
-- All loadout logic lives in Modules/PlayerLoadout.luau. SwordGiver / SwordHitbox /
-- SkeletonAI / DarknessManager require that ModuleScript directly to query stats.

local PlayerLoadout = require(script.Parent:WaitForChild("Modules"):WaitForChild("PlayerLoadout"))
PlayerLoadout.init()

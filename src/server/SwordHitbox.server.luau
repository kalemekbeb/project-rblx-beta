--!strict
-- SwordHitbox.server.luau (bootstrap Script)
-- Thin entry point: requires the SwordHitbox ModuleScript and calls init().
-- All hitbox logic lives in Modules/SwordHitbox.luau. Other systems
-- (e.g. GameManager in Phase 3) can require that ModuleScript directly.

local SwordHitbox = require(script.Parent:WaitForChild("Modules"):WaitForChild("SwordHitbox"))
SwordHitbox.init()

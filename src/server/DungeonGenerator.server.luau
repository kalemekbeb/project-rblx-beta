--!strict
-- DungeonGenerator.server.luau (bootstrap Script)
-- Preloads the DungeonGenerator ModuleScript so its module-level code runs at
-- server start. The module exposes pure lifecycle functions (generate, destroy,
-- setDungeonLighting, resetLighting) that GameManager calls directly via
-- tryRequireSibling — there is no init() to invoke here.

require(script.Parent:WaitForChild("Modules"):WaitForChild("DungeonGenerator"))

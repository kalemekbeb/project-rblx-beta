--!strict
-- TrapTypes.luau (ModuleScript) — DATA ONLY
-- Trap archetypes. Each:
--   trigger   — "pressure" (a player steps on the plate) | "proximity" (a player
--               comes within `range` studs)
--   damage    — HP dealt to victims when it fires (server-applied)
--   telegraph — seconds of warning (flash/arming) before damage lands
--   cooldown  — seconds before it can fire again
--   range     — proximity radius / damage radius (studs)
--   color     — placeholder tint
--
-- To add a trap or retune: edit this table only. All values are placeholders.

local TrapTypes = {}

TrapTypes.archetypes = {
	SpikeFloor = {
		trigger = "pressure",
		damage = 20,
		telegraph = 0.5,
		cooldown = 3,
		range = 4,
		color = Color3.fromRGB(120, 120, 130),
	},
	FireJet = {
		trigger = "proximity",
		damage = 15,
		telegraph = 0.8,
		cooldown = 2,
		range = 6,
		color = Color3.fromRGB(180, 90, 40),
	},
	DartWall = {
		trigger = "proximity",
		damage = 12,
		telegraph = 0.4,
		cooldown = 2.5,
		range = 10,
		color = Color3.fromRGB(90, 80, 70),
	},
	FallingBlock = {
		trigger = "pressure",
		damage = 35,
		telegraph = 0.6,
		cooldown = 6,
		range = 5,
		color = Color3.fromRGB(70, 70, 78),
	},
}

return TrapTypes

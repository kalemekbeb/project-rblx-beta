--!strict
-- ShrineTypes.luau (ModuleScript) — DATA ONLY
-- Buff shrines. Each archetype:
--   effect    — "heal" | "might" | "swift" | "regen"
--   magnitude — heal: HP restored; might: damage multiplier; swift: +WalkSpeed;
--               regen: HP per second
--   duration  — seconds the effect lasts (0 = instant, e.g. heal)
--   mode      — "single" (one use, then spent) | "cooldown" (reusable)
--   cooldown  — seconds before reuse (mode == "cooldown" only)
--   color     — placeholder orb tint
--
-- To add a shrine or retune: edit this table only. All values are placeholders.

local ShrineTypes = {}

ShrineTypes.archetypes = {
	Heal = {
		effect = "heal",
		magnitude = 40,
		duration = 0,
		mode = "single",
		color = Color3.fromRGB(90, 200, 110),
	},
	Might = {
		effect = "might",
		magnitude = 1.5, -- 1.5× outgoing damage
		duration = 20,
		mode = "single",
		color = Color3.fromRGB(210, 80, 60),
	},
	Swift = {
		effect = "swift",
		magnitude = 6, -- +6 WalkSpeed
		duration = 15,
		mode = "single",
		color = Color3.fromRGB(90, 160, 220),
	},
	Regen = {
		effect = "regen",
		magnitude = 4, -- 4 HP/sec
		duration = 10,
		mode = "cooldown",
		cooldown = 30,
		color = Color3.fromRGB(170, 120, 210),
	},
}

return ShrineTypes

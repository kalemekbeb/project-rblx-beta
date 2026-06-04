--!strict
-- StatConfig.luau (shared, ReplicatedStorage.Shared)
-- Dark-and-Darker-style stat model: 7 attributes -> derived stats via piecewise
-- curves. ALL numbers live here so logic stays magic-number-free and tunable.
--
-- Curve format: an ordered list of segments { from, base, slope } where for an
-- input in [from, nextFrom): output = base + slope * (input - from). `evalCurve`
-- is the single evaluator used by every derived stat. Values are stored in their
-- natural DISPLAY unit (percent stats as percent numbers, e.g. -80 means -80%);
-- the engine/UI know which stats are percentages via `PERCENT_STATS`.
--
-- Curves transcribed from the goal doc (Patch 6.11 game curves). Class base
-- attribute spreads: Fighter from the goal doc's explicit values; Rogue/Ranger/
-- Wizard from the wiki. All marked VERIFY — tune here, never in logic.

local StatConfig = {}

export type Segment = { from: number, base: number, slope: number }
export type Curve = { Segment }

-- ── Generic piecewise evaluator ──────────────────────────────────────────────
-- Below the table -> first segment's base. Within/above -> segment formula (the
-- last segment extrapolates by its slope). Optional hard `cap` (upper) and
-- `floor` (lower) applied after.
function StatConfig.evalCurve(curve: Curve, input: number, cap: number?, floor: number?): number
	local seg = curve[1]
	local out: number
	if input <= seg.from then
		out = seg.base
	else
		for i = 1, #curve do
			if curve[i].from <= input then seg = curve[i] else break end
		end
		out = seg.base + seg.slope * (input - seg.from)
	end
	if cap and out > cap then out = cap end
	if floor and out < floor then out = floor end
	return out
end

-- ── Attributes ───────────────────────────────────────────────────────────────
StatConfig.ATTRIBUTES = {
	"Strength", "Vigor", "Agility", "Dexterity", "Will", "Knowledge", "Resourcefulness",
} :: { string }

-- Base attribute spreads (sum to 105 each). VERIFY against the wiki — these are
-- config, so correcting them never touches logic.
-- Fighter: goal doc visible spread (STR20/AGI17/WILL18/KNOW16/RES18); the hidden
-- Vigor+Dexterity 16 is split VIG3/DEX13 so base Health lands ~110 (sanity check).
StatConfig.CLASS_BASE = {
	Fighter = { Strength = 20, Vigor = 3,  Agility = 17, Dexterity = 13, Will = 18, Knowledge = 16, Resourcefulness = 18 },
	Rogue   = { Strength = 9,  Vigor = 6,  Agility = 25, Dexterity = 20, Will = 10, Knowledge = 10, Resourcefulness = 25 },
	Ranger  = { Strength = 12, Vigor = 10, Agility = 20, Dexterity = 18, Will = 10, Knowledge = 12, Resourcefulness = 23 },
	Wizard  = { Strength = 6,  Vigor = 7,  Agility = 15, Dexterity = 17, Will = 20, Knowledge = 25, Resourcefulness = 15 },
} :: { [string]: { [string]: number } }

-- ── Hybrid rating weights (Rating = a*wA + b*wB) ──────────────────────────────
StatConfig.HYBRID = {
	BaseHealth         = { Strength = 0.25, Vigor = 0.75 },
	ActionSpeed        = { Agility = 0.25, Dexterity = 0.75 },
	RegularInteraction = { Dexterity = 0.25, Resourcefulness = 0.75 },
}

-- ── Constants ────────────────────────────────────────────────────────────────
StatConfig.FLAT_HEALTH_BONUS = 25      -- all player classes get +25 on top of Base Health
StatConfig.MOVE_SPEED_BASE    = 300     -- Move Speed total = base + curve value
StatConfig.MOVE_SPEED_CAP     = 330     -- hard cap on total move speed

-- Stats expressed as percentages (for display formatting + multiplicative apply).
StatConfig.PERCENT_STATS = {
	PhysicalPowerBonus = true, MagicPowerBonus = true, MagicalDamageReduction = true,
	PhysicalDamageReduction = true, HealthRecovery = true, ActionSpeed = true,
	SpellCastingSpeed = true, RegularInteractionSpeed = true, ItemEquipSpeed = true,
	MagicalInteractionSpeed = true, BuffDuration = true, DebuffDuration = true,
	CooldownReduction = true, MemoryRecovery = true, ManualDexterity = true,
} :: { [string]: boolean }

-- ── Curves ───────────────────────────────────────────────────────────────────
-- Each entry transcribed from the goal doc. `cap`/`floor` are hard limits.

-- Physical Power / Magical Power: linear 1:1, 0..100.
StatConfig.PowerLinear = { { from = 0, base = 0, slope = 1 } } :: Curve

-- Physical Power Bonus AND Magic Power Bonus share this curve. Floor -100%.
StatConfig.PowerBonus = {
	{ from = 0,  base = -80, slope = 10 },
	{ from = 5,  base = -30, slope = 5 },
	{ from = 7,  base = -20, slope = 3 },
	{ from = 11, base = -8,  slope = 2 },
	{ from = 15, base = 0,   slope = 1 },
	{ from = 50, base = 35,  slope = 0.5 },
	{ from = 60, base = 40,  slope = 0.25 },
} :: Curve

-- Magic Resistance (from Will). Raw value, starts -20.
StatConfig.MagicResistance = {
	{ from = 0,  base = -20, slope = 4 },
	{ from = 5,  base = 0,   slope = 3 },
	{ from = 15, base = 30,  slope = 4 },
	{ from = 33, base = 102, slope = 3 },
	{ from = 48, base = 147, slope = 2 },
	{ from = 58, base = 167, slope = 1 },
} :: Curve

-- Magical Damage Reduction (from Magic Resistance). Cap 65%.
StatConfig.MagicalDamageReduction = {
	{ from = -300, base = -595, slope = 2 },
	{ from = -15,  base = -25,  slope = 1 },
	{ from = 8,    base = -2,   slope = 0.5 },
	{ from = 18,   base = 3,    slope = 0.4 },
	{ from = 33,   base = 9,    slope = 0.3 },
	{ from = 53,   base = 15,   slope = 0.25 },
	{ from = 85,   base = 23,   slope = 0.2 },
	{ from = 280,  base = 62,   slope = 0.15 },
	{ from = 340,  base = 71,   slope = 0.1 },
	{ from = 430,  base = 80,   slope = 0.05 },
} :: Curve

-- Physical Damage Reduction (from Armor Rating). Cap 61.8%.
StatConfig.PhysicalDamageReduction = {
	{ from = -300, base = -614.8, slope = 2 },
	{ from = -12,  base = -38.8,  slope = 1.5 },
	{ from = -4,   base = -26.8,  slope = 1.2 },
	{ from = 6,    base = -14.8,  slope = 1.3 },
	{ from = 12,   base = -7,     slope = 1.4 },
	{ from = 20,   base = 4.2,    slope = 0.15 },
	{ from = 75,   base = 12.45,  slope = 0.155 },
	{ from = 95,   base = 15.55,  slope = 0.15 },
	{ from = 115,  base = 18.55,  slope = 0.145 },
	{ from = 135,  base = 21.45,  slope = 0.14 },
	{ from = 155,  base = 24.25,  slope = 0.135 },
	{ from = 175,  base = 26.95,  slope = 0.13 },
	{ from = 195,  base = 29.55,  slope = 0.125 },
	{ from = 215,  base = 32.05,  slope = 0.12 },
	{ from = 235,  base = 34.45,  slope = 0.115 },
	{ from = 255,  base = 36.75,  slope = 0.11 },
	{ from = 275,  base = 38.95,  slope = 0.105 },
	{ from = 295,  base = 41.05,  slope = 0.1 },
	{ from = 315,  base = 43.05,  slope = 0.095 },
	{ from = 335,  base = 44.95,  slope = 0.09 },
	{ from = 355,  base = 46.75,  slope = 0.085 },
	{ from = 375,  base = 48.45,  slope = 0.08 },
	{ from = 395,  base = 50.05,  slope = 0.075 },
	{ from = 415,  base = 51.55,  slope = 0.07 },
	{ from = 435,  base = 52.95,  slope = 0.065 },
	{ from = 455,  base = 54.25,  slope = 0.06 },
	{ from = 475,  base = 55.45,  slope = 0.055 },
	{ from = 495,  base = 56.55,  slope = 0.05 },
} :: Curve

-- Base Health (from hybrid rating). Raw.
StatConfig.BaseHealth = {
	{ from = 0,  base = 70,    slope = 2 },
	{ from = 15, base = 100,   slope = 1.75 },
	{ from = 21, base = 110.5, slope = 1.5 },
	{ from = 44, base = 145,   slope = 1.25 },
	{ from = 48, base = 150,   slope = 1 },
	{ from = 64, base = 166,   slope = 0.5 },
} :: Curve

-- Health Recovery (from Vigor). Percent.
StatConfig.HealthRecovery = {
	{ from = 0,  base = -55, slope = 5 },
	{ from = 5,  base = -30, slope = 3 },
	{ from = 15, base = 0,   slope = 7 },
	{ from = 25, base = 70,  slope = 5 },
	{ from = 35, base = 120, slope = 2 },
	{ from = 84, base = 218, slope = 1 },
	{ from = 85, base = 219, slope = 3 },
	{ from = 86, base = 222, slope = 2 },
} :: Curve

-- Action Speed (from hybrid rating). Percent.
StatConfig.ActionSpeed = {
	{ from = 0,  base = -38,  slope = 3 },
	{ from = 10, base = -8,   slope = 2 },
	{ from = 13, base = -2,   slope = 1 },
	{ from = 15, base = 0,    slope = 1.25 },
	{ from = 33, base = 22.5, slope = 1 },
	{ from = 45, base = 34.5, slope = 0.75 },
	{ from = 49, base = 37.5, slope = 0.5 },
} :: Curve

-- Move Speed (from Agility). Raw curve; total = MOVE_SPEED_BASE + curve, cap 330.
StatConfig.MoveSpeed = {
	{ from = 0,  base = -10, slope = 0.5 },
	{ from = 10, base = -5,  slope = 1 },
	{ from = 15, base = 0,   slope = 0.6 },
	{ from = 75, base = 36,  slope = 0.3 },
} :: Curve

-- Spell Casting Speed (from Knowledge). Percent.
StatConfig.SpellCastingSpeed = {
	{ from = 0,  base = -60, slope = 5 },
	{ from = 5,  base = -35, slope = 4 },
	{ from = 10, base = -15, slope = 3 },
	{ from = 15, base = 0,   slope = 2.1 },
	{ from = 25, base = 21,  slope = 2 },
	{ from = 40, base = 51,  slope = 1 },
} :: Curve

-- Regular Interaction Speed (from hybrid rating). Percent.
StatConfig.RegularInteractionSpeed = {
	{ from = 0,  base = -26, slope = 2 },
	{ from = 7,  base = -12, slope = 1.5 },
	{ from = 15, base = 0,   slope = 5.6 },
	{ from = 20, base = 28,  slope = 4.8 },
	{ from = 25, base = 52,  slope = 4 },
	{ from = 30, base = 72,  slope = 3.2 },
	{ from = 35, base = 88,  slope = 2.4 },
	{ from = 40, base = 100, slope = 1.6 },
	{ from = 45, base = 108, slope = 0.8 },
} :: Curve

-- Item Equip Speed (from Dexterity). Percent.
StatConfig.ItemEquipSpeed = {
	{ from = 0,  base = -95, slope = 0 },
	{ from = 1,  base = -95, slope = 4 },
	{ from = 2,  base = -91, slope = 7 },
	{ from = 15, base = 0,   slope = 5 },
	{ from = 35, base = 100, slope = 2 },
	{ from = 70, base = 170, slope = 1 },
} :: Curve

-- Magical Interaction Speed (from Will). Percent.
StatConfig.MagicalInteractionSpeed = {
	{ from = 0,  base = -75, slope = 5 },
	{ from = 15, base = 0,   slope = 7 },
	{ from = 25, base = 70,  slope = 5 },
	{ from = 35, base = 120, slope = 2 },
	{ from = 84, base = 218, slope = 1 },
	{ from = 85, base = 219, slope = 3 },
	{ from = 86, base = 222, slope = 2 },
} :: Curve

-- Buff Duration (from Will). Percent.
StatConfig.BuffDuration = {
	{ from = 0,  base = -80, slope = 10 },
	{ from = 5,  base = -30, slope = 5 },
	{ from = 7,  base = -20, slope = 3 },
	{ from = 11, base = -8,  slope = 2 },
	{ from = 15, base = 0,   slope = 1 },
	{ from = 50, base = 35,  slope = 0.5 },
} :: Curve

-- Debuff Duration (from Will). Percent; NEGATIVE is good (shorter). Floor -95%.
-- APPROXIMATE: piecewise-linear between the goal doc's anchor points. TODO: replace
-- with the full per-point table from the wiki Stats page ("Debuff Duration").
StatConfig.DebuffDuration = {
	{ from = 0,  base = 400,   slope = -71.42 },
	{ from = 5,  base = 42.9,  slope = -6.1 },
	{ from = 10, base = 12.4,  slope = -2.48 },
	{ from = 15, base = 0,     slope = -0.96 },
	{ from = 20, base = -4.8,  slope = -0.70333 },
	{ from = 50, base = -25.9, slope = -0.232 },
} :: Curve

-- Cooldown Reduction (from Resourcefulness). Percent. Cap 65%.
StatConfig.CooldownReduction = {
	{ from = 0,  base = -30, slope = 2 },
	{ from = 20, base = 10,  slope = 1 },
	{ from = 50, base = 40,  slope = 0.5 },
} :: Curve

-- Memory Recovery (from Knowledge). Percent.
StatConfig.MemoryRecovery = {
	{ from = 0,  base = 43,  slope = 1.5 },
	{ from = 28, base = 85,  slope = 5 },
	{ from = 35, base = 120, slope = 2 },
	{ from = 84, base = 218, slope = 1 },
	{ from = 85, base = 219, slope = 3 },
	{ from = 86, base = 222, slope = 2 },
} :: Curve

-- Manual Dexterity (from Dexterity) — Bard only. Percent. Effect cap 50%.
StatConfig.ManualDexterity = {
	{ from = 0,  base = -15, slope = 1 },
	{ from = 15, base = 0,   slope = 3 },
	{ from = 23, base = 24,  slope = 2 },
	{ from = 31, base = 40,  slope = 1 },
	{ from = 37, base = 46,  slope = 0.5 },
	{ from = 45, base = 50,  slope = 0.1 },
	{ from = 95, base = 55,  slope = 0 },
} :: Curve

-- Persuasiveness (from Resourcefulness) — Bard only. Raw, base 15.
StatConfig.Persuasiveness = {
	{ from = 0,  base = 0,  slope = 1 },
	{ from = 35, base = 35, slope = 0.5 },
	{ from = 71, base = 53, slope = 0.25 },
	{ from = 99, base = 60, slope = 0 },
} :: Curve

-- Hard caps / floors per derived stat (nil = none).
StatConfig.CAPS = {
	PhysicalPower = 100, MagicalPower = 100,
	MagicalDamageReduction = 65, PhysicalDamageReduction = 61.8,
	CooldownReduction = 65, ManualDexterity = 50,
} :: { [string]: number }
StatConfig.FLOORS = {
	PhysicalPowerBonus = -100, MagicPowerBonus = -100, DebuffDuration = -95,
} :: { [string]: number }

return StatConfig

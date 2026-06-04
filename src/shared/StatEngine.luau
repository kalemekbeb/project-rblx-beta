--!strict
-- StatEngine.luau (shared, ReplicatedStorage.Shared)
-- Pure functions that turn attribute sources into the full derived stat block,
-- following the goal doc's application order. No Roblox instances, no state — the
-- server calls this whenever gear/perks/buffs change and replicates the result;
-- the client panel only renders it (never recomputes for authority).
--
-- Application order:
--   1. Sum flat attribute sources (class base + armour + enchants + perks)  [caller]
--   2. Apply Attribute Bonus multipliers (Final = Attr * (1 + bonus))        [finalAttributes]
--   3. Compute hybrid Ratings (Base Health, Action Speed, Reg. Interaction)  [compute]
--   4. Run every derived stat through evalCurve + hard caps                  [compute]
--   5. Armor Rating (item-bonus rule) -> Physical Damage Reduction           [compute]
--   6. +25 flat Health for player classes                                    [compute]
--   7. Replicate to the owning client (caller)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SC = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("StatConfig"))

local StatEngine = {}

export type Attributes = { [string]: number }

-- Options feeding non-attribute inputs to the derived stats.
export type ComputeOpts = {
	itemArmorRating       : number?,  -- AR contributed by equipped armour items
	itemArmorRatingBonus  : number?,  -- multiplies ONLY the item AR portion (fraction)
	otherAR               : number?,  -- enchant/perk AR (not multiplied by item bonus)
	memoryCapBonus        : number?,  -- fraction
	addMemoryCap          : number?,  -- flat
}

-- Step 1 already done by caller (sum flat). Step 2: apply Attribute Bonus.
function StatEngine.finalAttributes(flat: Attributes, attributeBonus: Attributes?): Attributes
	local out: Attributes = {}
	for _, a in ipairs(SC.ATTRIBUTES) do
		local v = flat[a] or 0
		local b = (attributeBonus and attributeBonus[a]) or 0
		out[a] = v * (1 + b)
	end
	return out
end

local eval = SC.evalCurve

-- Steps 3-6: derived stat block from final attributes.
function StatEngine.compute(attrs: Attributes, opts: ComputeOpts?): { [string]: number }
	local o = opts or {}
	local STR  = attrs.Strength or 0
	local VIG  = attrs.Vigor or 0
	local AGI  = attrs.Agility or 0
	local DEX  = attrs.Dexterity or 0
	local WILL = attrs.Will or 0
	local KNOW = attrs.Knowledge or 0
	local RES  = attrs.Resourcefulness or 0

	local b: { [string]: number } = {}

	-- Attributes (raw; round only for display)
	b.Strength, b.Vigor, b.Agility, b.Dexterity = STR, VIG, AGI, DEX
	b.Will, b.Knowledge, b.Resourcefulness = WILL, KNOW, RES

	-- Damage
	b.PhysicalPower      = eval(SC.PowerLinear, STR, SC.CAPS.PhysicalPower)
	b.MagicalPower       = eval(SC.PowerLinear, WILL, SC.CAPS.MagicalPower)
	b.PhysicalPowerBonus = eval(SC.PowerBonus, b.PhysicalPower, nil, SC.FLOORS.PhysicalPowerBonus)
	b.MagicPowerBonus    = eval(SC.PowerBonus, b.MagicalPower, nil, SC.FLOORS.MagicPowerBonus)

	-- Defense
	b.MagicResistance        = eval(SC.MagicResistance, WILL)
	b.MagicalDamageReduction = eval(SC.MagicalDamageReduction, b.MagicResistance, SC.CAPS.MagicalDamageReduction)
	-- Armor Rating: item AR scaled by Item AR Bonus, plus non-item AR.
	b.ArmorRating = (o.itemArmorRating or 0) * (1 + (o.itemArmorRatingBonus or 0)) + (o.otherAR or 0)
	b.PhysicalDamageReduction = eval(SC.PhysicalDamageReduction, b.ArmorRating, SC.CAPS.PhysicalDamageReduction)

	-- Health (hybrid + flat bonus)
	b.BaseHealthRating = STR * SC.HYBRID.BaseHealth.Strength + VIG * SC.HYBRID.BaseHealth.Vigor
	b.MaxHealth        = eval(SC.BaseHealth, b.BaseHealthRating) + SC.FLAT_HEALTH_BONUS
	b.HealthRecovery   = eval(SC.HealthRecovery, VIG)

	-- Speed
	b.ActionSpeedRating = AGI * SC.HYBRID.ActionSpeed.Agility + DEX * SC.HYBRID.ActionSpeed.Dexterity
	b.ActionSpeed       = eval(SC.ActionSpeed, b.ActionSpeedRating)
	b.MoveSpeed         = math.min(SC.MOVE_SPEED_BASE + eval(SC.MoveSpeed, AGI), SC.MOVE_SPEED_CAP)
	b.SpellCastingSpeed = eval(SC.SpellCastingSpeed, KNOW)
	b.RegularInteractionRating = DEX * SC.HYBRID.RegularInteraction.Dexterity + RES * SC.HYBRID.RegularInteraction.Resourcefulness
	b.RegularInteractionSpeed  = eval(SC.RegularInteractionSpeed, b.RegularInteractionRating)
	b.ItemEquipSpeed           = eval(SC.ItemEquipSpeed, DEX)
	b.MagicalInteractionSpeed  = eval(SC.MagicalInteractionSpeed, WILL)

	-- Duration & cooldown
	b.BuffDuration      = eval(SC.BuffDuration, WILL)
	b.DebuffDuration    = eval(SC.DebuffDuration, WILL, nil, SC.FLOORS.DebuffDuration)
	b.CooldownReduction = eval(SC.CooldownReduction, RES, SC.CAPS.CooldownReduction)

	-- Spell economy
	local rawCap = math.max(0, math.floor(KNOW) - 6)
	b.MemoryCapacity = math.ceil(rawCap * (1 + (o.memoryCapBonus or 0))) + (o.addMemoryCap or 0)
	b.MemoryRecovery = eval(SC.MemoryRecovery, KNOW)

	-- Bard-only attributes (always computed; effect gated by class elsewhere)
	b.ManualDexterity = eval(SC.ManualDexterity, DEX, SC.CAPS.ManualDexterity)
	b.Persuasiveness  = eval(SC.Persuasiveness, RES)

	return b
end

-- Convenience: full block straight from a class' base attributes (no gear).
function StatEngine.computeForClass(className: string, opts: ComputeOpts?): { [string]: number }
	local base = SC.CLASS_BASE[className]
	assert(base, "Unknown class: " .. tostring(className))
	-- shallow copy so callers can't mutate config
	local flat: Attributes = {}
	for _, a in ipairs(SC.ATTRIBUTES) do flat[a] = base[a] end
	return StatEngine.compute(StatEngine.finalAttributes(flat), opts)
end

return StatEngine

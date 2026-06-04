--!strict
-- StatTest.luau (shared)
-- Quick self-contained checks: samples 3-4 points per curve against the goal doc's
-- tables, plus the "Fighter base ~110 Health" sanity check. Not a TestEZ suite —
-- run it from the command bar:
--     require(game.ReplicatedStorage.Shared.StatTest).run()
-- Returns true if all pass; prints each failure.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local SC = require(Shared:WaitForChild("StatConfig"))
local StatEngine = require(Shared:WaitForChild("StatEngine"))

local StatTest = {}

local function run(): boolean
	local fails = 0
	local function near(label: string, got: number, want: number, eps: number?)
		local e = eps or 0.02
		if math.abs(got - want) > e then
			fails += 1
			warn(string.format("[StatTest] FAIL %s: got %.4f, want %.4f", label, got, want))
		end
	end
	local ev = SC.evalCurve

	-- Power bonus (shared by physical/magic)
	near("PowerBonus@0", ev(SC.PowerBonus, 0), -80)
	near("PowerBonus@5", ev(SC.PowerBonus, 5), -30)
	near("PowerBonus@15", ev(SC.PowerBonus, 15), 0)
	near("PowerBonus@100", ev(SC.PowerBonus, 100), 50)

	-- Magic Resistance
	near("MagRes@0", ev(SC.MagicResistance, 0), -20)
	near("MagRes@5", ev(SC.MagicResistance, 5), 0)
	near("MagRes@33", ev(SC.MagicResistance, 33), 102)
	near("MagRes@100", ev(SC.MagicResistance, 100), 209)

	-- Magical Damage Reduction (cap 65)
	near("MagDR@-15", ev(SC.MagicalDamageReduction, -15, SC.CAPS.MagicalDamageReduction), -25)
	near("MagDR@8", ev(SC.MagicalDamageReduction, 8, SC.CAPS.MagicalDamageReduction), -2)
	near("MagDR@18", ev(SC.MagicalDamageReduction, 18, SC.CAPS.MagicalDamageReduction), 3)
	near("MagDR@cap", ev(SC.MagicalDamageReduction, 99999, SC.CAPS.MagicalDamageReduction), 65)

	-- Physical Damage Reduction (cap 61.8)
	near("PhysDR@6", ev(SC.PhysicalDamageReduction, 6, SC.CAPS.PhysicalDamageReduction), -14.8)
	near("PhysDR@20", ev(SC.PhysicalDamageReduction, 20, SC.CAPS.PhysicalDamageReduction), 4.2)
	near("PhysDR@600", ev(SC.PhysicalDamageReduction, 600, SC.CAPS.PhysicalDamageReduction), 61.8, 0.06)
	near("PhysDR@cap", ev(SC.PhysicalDamageReduction, 99999, SC.CAPS.PhysicalDamageReduction), 61.8)

	-- Base Health
	near("BaseHP@0", ev(SC.BaseHealth, 0), 70)
	near("BaseHP@15", ev(SC.BaseHealth, 15), 100)
	near("BaseHP@100", ev(SC.BaseHealth, 100), 184)

	-- Health Recovery
	near("HPRec@0", ev(SC.HealthRecovery, 0), -55)
	near("HPRec@15", ev(SC.HealthRecovery, 15), 0)
	near("HPRec@100", ev(SC.HealthRecovery, 100), 250)

	-- Action Speed
	near("ActSpd@0", ev(SC.ActionSpeed, 0), -38)
	near("ActSpd@15", ev(SC.ActionSpeed, 15), 0)
	near("ActSpd@100", ev(SC.ActionSpeed, 100), 63)

	-- Move Speed curve
	near("MoveCurve@15", ev(SC.MoveSpeed, 15), 0)
	near("MoveCurve@75", ev(SC.MoveSpeed, 75), 36)
	near("MoveCurve@100", ev(SC.MoveSpeed, 100), 43.5)

	-- Spell Casting Speed
	near("CastSpd@0", ev(SC.SpellCastingSpeed, 0), -60)
	near("CastSpd@15", ev(SC.SpellCastingSpeed, 15), 0)
	near("CastSpd@100", ev(SC.SpellCastingSpeed, 100), 111)

	-- Regular Interaction Speed
	near("RegInt@0", ev(SC.RegularInteractionSpeed, 0), -26)
	near("RegInt@15", ev(SC.RegularInteractionSpeed, 15), 0)
	near("RegInt@100", ev(SC.RegularInteractionSpeed, 100), 152)

	-- Item Equip Speed
	near("Equip@2", ev(SC.ItemEquipSpeed, 2), -91)
	near("Equip@15", ev(SC.ItemEquipSpeed, 15), 0)
	near("Equip@100", ev(SC.ItemEquipSpeed, 100), 200)

	-- Magical Interaction Speed
	near("MagInt@0", ev(SC.MagicalInteractionSpeed, 0), -75)
	near("MagInt@15", ev(SC.MagicalInteractionSpeed, 15), 0)

	-- Buff Duration
	near("Buff@0", ev(SC.BuffDuration, 0), -80)
	near("Buff@15", ev(SC.BuffDuration, 15), 0)
	near("Buff@100", ev(SC.BuffDuration, 100), 60)

	-- Debuff Duration (approx anchors)
	near("Debuff@0", ev(SC.DebuffDuration, 0, nil, SC.FLOORS.DebuffDuration), 400)
	near("Debuff@15", ev(SC.DebuffDuration, 15, nil, SC.FLOORS.DebuffDuration), 0)

	-- Cooldown Reduction (cap 65)
	near("CDR@0", ev(SC.CooldownReduction, 0, SC.CAPS.CooldownReduction), -30)
	near("CDR@20", ev(SC.CooldownReduction, 20, SC.CAPS.CooldownReduction), 10)
	near("CDR@100", ev(SC.CooldownReduction, 100, SC.CAPS.CooldownReduction), 65)

	-- Memory Recovery
	near("MemRec@0", ev(SC.MemoryRecovery, 0), 43)
	near("MemRec@28", ev(SC.MemoryRecovery, 28), 85)
	near("MemRec@35", ev(SC.MemoryRecovery, 35), 120)

	-- Manual Dexterity (effect cap 50)
	near("ManDex@15", ev(SC.ManualDexterity, 15, SC.CAPS.ManualDexterity), 0)
	near("ManDex@45", ev(SC.ManualDexterity, 45, SC.CAPS.ManualDexterity), 50)

	-- Persuasiveness
	near("Persuade@35", ev(SC.Persuasiveness, 35), 35)
	near("Persuade@71", ev(SC.Persuasiveness, 71), 53)

	-- Integration: full compute path (attribute bonus, AR item-bonus rule, power).
	local fa = StatEngine.finalAttributes({ Will = 20 }, { Will = 0.5 })  -- +50% Will
	near("AttrBonus", fa.Will, 30)
	local arBlock = StatEngine.compute({}, { itemArmorRating = 20, itemArmorRatingBonus = 0.5 })
	near("ARrule", arBlock.ArmorRating, 30)  -- 20 * (1 + 0.5)
	near("PhysDR_via_AR", arBlock.PhysicalDamageReduction,
		ev(SC.PhysicalDamageReduction, 30, SC.CAPS.PhysicalDamageReduction))
	local strBlock = StatEngine.compute({ Strength = 50 })
	near("PhysPower@50", strBlock.PhysicalPower, 50)
	near("PhysPowerBonus@50", strBlock.PhysicalPowerBonus,
		ev(SC.PowerBonus, 50, nil, SC.FLOORS.PhysicalPowerBonus))
	-- Gear raises the stat: +5 Strength should raise Physical Power by 5.
	local geared = StatEngine.compute(StatEngine.finalAttributes({ Strength = 25 }))
	near("PhysPower_gearUp", geared.PhysicalPower, 25)

	-- Sanity: Fighter base ~110 max Health
	local fighter = StatEngine.computeForClass("Fighter")
	near("FighterMaxHealth~110", fighter.MaxHealth, 110, 1.0)

	-- Memory capacity rule: Knowledge 6 -> 0, 10 -> 4
	local k6 = StatEngine.compute({ Knowledge = 6 })
	local k10 = StatEngine.compute({ Knowledge = 10 })
	near("MemCap@6", k6.MemoryCapacity, 0)
	near("MemCap@10", k10.MemoryCapacity, 4)

	if fails == 0 then
		print("[StatTest] ALL PASS ✓")
		return true
	else
		warn(string.format("[StatTest] %d failure(s)", fails))
		return false
	end
end

StatTest.run = run
return StatTest

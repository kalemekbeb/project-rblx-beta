/goal (Part 2) Implement the Dark-and-Darker-style stat system + inventory stat panel

> Extends the class-system goal (Part 1). Reuses the same rules: config-driven
> (no magic numbers in logic), server-authoritative (server computes all stats),
> and one shared StatModifier system that class + armour + weapon-in-hand + perks +
> buffs/debuffs all feed into. This part defines WHAT those stats are and how they
> derive, plus the inventory UI that displays them. Values below are the actual
> game curves (Patch 6.11) — keep them in config so they're tunable.

## Before writing anything
- Confirm the StatModifier system from Part 1 exists. This part plugs the attribute
  -> derived-stat pipeline into it. If it doesn't exist yet, build it first.
- Fetch each class's exact base attribute spread from the class pages on
  darkanddarker.wiki.spellsandguns.com (Fighter/Ranger/Rogue/Wizard). Every class's
  7 attributes sum to 105. Known reference from the in-game card: Fighter =
  STR 20, AGI 17, WILL 18, KNOW 16, RES 18 (the remaining 16 is split across the
  two hidden attributes Vigor + Dexterity — confirm exact split from the wiki).

## Core model
There are 7 ATTRIBUTES. Each attribute governs one or more DERIVED stats. Some
derived stats are HYBRID (computed from a weighted blend of two attributes via an
intermediate "Rating"). All derived stats use PIECEWISE curves, not flat scaling.

Implement ONE generic evaluator and drive every curve from config:

    -- A curve is an ordered list of segments. Each segment:
    --   { from = <input at segment start>, base = <output value at `from`>, slope = <output change per +1 input> }
    -- Evaluate: find the segment where input is in [from, nextFrom), then
    --   output = base + slope * (input - from)
    -- Clamp input to the last segment for values above the table; apply any hard cap after.
    local function evalCurve(curve, input, cap)
        -- ... single implementation, used by ALL derived stats ...
    end

Store every curve as such a list in config. The "X to Y = Z each, up to W" notation
below maps directly: from=X, slope=Z, and base = the running value at X.

## The 7 attributes and what each governs
- Strength    -> Physical Power (1:1, 0..100); contributes 0.25 weight to Base Health
- Vigor       -> contributes 0.75 weight to Base Health; Health Recovery (resting only)
- Agility     -> Move Speed; contributes 0.25 weight to Action Speed
- Dexterity   -> contributes 0.75 weight to Action Speed; Item Equip Speed;
                 Manual Dexterity (Bard only); contributes 0.25 weight to Regular Interaction Speed
- Will        -> Magical Power (1:1, 0..100); Magic Resistance; Buff Duration;
                 Debuff Duration; Magical Interaction Speed
- Knowledge   -> Spell Casting Speed; Memory Capacity; Memory Recovery
- Resourcefulness -> Cooldown Reduction; Persuasiveness (Bard only);
                 contributes 0.75 weight to Regular Interaction Speed

Attribute Bonus (multiplicative, applied LAST after all flat attribute sources):
    Final Attribute = Attribute * (1 + Attribute Bonus)
    (e.g. Wizard's Sage perk, Warlock's Curse of Weakness use this.) Attributes can be
    fractional internally; round only for display.

## Power curves (Strength->Physical, Will->Magical share the same shape)
Physical Power (from Strength) / Magical Power (from Will): linear 1:1, 0 at 0, up to 100.

Physical Power Bonus (from Physical Power) AND Magic Power Bonus (from Magical Power)
use the identical curve. Starts at -80% at 0. Hard floor -100%.
    0   -> -80%
    0..5   = +10% each   up to -30%
    5..7   = +5%  each   up to -20%
    7..11  = +3%  each   up to -8%
    11..15 = +2%  each   up to 0%
    15..50 = +1%  each   up to 35%
    50..60 = +0.5% each  up to 40%
    60..100= +0.25% each up to 50%
(Magic Power Bonus also scales magical HEALING, not just damage.)

## Defense
Magic Resistance (from Will). Starts at -20 at 0.
    0..5   = +4 each up to 0
    5..15  = +3 each up to 30
    15..33 = +4 each up to 102
    33..48 = +3 each up to 147
    48..58 = +2 each up to 167
    58..100= +1 each up to 209

Magical Damage Reduction (from Magic Resistance). Cap 65%.
    -300 -> -595%
    -300..-15 = +2%   each up to -25%
    -15..8    = +1%   each up to -2%
    8..18     = +0.5% each up to 3%
    18..33    = +0.4% each up to 9%
    33..53    = +0.3% each up to 15%
    53..85    = +0.25% each up to 23%
    85..280   = +0.2% each up to 62%
    280..340  = +0.15% each up to 71%
    340..430  = +0.1% each up to 80%
    430..500  = +0.05% each up to 83.5%

Armor Rating (AR) — from equipped armour + sources like Fighter Barricade.
    Final AR = (AR from armour items) * (1 + Item Armor Rating Bonus) + other AR
    (Fighter Defense Mastery / Rogue Weakpoint Attack are *Item* AR Bonus -> only
     multiply the item AR portion, not enchant/perk AR.)

Physical Damage Reduction (from Armor Rating). No governing attribute. Cap ~61.8%.
    -300 -> -614.8%
    -300..-12 = +2%    each up to -38.8%
    -12..-4   = +1.5%  each up to -26.8%
    -4..6     = +1.2%  each up to -14.8%
    6..12     = +1.3%  each up to -7%
    12..20    = +1.4%  each up to 4.2%
    20..75    = +0.15% each up to 12.45%
    75..95    = +0.155% each up to 15.55%
    95..115   = +0.15% each up to 18.55%
    115..135  = +0.145% each up to 21.45%
    135..155  = +0.14% each up to 24.25%
    155..175  = +0.135% each up to 26.95%
    175..195  = +0.13% each up to 29.55%
    195..215  = +0.125% each up to 32.05%
    215..235  = +0.12% each up to 34.45%
    235..255  = +0.115% each up to 36.75%
    255..275  = +0.11% each up to 38.95%
    275..295  = +0.105% each up to 41.05%
    295..315  = +0.1% each up to 43.05%
    315..335  = +0.095% each up to 44.95%
    335..355  = +0.09% each up to 46.75%
    355..375  = +0.085% each up to 48.45%
    375..395  = +0.08% each up to 50.05%
    395..415  = +0.075% each up to 51.55%
    415..435  = +0.07% each up to 52.95%
    435..455  = +0.065% each up to 54.25%
    455..475  = +0.06% each up to 55.45%
    475..495  = +0.055% each up to 56.55%
    495..600  = +0.05% each up to 61.8%

## Health
Base Health is a HYBRID stat. NOTE: all player classes get +25 health on top.
    Base Health Rating = Strength * 0.25 + Vigor * 0.75
    Rating -> Base Health curve:
    0 -> 70
    0..15  = +2    each up to 100
    15..21 = +1.75 each up to 110.5
    21..44 = +1.5  each up to 145
    44..48 = +1.25 each up to 150
    48..64 = +1    each up to 166
    64..100= +0.5  each up to 184
(Fighter card shows 110 -> matches ~STR20/Vigor split + the flat +25 region; verify.)

Health Recovery (from Vigor) — affects resting regen only, NOT bandages.
    Health Recovered per tick = Base Recovery * (1 + Health Recovery Bonus)
    0 -> -55%
    0..5   = +5% each up to -30%
    5..15  = +3% each up to 0%
    15..25 = +7% each up to 70%
    25..35 = +5% each up to 120%
    35..84 = +2% each up to 218%
    84..85 = +1% each up to 219%
    85..86 = +3% each up to 222%
    86..100= +2% each up to 250%

## Speed (Action / Move / Interaction / Cast)
Action Speed (HYBRID). Governs weapon stow/swap/reload/attack + consumable use.
    Action Speed Rating = Agility * 0.25 + Dexterity * 0.75
    New animation length = Base length / (1 + Action Speed)
    Rating -> Action Speed:
    0 -> -38%
    0..10  = +3%    each up to -8%
    10..13 = +2%    each up to -2%
    13..15 = +1%    each up to 0%
    15..33 = +1.25% each up to 22.5%
    33..45 = +1%    each up to 34.5%
    45..49 = +0.75% each up to 37.5%
    49..100= +0.5%  each up to 63%

Move Speed (from Agility). Total = 300 + curve value. Every 3 points = 1% speed.
Hard cap 330 total.
    0 -> -10
    0..10  = +0.5 each up to -5
    10..15 = +1   each up to 0
    15..75 = +0.6 each up to 36
    75..100= +0.3 each up to 43.5

Spell Casting Speed (from Knowledge).
    Cast time = Base cast time / (1 + Spell Casting Speed)
    0 -> -60%
    0..5   = +5%   each up to -35%
    5..10  = +4%   each up to -15%
    10..15 = +3%   each up to 0%
    15..25 = +2.1% each up to 21%
    25..40 = +2%   each up to 51%
    40..100= +1%   each up to 111%

Regular Interaction Speed (HYBRID). Object/mechanism interaction in dungeon.
    Rating = Dexterity * 0.25 + Resourcefulness * 0.75
    New interaction length = Base / (1 + Interaction Speed)
    (Bandages / Surgical Kits scale at 50%: Base / (1 + Speed * 0.5))
    0 -> -26%
    0..7   = +2%   each up to -12%
    7..15  = +1.5% each up to 0%
    15..20 = +5.6% each up to 28%
    20..25 = +4.8% each up to 52%
    25..30 = +4%   each up to 72%
    30..35 = +3.2% each up to 88%
    35..40 = +2.4% each up to 100%
    40..45 = +1.6% each up to 108%
    45..100= +0.8% each up to 152%

Item Equip Speed (from Dexterity) — armour, ranged weapons, throwables/explosives.
(Melee weapons, jewelry, shields, drinks equip instantly.)
    0 -> -95%
    0..1   = +0% each up to -95%
    1..2   = +4% each up to -91%
    2..15  = +7% each up to 0%
    15..35 = +5% each up to 100%
    35..70 = +2% each up to 170%
    70..100= +1% each up to 200%

Magical Interaction Speed (from Will) — shrines, portals.
    0 -> -75%
    0..15  = +5% each up to 0%
    15..25 = +7% each up to 70%
    25..35 = +5% each up to 120%
    35..84 = +2% each up to 218%
    84..85 = +1% each up to 219%
    85..86 = +3% each up to 222%
    86..100= +2% each up to 250%

## Duration & cooldown
Buff Duration (from Will) — duration of beneficial effects ON you (not ones you apply to others).
    0 -> -80%
    0..5   = +10%  each up to -30%
    5..7   = +5%   each up to -20%
    7..11  = +3%   each up to -8%
    11..15 = +2%   each up to 0%
    15..50 = +1%   each up to 35%
    50..100= +0.5% each up to 60%

Debuff Duration (from Will) — duration of negative effects ON you; NEGATIVE = good
(shorter). Lower cap -95% (min 1/20th base duration). Starts at +400% at 0 Will and
falls steeply. This is a very granular curve; pull the full per-point table from the
wiki Stats page (section "Debuff Duration") and store as-is. Key anchors:
    0 -> +400%   |  5 -> +42.9%  |  10 -> +12.4%  |  15 -> 0%  |  20 -> -4.8%
    50 -> -25.9% |  100 -> -37.5%

Cooldown Reduction (from Resourcefulness). Cap 65% (curve caps 65%, final also 65%).
    Reduced cooldown = Base * (1 - Cooldown Reduction)
    (Perk cooldowns are debuffs -> also affected by Debuff Duration.)
    0 -> -30%
    0..20  = +2%   each up to 10%
    20..50 = +1%   each up to 40%
    50..100= +0.5% each up to 65%

## Spell economy (Knowledge)
Memory Capacity (from Knowledge) — caps total spell/song cost you can equip.
    Raw cap: 0 from 0..6 Knowledge, then +1 per point (6 -> 0, 7 -> 1, ...).
    Total Memory Capacity = ceil(rawCap * (1 + Memory Cap Bonus%)) + Add Memory Cap
    (Memory Cap Bonus% and Add Memory Cap are separate enchant sources.)

Memory Recovery (from Knowledge) — SP restored per tick (also applies to Bard songs).
    SP per tick = Base Recharge * (1 + Memory Recovery Bonus)
    0 -> +43%
    0..28  = +1.5% each up to 85%
    28..35 = +5%   each up to 120%
    35..84 = +2%   each up to 218%
    84..85 = +1%   each up to 219%
    85..86 = +3%   each up to 222%
    86..100= +2%   each up to 250%

## Class-specific (implement the attribute->curve, gate the EFFECT by class)
Manual Dexterity (from Dexterity) — Bard instrument speed. Cap 50%.
    0 -> -15%; 0..15=+1%; 15..23=+3%; 23..31=+2%; 31..37=+1%; 37..45=+0.5%;
    45..95=+0.1% (up to 55%, but effect capped 50%); 95..100=+0%
Persuasiveness (from Resourcefulness) — Bard song buff/debuff duration. Base is 15.
    0 -> 0; 0..35=+1; 35..71=+0.5; 71..99=+0.25; 99..100=+0
    Each point over 15 = +6.66% base song duration.

## Other stats (names + behaviour; pull exact curves from wiki if not flat)
- Impact Power     -> stagger/knockback contribution. Pull curve from wiki.
- Item Swap Speed  -> weapon-slot swap speed.
- Wearing Time Speed
- Luck / Luck Scalar -> loot rarity rolls (see wiki Luck page).
- Max Spell Count  -> hard ceiling on equipped spells.
- Oxygen           -> underwater timer.
- Utility Effectiveness Bonus -> currently UNIMPLEMENTED in-game; show as 0 on the
  card for fidelity but don't wire effects.

## Stat application order (server, every time gear/perk/buff changes)
1. Sum flat attribute sources: class base + armour primaries + enchants + unconditional perks.
2. Apply Attribute Bonus multipliers (Final Attribute = Attribute * (1 + bonus)).
3. Compute hybrid Ratings (Base Health, Action Speed, Regular Interaction Speed).
4. Run every derived stat through evalCurve, apply hard caps.
5. Compute Armor Rating (item-bonus rules) -> Physical Damage Reduction.
6. Add +25 flat Health to the Base Health result for player classes.
7. Replicate the resulting stat block to the owning client for the panel (read-only).
Conditional perks / buffs / debuffs are applied on top at runtime and are NOT shown
in the lobby card (only the unconditional, always-on stats are).

## INVENTORY STAT PANEL (mirror the in-game card + Details screen)
Build this as a side panel of the inventory, matching the reference screenshot.

SUMMARY CARD (always visible):
- Header: the class name centered, flanked by small decorative marks (e.g. "• Fighter •").
- Character viewport above the stats (ViewportFrame of the equipped character).
- Two skill-slot icons flanking the viewport (left + right) for the 2 equipped abilities.
- Primary attribute rows (right-aligned values, tinted): Strength, Agility, Will,
  Strength, Vigor, Agility, Dexterity, Will, Knowledge, Resourcefulness
- Divider, then derived summary rows: Health (current / max, e.g. 110 / 110),
  Memory Capacity (current / max, e.g. 0 / 10), Utility Effectiveness (e.g. 0).
- "Open Details" button bottom-right.

DETAILS VIEW (opens on button, scrollable; full breakdown grouped):
- Attributes: all 7 (Strength, Vigor, Agility, Dexterity, Will, Knowledge, Resourcefulness).
- Damage: Physical Power, Physical Power Bonus, Magical Power, Magic Power Bonus.
- Defense: Armor Rating, Physical Damage Reduction, Magic Resistance, Magical Damage Reduction.
- Speed: Move Speed, Action Speed, Spell Casting Speed, Regular Interaction Speed,
  Item Equip Speed, Magical/Item Swap speeds.
- Duration: Buff Duration, Debuff Duration, Cooldown Reduction.
- Spell: Memory Capacity, Memory Recovery, Max Spell Count.
- Utility: Health Recovery, Luck, Oxygen (+ Bard's Manual Dexterity / Persuasiveness when relevant).
- Show each as "Label .... value" with percentages where the stat is a percent.

PANEL BEHAVIOUR:
- Reads ONLY the server-replicated stat block (never recomputes on client).
- Live-updates whenever the player swaps class, armour, weapon-in-hand, or perks.
- A held weapon/utility's stats apply only while held (reflect that in the card while
  the inventory preview shows the equipped loadout).
- Colour values relative to a baseline (green = above class base, red = below) like the game.

## Acceptance criteria
- Equipping/removing gear and toggling perks updates every derived stat correctly on
  the server, and the panel reflects it within one frame.
- Fighter at base attributes shows ~110 max Health on the card (sanity check vs screenshot).
- "Open Details" lists all 7 attributes and every derived stat grouped as above.
- An exploiter editing the client stat block cannot change actual combat outcomes
  (server is the source of truth; client panel is display-only).
- Every curve lives in config and produces the wiki's values at sampled inputs
  (write a quick unit test sampling 3-4 points per curve against the tables above).

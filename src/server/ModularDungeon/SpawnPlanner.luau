--!strict
-- SpawnPlanner.luau (ModuleScript)
-- Pure decision logic for interactable spawns: given a room's ordered markers,
-- its SpawnRules, and the seeded rng, decide what fills each marker (chest tier +
-- pre-rolled loot, shrine/trap archetype, or a ground-loot drop). No Instances,
-- so it's deterministic and unit-testable headlessly. InteractableSpawner turns
-- these plans into real models.

local SpawnMath = require(script.Parent.SpawnMath)
local LootRoller = require(script.Parent.LootRoller)
local ChestTypes = require(script.Parent.ChestTypes)

local SpawnPlanner = {}

export type Marker = { name: string, type: string }
export type Fill = {
	index: number,    -- which marker (1-based) this fill belongs to
	kind: string,     -- "Chest" | "Shrine" | "Trap" | "Loot"
	subtype: string?, -- chest tier / shrine / trap archetype
	loot: { { id: string, quantity: number } }?, -- chest contents
	drop: { id: string, quantity: number }?,     -- ground-loot drop
}

-- How many chests a room should get: at least `min`, leaning toward two when the
-- cap allows. Deterministic given the rng.
local function chestCount(rule: any, rng: Random): number
	local lo = rule.min or 0
	local hi = rule.max or 0
	if hi <= lo then
		return lo
	end
	if hi >= 2 and rng:NextNumber() < 0.65 then
		return 2 -- "typically two"
	end
	return rng:NextInteger(lo, hi)
end

-- Plan the fills for one room.
-- params: markers (array of {name,type}, MUST be pre-sorted for determinism),
--         rules (a SpawnRules.byRoomType entry), rng (Random)
-- returns: { Fill } in marker order
function SpawnPlanner.plan(markers: { Marker }, rules: any, rng: Random): { Fill }
	local fills: { Fill } = {}
	local counts: { [string]: number } = { Chest = 0, Shrine = 0, Trap = 0, Loot = 0 }

	-- Chests are guaranteed: decide the target count up front (consumes rng once).
	local chestTarget = rules.Chest and chestCount(rules.Chest, rng) or 0

	for i, m in markers do
		local st = m.type
		local rule = rules[st]
		if st == "Chest" then
			-- Fill chest markers in order until we hit the guaranteed target.
			if rule and counts.Chest < chestTarget then
				local tier = SpawnMath.weightedPick(rule.tiers, rng)
				if tier then
					local tierData = ChestTypes.tiers[tier]
					local loot = {}
					for _ = 1, tierData.rolls do
						local rarity = SpawnMath.weightedPick(tierData.tables, rng)
						if rarity then
							local d = LootRoller.rollRarity(rarity, rng)
							if d then
								table.insert(loot, d)
							end
						end
					end
					table.insert(fills, { index = i, kind = "Chest", subtype = tier, loot = loot })
					counts.Chest += 1
				end
			end
		-- Shrine / Trap / Loot use per-marker chance under a max cap.
		elseif rule and counts[st] ~= nil and counts[st] < rule.max then
			if rng:NextNumber() < rule.chance then
				if st == "Shrine" then
					local arch = SpawnMath.weightedPick(rule.types, rng)
					if arch then
						table.insert(fills, { index = i, kind = "Shrine", subtype = arch })
						counts.Shrine += 1
					end
				elseif st == "Trap" then
					local arch = SpawnMath.weightedPick(rule.types, rng)
					if arch then
						table.insert(fills, { index = i, kind = "Trap", subtype = arch })
						counts.Trap += 1
					end
				elseif st == "Loot" then
					local rarity = SpawnMath.weightedPick(rule.rarities, rng)
					if rarity then
						local d = LootRoller.rollRarity(rarity, rng)
						if d then
							table.insert(fills, { index = i, kind = "Loot", drop = d })
							counts.Loot += 1
						end
					end
				end
			end
		end
	end

	return fills
end

return SpawnPlanner

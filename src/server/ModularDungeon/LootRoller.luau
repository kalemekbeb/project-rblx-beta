--!strict
-- LootRoller.luau (ModuleScript)
-- Rolls items from the LootTables. Pure (rng in → drop out), so loot can be
-- pre-rolled during generation with the map's seed and is unit-testable.

local LootTables = require(script.Parent.LootTables)

local LootRoller = {}

export type LootDrop = { id: string, quantity: number }

-- Roll a single item from a rarity table. The entries are an array, so iteration
-- order is stable → the same rng sequence always yields the same drop.
-- params: rarity ("Common"/…), rng (Random)
-- returns: LootDrop or nil (empty table)
function LootRoller.rollRarity(rarity: string, rng: Random): LootDrop?
	local entries = LootTables.tables[rarity]
	if not entries or #entries == 0 then
		return nil
	end

	local total = 0
	for _, e in entries do
		total += e.weight
	end
	if total <= 0 then
		return nil
	end

	local r = rng:NextNumber() * total
	local acc = 0
	for _, e in entries do
		acc += e.weight
		if r < acc then
			local qty = 1
			if e.qty then
				qty = rng:NextInteger(e.qty[1], e.qty[2])
			end
			return { id = e.id, quantity = qty }
		end
	end
	return nil
end

return LootRoller

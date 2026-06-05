--!strict
-- SpawnMath.luau (ModuleScript)
-- Pure helpers for the spawn system. Kept separate (no Roblox API) so they're
-- deterministic and unit-testable headlessly.

local SpawnMath = {}

-- Deterministic weighted pick from a { name = weight } map. Keys are SORTED
-- before picking, so the result depends only on the rng sequence — never on
-- Luau's unspecified table iteration order. Returns nil for an empty/zero map.
-- params: weights ({ [string]: number }), rng (Random)
-- returns: chosen name (string) or nil
function SpawnMath.weightedPick(weights: { [string]: number }, rng: Random): string?
	local names: { string } = {}
	for name in weights do
		table.insert(names, name)
	end
	if #names == 0 then
		return nil
	end
	table.sort(names)

	local total = 0
	for _, name in names do
		total += math.max(0, weights[name])
	end
	if total <= 0 then
		return nil
	end

	local r = rng:NextNumber() * total
	local acc = 0
	for _, name in names do
		acc += math.max(0, weights[name])
		if r < acc then
			return name
		end
	end
	return names[#names] -- float-rounding safety net
end

return SpawnMath

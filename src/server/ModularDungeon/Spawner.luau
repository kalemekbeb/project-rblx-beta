--!strict
-- Spawner.luau (ModuleScript)
-- Decides which of a room's "Enemy" markers become DORMANT BONE PILES, and builds
-- them. This replaces the old wave/pack monster spawner: nothing spawns as a live
-- skeleton at generation time anymore — every enemy starts as a quiet pile of
-- bones and only wakes when a player walks up to it (see BonePileManager).
--
-- Determinism: planRoom() is pure (room type + marker count + rng → which markers
-- fill), and spawnBonePiles() walks rooms in (row,col) order and markers in name
-- order through the map's single seeded rng. So a given seed always heaps bones in
-- the same spots — but WAKING is driven by live player proximity, never the seed.
--
-- planRoom() is Instance-free so it can be unit-tested headlessly.

local Config = require(script.Parent.DungeonConfig)
local BonePile = require(script.Parent.BonePile)
local SkeletonTypes = require(script.Parent.SkeletonTypes)

local Spawner = {}

-- Decide which Enemy markers in a room become piles.
-- Reads Config.ENEMY_PILES_BY_TYPE for a {min,max} band, clamps to the markers
-- actually available, then picks that many distinct markers. Returns the chosen
-- marker indices SORTED ascending (stable for a given rng).
-- params: roomType (string), markerCount (number of Enemy markers), rng (Random)
-- returns: { number } — 1-based marker indices to fill (possibly empty)
function Spawner.planRoom(roomType: string, markerCount: number, rng: Random): { number }
	local chosen: { number } = {}
	if markerCount <= 0 then
		return chosen
	end

	local rule = Config.ENEMY_PILES_BY_TYPE[roomType] or Config.ENEMY_PILES_BY_TYPE.Normal
	local lo = math.max(0, rule.min or 0)
	local hi = math.max(lo, rule.max or 0)
	-- Never ask for more piles than there are markers to host them.
	lo = math.min(lo, markerCount)
	hi = math.min(hi, markerCount)
	if hi <= 0 then
		return chosen
	end

	local target = rng:NextInteger(lo, hi)
	if target <= 0 then
		return chosen
	end

	-- Build the candidate index list and partial Fisher–Yates shuffle for `target`
	-- distinct picks (deterministic given the rng).
	local pool: { number } = {}
	for i = 1, markerCount do
		pool[i] = i
	end
	for i = 1, target do
		local j = rng:NextInteger(i, markerCount)
		pool[i], pool[j] = pool[j], pool[i]
		table.insert(chosen, pool[i])
	end

	table.sort(chosen)
	return chosen
end

-- Collect placed rooms (Models stamped with GridRow/GridCol) in (row,col) order.
local function orderedRooms(dungeonFolder: Instance): { Model }
	local rooms: { Model } = {}
	for _, m in dungeonFolder:GetChildren() do
		if m:IsA("Model") and typeof(m:GetAttribute("GridRow")) == "number" and typeof(m:GetAttribute("GridCol")) == "number" then
			table.insert(rooms, m)
		end
	end
	table.sort(rooms, function(a, b)
		local ar, br = a:GetAttribute("GridRow") :: number, b:GetAttribute("GridRow") :: number
		if ar ~= br then
			return ar < br
		end
		return (a:GetAttribute("GridCol") :: number) < (b:GetAttribute("GridCol") :: number)
	end)
	return rooms
end

-- Read a room's "Enemy" Spawns markers (BaseParts with SpawnType == "Enemy"),
-- sorted by name for a stable order.
local function orderedEnemyMarkers(room: Model): { BasePart }
	local spawns = room:FindFirstChild("Spawns")
	if not spawns then
		return {}
	end
	local parts: { BasePart } = {}
	for _, child in spawns:GetChildren() do
		if child:IsA("BasePart") and child:GetAttribute("SpawnType") == "Enemy" then
			table.insert(parts, child)
		end
	end
	table.sort(parts, function(a, b)
		return a.Name < b.Name
	end)
	return parts
end

-- Build dormant bone piles across the whole dungeon from the Enemy markers.
-- Piles are parented under their room Model so a dungeon teardown removes them.
-- params: dungeonFolder (Folder), rng (Random — the map's generation rng)
-- returns: number of piles placed
function Spawner.spawnBonePiles(dungeonFolder: Instance, rng: Random): number
	local total = 0
	local cap = Config.MAX_BONE_PILES or math.huge

	for _, room in orderedRooms(dungeonFolder) do
		if total >= cap then
			break
		end
		local roomType = room:GetAttribute("RoomType")
		roomType = if typeof(roomType) == "string" then roomType else "Normal"

		local markers = orderedEnemyMarkers(room)
		if #markers == 0 then
			continue
		end

		for _, index in Spawner.planRoom(roomType, #markers, rng) do
			if total >= cap then
				break
			end
			local marker = markers[index]
			-- A marker may name a specific variant via an EnemyType attribute;
			-- otherwise the pile uses the default skeleton.
			local enemyType = marker:GetAttribute("EnemyType")
			enemyType = if typeof(enemyType) == "string" then enemyType else SkeletonTypes.DEFAULT
			BonePile.build(room, CFrame.new(marker.Position), enemyType)
			total += 1
		end
	end

	print(string.format("[ModularDungeon] Placed %d dormant bone piles.", total))
	return total
end

return Spawner

--!strict
-- Spawner.luau (ModuleScript)
-- Reads the room tags the Generator left behind (EncounterTag + MonsterPool) and
-- populates the dungeon with monsters via MonsterFactory. Entrance/Safe rooms
-- stay empty; normal rooms get a small pack; treasure rooms an elite + adds; the
-- boss lair a boss + guards. A global cap keeps pathfinding cost in check.
--
-- planRoom() is pure (tags + rng → list of monster names) so it's unit-testable;
-- spawnForDungeon() does the Instance work.

local Config = require(script.Parent.DungeonConfig)
local MonsterFactory = require(script.Parent.MonsterFactory)

local Spawner = {}

-- Fixed support types (defined in MONSTER_STATS) used as weaker adds/guards.
local ELITE_ADD = "Skeleton Swordman"
local BOSS_GUARD = "Skeleton Guardsman"

-- Decide which monsters a room should contain.
-- params: encounterTag ("Safe"/"Pack"/"Elite"/"Boss"), pool ({string}), rng
-- returns: { string } — monster type names (possibly empty)
function Spawner.planRoom(encounterTag: string, pool: { string }, rng: Random): { string }
	local names: { string } = {}
	if encounterTag == "Safe" or #pool == 0 then
		return names
	end
	local function pick(): string
		return pool[rng:NextInteger(1, #pool)]
	end

	if encounterTag == "Pack" then
		local n = rng:NextInteger(Config.SPAWN_COUNTS.Pack.min, Config.SPAWN_COUNTS.Pack.max)
		for _ = 1, n do
			table.insert(names, pick())
		end
	elseif encounterTag == "Elite" then
		table.insert(names, pick()) -- the elite / sub-boss
		local n = rng:NextInteger(Config.SPAWN_COUNTS.EliteAdds.min, Config.SPAWN_COUNTS.EliteAdds.max)
		for _ = 1, n do
			table.insert(names, ELITE_ADD)
		end
	elseif encounterTag == "Boss" then
		table.insert(names, pick()) -- the boss
		local n = rng:NextInteger(Config.SPAWN_COUNTS.BossGuards.min, Config.SPAWN_COUNTS.BossGuards.max)
		for _ = 1, n do
			table.insert(names, BOSS_GUARD)
		end
	end
	return names
end

-- Resolve a monster name to a full spec (falls back to the default stats).
-- params: name (string)
-- returns: MonsterFactory.MonsterSpec
function Spawner.specFor(name: string): MonsterFactory.MonsterSpec
	local s = Config.MONSTER_STATS[name] or Config.MONSTER_DEFAULT
	return { name = name, health = s.health, speed = s.speed, damage = s.damage, color = s.color }
end

-- Parse a "MonsterPool" attribute ("Zombie,Mummy") into a list.
local function parsePool(text: any): { string }
	local pool: { string } = {}
	if typeof(text) == "string" then
		for tok in string.gmatch(text, "[^,]+") do
			local trimmed = (string.gsub(tok, "^%s*(.-)%s*$", "%1"))
			if trimmed ~= "" then
				table.insert(pool, trimmed)
			end
		end
	end
	return pool
end

-- Spawn monsters into a built dungeon, reading each room's tags. Monsters are
-- parented under the dungeon folder so teardown removes them. Set-piece rooms
-- (boss, then elite) are filled first so the cap favours them.
-- params: dungeonFolder (Folder), rng (Random)
-- returns: number of monsters spawned
function Spawner.spawnForDungeon(dungeonFolder: Instance, rng: Random): number
	local roomSizeAttr = dungeonFolder:GetAttribute("RoomSize")
	local roomSize = (typeof(roomSizeAttr) == "number") and roomSizeAttr or Config.ROOM_SIZE

	-- Collect non-Safe rooms and order them boss → elite → pack.
	local rooms: { Model } = {}
	for _, m in dungeonFolder:GetChildren() do
		if m:IsA("Model") then
			local tag = m:GetAttribute("EncounterTag")
			if typeof(tag) == "string" and tag ~= "Safe" then
				table.insert(rooms, m)
			end
		end
	end
	local priority = { Boss = 1, Elite = 2, Pack = 3 }
	table.sort(rooms, function(a, b)
		local pa = priority[a:GetAttribute("EncounterTag")] or 9
		local pb = priority[b:GetAttribute("EncounterTag")] or 9
		return pa < pb
	end)

	local total = 0
	for _, m in rooms do
		if total >= Config.MAX_MONSTERS then
			break
		end
		local tag = m:GetAttribute("EncounterTag") :: string
		local pool = parsePool(m:GetAttribute("MonsterPool"))
		local names = Spawner.planRoom(tag, pool, rng)

		local row = m:GetAttribute("GridRow")
		local col = m:GetAttribute("GridCol")
		if typeof(row) == "number" and typeof(col) == "number" then
			local spanR = m:GetAttribute("RoomSpanRows")
			local spanC = m:GetAttribute("RoomSpanCols")
			spanR = (typeof(spanR) == "number") and spanR or 1
			spanC = (typeof(spanC) == "number") and spanC or 1
			local cx = (col - 1 + (spanC - 1) / 2) * roomSize
			local cz = (row - 1 + (spanR - 1) / 2) * roomSize
			local jitter = roomSize / 2 - 4

			for _, name in names do
				if total >= Config.MAX_MONSTERS then
					break
				end
				local jx = (rng:NextNumber() * 2 - 1) * jitter
				local jz = (rng:NextNumber() * 2 - 1) * jitter
				MonsterFactory.build(dungeonFolder, Vector3.new(cx + jx, 0, cz + jz), Spawner.specFor(name))
				total += 1
			end
		end
	end

	print(string.format("[ModularDungeon] Spawned %d monsters across the dungeon.", total))
	return total
end

return Spawner

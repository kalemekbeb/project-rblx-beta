--!strict
-- InteractableSpawner.luau (ModuleScript)
-- After rooms are placed, walks each room's "Spawns" folder, asks SpawnPlanner
-- what fills each marker (using the map's seeded rng), and instantiates the
-- chosen chests / shrines / traps / ground loot at the marker positions.
--
-- Determinism: rooms are processed in (row, col) order and markers in name
-- order, and all randomness flows through the single seeded rng — so a given
-- seed yields identical spawns (placement AND pre-rolled loot).

local SpawnRules = require(script.Parent.SpawnRules)
local SpawnPlanner = require(script.Parent.SpawnPlanner)
local ChestTypes = require(script.Parent.ChestTypes)
local ShrineTypes = require(script.Parent.ShrineTypes)
local TrapTypes = require(script.Parent.TrapTypes)
local Chest = require(script.Parent.Chest)
local Shrine = require(script.Parent.Shrine)
local Trap = require(script.Parent.Trap)
local GroundLoot = require(script.Parent.GroundLoot)

local InteractableSpawner = {}

-- Collect placed rooms (Models tagged with GridRow/GridCol) in a stable order.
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

-- Read a room's Spawns markers (BaseParts with a SpawnType) sorted by name.
local function orderedMarkers(room: Model): { BasePart }
	local spawns = room:FindFirstChild("Spawns")
	if not spawns then
		return {}
	end
	local parts: { BasePart } = {}
	for _, child in spawns:GetChildren() do
		if child:IsA("BasePart") and typeof(child:GetAttribute("SpawnType")) == "string" then
			table.insert(parts, child)
		end
	end
	table.sort(parts, function(a, b)
		return a.Name < b.Name
	end)
	return parts
end

-- Populate the whole dungeon with interactables.
-- params: dungeonFolder (Folder), rng (Random — the map's generation rng)
-- returns: number of interactables placed
function InteractableSpawner.populate(dungeonFolder: Instance, rng: Random): number
	local total = 0

	for _, room in orderedRooms(dungeonFolder) do
		local roomType = room:GetAttribute("RoomType")
		local rules = SpawnRules.forRoomType(typeof(roomType) == "string" and roomType or "Normal")

		local markerParts = orderedMarkers(room)
		if #markerParts == 0 then
			continue
		end

		-- Build the plain marker list for the planner.
		local markers: { SpawnPlanner.Marker } = {}
		for i, mp in markerParts do
			markers[i] = { name = mp.Name, type = mp:GetAttribute("SpawnType") :: string }
		end

		for _, fill in SpawnPlanner.plan(markers, rules, rng) do
			local marker = markerParts[fill.index]
			local cf = CFrame.new(marker.Position) -- upright, at the marker's spot
			if fill.kind == "Chest" and fill.subtype then
				Chest.spawn(room, cf, fill.subtype, ChestTypes.tiers[fill.subtype], fill.loot or {})
			elseif fill.kind == "Shrine" and fill.subtype then
				Shrine.spawn(room, cf, fill.subtype, ShrineTypes.archetypes[fill.subtype])
			elseif fill.kind == "Trap" and fill.subtype then
				Trap.spawn(room, cf, fill.subtype, TrapTypes.archetypes[fill.subtype])
			elseif fill.kind == "Loot" and fill.drop then
				GroundLoot.spawn(room, cf, fill.drop)
			end
			total += 1
		end
	end

	print(string.format("[ModularDungeon] Placed %d interactables (chests/shrines/traps/loot).", total))
	return total
end

return InteractableSpawner

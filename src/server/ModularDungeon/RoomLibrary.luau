--!strict
-- RoomLibrary.luau (ModuleScript)
-- At startup, scans ServerStorage/RoomModules and indexes every room Model by
-- its type (the subfolder it lives in) and its BASE door mask (read from the
-- Model's "Doors" attribute). Generation then asks the library for a room that
-- can satisfy a required door mask under some 90° rotation.

local DoorMask = require(script.Parent.DoorMask)
local Config = require(script.Parent.DungeonConfig)

local RoomLibrary = {}

export type Entry = {
	model: Model,  -- the source Model (cloned by the Placer, never moved)
	baseMask: number,
}

export type Library = { [string]: { Entry } } -- keyed by room type

-- A chosen room ready to place: which Model, how many CW quarter-turns to apply,
-- and which extra doors must be capped off afterwards (0 on an exact match).
export type Pick = {
	model: Model,
	rotationSteps: number,
	extraMask: number,
}

-- Build the index from a RoomModules folder. Each immediate subfolder is a type.
-- params: roomModulesFolder (Folder)
-- returns: Library
function RoomLibrary.build(roomModulesFolder: Folder): Library
	local library: Library = {}

	for _, typeFolder in roomModulesFolder:GetChildren() do
		if typeFolder:IsA("Folder") then
			local roomType = typeFolder.Name
			local entries: { Entry } = {}

			for _, model in typeFolder:GetChildren() do
				if model:IsA("Model") then
					-- A room without an Anchor PrimaryPart can't be positioned
					-- reliably — warn loudly but keep going.
					if not model.PrimaryPart or model.PrimaryPart.Name ~= Config.ANCHOR_NAME then
						warn(string.format(
							"[ModularDungeon] Room '%s/%s' has no PrimaryPart named '%s' — skipping.",
							roomType, model.Name, Config.ANCHOR_NAME
						))
					else
						local doorsText = model:GetAttribute(Config.DOORS_ATTRIBUTE)
						local baseMask = DoorMask.fromString(if typeof(doorsText) == "string" then doorsText else nil)
						table.insert(entries, { model = model, baseMask = baseMask })
					end
				end
			end

			-- Sort for a stable, reproducible order so a given seed always picks
			-- the same rooms (GetChildren order is otherwise not guaranteed).
			table.sort(entries, function(a, b)
				if a.baseMask ~= b.baseMask then
					return a.baseMask < b.baseMask
				end
				return a.model.Name < b.model.Name
			end)

			library[roomType] = entries
		end
	end

	return library
end

-- Try to choose an IMPORTED room of `roomType` that can present `requiredMask`
-- after rotation. Prefers an exact rotation match; otherwise a room with extra
-- doors (which the Placer caps). Returns nil if the library has nothing usable
-- for this cell, so the caller can fall back to a procedural room.
-- params: library, roomType, requiredMask, rng (seeded Random)
-- returns: Pick?
function RoomLibrary.tryPick(library: Library, roomType: string, requiredMask: number, rng: Random): Pick?
	local entries = library[roomType]
	if not entries or #entries == 0 then
		return nil
	end

	-- Pass 1: exact matches under some rotation.
	local exact: { Pick } = {}
	-- Pass 2 candidates: rooms whose rotated doors are a superset of required.
	local superset: { Pick } = {}

	for _, entry in entries do
		for steps = 0, 3 do
			local rotated = DoorMask.rotateCW(entry.baseMask, steps)
			if rotated == requiredMask then
				table.insert(exact, { model = entry.model, rotationSteps = steps, extraMask = 0 })
			elseif DoorMask.contains(rotated, requiredMask) then
				table.insert(superset, {
					model = entry.model,
					rotationSteps = steps,
					extraMask = DoorMask.extras(rotated, requiredMask),
				})
			end
		end
	end

	if #exact > 0 then
		return exact[rng:NextInteger(1, #exact)]
	end

	if #superset > 0 then
		-- Prefer the fallback that wastes the fewest doors (least to cap).
		local fewest = math.huge
		for _, pick in superset do
			fewest = math.min(fewest, DoorMask.count(pick.extraMask))
		end
		local best: { Pick } = {}
		for _, pick in superset do
			if DoorMask.count(pick.extraMask) == fewest then
				table.insert(best, pick)
			end
		end
		return best[rng:NextInteger(1, #best)]
	end

	return nil
end

return RoomLibrary

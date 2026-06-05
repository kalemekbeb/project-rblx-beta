--!strict
-- DoorMask.luau (ModuleScript)
-- A "door mask" is a tiny 4-bit number describing which edges of a square room
-- have an open doorway. One bit per compass direction:
--
--        N = 1   (bit 0)
--        E = 2   (bit 1)
--        S = 4   (bit 2)
--        W = 8   (bit 3)
--
-- A room open on the North and East edges has mask 1 + 2 = 3.
-- A sealed room is 0. A 4-way crossroads is 1+2+4+8 = 15.
--
-- Because a square room can be rotated in 90° steps, a single Model can satisfy
-- several different required layouts. This module provides the bit helpers plus
-- the all-important rotateCW, which tells you what the doors become after the
-- Model is spun 90° clockwise (viewed from above).

local DoorMask = {}

-- Public bit constants, so other modules read DoorMask.N instead of magic 1s.
DoorMask.N = 1
DoorMask.E = 2
DoorMask.S = 4
DoorMask.W = 8

-- Ordered list of (letter, bit) used for string conversion and iteration.
local ORDER = {
	{ letter = "N", bit = DoorMask.N },
	{ letter = "E", bit = DoorMask.E },
	{ letter = "S", bit = DoorMask.S },
	{ letter = "W", bit = DoorMask.W },
}

-- True if `mask` has the door for direction-bit `dir` set.
-- params: mask (4-bit number), dir (one of N/E/S/W bits)
-- returns: boolean
function DoorMask.has(mask: number, dir: number): boolean
	return bit32.band(mask, dir) ~= 0
end

-- Parse a "Doors" attribute string like "N,E" into a mask. Order, spaces and
-- letter case don't matter; an empty/blank string is a sealed room (0).
-- params: text (string)
-- returns: 4-bit mask number
function DoorMask.fromString(text: string?): number
	local mask = 0
	if not text then
		return mask
	end
	-- Walk each comma-separated token and OR in the matching bit.
	for token in string.gmatch(text, "[^,]+") do
		local letter = string.upper((string.gsub(token, "%s", "")))
		for _, entry in ORDER do
			if entry.letter == letter then
				mask = bit32.bor(mask, entry.bit)
			end
		end
	end
	return mask
end

-- Render a mask back to a readable "N,E" style string (mainly for prints/errors).
-- params: mask (4-bit number)
-- returns: string ("" when sealed)
function DoorMask.toString(mask: number): string
	local parts = {}
	for _, entry in ORDER do
		if DoorMask.has(mask, entry.bit) then
			table.insert(parts, entry.letter)
		end
	end
	return table.concat(parts, ",")
end

-- Rotate a mask by `steps` × 90° CLOCKWISE (as seen looking down the +Y axis).
-- A clockwise turn sends each doorway N→E→S→W→N. In bit terms that is a 4-bit
-- left-rotate: a North door (bit 0) ends up as an East door (bit 1), and a West
-- door (bit 3) wraps around to North (bit 0).
-- params: mask (4-bit number), steps (integer; negatives & >3 are handled)
-- returns: rotated 4-bit mask
function DoorMask.rotateCW(mask: number, steps: number): number
	steps = steps % 4
	local result = mask
	for _ = 1, steps do
		-- Shift every bit up one position, and wrap bit 3 back to bit 0.
		result = bit32.band(bit32.bor(bit32.lshift(result, 1), bit32.rshift(result, 3)), 0xF)
	end
	return result
end

-- True when `superset` contains every door in `required` (and maybe more).
-- Used by the fallback path: a room with extra doors can still serve a cell as
-- long as the extra doors get capped off afterwards.
-- params: superset (mask), required (mask)
-- returns: boolean
function DoorMask.contains(superset: number, required: number): boolean
	return bit32.band(superset, required) == required
end

-- The doors present in `mask` that are NOT required — i.e. the ones to cap.
-- params: mask (mask), required (mask)
-- returns: mask of extra doors
function DoorMask.extras(mask: number, required: number): number
	return bit32.band(mask, bit32.bnot(required))
end

-- Number of doors (set bits) in a mask. Handy for ranking fallback candidates.
-- params: mask (4-bit number)
-- returns: integer 0–4
function DoorMask.count(mask: number): number
	local n = 0
	for _, entry in ORDER do
		if DoorMask.has(mask, entry.bit) then
			n += 1
		end
	end
	return n
end

return DoorMask

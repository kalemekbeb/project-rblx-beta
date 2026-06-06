--!nocheck
-- harness.luau (lune)
-- Loads the Roblox-style ModularDungeon ModuleScripts in a plain lune process so
-- their pure logic can be unit-tested WITHOUT Roblox Studio.
--
-- The modules use Roblox idioms that lune doesn't provide natively:
--   • `require(script.Parent.X)` — we shim `script.Parent` so indexing it yields
--     a sentinel, and a shimmed `require` resolves that sentinel by loading the
--     sibling source file.
--   • `Random.new(seed)` — we provide a deterministic LCG with the same
--     NextInteger / NextNumber surface so seeded results are reproducible.
--
-- Only dependency-light, Roblox-API-free modules are meant to be loaded here
-- (DoorMask, DungeonConfig, Grid, RoomLibrary's pure functions). Modules that
-- build Instances (RoomBuilder, Placer, Doors, Generator) are Studio-only.

local fs = require("@lune/fs")
local luau = require("@lune/luau")

local SRC = "src/server/ModularDungeon/"
local cache = {}

-- Deterministic RNG matching Roblox Random's surface (MINSTD / Lehmer LCG).
local function newRandom(seed: number?)
	local state = (seed or 0) % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	local function nextUnit(): number -- [0,1)
		state = (state * 16807) % 2147483647
		return (state - 1) / 2147483646
	end
	local r = {}
	function r:NextInteger(min: number, max: number): number
		return min + math.floor(nextUnit() * (max - min + 1))
	end
	function r:NextNumber(min: number?, max: number?): number
		if min and max then
			return min + nextUnit() * (max - min)
		end
		return nextUnit()
	end
	return r
end

local loadModule

-- Build the shimmed global environment a single module sees.
local function makeEnv(name: string)
	local fakeParent = setmetatable({}, {
		__index = function(_, child)
			return { __moduleName = child } -- a sentinel resolved by `require` below
		end,
	})
	return {
		script = { Name = name, Parent = fakeParent },
		require = function(target)
			if type(target) == "table" and target.__moduleName then
				return loadModule(target.__moduleName)
			end
			error("harness require: unexpected target " .. tostring(target))
		end,
		bit32 = bit32,
		Random = { new = function(seed) return newRandom(seed) end },
		-- Minimal Roblox global stubs so data/config modules load headlessly.
		-- (Only used at module-load time; Instance-building code isn't exercised here.)
		Color3 = { fromRGB = function(r, g, b) return { R = r, G = g, B = b } end },
		Vector3 = { new = function(x, y, z) return { X = x, Y = y, Z = z } end },
		Enum = setmetatable({}, { __index = function()
			return setmetatable({}, { __index = function() return 0 end })
		end }),
		game = { GetService = function(_, _) return {} end },
	}
end

-- Load a ModularDungeon module by file stem (e.g. "DoorMask"), with caching.
function loadModule(name: string)
	if cache[name] then
		return cache[name]
	end
	local source = fs.readFile(SRC .. name .. ".luau")
	local chunk = luau.load(source, { environment = makeEnv(name), injectGlobals = true })
	local result = chunk()
	cache[name] = result
	return result
end

-- Load a module by an explicit repo-relative path (for files outside ModularDungeon,
-- e.g. shared configs). The module must be dependency-free.
local function loadPath(relpath: string)
	local source = fs.readFile(relpath)
	local chunk = luau.load(source, { environment = makeEnv("module"), injectGlobals = true })
	return chunk()
end

return {
	load = loadModule,
	loadPath = loadPath,
	newRandom = newRandom,
}

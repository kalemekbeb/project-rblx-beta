--!strict
-- init.luau (ModuleScript) — ItemData aggregator
-- Merges every per-category module into ONE id -> ItemDef lookup and exposes the
-- only accessors consumers should use:
--   ItemData.getItem(id)              -> ItemDef?      single item by id
--   ItemData.getByCategory(category)  -> { ItemDef }   all items in a category
--   ItemData.all()                    -> ItemTable     the full id -> def map
--
-- UI, inventory, shop, and spawn/loot code call ONLY through here — never reach
-- into a category module directly. Adding a category later is a one-line require
-- below and touches no consumer code.

local Types = require(script.Types)

export type ItemDef = Types.ItemDef
export type Category = Types.Category
export type ItemTable = Types.ItemTable

-- Every category module to merge. Add new categories here only.
local categoryModules: { Types.ItemTable } = {
	require(script.Gems),
	require(script.Weapons),
	require(script.Armor),
	require(script.Consumables),
	require(script.Misc),
}

-- Build the merged id -> def registry once at require time. Duplicate ids across
-- modules are a data error; warn loudly rather than silently clobbering.
local registry: Types.ItemTable = {}
for _, moduleTable in categoryModules do
	for id, def in moduleTable do
		if registry[id] then
			warn(string.format("[ItemData] duplicate item id '%s' — later definition ignored", id))
		else
			registry[id] = def
		end
	end
end

-- Resolve icons: turn each entry's iconSource / iconSources (PNG basenames) into
-- real "rbxassetid://<id>" strings via the uploaded-asset manifest. Entries only
-- ever store basenames; the real ids live in one auto-generated file, so a
-- re-upload is a single regenerated module and never touches item data.
local IconManifest = require(script.IconManifest)
local function resolve(source: string?): string
	local id = source and IconManifest[source]
	if id then
		return "rbxassetid://" .. tostring(id)
	end
	return "rbxassetid://0" -- not uploaded / unknown source
end
for _, def in registry do
	def.icon = resolve(def.iconSource)
	if def.iconSources then
		local map: { [string]: string } = {}
		for rarity, source in def.iconSources do
			map[rarity] = resolve(source)
		end
		def.icons = map
	end
end

local ItemData = {}

-- Look up a single item definition by id. Returns nil for unknown ids.
-- params: id (string)
-- returns: ItemDef?
function ItemData.getItem(id: string): Types.ItemDef?
	return registry[id]
end

-- All items belonging to a category, as an array (order not guaranteed).
-- params: category (Category)
-- returns: { ItemDef }
function ItemData.getByCategory(category: Types.Category): { Types.ItemDef }
	local out: { Types.ItemDef } = {}
	for _, def in registry do
		if def.category == category then
			table.insert(out, def)
		end
	end
	return out
end

-- The full id -> def map (read-only by convention; do not mutate).
-- returns: ItemTable
function ItemData.all(): Types.ItemTable
	return registry
end

return ItemData

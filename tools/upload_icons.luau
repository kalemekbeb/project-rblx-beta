--!strict
-- upload_icons.luau — bulk-upload the Dark and Darker PNG icons to Roblox via the
-- Open Cloud Assets API, writing a filename -> assetId manifest as it goes.
--
-- Run with:   lune run tools/upload_icons
-- Requires env vars (set in the SAME terminal):
--   ROBLOX_API_KEY   (required) — Open Cloud key with Assets read+write
--   ROBLOX_USER_ID   (or ROBLOX_GROUP_ID) — the asset creator
--
-- Safe to re-run: it loads the existing manifest and SKIPS already-uploaded
-- icons, so if it dies partway (rate limit / IP change) just run it again.

local fs = require("@lune/fs")
local net = require("@lune/net")
local task = require("@lune/task")
local serde = require("@lune/serde")
local process = require("@lune/process")

-- ── Config ────────────────────────────────────────────────────────────────────
-- Source folders (forward slashes are fine on Windows). Edit if yours differ.
local ICON_DIRS = {
	"C:/Users/Kalef/OneDrive/Desktop/EVERYTHING/funny twitch stuff/dark and darker icons/Icon_Item_Etc",
	"C:/Users/Kalef/OneDrive/Desktop/EVERYTHING/funny twitch stuff/dark and darker icons/Icon_Item_Equip",
}
local MANIFEST_PATH = "tools/icon_manifest.json"
local UPLOAD_PACE = 0.35   -- seconds between uploads (stay under rate limits)
local POLL_EVERY = 1.0     -- seconds between operation polls
local POLL_TRIES = 30      -- give up polling one asset after ~30s

-- ── Env ───────────────────────────────────────────────────────────────────────
local API_KEY = process.env.ROBLOX_API_KEY
if not API_KEY or API_KEY == "" then
	error("Set ROBLOX_API_KEY in your terminal first.")
end
local USER_ID = process.env.ROBLOX_USER_ID
local GROUP_ID = process.env.ROBLOX_GROUP_ID
if (not USER_ID or USER_ID == "") and (not GROUP_ID or GROUP_ID == "") then
	error("Set ROBLOX_USER_ID (or ROBLOX_GROUP_ID) in your terminal first.")
end
local creator: { [string]: number } = {}
if GROUP_ID and GROUP_ID ~= "" then
	creator.groupId = assert(tonumber(GROUP_ID), "ROBLOX_GROUP_ID must be numeric")
else
	creator.userId = assert(tonumber(USER_ID), "ROBLOX_USER_ID must be numeric")
end

-- ── Manifest (resume support) ─────────────────────────────────────────────────
local manifest: { [string]: number } = {}
if fs.isFile(MANIFEST_PATH) then
	local ok, decoded = pcall(serde.decode, "json", fs.readFile(MANIFEST_PATH))
	if ok and type(decoded) == "table" then
		manifest = decoded :: any
	end
end
local function saveManifest()
	fs.writeFile(MANIFEST_PATH, serde.encode("json", manifest, true))
end

-- ── Upload one file → returns assetId or nil + error string ───────────────────
local function uploadOne(path: string, displayName: string): (number?, string?)
	local bytes = fs.readFile(path)
	local boundary = "----LuneBoundary" .. tostring(math.random(1e6, 9e6))
	local CRLF = "\r\n"
	local requestJson = serde.encode("json", {
		assetType = "Decal",
		displayName = displayName,
		description = "Dark and Darker item icon",
		creationContext = { creator = creator },
	})
	local body = table.concat({
		"--" .. boundary,
		'Content-Disposition: form-data; name="request"',
		"",
		requestJson,
		"--" .. boundary,
		'Content-Disposition: form-data; name="fileContent"; filename="' .. displayName .. '.png"',
		"Content-Type: image/png",
		"",
		bytes,
		"--" .. boundary .. "--",
		"",
	}, CRLF)

	local res = net.request({
		url = "https://apis.roblox.com/assets/v1/assets",
		method = "POST",
		headers = {
			["x-api-key"] = API_KEY,
			["Content-Type"] = "multipart/form-data; boundary=" .. boundary,
		},
		body = body,
	})
	if not res.ok then
		return nil, "POST " .. tostring(res.statusCode) .. ": " .. tostring(res.body):sub(1, 200)
	end

	local op = serde.decode("json", res.body)
	local opId = op.operationId or (type(op.path) == "string" and (op.path :: string):match("operations/(.+)"))
	if not opId then
		-- Some responses include the asset inline.
		if op.response and op.response.assetId then
			return tonumber(op.response.assetId)
		end
		return nil, "no operationId in response: " .. tostring(res.body):sub(1, 200)
	end

	for _ = 1, POLL_TRIES do
		task.wait(POLL_EVERY)
		local poll = net.request({
			url = "https://apis.roblox.com/assets/v1/operations/" .. opId,
			method = "GET",
			headers = { ["x-api-key"] = API_KEY },
		})
		if poll.ok then
			local pd = serde.decode("json", poll.body)
			if pd.done and pd.response and pd.response.assetId then
				return tonumber(pd.response.assetId)
			end
		end
	end
	return nil, "operation did not finish in time (still moderating?)"
end

-- ── Main ──────────────────────────────────────────────────────────────────────
local uploaded, skipped, failed = 0, 0, 0
local failures: { string } = {}

for _, dir in ICON_DIRS do
	if not fs.isDir(dir) then
		print("[skip dir] not found: " .. dir)
		continue
	end
	for _, name in fs.readDir(dir) do
		if not name:match("%.png$") then
			continue -- ignore .psd and non-images
		end
		local base = name:gsub("%.png$", "")
		if manifest[base] then
			skipped += 1
			continue
		end
		local id, err = uploadOne(dir .. "/" .. name, base)
		if id then
			manifest[base] = id
			uploaded += 1
			print(string.format("[ok] %s -> %d", base, id))
			saveManifest() -- persist after every success so a crash loses nothing
		else
			failed += 1
			table.insert(failures, base .. " :: " .. tostring(err))
			print(string.format("[FAIL] %s :: %s", base, tostring(err)))
		end
		task.wait(UPLOAD_PACE)
	end
end

saveManifest()
print(string.format("\nDone. uploaded=%d skipped(existing)=%d failed=%d", uploaded, skipped, failed))
print("Manifest: " .. MANIFEST_PATH)
if #failures > 0 then
	print("\nFailures (re-run to retry these):")
	for _, f in failures do
		print("  " .. f)
	end
end

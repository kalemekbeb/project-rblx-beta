--!strict
-- PlaytestRunner.server.luau
-- Autonomous playtest driver. Runs up to MAX_ITERATIONS simulation cycles,
-- fetching config overrides from the Python runner before each iteration and
-- posting results back. Only active when the PlaytestEnabled attribute is true
-- on ServerScriptService — set it to false for normal game sessions.
--
-- Prerequisites:
--   1. Run playtest_runner.py FIRST (it starts the HTTP server on port 8080)
--   2. In Studio: Game Settings → Security → enable Allow HTTP Requests
--   3. On ServerScriptService in Studio, add a bool attribute PlaytestEnabled=true
--
-- Flow (per iteration):
--   GET  localhost:8080/config   → flat JSON table of Config overrides
--   run  PlaytestHarness.run(override) locally
--   POST localhost:8080/results  → JSON-encoded PlaytestResult
--   repeat (Python adjusts /config between iterations)

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

-- Hard guard so this script is a no-op in production.
if not ServerScriptService:GetAttribute("PlaytestEnabled") then
	return
end

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BalanceConfig = require(Shared:WaitForChild("BalanceConfig"))

local Modules = script.Parent:WaitForChild("Modules")
local PlaytestHarness = require(Modules:WaitForChild("PlaytestHarness"))

local PORT = BalanceConfig.RUNNER.HTTP_PORT
local MAX_ITER = BalanceConfig.RUNNER.MAX_ITERATIONS
local BASE_URL = "http://localhost:" .. tostring(PORT)

-- Fetch config overrides from the Python runner.
-- Returns a table on success, nil on any network/parse error.
-- params: none
-- returns: override table or nil
local function fetchConfig(): { [string]: number }?
	local ok, body = pcall(function()
		return HttpService:GetAsync(BASE_URL .. "/config", true)
	end)
	if not ok or type(body) ~= "string" then
		warn("[PlaytestRunner] GET /config failed: " .. tostring(body))
		return nil
	end
	local parseOk, data = pcall(HttpService.JSONDecode, HttpService, body)
	if not parseOk or type(data) ~= "table" then
		warn("[PlaytestRunner] JSON decode failed for config response")
		return nil
	end
	return data :: { [string]: number }
end

-- Post simulation results to the Python runner.
-- Silently warns on failure (the loop continues regardless so all iterations run).
-- params: result (PlaytestResult from PlaytestHarness.run)
-- returns: nothing
local function postResult(result: any)
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, result)
	if not ok then
		warn("[PlaytestRunner] JSONEncode failed: " .. tostring(encoded))
		return
	end
	local postOk, err = pcall(function()
		HttpService:PostAsync(BASE_URL .. "/results", encoded, Enum.HttpContentType.ApplicationJson)
	end)
	if not postOk then
		warn("[PlaytestRunner] POST /results failed: " .. tostring(err))
		-- Fallback: print structured JSON so it can be scraped from Studio output if needed.
		print("[PlaytestRunner][FALLBACK_JSON] " .. encoded)
	end
end

-- Brief yield on startup so all modules settle after a Studio play session begins.
task.wait(1)

print(string.format("[PlaytestRunner] Starting %d-iteration playtest loop", MAX_ITER))

for iteration = 1, MAX_ITER do
	print(string.format("[PlaytestRunner] ── Iteration %d/%d ──", iteration, MAX_ITER))

	-- Fetch override config before every iteration so Python's adjustments take effect.
	local configOverride = fetchConfig()
	if configOverride then
		print(string.format(
			"[PlaytestRunner] Config: SHRINK_RATE=%.2f START_DELAY=%s ROOMS=%s-%s",
			configOverride.SHRINK_RATE or -1,
			tostring(configOverride.START_DELAY),
			tostring(configOverride.ROOM_COUNT_MIN),
			tostring(configOverride.ROOM_COUNT_MAX)
		))
	else
		print("[PlaytestRunner] Using default Config (could not reach runner)")
	end

	local result = PlaytestHarness.run(configOverride)

	print(string.format(
		"[PlaytestRunner] rooms=%d deathRate=%.1f%% avgTime=%.1fs fps=%.0f currency=%.1f",
		result.roomCount,
		result.overallDeathRate * 100,
		result.overallAvgTimeSec,
		result.estimatedFPS,
		result.overallAvgCurrency
	))

	postResult(result)

	-- Brief pause so Python can update _current_config before we GET /config next iter.
	if iteration < MAX_ITER then
		task.wait(0.5)
	end
end

print("[PlaytestRunner] All iterations complete. Check playtest_report.md for results.")

--!strict
-- T-114 part 2: the Lune-side check of an engine-test verdict, run by .github/workflows/engine-test.yml right after the
-- task (no key needed: it only reads <dir>/<scenario>.verdict.json and rewrites it).
--
--   lune run tools/engine_post <scenario> <seed> <dir>
--
-- Runs once per scenario after all its tasks (R-107: a split scenario's <name>.<k> verdicts are merged into
-- <name>.verdict.json first, EngineCloud.mergeParts). A scenario without `post` (tests/EngineCloud.SCENARIOS) passes
-- through unchanged (exit 0). post = "parity":
-- the live MatchLog lines in the verdict's data are decoded, the config hash is checked against this checkout's Config
-- (with the header's seed), MatchSim plays EngineParity.SIM_MATCHES x SIM_RALLIES on the header's settings
-- (EngineParity.simOptions), and tests/EngineParity compares the two; the verdict becomes ok = live ok and parity ok,
-- with the table in data.parity. Exit 0 = PASS. Also runs locally on a downloaded verdict (.cache/engine/...).
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local EngineCloud = require("../tests/EngineCloud")
local EngineParity = require("../tests/EngineParity")
local MatchRecord = require("../tests/MatchRecord")

-- The live header's configHash is RecorderService's hash of the game's (frozen) Config; the seed isn't part of it
-- changing (R-107: a part's seed goes through BotDebug "seed", not Config), so it compares with this checkout's.
local function configOkFor(header: any): boolean
	local hash = MatchLog.configHash(Config)
	if hash ~= header.configHash then
		print(
			`engine_post: seed {tostring(header.seed)}: config hash live {tostring(header.configHash)} vs this checkout {hash}`
		)
	end
	return hash == header.configHash
end

-- v.data.logs = one MatchLog line list per live part (R-107, EngineCloud.mergeParts); v.data.lines = a one-task run.
local function parity(v: any): (boolean, string, any)
	local data = if type(v.data) == "table" then v.data else {}
	local logs = if type(data.logs) == "table"
		then data.logs
		elseif type(data.lines) == "table" then { data.lines }
		else {}
	local lives: { { any } } = {}
	for _, lines in logs do
		if type(lines) == "table" and #lines > 0 then
			table.insert(lives, MatchRecord.decodeAll(lines))
		end
	end
	if #lives == 0 then
		return false, "parity FAIL: the verdict has no MatchLog lines", nil
	end
	local configOk = true
	local liveSeeds: { number } = {}
	for k, events in lives do
		local h = events[1]
		if type(h) ~= "table" or h.ev ~= "header" then
			return false, `parity FAIL: live log {k} has no header`, nil
		end
		configOk = configOkFor(h) and configOk
		table.insert(liveSeeds, h.seed)
	end
	local header = lives[1][1]
	local live = EngineParity.merge(lives)
	local sims: { { any } } = {}
	local seeds: { number } = {}
	local simErr: string? = nil
	for k = 0, EngineParity.SIM_MATCHES - 1 do
		local opts = EngineParity.simOptions(header, k)
		local t0 = os.clock()
		local rec = MatchRecord.record(opts :: any, EngineParity.SIM_RALLIES, "engine_post")
		print(
			string.format(
				"engine_post: sim seed %d, %d rallies, %.0f s%s",
				opts.seed,
				EngineParity.SIM_RALLIES,
				os.clock() - t0,
				if rec.err then ` INVARIANT {rec.err}` else ""
			)
		)
		simErr = simErr or rec.err
		table.insert(sims, MatchRecord.decodeAll(rec.lines))
		table.insert(seeds, opts.seed)
	end
	local res = EngineParity.compare(live, sims, configOk)
	for _, line in EngineParity.report(res) do
		print(line)
	end
	local ok = res.ok and simErr == nil
	local summary = if simErr then `{res.summary}; sim invariant: {simErr}` else res.summary
	return ok,
		summary,
		{
			rows = res.rows,
			rejected = res.rejected,
			benign = res.benign,
			gates = res.gates,
			liveRallies = res.liveRallies,
			simRallies = res.simRallies,
			simSeeds = seeds,
			liveSeeds = liveSeeds,
			z = EngineParity.Z,
			configOk = configOk,
		}
end

local a = process.args
local name, dir = a[1], a[3]
local s = if name then EngineCloud.scenario(name) else nil
if not s or not dir then
	print("usage: engine_post <scenario> <seed> <dir>")
	process.exit(2)
	return
end
if not s.post then
	print(`engine_post: {name} has no post-check`)
	process.exit(0)
	return
end
local path = `{dir}/{name}.verdict.json`
local v: any
if s.parts then
	-- R-107: a split scenario's tasks each left <name>.<k>.verdict.json; merge them into <name>.verdict.json
	local seed = tonumber(a[2]) or 0
	local parts: { [number]: any } = {}
	for _, t in EngineCloud.tasksOf(s, seed) do
		local f = `{dir}/{t.id}.verdict.json`
		if fs.isFile(f) then
			parts[t.part :: number] = serde.decode("json", fs.readFile(f))
		else
			print(`engine_post: no verdict at {f}`)
		end
	end
	v = EngineCloud.mergeParts(s, seed, parts)
	for k, p in v.data.parts do
		print(`engine_post: {name}.{k} seed {p.seed}: {if p.ok then "PASS" else "FAIL"}: {p.summary}`)
	end
else
	if not fs.isFile(path) then
		print(`engine_post: no verdict at {path}`)
		process.exit(1)
		return
	end
	v = serde.decode("json", fs.readFile(path))
end
if s.post ~= "parity" then
	print(`engine_post: unknown post-check '{s.post}'`)
	process.exit(2)
	return
end
local ok, summary, data = parity(v)
v.ok = v.ok == true and ok
v.summary = `{v.summary}; {summary}`
if type(v.data) ~= "table" then
	v.data = {}
end
v.data.parity = data
fs.writeFile(path, serde.encode("json", v, true))
print(`engine_post: {name} {if v.ok then "PASS" else "FAIL"}: {v.summary}`)
process.exit(if v.ok then 0 else 1)

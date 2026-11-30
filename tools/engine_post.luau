--!strict
-- T-114 part 2: the Lune-side check of an engine-test verdict, run by .github/workflows/engine-test.yml right after the
-- task (no key needed: it only reads <dir>/<scenario>.verdict.json and rewrites it).
--
--   lune run tools/engine_post <scenario> <seed> <dir>
--
-- A scenario without `post` (tests/EngineCloud.SCENARIOS) passes through unchanged (exit 0). post = "parity":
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

local function parity(v: any): (boolean, string, any)
	local lines = if type(v.data) == "table" then v.data.lines else nil
	if type(lines) ~= "table" or #lines == 0 then
		return false, "parity FAIL: the verdict has no MatchLog lines", nil
	end
	local live = MatchRecord.decodeAll(lines)
	local header = live[1]
	if type(header) ~= "table" or header.ev ~= "header" then
		return false, "parity FAIL: the live log has no header", nil
	end
	local cfg = Config :: any
	local seedBefore = cfg.Bot.Seed
	cfg.Bot.Seed = header.seed -- the scenario set Config.Bot.Seed live before the header was hashed
	local hash = MatchLog.configHash(Config)
	cfg.Bot.Seed = seedBefore
	local configOk = hash == header.configHash
	if not configOk then
		print(`engine_post: config hash live {tostring(header.configHash)} vs this checkout {hash}`)
	end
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
if not fs.isFile(path) then
	print(`engine_post: no verdict at {path}`)
	process.exit(1)
	return
end
local v = serde.decode("json", fs.readFile(path))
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

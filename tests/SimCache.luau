--!strict
-- T-123 part 3 (0c): the baseline cache of `sim_sweep --phases`, keyed by the sim's inputs instead of the commit sha.
--
-- A --phases sweep's logs are a function of (a) the code match_record runs and (b) the match_record argv of every
-- phase (seeds, length, fps, difficulty, team, latency, params, crn, phase=, --arg options), not of the commit or the
-- worker count (T-095: same seeds + same code = the same logs at any worker count). So the key is
--   sha256(VERSION, the input lines below, every file of tools/match_record's static closure (tests/TestImpact:
--   requires + path literals; a literal folder = its whole tree) + GLOBAL_FILES with their content hashes, sorted).
-- The input lines are each phase's match_record argv with the output folder / seed range replaced by placeholders
-- (the seed range is its own line) and every `params=` / `teamparams=` file replaced by its content hash, so a file
-- with the same JSON under another name is the same input, and an edited file under the same name is not.
-- A closure with an unresolved dynamic require (TestImpact.DYNAMIC_OK aside) gives no key: never cached.
--
-- The store (shared by the three clones, like tests/TestCache): $PNET_SIMCACHE, else a `simcache` folder next to the
-- test cache (%LOCALAPPDATA%\ProjectNET\simcache on Windows). One file per key, `<key>.txt` (encodeEntry): the
-- absolute folder of the finished sweep that has those inputs, the sha it was built at, the seeds / phases. The logs
-- stay where they are (a 60 x 4 sweep is ~400 MB); a hit points at them.
--
-- A hit is checked before it is used: one seed x phase (pickVerify: chosen from the key, so it varies between keys) is
-- re-run now and must be bit-identical to the cached log (tests/PhaseSweep.sameLog). A difference means an input the
-- key missed: the entry is dropped and the sweep runs in full.
local TestCache = require("./TestCache")
local TestImpact = require("./TestImpact")
local SimSweep = require("./SimSweep")
local PhaseSweep = require("./PhaseSweep")

local SimCache = {}

SimCache.VERSION = "simcache-1"
SimCache.ROOT = "tools/match_record.luau"
-- Inputs outside the require closure: the Lune version (rokit.toml).
SimCache.GLOBAL_FILES = { "rokit.toml" }
-- The file a cache-hit sweep's own folder holds instead of logs: the folder the logs are in.
SimCache.POINTER = "cached.txt"

export type Hash = (data: string) -> string
-- (lines, nil) or (nil, why there is no key).
function SimCache.inputLines(
	o: SimSweep.Options,
	n: number,
	fileHash: (path: string) -> string?
): ({ string }?, string?)
	local lines = {
		SimCache.VERSION,
		`seeds {SimSweep.rangeText(SimSweep.seedList(o))}`,
		`phases {n}`,
	}
	for k = 0, n - 1 do
		local sub = PhaseSweep.phaseOptions(o, k, n, "<OUT>")
		sub.metricsOnly = false -- T-123 part 3 (0d): logs or digests of the same play are the same input
		local argv = SimSweep.recordArgs(sub, "<DIR>", 0, 0, nil)
		for i, a in argv do
			local key, path = string.match(a, "^(%a+)=(.+)$")
			if (key == "params" or key == "teamparams") and path then
				local h = fileHash(path :: string)
				if h == nil then
					return nil, `{key}={path} can't be read`
				end
				argv[i] = `{key}=#{h}`
			end
		end
		table.insert(lines, `p{k} {table.concat(argv, " ")}`)
	end
	return lines, nil
end

-- The input files: tools/match_record's closure + GLOBAL_FILES (sorted), the folders read whole, or (nil, nil, why).
function SimCache.inputFiles(g: TestImpact.Graph): ({ string }?, { string }?, string?)
	local c = TestImpact.closure(g, SimCache.ROOT)
	if #c.dynamic > 0 then
		return nil, nil, `dynamic require in the sim's closure: {c.dynamic[1]}`
	end
	if g.modules[SimCache.ROOT] == nil then
		return nil, nil, `{SimCache.ROOT} is not in the require graph`
	end
	local files: { string } = {}
	for f in c.files do
		table.insert(files, f)
	end
	for _, f in SimCache.GLOBAL_FILES do
		if not c.files[f] then
			table.insert(files, f)
		end
	end
	table.sort(files)
	local dirs = table.clone(c.dirs)
	table.sort(dirs)
	return files, dirs, nil
end

-- `hashOf` = TestCache.hasher(...).hashOf ("file" / "tree"). Returns (key, the manifest lines) or (nil, why).
function SimCache.key(
	lines: { string },
	files: { string },
	dirs: { string },
	hashOf: (kind: string, path: string) -> string?,
	hash: Hash
): (string?, { string }?, string?)
	local parts = table.clone(lines)
	for _, f in files do
		local h = hashOf("file", f)
		if h == nil then
			return nil, nil, `{f} can't be read`
		end
		table.insert(parts, `f {f} {h}`)
	end
	for _, d in dirs do
		local h = hashOf("tree", d)
		if h == nil then
			return nil, nil, `{d}/ can't be read`
		end
		table.insert(parts, `t {d} {h}`)
	end
	return hash(table.concat(parts, "\n")), parts, nil
end

-- The seed x phase a hit re-runs: from the key's first 8 hex digits.
function SimCache.pickVerify(key: string, seeds: { number }, n: number): (number, number)
	local x = tonumber(string.sub(key, 1, 8), 16) or 0
	local seed = seeds[1 + x % #seeds]
	local phase = (x // #seeds) % n
	return seed, phase
end

-- The store folder (see the header). `env` = process.env.
function SimCache.dir(env: { [string]: string? }, os: string): string?
	local override = env.PNET_SIMCACHE
	if override and override ~= "" then
		return (string.gsub(override :: string, "\\", "/"))
	end
	local probe = table.clone(env)
	probe.PNET_TESTCACHE = nil
	local t = TestCache.dir(probe, os)
	if t == nil then
		return nil
	end
	return (string.gsub(t, "testcache$", "simcache"))
end

export type Entry = { dir: string, sha: string, seeds: string, phases: number }

function SimCache.encodeEntry(key: string, e: Entry): string
	return table.concat({
		`key {key}`,
		`dir {e.dir}`,
		`sha {e.sha}`,
		`seeds {e.seeds}`,
		`phases {e.phases}`,
	}, "\n") .. "\n"
end

-- nil when the text is not an entry for `key` (a torn write, another key's file).
function SimCache.decodeEntry(key: string, text: string): Entry?
	local f: { [string]: string } = {}
	for _, line in string.split(text, "\n") do
		local k, v = string.match(line, "^(%a+) (.+)$")
		if k and v then
			f[k] = v
		end
	end
	local phases = tonumber(f.phases or "")
	if f.key ~= key or f.dir == nil or f.sha == nil or f.seeds == nil or phases == nil then
		return nil
	end
	return { dir = f.dir, sha = f.sha, seeds = f.seeds, phases = phases :: number }
end

-- An absolute path ("/x", "C:/x", "C:\x") as is, else cwd + "/" + path; forward slashes.
function SimCache.absolute(cwd: string, path: string): string
	local p = string.gsub(path, "\\", "/")
	if string.sub(p, 1, 1) == "/" or string.match(p, "^%a:/") then
		return p
	end
	local c = string.gsub(string.gsub(cwd, "\\", "/"), "/$", "")
	p = string.gsub(p, "^%./", "")
	return `{c}/{p}`
end

-- The pointer file a cache-hit folder holds, and its reading: `logs <dir>` (+ `key <key>`, `sha <sha>`).
function SimCache.encodePointer(key: string, e: Entry): string
	return `logs {e.dir}\nkey {key}\nsha {e.sha}\n`
end

function SimCache.pointerDir(text: string): string?
	return string.match(text, "^logs ([^\n]+)")
end

return SimCache

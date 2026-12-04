--!strict
-- T-160 item 1 (O2): the IO of tests/DefaultHash for tools/check_all and tools/default_hash: the default sweep's
-- SimCache input key now (the same key sim_sweep computes for `sim_sweep <DefaultHash.ARGS> --phases <n>`), the
-- registered sweep with that key (its p0 report hash), and the record file.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local DefaultHash = require("../tests/DefaultHash")
local SimCache = require("../tests/SimCache")
local SimSweep = require("../tests/SimSweep")
local TestCache = require("../tests/TestCache")
local PhaseSweep = require("../tests/PhaseSweep")
local ImpactIO = require("./ImpactIO")

local DefaultHashIO = {}

local function sha256(data: string): string
	return serde.hash("sha256", data)
end

function DefaultHashIO.options(n: number): SimSweep.Options
	local args = table.clone(DefaultHash.ARGS)
	table.insert(args, "--phases")
	table.insert(args, tostring(n))
	local o, err = SimSweep.parseArgs(args)
	assert(o, err)
	return o
end

-- The p0 report hash of a finished sweep folder (or a cache-hit folder's logs), nil if it has none.
function DefaultHashIO.p0Hash(dir: string): string?
	local logs = dir
	local pointer = `{dir}/{SimCache.POINTER}`
	if not fs.isDir(`{dir}/{PhaseSweep.phaseDir(0)}`) and fs.isFile(pointer) then
		logs = SimCache.pointerDir(fs.readFile(pointer)) or dir
	end
	local report = `{logs}/{PhaseSweep.phaseDir(0)}/report.txt`
	if not fs.isFile(report) then
		return nil
	end
	return string.match(fs.readFile(report), "report hash (%x+)")
end

-- The default sweep's keys now (per DefaultHash.PHASES), the manifest, and the registered finished sweep (if any).
function DefaultHashIO.now(): DefaultHash.Now
	local now: DefaultHash.Now = { keys = {}, files = {}, off = nil, found = nil }
	local g = ImpactIO.graph()
	if g == nil then
		now.off = "git ls-files failed"
		return now
	end
	local files, dirs, fwhy = SimCache.inputFiles(g)
	if files == nil or dirs == nil then
		now.off = fwhy
		return now
	end
	local hasher = TestCache.hasher(fs, sha256)
	for _, n in DefaultHash.PHASES do
		local lines, lwhy = SimCache.inputLines(DefaultHashIO.options(n), n, function(path: string): string?
			return if fs.isFile(path) then hasher.hashOf("file", path) else nil
		end)
		if lines == nil then
			now.off = lwhy
			return now
		end
		local key, manifest, kwhy = SimCache.key(lines, files, dirs, hasher.hashOf, sha256)
		if key == nil or manifest == nil then
			now.off = kwhy
			return now
		end
		now.keys[n] = key
		now.files = DefaultHash.filesOf(manifest)
	end
	local store = SimCache.dir(process.env, process.os)
	if store then
		for _, n in DefaultHash.PHASES do
			local key = now.keys[n]
			local path = `{store}/{key}.txt`
			local entry = if fs.isFile(path) then SimCache.decodeEntry(key, fs.readFile(path)) else nil
			local h = if entry then DefaultHashIO.p0Hash(entry.dir) else nil
			if entry and h then
				now.found = { hash = h, phases = n, dir = entry.dir }
				break
			end
		end
	end
	return now
end

function DefaultHashIO.readRecord(): (DefaultHash.Record?, string?)
	if not fs.isFile(DefaultHash.RECORD) then
		return nil, `{DefaultHash.RECORD} missing`
	end
	return DefaultHash.decode(fs.readFile(DefaultHash.RECORD))
end

-- check_all's lines (never throws: a broken gate is a note, not a failed check).
function DefaultHashIO.checkLines(): ({ string }, boolean)
	local ok, res = pcall(function(): DefaultHash.Verdict
		local rec, why = DefaultHashIO.readRecord()
		return DefaultHash.verdict(rec, why, DefaultHashIO.now())
	end)
	if not ok then
		return { `[check_all] default hash: gate error ({res}); tell Coder C (tests/DefaultHash)` }, false
	end
	local v = res :: DefaultHash.Verdict
	return v.lines, v.warn
end

return DefaultHashIO

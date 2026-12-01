--!strict
-- The files of a sweep folder (moved out of tools/sim_sweep for T-123 part 3, so tools/seq_replay reads them the same
-- way): every match log / --metrics-only digest in a sweep's worker folders, one match's digest, and the per seed x
-- phase units of a --phases sweep (tests/PhaseSweep). Same code as before the move.
local fs = require("@lune/fs")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local MatchMetrics = require("../tests/MatchMetrics")
local SimSweep = require("../tests/SimSweep")
local PhaseSweep = require("../tests/PhaseSweep")

local SweepFiles = {}

-- Every match log in `out`'s worker folders, by seed.
function SweepFiles.listLogs(out: string, fps: number): { [number]: string }
	local found: { [number]: string } = {}
	if not fs.isDir(out) then
		return found
	end
	for _, sub in fs.readDir(out) do
		local dir = out .. "/" .. sub
		if fs.isDir(dir) then
			for _, name in fs.readDir(dir) do
				local seed = SimSweep.seedOf(name, fps)
				if seed then
					found[seed] = dir .. "/" .. name
				end
			end
		end
	end
	return found
end

-- T-123 part 3 (0d): every finished match in `out`: its log, else its --metrics-only digest file.
function SweepFiles.listRuns(out: string, fps: number): { [number]: string }
	local found: { [number]: string } = {}
	if not fs.isDir(out) then
		return found
	end
	for _, sub in fs.readDir(out) do
		local dir = out .. "/" .. sub
		if fs.isDir(dir) then
			for _, name in fs.readDir(dir) do
				local seed, isLog = SimSweep.runOf(name, fps)
				if seed and (isLog or found[seed] == nil) then
					found[seed] = dir .. "/" .. name
				end
			end
		end
	end
	return found
end

function SweepFiles.isLogPath(path: string): boolean
	return string.sub(path, -6) == ".jsonl"
end

-- One match's digest from its log or its digest file; (nil, why) if the file is not one.
function SweepFiles.digestOf(path: string): (MatchMetrics.Digest?, string?)
	if SweepFiles.isLogPath(path) then
		return MatchMetrics.digest(MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))), nil
	end
	local d, why = MatchMetrics.parse(fs.readFile(path))
	return d, if d then nil else `{path}: {why}`
end

-- T-123 part 3: a finished match file never changes, so a sweep that reads the units again at every look decodes
-- each file once.
local unitMemo: { [string]: PhaseSweep.Unit } = {}

-- A-088 item 1: the units (one per seed x phase) of a --phases sweep folder for `seeds`; (units, nil) or (nil, reason).
function SweepFiles.phaseUnits(
	dir: string,
	seeds: { number },
	fps: number,
	n: number
): ({ PhaseSweep.Unit }?, string?)
	local units: { PhaseSweep.Unit } = {}
	for k = 0, n - 1 do
		local sub = `{dir}/{PhaseSweep.phaseDir(k)}`
		local found = SweepFiles.listRuns(sub, fps)
		for _, seed in seeds do
			local path = found[seed]
			if not path then
				return nil, `{sub} has no log or digest for seed {seed}`
			end
			local unit = unitMemo[path]
			if unit == nil then
				-- T-123 part 3 (0d): a log or a --metrics-only digest, the same numbers either way.
				local d, why = SweepFiles.digestOf(path)
				if not d then
					return nil, why
				end
				unit = {
					seed = seed,
					phase = k,
					m = PhaseSweep.metricsOf(d),
					crn = d.crn,
				}
				unitMemo[path] = unit
			end
			table.insert(units, unit :: PhaseSweep.Unit)
		end
	end
	return units, nil
end

return SweepFiles

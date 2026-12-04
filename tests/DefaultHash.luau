--!strict
-- T-160 item 1 (O2, docs/handbook/03): the stale-hash gate. `check_all` prints
--   [check_all] default hash: <recorded> -> <now>
-- and warns loudly when they differ, without running a sim: <now> comes from the sim baseline cache (tests/SimCache).
--
-- The default hash = the report hash of the default sweep, `sim_sweep --matches 60 --seed0 8500 --length set` (= phase
-- p0 of any --phases sweep of those seeds; --metrics-only gives the same hash). RECORD (tools/default_hash.txt, written
-- by `lune run tools/default_hash --record`) holds that hash, the sha it was measured at, and the SimCache input key +
-- per-file manifest of the sweep that measured it. check_all computes the input key the default sweep has NOW (for
-- --phases 4, the phase-standard baseline, and --phases 1, tools/default_hash's own run) and:
--   * key = the recorded key            -> `H -> H (sim inputs unchanged)`, no warning;
--   * a registered sweep has the key    -> its p0 report hash is <now>: same = a note to refresh the record,
--                                          different = WARN (the default moved: re-measure on it, state both, O2);
--   * neither                           -> `H -> ?` + WARN: the sim inputs changed (the files named) and nobody has
--                                          measured this tree; run tools/default_hash before stating a hash.
-- No record / no key (store off, dynamic require) -> a note, no warning. Never a failure: check_all goes on.
-- Pure: tools/DefaultHashIO does the IO (keys, store lookup, record file).

local DefaultHash = {}

DefaultHash.RECORD = "tools/default_hash.txt"
-- the default sweep's sim_sweep options; PHASES = the --phases forms whose cached sweeps give its hash (p0)
DefaultHash.ARGS = { "--matches", "60", "--seed0", "8500", "--length", "set" }
DefaultHash.PHASES = { 4, 1 }
DefaultHash.MAX_FILES = 6 -- changed files named in a warning line

export type Record = {
	hash: string,
	sha: string,
	phases: number,
	key: string,
	files: { [string]: string }, -- manifest "f <path>" / "t <dir>" -> content hash
}

export type Found = { hash: string, phases: number, dir: string }

export type Now = {
	keys: { [number]: string }, -- phases n -> the default sweep's input key now
	files: { [string]: string }, -- the manifest now (same shape as Record.files)
	off: string?, -- why there is no key now (nil = keys are set)
	found: Found?, -- a registered sweep with one of `keys`, finished, with a p0 report hash
}

export type Verdict = {
	state: string, -- "same" | "moved" | "unknown" | "refresh" | "norecord" | "off"
	lines: { string },
	warn: boolean,
}

-- The manifest's file lines of a SimCache.key manifest: `f <path> <hash>` / `t <dir> <hash>` -> map.
function DefaultHash.filesOf(manifest: { string }): { [string]: string }
	local out: { [string]: string } = {}
	for _, line in manifest do
		local kind, path, h = string.match(line, "^([ft]) (%S+) (%S+)$")
		if kind and path and h then
			out[`{kind} {path}`] = h :: string
		end
	end
	return out
end

function DefaultHash.encode(r: Record): string
	local out = {
		"# T-160 item 1 (O2): the recorded default hash (tests/DefaultHash). Written by `lune run tools/default_hash --record`;",
		"# update it in the commit that moves the default hash. check_all compares it with the sim cache's current answer.",
		`hash {r.hash}`,
		`sha {r.sha}`,
		`phases {r.phases}`,
		`key {r.key}`,
	}
	local names = {}
	for k in r.files do
		table.insert(names, k)
	end
	table.sort(names)
	for _, k in names do
		table.insert(out, `{k} {r.files[k]}`)
	end
	return table.concat(out, "\n") .. "\n"
end

-- (record, nil) or (nil, why)
function DefaultHash.decode(text: string): (Record?, string?)
	local f: { [string]: string } = {}
	local files: { [string]: string } = {}
	for _, raw in string.split(text, "\n") do
		local line = string.gsub(raw, "\r$", "")
		if string.sub(line, 1, 1) == "#" or line == "" then
			continue
		end
		local kind, path, h = string.match(line, "^([ft]) (%S+) (%S+)$")
		if kind and path and h then
			files[`{kind} {path}`] = h :: string
			continue
		end
		local k, v = string.match(line, "^(%a+) (%S+)$")
		if k == nil or v == nil then
			return nil, `bad line '{line}'`
		end
		f[k :: string] = v :: string
	end
	local phases = tonumber(f.phases or "")
	if f.hash == nil or not string.match(f.hash, "^%x+$") then
		return nil, "no `hash <hex>` line"
	end
	if f.key == nil or not string.match(f.key, "^%x+$") then
		return nil, "no `key <hex>` line"
	end
	if phases == nil or f.sha == nil then
		return nil, "no `phases` / `sha` line"
	end
	return { hash = f.hash, sha = f.sha, phases = phases :: number, key = f.key, files = files }, nil
end

-- The manifest entries that differ: changed / added / removed, sorted.
function DefaultHash.changedFiles(before: { [string]: string }, now: { [string]: string }): { string }
	local out = {}
	for k, h in now do
		local path = string.sub(k, 3) .. (if string.sub(k, 1, 1) == "t" then "/" else "")
		if before[k] == nil then
			table.insert(out, `{path} (new)`)
		elseif before[k] ~= h then
			table.insert(out, path)
		end
	end
	for k in before do
		if now[k] == nil then
			table.insert(out, `{string.sub(k, 3)} (gone)`)
		end
	end
	table.sort(out)
	return out
end

local function fileList(names: { string }): string
	if #names == 0 then
		return "no file in the closure; the sweep's options / phases differ"
	end
	local shown = table.move(names, 1, math.min(#names, DefaultHash.MAX_FILES), 1, {})
	return table.concat(shown, ", ")
		.. (if #names > DefaultHash.MAX_FILES then ` + {#names - DefaultHash.MAX_FILES} more` else "")
end

function DefaultHash.verdict(rec: Record?, recWhy: string?, now: Now): Verdict
	local P = "[check_all] default hash:"
	local W = "[check_all] WARN default hash:"
	if rec == nil then
		return {
			state = "norecord",
			warn = false,
			lines = {
				`{P} no record ({recWhy or DefaultHash.RECORD .. " missing"}); lune run tools/default_hash --record`,
			},
		}
	end
	if now.off then
		return {
			state = "off",
			warn = false,
			lines = { `{P} {rec.hash} (recorded at {rec.sha}) -> ? (no sim input key: {now.off})` },
		}
	end
	if now.keys[rec.phases] == rec.key then
		return {
			state = "same",
			warn = false,
			lines = { `{P} {rec.hash} -> {rec.hash} (sim inputs unchanged since {rec.sha})` },
		}
	end
	local changed = fileList(DefaultHash.changedFiles(rec.files, now.files))
	local found = now.found
	if found and found.hash == rec.hash then
		return {
			state = "refresh",
			warn = false,
			lines = {
				`{P} {rec.hash} -> {found.hash} (sim inputs changed: {changed}; play identical per the cached --phases {found.phases} sweep {found.dir})`,
				`[check_all] note: refresh the record in this commit: lune run tools/default_hash --record (a cache hit, ~1 min)`,
			},
		}
	elseif found then
		return {
			state = "moved",
			warn = true,
			lines = {
				`{W} {rec.hash} -> {found.hash}  !!! THE DEFAULT HASH MOVED !!! (sim inputs changed: {changed}; measured by {found.dir})`,
				`[check_all] WARN default hash: re-run every declared comparison on {found.hash}, state both hashes (rule O2), and record it: lune run tools/default_hash --record`,
			},
		}
	end
	return {
		state = "unknown",
		warn = true,
		lines = {
			`{W} {rec.hash} -> ?  !!! sim inputs changed since {rec.sha} and this tree's default hash is unmeasured: {changed}`,
			`[check_all] WARN default hash: lune run tools/default_hash (60 x set, ~15 min; --record to write it) or sim_sweep --same <a default run> before stating a hash (rule O2)`,
		},
	}
end

return DefaultHash

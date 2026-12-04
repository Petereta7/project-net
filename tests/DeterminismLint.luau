--!strict
-- T-160 item 4 (handbook 11 rule A3): the determinism lint's pure half. tests/DeterminismLint.spec.luau holds the rows
-- and runs it over the real tree; tests/DeterminismAllow.luau is the allow-file (every existing hit, with its reason).
--
-- Scope: every .luau under src/shared/ (shared code runs on both sides and in the sim) plus every non-spec .luau in
-- tools/match_record's static require closure (tests/TestImpact.closure: the sim path, the same files tests/SimCache
-- keys a sweep on: tests/MatchSim, tests/MatchRecord, tools/match_record, the shared modules they reach).
--
-- Rules (counted per file on the source with comments and one-line strings blanked, like tests/ClockLint):
--   everywhere in scope:
--     os.clock / tick( / os.time / os.date / DateTime  wall clocks (a reference like `= os.clock` counts too): game time
--                                                      comes from GameClock, sim time from the sim
--     math.random / Random.new()                       unseeded randomness (Random.new(seed) is fine; it isn't counted)
--     game:<Method>                                    the engine: the sim must not reach it (`game: number` type fields
--                                                      don't count)
--     time( / elapsedTime(                             Roblox's global run clocks (STANDBY, Dec 4: A3's wall clocks the
--                                                      first rules missed); `os.time` / `GameClock.time(` don't count
--     workspace.<x> / workspace:<x>                    the engine through its global (the `game:` rule's blind spot);
--                                                      a `workspace: Workspace` type field doesn't count
--     GetServerTimeNow / DistributedGameTime           the server clocks, read only by GameClock
--   in the sim path only:
--     pairs( / `in next,`                              dictionary iteration with an explicit iterator
--     keyed loop                                       a generalized `for k, v in t do` / `for k in t do` whose first name
--                                                      isn't `_`, `i` or `j` (array index names) and whose iterator isn't
--                                                      ipairs / string.gmatch. Heuristic: the lint can't see a table's
--                                                      type, so an array walked with another index name counts too.
--                                                      Luau's hash order is fixed for the same inserts on the same build,
--                                                      so these don't break today's hash; they can on another Luau build or
--                                                      after an unrelated insert. New ones: sort the keys or walk an array.
-- `next(t) == nil` (an emptiness check) is not iteration and isn't counted.
--
-- An allow entry caps one (file, rule) count; a file over its cap fails with every excess listed. An entry whose file
-- no longer has that rule's hit is stale (fails too, so the list stays honest).

local DeterminismLint = {}

export type Rule = { kind: string, pattern: string, simOnly: boolean }
export type Allow = { file: string, kind: string, max: number, reason: string }
export type Counts = { [string]: number }

DeterminismLint.KEYED = "keyed loop"

-- Patterns run over "\n" .. stripped source. Frontier patterns keep `Stamina.tick(`, `ipairs(` and `x.random` out.
local RULES: { Rule } = {
	{ kind = "os.clock", pattern = "%f[%w_.:]os%.clock%f[^%w_]", simOnly = false },
	{ kind = "tick", pattern = "%f[%w_.:]tick%s*%(", simOnly = false },
	{ kind = "os.time", pattern = "%f[%w_.:]os%.time%f[^%w_]", simOnly = false },
	{ kind = "os.date", pattern = "%f[%w_.:]os%.date%f[^%w_]", simOnly = false },
	{ kind = "DateTime", pattern = "%f[%w_.:]DateTime%f[^%w_]", simOnly = false },
	{ kind = "math.random", pattern = "%f[%w_.:]math%.random", simOnly = false },
	{ kind = "Random.new()", pattern = "%f[%w_.:]Random%.new%s*%(%s*%)", simOnly = false },
	{ kind = "game:", pattern = "%f[%w_.:]game:%a", simOnly = false },
	{ kind = "time()", pattern = "%f[%w_.:]time%s*%(", simOnly = false },
	{ kind = "elapsedTime()", pattern = "%f[%w_.:]elapsedTime%s*%(", simOnly = false },
	{ kind = "workspace", pattern = "%f[%w_.:]workspace[.:]%a", simOnly = false },
	{ kind = "GetServerTimeNow", pattern = "%f[%w_]GetServerTimeNow%f[^%w_]", simOnly = false },
	{ kind = "DistributedGameTime", pattern = "%f[%w_]DistributedGameTime%f[^%w_]", simOnly = false },
	{ kind = "pairs", pattern = "%f[%w_.:]pairs%s*%(", simOnly = true },
	{ kind = "in next", pattern = "%sin%s+next%s*,", simOnly = true },
}

DeterminismLint.RULES = RULES

local INDEX_NAMES = { _ = true, i = true, j = true }

-- Comments out, then one-line string literals (a label like "tick(" is not a call). Same approach as tests/ClockLint:
-- a `--` inside a string would cut the line early (no scanned file has one in a way that hides a hit).
function DeterminismLint.strip(src: string): string
	src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	src = string.gsub(src, "%[(=*)%[.-%]%1%]", '""')
	src = string.gsub(src, "%-%-[^\n]*", "")
	src = string.gsub(src, '"[^"\n]*"', '""')
	src = string.gsub(src, "'[^'\n]*'", "''")
	return (string.gsub(src, "`[^`\n]*`", "``"))
end

-- Generalized loops that walk a table by a named key (see the header).
local function keyedLoops(src: string): number
	local n = 0
	for line in string.gmatch(src, "[^\n]+") do
		local first, iter = string.match(line, "^%s*for%s+([%a_][%w_]*)[^\n]-%sin%s+(.-)%s+do%f[^%w_]")
		if first and iter and not INDEX_NAMES[first] then
			local explicit = string.match(iter, "^i?pairs%s*%(") or string.match(iter, "^next%s*,")
			local text = string.match(iter, "^string%.gmatch%s*%(")
				or string.match(iter, "^[%w_.]+:gmatch%s*%(")
			if not explicit and not text then
				n += 1
			end
		end
	end
	return n
end

-- Hit counts by rule kind for one file (already stripped or not: `strip` is applied here).
function DeterminismLint.scan(src: string, simPath: boolean): Counts
	local s = "\n" .. DeterminismLint.strip(src)
	local out: Counts = {}
	for _, r in DeterminismLint.RULES do
		if simPath or not r.simOnly then
			local n = 0
			for _ in string.gmatch(s, r.pattern) do
				n += 1
			end
			if n > 0 then
				out[r.kind] = n
			end
		end
	end
	if simPath then
		local n = keyedLoops(s)
		if n > 0 then
			out[DeterminismLint.KEYED] = n
		end
	end
	return out
end

-- The files in scope: path -> true when it is on the sim path (gets the iteration rules), false for the rest of
-- src/shared. `closureFiles` = TestImpact.closure(graph, "tools/match_record.luau").files; `all` = every repo path.
function DeterminismLint.scope(all: { string }, closureFiles: { [string]: boolean }): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, p in all do
		if string.sub(p, -5) == ".luau" and not string.find(p, "%.spec%.luau$") then
			if closureFiles[p] then
				out[p] = true
			elseif string.sub(p, 1, 11) == "src/shared/" then
				out[p] = false
			end
		end
	end
	return out
end

-- (over cap lines, stale entry lines, malformed entry lines), each sorted.
function DeterminismLint.check(
	hits: { [string]: Counts },
	allow: { Allow }
): ({ string }, { string }, { string })
	local cap: { [string]: number } = {}
	local bad, stale, malformed = {}, {}, {}
	local kinds: { [string]: boolean } = { [DeterminismLint.KEYED] = true }
	for _, r in DeterminismLint.RULES do
		kinds[r.kind] = true
	end
	for _, a in allow do
		local key = a.file .. " | " .. a.kind
		if not kinds[a.kind] or a.max < 1 or #a.reason < 20 or cap[key] ~= nil then
			table.insert(malformed, `{key}: unknown kind, max < 1, a reason under 20 chars, or listed twice`)
		end
		cap[key] = a.max
		local n = (hits[a.file] or {})[a.kind] or 0
		if n == 0 then
			table.insert(stale, `{key}: no hit any more (delete the entry)`)
		end
	end
	for file, counts in hits do
		for kind, n in counts do
			local m = cap[file .. " | " .. kind] or 0
			if n > m then
				table.insert(bad, `{file}: {n} x {kind} (allowed {m})`)
			end
		end
	end
	table.sort(bad)
	table.sort(stale)
	table.sort(malformed)
	return bad, stale, malformed
end

return DeterminismLint

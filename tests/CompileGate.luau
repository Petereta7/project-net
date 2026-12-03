--!strict
-- T-138 (A-129): the offline gate for Luau's 200-local limit. A function holds at most 200 local registers, and a
-- module's top level is one function, so every top-level local takes one for the rest of the file (locals inside a
-- top-level `do ... end` free theirs at its `end`). Studio refuses a module over the limit ("Out of local registers
-- when trying to allocate X: exceeded limit 200": the module doesn't load), and nothing offline used to compile it.
-- Lune's `luau.compile` is stricter than Studio (it failed BotService at 367b2dc while Studio loaded it), so
-- "Lune compiles it" implies "Studio compiles it".
--
-- The gate: every `src/**/*.luau` compiles, and compiles again with HEADROOM extra top-level locals. The extra locals
-- go first (after any `--!` directive lines), so they are live through the whole top level, inside every top-level
-- `do` block too: the check is "HEADROOM more top-level locals anywhere in the file still compile", which also
-- covers a module whose peak is inside a do block, and a module that ends in `return` (nothing may follow it).
-- Their values are `select("#")`, which the compiler can't fold into a constant (a folded constant local takes no
-- register). tools/compile_gate runs it (check_all + CI); tests/CompileGate.spec.luau holds the rows.
--
-- A-163 (Q-118): since Luau 0.743 (Lune 0.11.2 ships 0.748) a local frees its register after its last use, even
-- inside its block, so never-used extra locals take no register and the gate could not fail. withHeadroom keeps
-- them live: one global store per local (`__headroomKeep = __headroomN`, which reads the register in place and
-- needs no temporary, unlike one call with N arguments) right before the module's final top-level `return`, or at
-- the end of a file without one. So the gate is stricter than Studio's compiler by the locals a module never uses
-- again (Studio frees those; fine), and looser only inside the final `return` expression, where they are dead.

local CompileGate = {}

CompileGate.HEADROOM = 10
CompileGate.HINT = "needs >= 10 top-level locals of headroom under Luau's 200-local limit (A-129); "
	.. "move helpers into a do block / table / module"

export type Compile = (source: string) -> (boolean, string?)
export type Failure = { path: string, kind: "compile" | "headroom", err: string }

-- `source` with `n` non-foldable top-level locals inserted after its leading `--!` directive lines, kept live to the
-- end of the top level (A-163): their uses go right before the last column-0 `return` (stylua puts every top-level
-- statement at column 0 and everything nested deeper), or at the end when there is none.
function CompileGate.withHeadroom(source: string, n: number): string
	if n <= 0 then
		return source
	end
	local lines = string.split(source, "\n")
	local ret = #lines + 1
	for k = #lines, 1, -1 do
		if lines[k] == "return" or string.match(lines[k], "^return[%s%(%{\"']") then
			ret = k
			break
		end
	end
	for i = n, 1, -1 do
		table.insert(lines, ret, `__headroomKeep = __headroom{i}`)
	end
	local at = 1
	while at <= #lines and string.sub(lines[at], 1, 3) == "--!" do
		at += 1
	end
	for i = n, 1, -1 do
		table.insert(lines, at, `local __headroom{i} = select("#")`)
	end
	return table.concat(lines, "\n")
end

-- nil = the file passes the gate.
function CompileGate.check(path: string, source: string, compile: Compile, headroom: number?): Failure?
	local ok, err = compile(source)
	if not ok then
		return { path = path, kind = "compile", err = err or "?" }
	end
	ok, err = compile(CompileGate.withHeadroom(source, headroom or CompileGate.HEADROOM))
	if not ok then
		return { path = path, kind = "headroom", err = err or "?" }
	end
	return nil
end

-- The largest n (0 ... cap) with which the file still compiles; -1 when it doesn't compile as it is.
function CompileGate.maxHeadroom(source: string, compile: Compile, cap: number?): number
	if not (compile(source)) then
		return -1
	end
	local lo, hi = 0, cap or 200 -- lo compiles; find the last n that does (more locals never helps)
	if compile(CompileGate.withHeadroom(source, hi)) then
		return hi
	end
	while hi - lo > 1 do
		local mid = (lo + hi) // 2
		if compile(CompileGate.withHeadroom(source, mid)) then
			lo = mid
		else
			hi = mid
		end
	end
	return lo
end

-- Column-0 `local` lines: a rough size of the top level, to pick the files worth a maxHeadroom report. Not the
-- compiler's count (constants fold, do-block locals are indented), so the gate never decides on it.
function CompileGate.topLevelLocals(source: string): number
	local n = 0
	for _, line in string.split(source, "\n") do
		if string.match(line, "^local[%s%(]") then
			n += 1
		end
	end
	return n
end

local function firstLine(text: string): string
	return (string.gsub(string.split(text, "\n")[1] or "", "%s+$", ""))
end

function CompileGate.message(f: Failure): string
	if f.kind == "compile" then
		return `{f.path}: does not compile: {firstLine(f.err)}`
	end
	return `{f.path}: {CompileGate.HINT} (with {CompileGate.HEADROOM} more: {firstLine(f.err)})`
end

return CompileGate

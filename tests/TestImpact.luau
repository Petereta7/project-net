--!strict
-- T-123 part 2: which specs can a change reach? The pure half of `lune run tools/check_all`'s affected mode
-- (tools/check_all reads git and the files; tests/TestImpact.spec.luau holds the rows).
--
-- The graph covers every .luau file under src/, tests/ and tools/. Its edges come from a light Luau lexer (comments
-- and string contents are skipped, so a fixture's `require(...)` inside a string is not an edge):
--   * `require("./X")` / `require("../src/shared/X")` / `(require :: any)("...")`: resolved like Lune and Roblox do,
--     relative to the requiring file (X.luau, X.lua, X/init.luau). `@lune/...` is external. Transitive.
--   * Rojo-path requires: `script`, `script.Parent`, `game:GetService("S")`, the services by name and `local`
--     aliases of those, then `.Name`, `:WaitForChild("Name")` and `:FindFirstChild("Name")` steps. `script` follows the
--     file system (a folder is its init file); a service step reaches a folder through the Rojo mounts of
--     default.project.json ("ReplicatedStorage.Shared" -> "src/shared"). Transitive.
--   * Path literals: a string that names a repo file or folder ("src/shared/Config.luau", "tests/engine/", the
--     prefix of an interpolated `tests/engine/{mod}.luau`) is a read of that file / folder: a spec that lints a file as
--     text is reached when the file changes. A literal naming a .luau under tests/ or tools/ (with or without the
--     extension, e.g. "tools/check_all" for `lune run`) is treated like a require (it may be run), so it is
--     transitive; any other file or folder is a leaf.
--   * Anything else in `require(...)` (a variable, a concatenation) is dynamic: a spec whose closure holds one always
--     runs, and a changed file holding one forces the full run, unless DYNAMIC_OK lists it with the reason.
--
-- A selection = every changed spec + every spec whose closure reaches a changed file + SMOKE. The full suite runs
-- instead (Selection.full, with the reason) when: a changed guarded file is outside src/ tests/ tools/ (tool configs,
-- *.project.json, .github/**); a changed file has a require the graph can't resolve; the runner, test_all, the commit
-- guard, check_all or this module changed (FULL_FILES); or the selection is over FULL_SHARE of the specs anyway.
-- coord/**, docs/** and *.md changes run nothing on their own (no check reads them) but select a spec that reads them
-- (tests/CoordFiles). CI still runs the whole suite on every push.
local CommitGuard = require("./CommitGuard")
local TestCache = require("./TestCache")

local TestImpact = {}

-- The smoke set (always selected, ~2 s together on the PC): the commit guard's rows, Config's sanity rows, and
-- MatchSim's reproducibility row (one short seeded match twice, the default-hash check every flag-0 claim rests on).
-- `File.spec.luau` = the whole file; `File.spec.luau > test name` = that one test.
TestImpact.SMOKE = {
	"CommitGuard.spec.luau",
	"Config.spec.luau",
	"MatchSim.spec.luau > same seed -> same match (reproducible)",
}

-- A selection above this share of the specs runs the full suite (the split would save little).
TestImpact.FULL_SHARE = 0.6

-- Changing any of these runs everything: they decide what runs and what counts as a pass.
TestImpact.FULL_FILES = {
	"tests/run.luau",
	"tests/Loader.luau",
	"tests/ShardPlan.luau",
	"tests/ShardTimes.luau",
	"tests/TestAll.luau",
	"tests/TestImpact.luau",
	"tests/TestCache.luau",
	"tests/CommitGuard.luau",
	"tests/CheckHost.luau",
	"tools/test_all.luau",
	"tools/check_all.luau",
	"tools/GuardDeps.luau",
	"tools/hook_commit_guard.luau",
}

-- Files whose dynamic require loads nothing a Lune spec runs (path -> why).
TestImpact.DYNAMIC_OK = {
	["src/client/init.client.luau"] = "loads its Controllers at run time in Roblox; no Lune spec requires it",
	["src/server/init.server.luau"] = "loads its Services at run time in Roblox; no Lune spec requires it",
	["src/client/Controllers/InputController.luau"] = "requires Roblox's own PlayerModule (not in the repo)",
	["tests/engine/Boot.luau"] = "Roblox-only engine test loader; EngineParity reads tests/engine/ as text",
	["tests/engine/Runner.luau"] = "Roblox-only engine test runner; EngineParity reads tests/engine/ as text",
	["tests/run.luau"] = "the runner loads every spec by name (a change to it runs everything anyway)",
	["tests/Loader.luau"] = "T-124: the module loader; `@` paths go to Lune's require (a change to it runs everything anyway)",
}

-- Roblox services a Rojo path may start from by name (no `local` alias needed).
local SERVICES = {
	ReplicatedStorage = true,
	ServerScriptService = true,
	ServerStorage = true,
	StarterPlayer = true,
	StarterGui = true,
	Workspace = true,
	Players = true,
}

export type Require = { kind: "string" | "rojo" | "dynamic", text: string }
export type Scan = { requires: { Require }, strings: { string }, interps: { string } }

local function isIdentStart(c: string): boolean
	return string.match(c, "^[%a_]$") ~= nil
end

local function isIdent(c: string): boolean
	return string.match(c, "^[%w_]$") ~= nil
end

-- Index just past a quoted string that opens at i (" or '), and its raw contents.
local function readQuoted(src: string, i: number): (number, string)
	local q = string.sub(src, i, i)
	local j = i + 1
	local n = #src
	while j <= n do
		local c = string.sub(src, j, j)
		if c == "\\" then
			j += 2
		elseif c == q or c == "\n" then
			return j + 1, string.sub(src, i + 1, j - 1)
		else
			j += 1
		end
	end
	return n + 1, string.sub(src, i + 1)
end

-- `[[`, `[==[` ... at i: the index past the closing bracket, or nil when i doesn't open a long bracket.
local function longBracketEnd(src: string, i: number): number?
	local eq = string.match(src, "^%[(=*)%[", i)
	if eq == nil then
		return nil
	end
	local close = "]" .. eq .. "]"
	local _, e = string.find(src, close, i + #eq + 2, true)
	return if e then e + 1 else #src + 1
end

-- An interpolated string at i (backtick): the index past it and the literal text before its first `{`.
local function readInterp(src: string, i: number): (number, string)
	local j = i + 1
	local n = #src
	local prefixEnd: number? = nil
	while j <= n do
		local c = string.sub(src, j, j)
		if c == "\\" then
			j += 2
		elseif c == "`" then
			break
		elseif c == "{" then
			prefixEnd = prefixEnd or (j - 1)
			-- skip the expression, its strings and nested braces
			local depth = 1
			j += 1
			while j <= n and depth > 0 do
				local d = string.sub(src, j, j)
				if d == '"' or d == "'" then
					j = readQuoted(src, j)
				elseif d == "`" then
					j = readInterp(src, j)
				else
					if d == "{" then
						depth += 1
					elseif d == "}" then
						depth -= 1
					end
					j += 1
				end
			end
		else
			j += 1
		end
	end
	return j + 1, string.sub(src, i + 1, (prefixEnd or (j - 1)))
end

-- Past whitespace from i.
local function skipSpace(src: string, i: number): number
	local _, e = string.find(src, "^%s*", i)
	return (e :: number) + 1
end

-- The text between the `(` at i and its matching `)`, and the index past the `)`.
local function readParens(src: string, i: number): (string?, number)
	local depth = 0
	local j = i
	local n = #src
	while j <= n do
		local c = string.sub(src, j, j)
		if c == '"' or c == "'" then
			j = readQuoted(src, j)
		elseif c == "`" then
			j = readInterp(src, j)
		else
			if c == "(" then
				depth += 1
			elseif c == ")" then
				depth -= 1
				if depth == 0 then
					return string.sub(src, i + 1, j - 1), j + 1
				end
			end
			j += 1
		end
	end
	return nil, n + 1
end

local function trim(s: string): string
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- One string literal and nothing else -> its contents.
local function soleString(arg: string): string?
	local a = trim(arg)
	local q = string.sub(a, 1, 1)
	if q ~= '"' and q ~= "'" then
		return nil
	end
	local stop, body = readQuoted(a, 1)
	if stop ~= #a + 1 then
		return nil
	end
	return body
end

-- Every require call and every string literal in a Luau source, outside comments.
function TestImpact.scan(src: string): Scan
	local out: Scan = { requires = {}, strings = {}, interps = {} }
	local i = 1
	local n = #src
	local prevSig = "" -- the last non-space code character before the current token
	while i <= n do
		local c = string.sub(src, i, i)
		if c == "-" and string.sub(src, i + 1, i + 1) == "-" then
			local e = longBracketEnd(src, i + 2)
			if e then
				i = e
			else
				local nl = string.find(src, "\n", i, true)
				i = if nl then nl + 1 else n + 1
			end
		elseif c == "[" and longBracketEnd(src, i) ~= nil then
			i = longBracketEnd(src, i) :: number
			prevSig = "]"
		elseif c == '"' or c == "'" then
			local e, body = readQuoted(src, i)
			table.insert(out.strings, body)
			i = e
			prevSig = c
		elseif c == "`" then
			local e, prefix = readInterp(src, i)
			table.insert(out.interps, prefix)
			i = e
			prevSig = "`"
		elseif isIdentStart(c) then
			local j = i
			while j <= n and isIdent(string.sub(src, j, j)) do
				j += 1
			end
			local word = string.sub(src, i, j - 1)
			if word == "require" and prevSig ~= "." and prevSig ~= ":" then
				local k = skipSpace(src, j)
				if string.sub(src, k, k + 1) == "::" then
					-- `(require :: any)(...)`: past the cast's `)`, to the call's `(`
					local close = string.find(src, ")", k, true)
					k = if close then skipSpace(src, close + 1) else n + 1
				end
				if string.sub(src, k, k) == "(" then
					local arg, after = readParens(src, k)
					if arg ~= nil then
						local s = soleString(arg)
						if s ~= nil then
							table.insert(out.requires, { kind = "string", text = s })
							table.insert(out.strings, s)
						else
							table.insert(out.requires, { kind = "rojo", text = trim(arg) })
						end
						i = after
						prevSig = ")"
						continue
					end
				end
			end
			i = j
			prevSig = "a"
		else
			if not string.match(c, "%s") then
				prevSig = c
			end
			i += 1
		end
	end
	return out
end

-- "a/b/../c/./d" -> "a/c/d"
function TestImpact.normalize(path: string): string
	local parts: { string } = {}
	for _, seg in string.split(CommitGuard.normPath(path), "/") do
		if seg == ".." and #parts > 0 and parts[#parts] ~= ".." then
			table.remove(parts)
		elseif seg ~= "." and seg ~= "" then
			table.insert(parts, seg)
		end
	end
	return table.concat(parts, "/")
end

local function dirOf(path: string): string
	return string.match(path, "^(.*)/[^/]*$") or ""
end

local function join(dir: string, rest: string): string
	return TestImpact.normalize(if dir == "" then rest else `{dir}/{rest}`)
end

export type Tree = {
	files: { [string]: boolean }, -- every file in the repo (tracked + untracked)
	dirs: { [string]: boolean }, -- every folder that holds one of them
	mounts: { [string]: string }, -- Rojo: "ReplicatedStorage.Shared" -> "src/shared"
}

function TestImpact.tree(paths: { string }, mounts: { [string]: string }?): Tree
	local t: Tree = { files = {}, dirs = {}, mounts = mounts or {} }
	for _, p in paths do
		local q = TestImpact.normalize(p)
		t.files[q] = true
		local d = dirOf(q)
		while d ~= "" and not t.dirs[d] do
			t.dirs[d] = true
			d = dirOf(d)
		end
	end
	return t
end

-- The Rojo mounts in a decoded *.project.json: instance path -> folder.
function TestImpact.mounts(project: any): { [string]: string }
	local out: { [string]: string } = {}
	local function walk(node: any, at: { string })
		if type(node) ~= "table" then
			return
		end
		if type(node["$path"]) == "string" and #at > 0 then
			out[table.concat(at, ".")] = TestImpact.normalize(node["$path"])
		end
		for k, v in node do
			if type(k) == "string" and string.sub(k, 1, 1) ~= "$" then
				local next = table.clone(at)
				table.insert(next, k)
				walk(v, next)
			end
		end
	end
	walk(if type(project) == "table" then project.tree else nil, {})
	return out
end

local MODULE_EXT = { ".luau", ".lua", ".server.luau", ".client.luau" }
local INIT_NAMES = { "init.luau", "init.lua", "init.server.luau", "init.client.luau" }

-- A folder's module (its init file), or nil.
local function initOf(t: Tree, dir: string): string?
	for _, name in INIT_NAMES do
		local p = join(dir, name)
		if t.files[p] then
			return p
		end
	end
	return nil
end

-- `require("<spec>")` from `from`: the file, or nil + the path it would have been (so a deleted target still matches).
function TestImpact.resolveString(t: Tree, from: string, spec: string): (string?, string?)
	if string.sub(spec, 1, 1) == "@" then
		return nil, nil -- an alias (@lune/...): outside the repo
	end
	local base = join(dirOf(from), spec)
	for _, ext in { ".luau", ".lua" } do
		if t.files[base .. ext] then
			return base .. ext, nil
		end
	end
	local init = initOf(t, base)
	if init and (string.sub(init, -9) == "init.luau" or string.sub(init, -8) == "init.lua") then
		return init, nil
	end
	return nil, base .. ".luau"
end

-- A Rojo node: a repo folder or file, or a service / instance path not yet mounted.
type Node = { dir: string?, file: string?, virtual: string? }

local function child(t: Tree, node: Node, name: string): Node?
	if node.virtual then
		local path = `{node.virtual}.{name}`
		local mounted = t.mounts[path]
		if mounted then
			return if t.files[mounted] then { file = mounted } else { dir = mounted }
		end
		return { virtual = path }
	end
	local dir = node.dir
	if dir == nil then
		return nil -- a plain ModuleScript file has no children in the repo
	end
	for _, ext in MODULE_EXT do
		local p = join(dir, name .. ext)
		if t.files[p] then
			return { file = p }
		end
	end
	local sub = join(dir, name)
	if t.dirs[sub] then
		return { dir = sub }
	end
	return nil
end

-- The instance a file is: a folder for an init file, else the file.
local function scriptNode(path: string): Node
	local base = string.match(path, "[^/]+$") or ""
	if string.sub(base, 1, 5) == "init." then
		return { dir = dirOf(path) }
	end
	return { file = path }
end

local function parentOf(node: Node): Node?
	if node.file then
		return { dir = dirOf(node.file :: string) }
	end
	if node.dir then
		return { dir = dirOf(node.dir :: string) }
	end
	return nil
end

-- `local X = <expr>` aliases in a source (the last one wins; good enough for module-level service aliases).
local function aliases(src: string): { [string]: string }
	local out: { [string]: string } = {}
	for name, expr in string.gmatch(src, "local%s+([%a_][%w_]*)%s*=%s*([^\n]+)") do
		out[name] = trim((string.gsub(expr, "%-%-.*$", "")))
	end
	return out
end

-- A Rojo-path expression -> a node, following `local` aliases up to `depth` levels.
local function evalChain(
	t: Tree,
	from: string,
	expr: string,
	alias: { [string]: string },
	depth: number
): Node?
	local e = trim((string.gsub(expr, "%s*::%s*[%a_][%w_%.]*%s*$", "")))
	local i = 1
	local node: Node? = nil
	local head = string.match(e, "^[%a_][%w_]*")
	if head == nil then
		return nil
	end
	i = #head + 1
	if head == "script" then
		node = scriptNode(from)
	elseif head == "game" then
		local svc, e2 = string.match(e, "^%s*:%s*GetService%s*%(%s*[\"']([%w_]+)[\"']%s*%)()", i)
		if svc == nil then
			return nil
		end
		node = { virtual = svc }
		i = e2 :: number
	elseif alias[head] and depth > 0 then
		node = evalChain(t, from, alias[head], alias, depth - 1)
	elseif SERVICES[head] then
		node = { virtual = head }
	else
		return nil
	end
	while node ~= nil and i <= #e do
		local name, nextI = string.match(e, "^%s*%.%s*([%a_][%w_]*)()", i)
		if name == nil then
			name, nextI = string.match(e, "^%s*:%s*WaitForChild%s*%(%s*[\"']([^\"']+)[\"'][^%)]*%)()", i)
		end
		if name == nil then
			name, nextI = string.match(e, "^%s*:%s*FindFirstChild%s*%(%s*[\"']([^\"']+)[\"'][^%)]*%)()", i)
		end
		if name == nil then
			return nil
		end
		i = nextI :: number
		if name == "Parent" and not node.virtual then
			node = parentOf(node)
		else
			node = child(t, node, name)
		end
	end
	return node
end

function TestImpact.resolveRojo(t: Tree, from: string, expr: string, src: string?): string?
	local node = evalChain(t, from, expr, aliases(src or ""), 4)
	if node == nil then
		return nil
	end
	if node.file then
		return node.file
	end
	if node.dir then
		return initOf(t, node.dir :: string)
	end
	return nil
end

export type Module = {
	path: string,
	deps: { string }, -- transitive edges: requires + run-able path literals
	reads: { string }, -- leaf file reads
	readDirs: { string }, -- leaf folder reads (any file under it)
	unresolved: { string }, -- require texts the graph can't place
}

local function isGraphFile(p: string): boolean
	local top = string.match(p, "^([^/]+)/")
	return (top == "src" or top == "tests" or top == "tools") and (string.sub(p, -5) == ".luau")
end

-- A path literal -> its file / folder (nil when it names nothing in the repo).
local function literalTarget(t: Tree, lit: string): (string?, "file" | "dir" | "run")
	local p = TestImpact.normalize(lit)
	if p == "" or string.find(lit, "\n", 1, true) then
		return nil, "file"
	end
	local runnable = string.match(p, "^tests/") or string.match(p, "^tools/")
	if t.files[p] then
		return p, if runnable and string.sub(p, -5) == ".luau" then "run" else "file"
	end
	if runnable and t.files[p .. ".luau"] then
		return p .. ".luau", "run"
	end
	if t.dirs[p] then
		return p, "dir"
	end
	return nil, "file"
end

-- One file's edges.
function TestImpact.module(t: Tree, path: string, src: string): Module
	local scan = TestImpact.scan(src)
	local m: Module = { path = path, deps = {}, reads = {}, readDirs = {}, unresolved = {} }
	local seen: { [string]: boolean } = {}
	local function add(list: { string }, p: string)
		if not seen[p] then
			seen[p] = true
			table.insert(list, p)
		end
	end
	for _, r in scan.requires do
		if r.kind == "string" then
			if string.sub(r.text, 1, 1) ~= "@" then
				local file, would = TestImpact.resolveString(t, path, r.text)
				if file then
					add(m.deps, file)
				else
					add(m.deps, would :: string) -- a deleted target still matches the change
					table.insert(m.unresolved, `require("{r.text}")`)
				end
			elseif string.sub(r.text, 1, 6) ~= "@lune/" then
				table.insert(m.unresolved, `require("{r.text}")`)
			end
		else
			local file = TestImpact.resolveRojo(t, path, r.text, src)
			if file then
				add(m.deps, file)
			else
				table.insert(m.unresolved, `require({r.text})`)
			end
		end
	end
	local function literal(lit: string)
		local target, kind = literalTarget(t, lit)
		if target == nil or target == path then
			return
		end
		if kind == "run" then
			add(m.deps, target)
		elseif kind == "dir" then
			add(m.readDirs, target)
		else
			add(m.reads, target)
		end
	end
	for _, s in scan.strings do
		literal(s)
	end
	for _, prefix in scan.interps do
		-- `tests/engine/{mod}.luau`: the folder before the first hole
		local d = string.match(prefix, "^(.*)/[^/]*$")
		if d and d ~= "" then
			literal(d)
		end
	end
	return m
end

export type Graph = { tree: Tree, modules: { [string]: Module }, specs: { string } }

-- `sources`: path -> content for the .luau files under src/ tests/ tools/; `paths`: every repo file.
function TestImpact.graph(
	sources: { [string]: string },
	paths: { string },
	mounts: { [string]: string }?
): Graph
	local t = TestImpact.tree(paths, mounts)
	for p in sources do
		t.files[TestImpact.normalize(p)] = true
	end
	local g: Graph = { tree = t, modules = {}, specs = {} }
	for p, src in sources do
		local q = TestImpact.normalize(p)
		if isGraphFile(q) then
			g.modules[q] = TestImpact.module(t, q, src)
			if string.match(q, "^tests/[^/]+%.spec%.luau$") then
				table.insert(g.specs, q)
			end
		end
	end
	table.sort(g.specs)
	return g
end

export type Closure = { files: { [string]: boolean }, dirs: { string }, dynamic: { string } }

-- Everything a module reaches: its transitive deps, their leaf reads and read folders, and the unlisted dynamic
-- requires among them.
function TestImpact.closure(g: Graph, root: string): Closure
	local c: Closure = { files = {}, dirs = {}, dynamic = {} }
	local stack = { root }
	local visited: { [string]: boolean } = {}
	while #stack > 0 do
		local p = table.remove(stack) :: string
		if visited[p] then
			continue
		end
		visited[p] = true
		c.files[p] = true
		local m = g.modules[p]
		if m == nil then
			continue
		end
		for _, d in m.deps do
			table.insert(stack, d)
		end
		for _, r in m.reads do
			c.files[r] = true
		end
		for _, d in m.readDirs do
			table.insert(c.dirs, d)
		end
		if #m.unresolved > 0 and TestImpact.DYNAMIC_OK[p] == nil then
			table.insert(c.dynamic, `{p}: {m.unresolved[1]}`)
		end
	end
	return c
end

-- Why a closure is reached by the change (nil = it isn't).
local function reachedBy(c: Closure, changed: { string }): string?
	for _, f in changed do
		if c.files[f] then
			return f
		end
		for _, d in c.dirs do
			if string.sub(f, 1, #d + 1) == d .. "/" then
				return `{f} (under {d}/)`
			end
		end
	end
	return nil
end

export type Selection = {
	full: boolean,
	reason: string,
	total: number, -- spec files in the suite
	specs: { string }, -- the selected spec files ("X.spec.luau"), sorted; every spec when full
	why: { [string]: string }, -- spec file -> the first reason it was picked
	lines: { string }, -- the `tests/run --select` file: whole spec files, then smoke single tests
	changed: { string }, -- the changed paths that count (normalized)
}

local function baseName(p: string): string
	return string.match(p, "[^/]+$") or p
end

local function isFullFile(p: string): boolean
	for _, f in TestImpact.FULL_FILES do
		if p == f then
			return true
		end
	end
	return false
end

-- The selection for a change. `changed`: repo-relative paths (any separator), deleted ones included.
function TestImpact.select(g: Graph, changedIn: { string }): Selection
	local changed: { string } = {}
	local seenChanged: { [string]: boolean } = {}
	for _, p in changedIn do
		local q = TestImpact.normalize(p)
		if q ~= "" and not seenChanged[q] then
			seenChanged[q] = true
			table.insert(changed, q)
		end
	end
	table.sort(changed)
	local total = #g.specs
	local function full(reason: string): Selection
		local specs: { string } = {}
		local why: { [string]: string } = {}
		for _, s in g.specs do
			table.insert(specs, baseName(s))
			why[baseName(s)] = "full run"
		end
		return {
			full = true,
			reason = reason,
			total = total,
			specs = specs,
			why = why,
			lines = {},
			changed = changed,
		}
	end

	for _, p in changed do
		local top = string.match(p, "^([^/]+)/")
		local inRoots = top == "src" or top == "tests" or top == "tools"
		if not inRoots and CommitGuard.isGuarded(p) then
			return full(`{p} is outside src/ tests/ tools/`)
		end
		if isFullFile(p) then
			return full(`{p} decides what runs`)
		end
		local m = g.modules[p]
		if m and #m.unresolved > 0 and TestImpact.DYNAMIC_OK[p] == nil then
			return full(`{p}: can't resolve {m.unresolved[1]}`)
		end
	end

	local why: { [string]: string } = {}
	for _, spec in g.specs do
		local name = baseName(spec)
		if seenChanged[spec] then
			why[name] = "changed"
			continue
		end
		local c = TestImpact.closure(g, spec)
		local hit = reachedBy(c, changed)
		if hit then
			why[name] = `reaches {hit}`
		elseif #c.dynamic > 0 then
			why[name] = `dynamic require ({c.dynamic[1]})`
		end
	end
	local specs: { string } = {}
	for name in why do
		table.insert(specs, name)
	end
	table.sort(specs)
	local reached = #specs
	-- the smoke set
	local smokeLines: { string } = {}
	for _, s in TestImpact.SMOKE do
		local file = string.match(s, "^(.-) > ") or s
		if why[file] == nil then
			if file == s then
				why[file] = "smoke"
				table.insert(specs, file)
			else
				table.insert(smokeLines, s)
			end
		end
	end
	table.sort(specs)
	if total > 0 and reached / total > TestImpact.FULL_SHARE then
		return full(`{reached} of {total} specs reached (> {math.floor(TestImpact.FULL_SHARE * 100)} %)`)
	end
	local lines = table.clone(specs)
	for _, s in smokeLines do
		table.insert(lines, s)
	end
	local reason = if reached == 0
		then "no spec reaches the change; smoke only"
		else `{reached} reached by {#changed} changed file(s)`
	return {
		full = false,
		reason = reason,
		total = total,
		specs = specs,
		why = why,
		lines = lines,
		changed = changed,
	}
end

-- T-123 part 2 amendment: the `tests/run --cache` plan for a selection (tests/TestCache): every spec's static closure
-- (files, folders read whole, an unlisted dynamic require = nocache), whether the selection picked it (a full
-- selection picks every spec), and the smoke set.
function TestImpact.cachePlan(g: Graph, s: Selection): TestCache.Plan
	local picked: { [string]: boolean } = {}
	for _, name in s.specs do
		picked[name] = true
	end
	local plan: TestCache.Plan = { specs = {}, smoke = {} }
	for _, spec in g.specs do
		local c = TestImpact.closure(g, spec)
		local files: { string } = {}
		for f in c.files do
			table.insert(files, f)
		end
		table.sort(files)
		local trees = table.clone(c.dirs)
		table.sort(trees)
		plan.specs[baseName(spec)] = {
			selected = s.full or picked[baseName(spec)] == true,
			files = files,
			trees = trees,
			nocache = if #c.dynamic > 0 then `dynamic require ({c.dynamic[1]})` else nil,
		}
	end
	for _, entry in TestImpact.SMOKE do
		local file, name = string.match(entry, "^(.-) > (.+)$")
		if file == nil then
			plan.smoke[entry] = true
		elseif plan.smoke[file :: string] ~= true then
			local names = (plan.smoke[file :: string] or {}) :: { [string]: boolean }
			names[name :: string] = true
			plan.smoke[file :: string] = names
		end
	end
	return plan
end

-- `[check_all] affected: <k> of <n> specs (<reason>)` / `[check_all] full: ...`
function TestImpact.summary(s: Selection): string
	if s.full then
		return `[check_all] full: {s.total} of {s.total} specs ({s.reason})`
	end
	local extra = #s.lines - #s.specs
	local plus = if extra > 0 then ` + {extra} smoke test(s)` else ""
	return `[check_all] affected: {#s.specs} of {s.total} specs{plus} ({s.reason})`
end

return TestImpact

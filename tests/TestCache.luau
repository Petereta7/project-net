--!strict
-- T-123 part 2 amendment (A 3:45 PM PST Nov 30): a content-hash result cache for tests/run, shared by the three clones.
--
-- What a test depends on (its "deps"), recorded when it passes:
--   * GLOBAL_DEPS: the runner, this module, TestImpact (it computes the closures below), the Rojo project and the
--     tool versions (rokit.toml). A change to any of them invalidates every entry.
--   * its spec's static closure from tests/TestImpact (every module the spec reaches through requires and path
--     literals; a literal folder counts as its whole tree). A dynamic `require` hook can't give this: Lune loads a
--     module once per process, so the second spec to require Config never re-enters it. The closure is a superset of
--     what the spec can load, which is all the soundness argument needs.
--   * every `fs.readFile` / `fs.readDir` / `fs.isFile` / `fs.isDir` / `fs.metadata` the spec made while loading and
--     the test made while running (tests/run hands specs and src modules a recording `@lune/fs`; recordingFs below).
--     Reads of a path the same test wrote (or below a folder it wrote into) are its own output, not a dep.
--   A test that runs a process (`process.exec` / `spawn` / `create`), reads outside the repo, sees a file change under
--   it mid-run, is marked `nocache`, or whose spec's closure holds an unlisted dynamic require, is never cached.
--
-- The key = sha256 over (VERSION, the platform (process.os/process.arch, R-194), the test's id, every dep's kind + path +
-- content hash, sorted). Entries:
--   <dir>/deps/<sha(id)>.txt  the test's last recorded dep list (kind + path per line; no hashes)
--   <dir>/ok/<key>            the test passed with exactly these inputs (its run time)
-- Lookup: read the dep list, hash today's contents, look for ok/<key>. Equal keys mean the same files with the same
-- bytes, so the test reads the same things and passes again (Ekstazi). A clone that wrote a different dep list for
-- the same id only causes a miss. A failing test is never cached. Writes go to a temp name and are renamed in.
--
-- The cache dir sits outside the clones so A, B and C share it: $PNET_TESTCACHE, else %LOCALAPPDATA%\ProjectNET\testcache
-- (Windows), else $XDG_CACHE_HOME or ~/.cache + /ProjectNET/testcache. Keys are content hashes, so sharing is safe.
--
-- Which tests run (decide): `--full` / CI never pass a plan, so everything runs and nothing is read. With a plan
-- (tools/check_all's default): a smoke or nocache test always runs; a test with an entry runs unless its key hits
-- ("cached"); a test with no entry runs if TestImpact selected its spec (the change reaches it, or the selection fell
-- back to full) and is "unaffected" otherwise (trusting main's CI, as part 2's selection does).

local TestCache = {}

-- testcache-2 (T-125): entries written by --cache runs between T-124 and the Loader.override restore fix may miss
-- recorded fs reads (Loader.spec cleared tests/run's recording @lune/fs for the specs after it); drop them all.
-- testcache-3 (R-194 part 2): the key gains the platform, so an entry vouches only for the OS / arch that passed it
-- (the store is shared by every clone and process on a machine, and a WSL / VM run may point PNET_TESTCACHE at it).
TestCache.VERSION = "testcache-3"

TestCache.GLOBAL_DEPS = {
	"tests/run.luau",
	"tests/Loader.luau",
	"tests/TestCache.luau",
	"tests/TestImpact.luau",
	"default.project.json",
	"rokit.toml",
}

export type Hash = (data: string) -> string
export type Record = {
	reads: { [string]: boolean }, -- "kind\tpath"
	writes: { string },
	nocache: string?, -- why this record can't be cached
}

function TestCache.newRecord(): Record
	return { reads = {}, writes = {}, nocache = nil }
end

local function slashes(p: string): string
	return (string.gsub(p, "\\", "/"))
end

-- `a/./b/../c/` -> `a/c` (a leading `..` that can't be removed stays). Forward slashes.
function TestCache.normalize(path: string): string
	local out: { string } = {}
	local abs = string.match(slashes(path), "^/") ~= nil
	for _, part in string.split(slashes(path), "/") do
		if part == ".." and #out > 0 and out[#out] ~= ".." then
			table.remove(out)
		elseif part ~= "." and part ~= "" then
			table.insert(out, part)
		end
	end
	return (if abs then "/" else "") .. table.concat(out, "/")
end

local function isAbsolute(p: string): boolean
	return string.match(p, "^/") ~= nil or string.match(p, "^%a:/") ~= nil
end

-- A path as the repo-relative key, or nil when it is outside `cwd` (the repo root). Case-insensitive prefix on
-- Windows drive paths.
function TestCache.repoPath(cwd: string, path: string): string?
	local p = slashes(path)
	if not isAbsolute(p) then
		local n = TestCache.normalize(p)
		if n == ".." or string.sub(n, 1, 3) == "../" then
			return nil
		end
		return n
	end
	local root = TestCache.normalize(cwd)
	local n = TestCache.normalize(p)
	if string.lower(n) == string.lower(root) then
		return ""
	end
	if string.lower(string.sub(n, 1, #root + 1)) == string.lower(root) .. "/" then
		return string.sub(n, #root + 2)
	end
	return nil
end

local function under(path: string, dir: string): boolean
	return path == dir or dir == "" or string.sub(path, 1, #dir + 1) == dir .. "/"
end

function TestCache.addRead(rec: Record, kind: string, path: string)
	rec.reads[`{kind}\t{path}`] = true
end

function TestCache.addWrite(rec: Record, path: string)
	table.insert(rec.writes, path)
end

function TestCache.markNocache(rec: Record, why: string)
	if rec.nocache == nil then
		rec.nocache = why
	end
end

export type Dep = { kind: string, path: string }

-- The test's sorted, de-duplicated deps: the globals, its spec's static closure (`staticFiles` / `staticTrees`), then
-- the load record's and the test record's reads, minus anything either record wrote.
function TestCache.deps(staticFiles: { string }, staticTrees: { string }, load: Record, run: Record): { Dep }
	local writes: { string } = table.clone(load.writes)
	for _, w in run.writes do
		table.insert(writes, w)
	end
	local seen: { [string]: boolean } = {}
	local list: { Dep } = {}
	local function add(kind: string, path: string)
		local k = `{kind}\t{path}`
		if seen[k] then
			return
		end
		for _, w in writes do
			if under(path, w) then
				return
			end
		end
		seen[k] = true
		table.insert(list, { kind = kind, path = path })
	end
	for _, p in TestCache.GLOBAL_DEPS do
		add("file", p)
	end
	for _, p in staticFiles do
		add("file", p)
	end
	for _, p in staticTrees do
		add("tree", p)
	end
	for _, rec in { load, run } do
		for k in rec.reads do
			local kind, path = string.match(k, "^([^\t]+)\t(.*)$")
			add(kind :: string, path :: string)
		end
	end
	table.sort(list, function(a, b)
		if a.path ~= b.path then
			return a.path < b.path
		end
		return a.kind < b.kind
	end)
	return list
end

function TestCache.encodeDeps(id: string, deps: { Dep }): string
	local lines = { `# {TestCache.VERSION} {id}` }
	for _, d in deps do
		table.insert(lines, `{d.kind}\t{d.path}`)
	end
	return table.concat(lines, "\n") .. "\n"
end

-- nil when the text isn't a dep list of this VERSION for this id (a clash or an old format = no entry).
function TestCache.decodeDeps(id: string, text: string): { Dep }?
	local lines = string.split(text, "\n")
	if lines[1] ~= `# {TestCache.VERSION} {id}` then
		return nil
	end
	local list: { Dep } = {}
	for i = 2, #lines do
		local line = lines[i]
		if line ~= "" then
			local kind, path = string.match(line, "^([^\t]+)\t(.*)$")
			if kind == nil then
				return nil
			end
			table.insert(list, { kind = kind :: string, path = path :: string })
		end
	end
	return list
end

-- The platform part of the key (R-194 part 2): `process.os .. "/" .. process.arch`, e.g. "windows/x86_64".
function TestCache.platform(process: any): string
	return `{process.os}/{process.arch}`
end

-- `hashOf(kind, path)` -> the content hash of one dep (nil = can't be read, so no key). `platform` = TestCache.platform:
-- a pass on one OS / arch never vouches for another (R-194: float / libm results may differ between them).
function TestCache.key(
	id: string,
	deps: { Dep },
	hashOf: (kind: string, path: string) -> string?,
	hash: Hash,
	platform: string
): string?
	local parts = { TestCache.VERSION, platform, id }
	for _, d in deps do
		local h = hashOf(d.kind, d.path)
		if h == nil then
			return nil
		end
		table.insert(parts, `{d.kind}\t{d.path}\t{h}`)
	end
	return hash(table.concat(parts, "\n"))
end

export type Decision = "run" | "cached" | "unaffected"
export type DecideIn = {
	smoke: boolean,
	nocache: boolean,
	selected: boolean,
	hasEntry: boolean,
	hit: boolean,
}

function TestCache.decide(d: DecideIn): Decision
	if d.smoke or d.nocache then
		return "run"
	end
	if d.hasEntry then
		return if d.hit then "cached" else "run"
	end
	return if d.selected then "run" else "unaffected"
end

-- The cache dir (see the header). `env` = process.env.
function TestCache.dir(env: { [string]: string? }, os: string): string?
	local override = env.PNET_TESTCACHE
	if override and override ~= "" then
		return slashes(override)
	end
	if os == "windows" and env.LOCALAPPDATA and env.LOCALAPPDATA ~= "" then
		return slashes(env.LOCALAPPDATA :: string) .. "/ProjectNET/testcache"
	end
	local xdg = env.XDG_CACHE_HOME
	if xdg and xdg ~= "" then
		return slashes(xdg) .. "/ProjectNET/testcache"
	end
	local home = env.HOME
	if home and home ~= "" then
		return slashes(home) .. "/.cache/ProjectNET/testcache"
	end
	return nil
end

-- ── The plan (tools/check_all writes it, tests/run --cache reads it) ──────────────────────────────────────────────
-- One block per spec file:
--   spec <X.spec.luau> run|skip        run = TestImpact selected it (or the selection fell back to full)
--   f <path>                           a file of its static closure
--   t <folder>                         a folder its closure reads as a whole (path literal)
--   nocache <why>                      its closure holds an unlisted dynamic require
-- and anywhere: `smoke <X.spec.luau>` / `smoke <X.spec.luau > test name>` (always run).
export type PlanSpec = { selected: boolean, files: { string }, trees: { string }, nocache: string? }
export type Plan = { specs: { [string]: PlanSpec }, smoke: { [string]: true | { [string]: boolean } } }

function TestCache.encodePlan(plan: Plan): string
	local lines: { string } = {}
	local names: { string } = {}
	for name in plan.specs do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		local s = plan.specs[name]
		table.insert(lines, `spec {name} {if s.selected then "run" else "skip"}`)
		for _, f in s.files do
			table.insert(lines, `f {f}`)
		end
		for _, t in s.trees do
			table.insert(lines, `t {t}`)
		end
		if s.nocache then
			table.insert(lines, `nocache {(string.gsub(s.nocache :: string, "\n", " "))}`)
		end
	end
	local smoke: { string } = {}
	for file, v in plan.smoke do
		if v == true then
			table.insert(smoke, `smoke {file}`)
		else
			for name in v :: { [string]: boolean } do
				table.insert(smoke, `smoke {file} > {name}`)
			end
		end
	end
	table.sort(smoke)
	for _, l in smoke do
		table.insert(lines, l)
	end
	return table.concat(lines, "\n") .. "\n"
end

function TestCache.decodePlan(text: string): Plan
	local plan: Plan = { specs = {}, smoke = {} }
	local cur: PlanSpec? = nil
	for _, raw in string.split(text, "\n") do
		local line = (string.gsub(raw, "\r$", ""))
		if line == "" then
			continue
		end
		local tag, rest = string.match(line, "^(%S+) (.*)$")
		assert(tag and rest, `plan: bad line "{line}"`)
		if tag == "spec" then
			local name, mode = string.match(rest :: string, "^(.-) (%a+)$")
			assert(name and (mode == "run" or mode == "skip"), `plan: bad spec line "{line}"`)
			local s: PlanSpec = { selected = mode == "run", files = {}, trees = {}, nocache = nil }
			plan.specs[name :: string] = s
			cur = s
		elseif tag == "smoke" then
			local file, name = string.match(rest :: string, "^(.-) > (.+)$")
			if file == nil then
				plan.smoke[rest :: string] = true
			elseif plan.smoke[file :: string] ~= true then
				local names = (plan.smoke[file :: string] or {}) :: { [string]: boolean }
				names[name :: string] = true
				plan.smoke[file :: string] = names
			end
		else
			local s = cur
			assert(s, `plan: "{line}" before any spec line`)
			if tag == "f" then
				table.insert(s.files, rest :: string)
			elseif tag == "t" then
				table.insert(s.trees, rest :: string)
			elseif tag == "nocache" then
				s.nocache = rest
			else
				error(`plan: unknown line "{line}"`)
			end
		end
	end
	return plan
end

-- ── Recording stand-ins for @lune/fs and @lune/process (Lune's own tables are read-only) ───────────────────────────
-- `sink()` = the record of whatever is running now (a spec loading, a test running) or nil (the runner itself).
-- `onRead(kind, path, contentHashOrNil)` lets tests/run check a file didn't change under the run (nil = no content).

export type Sink = () -> Record?

function TestCache.recordingFs(
	fs: any,
	cwd: string,
	sink: Sink,
	onRead: ((rec: Record, kind: string, path: string, content: string?) -> ())?
): any
	local function read(kind: string, path: string, content: string?)
		local rec = sink()
		if rec == nil then
			return
		end
		local p = TestCache.repoPath(cwd, path)
		if p == nil then
			-- outside the repo: fine if the test wrote it (a temp dir), else not cacheable
			for _, w in rec.writes do
				if under(TestCache.normalize(slashes(path)), w) then
					return
				end
			end
			TestCache.markNocache(rec, `reads {path} outside the repo`)
			return
		end
		TestCache.addRead(rec, kind, p)
		if onRead then
			onRead(rec, kind, p, content)
		end
	end
	local function wrote(path: string)
		local rec = sink()
		if rec == nil then
			return
		end
		local p = TestCache.repoPath(cwd, path) or TestCache.normalize(slashes(path))
		TestCache.addWrite(rec, p)
	end
	local proxy = {}
	proxy.readFile = function(path: string): string
		local content = fs.readFile(path)
		read("file", path, content)
		return content
	end
	proxy.readDir = function(path: string): { string }
		local list = fs.readDir(path)
		read("dir", path, nil)
		return list
	end
	proxy.isFile = function(path: string): boolean
		read("stat", path, nil)
		return fs.isFile(path)
	end
	proxy.isDir = function(path: string): boolean
		read("stat", path, nil)
		return fs.isDir(path)
	end
	proxy.metadata = function(path: string): any
		read("stat", path, nil)
		return fs.metadata(path)
	end
	proxy.writeFile = function(path: string, contents: any)
		wrote(path)
		return fs.writeFile(path, contents)
	end
	proxy.writeDir = function(path: string)
		wrote(path)
		return fs.writeDir(path)
	end
	proxy.removeFile = function(path: string)
		wrote(path)
		return fs.removeFile(path)
	end
	proxy.removeDir = function(path: string)
		wrote(path)
		return fs.removeDir(path)
	end
	proxy.move = function(from: string, to: string, opts: any)
		wrote(from)
		wrote(to)
		return fs.move(from, to, opts)
	end
	proxy.copy = function(from: string, to: string, opts: any)
		read("file", from, nil)
		wrote(to)
		return fs.copy(from, to, opts)
	end
	return setmetatable(proxy, { __index = fs })
end

function TestCache.recordingProcess(process: any, sink: Sink): any
	local function ran(what: string)
		local rec = sink()
		if rec then
			TestCache.markNocache(rec, `runs a process ({what})`)
		end
	end
	local proxy = {}
	for _, name in { "exec", "spawn", "create" } do
		if process[name] ~= nil then
			proxy[name] = function(program: string, ...: any)
				ran(`{name} {program}`)
				return process[name](program, ...)
			end
		end
	end
	return setmetatable(proxy, { __index = process })
end

-- ── Content hashes of deps (memoized per process; the runner passes the real fs) ──────────────────────────────────
-- kind "file": the bytes ("absent" when missing); "dir": the sorted names of a folder; "stat": file / dir / absent;
-- "tree": every file under a folder, path + bytes, sorted.
export type Hasher = {
	hashOf: (kind: string, path: string) -> string?,
	seen: (kind: string, path: string, content: string?) -> boolean, -- false = it changed under the run
}

function TestCache.hasher(fs: any, hash: Hash): Hasher
	local memo: { [string]: string } = {}
	local function stat(path: string): string
		if fs.isFile(path) then
			return "file"
		elseif fs.isDir(path) then
			return "dir"
		end
		return "absent"
	end
	local function compute(kind: string, path: string): string?
		if kind == "file" then
			if not fs.isFile(path) then
				return "absent"
			end
			return hash(fs.readFile(path))
		elseif kind == "dir" then
			if not fs.isDir(path) then
				return "absent"
			end
			local names = fs.readDir(path)
			table.sort(names)
			return hash(table.concat(names, "\n"))
		elseif kind == "stat" then
			return stat(path)
		elseif kind == "tree" then
			if not fs.isDir(path) then
				return stat(path) == "file" and hash(fs.readFile(path)) or "absent"
			end
			local parts: { string } = {}
			local function walk(dir: string)
				local names = fs.readDir(dir)
				table.sort(names)
				for _, n in names do
					local p = `{dir}/{n}`
					if fs.isDir(p) then
						walk(p)
					else
						table.insert(parts, `{p}\t{hash(fs.readFile(p))}`)
					end
				end
			end
			walk(path)
			return hash(table.concat(parts, "\n"))
		end
		return nil
	end
	local h: Hasher = {
		hashOf = function(kind: string, path: string): string?
			local k = `{kind}\t{path}`
			local v = memo[k]
			if v == nil then
				local ok, res = pcall(compute, kind, path)
				if not ok or res == nil then
					return nil
				end
				v = res :: string
				memo[k] = v
			end
			return v
		end,
		seen = function(kind: string, path: string, content: string?): boolean
			if kind ~= "file" or content == nil then
				return true
			end
			local k = `file\t{path}`
			local now = hash(content)
			local before = memo[k]
			if before == nil then
				memo[k] = now
				return true
			end
			return before == now
		end,
	}
	return h
end

-- ── The store ─────────────────────────────────────────────────────────────────────────────────────────────────────
export type Store = {
	entry: (id: string) -> { Dep }?,
	hit: (key: string) -> boolean,
	save: (id: string, deps: { Dep }, key: string, secs: number) -> boolean,
}

function TestCache.store(fs: any, dir: string, hash: Hash): Store
	local function idName(id: string): string
		return string.sub(hash(id), 1, 40)
	end
	local function atomicWrite(path: string, contents: string): boolean
		local tmp = `{path}.{math.random(1, 2 ^ 30)}.tmp`
		local ok = pcall(function()
			fs.writeFile(tmp, contents)
			fs.move(tmp, path, true)
		end)
		if not ok then
			pcall(fs.removeFile, tmp)
		end
		return ok
	end
	local ready = false
	local function ensureDirs(): boolean
		if not ready then
			ready = pcall(function()
				fs.writeDir(`{dir}/deps`)
				fs.writeDir(`{dir}/ok`)
			end)
		end
		return ready
	end
	return {
		entry = function(id: string): { Dep }?
			local path = `{dir}/deps/{idName(id)}.txt`
			local ok, text = pcall(fs.readFile, path)
			if not ok then
				return nil
			end
			return TestCache.decodeDeps(id, text)
		end,
		hit = function(key: string): boolean
			local ok, isFile = pcall(fs.isFile, `{dir}/ok/{key}`)
			return ok and isFile
		end,
		save = function(id: string, deps: { Dep }, key: string, secs: number): boolean
			if not ensureDirs() then
				return false
			end
			-- the result first: a dep list whose result is missing is only a miss
			return atomicWrite(`{dir}/ok/{key}`, string.format("%.3f\n", secs))
				and atomicWrite(`{dir}/deps/{idName(id)}.txt`, TestCache.encodeDeps(id, deps))
		end,
	}
end

return TestCache

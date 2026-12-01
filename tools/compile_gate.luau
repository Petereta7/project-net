--!strict
-- T-138 (A-129): every src/**/*.luau compiles with Lune's luau.compile, and again with 10 more top-level locals
-- (tests/CompileGate). A module past Luau's 200-local limit doesn't load in Studio; this catches it offline.
-- Runs in tools/check_all and CI.
--
-- Usage (repo root): lune run tools/compile_gate [--report <path> ...]
--   prints one line per failing file and exits 1, else a PASS line with the max headroom of the 3 files with the most
--   top-level locals. --report <path>: also print that file's max headroom (any .luau path, e.g. an old copy).
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local CompileGate = require("../tests/CompileGate")

local function compile(source: string): (boolean, string?)
	local ok, err = pcall(luau.compile, source)
	return ok, if ok then nil else tostring(err)
end

local function walk(dir: string, out: { string })
	local names = fs.readDir(dir)
	table.sort(names)
	for _, name in names do
		local path = `{dir}/{name}`
		if fs.isDir(path) then
			walk(path, out)
		elseif string.sub(name, -5) == ".luau" then
			table.insert(out, path)
		end
	end
end

local reports: { string } = {}
local i = 1
while i <= #process.args do
	if process.args[i] == "--report" and process.args[i + 1] then
		table.insert(reports, process.args[i + 1])
		i += 2
	else
		print(`compile_gate: unknown argument {process.args[i]}`)
		print("usage: lune run tools/compile_gate [--report <path> ...]")
		process.exit(2)
	end
end

local files: { string } = {}
walk("src", files)
local failures = 0
local sizes: { { path: string, source: string, n: number } } = {}
for _, path in files do
	local source = fs.readFile(path)
	local f = CompileGate.check(path, source, compile)
	if f then
		failures += 1
		print(`[compile_gate] FAIL {CompileGate.message(f)}`)
	end
	table.insert(sizes, { path = path, source = source, n = CompileGate.topLevelLocals(source) })
end
for _, path in reports do
	print(`[compile_gate] {path}: max headroom {CompileGate.maxHeadroom(fs.readFile(path), compile)}`)
end
if failures > 0 then
	print(`[compile_gate] FAIL: {failures} of {#files} files`)
	process.exit(1)
end
table.sort(sizes, function(a, b)
	return a.n > b.n
end)
local top = {}
for k = 1, math.min(3, #sizes) do
	local s = sizes[k]
	table.insert(top, `{s.path} {CompileGate.maxHeadroom(s.source, compile)}`)
end
print(
	`[compile_gate] PASS: {#files} files compile with {CompileGate.HEADROOM} more top-level locals; max headroom: {table.concat(
		top,
		", "
	)}`
)

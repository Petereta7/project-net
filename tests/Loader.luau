--!strict
-- T-124: the one module loader for src / tests code run under Lune (tests/run, tools/match_record, the sim_sweep
-- workers, every other tool).
--
-- Why: Lune JIT-compiles the modules it loads, but a single `getfenv` / `setfenv` call (how the runner used to put
-- Vector3 / CFrame / … in the globals) marks the environment unsafe, which turns off native code and the fast builtins
-- (math.*, vector ops) for the whole process. Giving a chunk its own `environment` table has the same effect (a fresh
-- table is not a safe environment: a math loop runs ~25x slower than with the default globals, measured on Lune 0.11.1).
-- So this loader keeps every chunk on Lune's own safe globals and hands it what Roblox has and Lune doesn't as **chunk
-- locals**: each module's source gets one line-preserving prefix
--     local require, Vector3, Vector2, CFrame, Color3, Enum, NumberRange, UDim2, UDim = ...;
-- placed after the leading `--!` hot comments, on the same line as the first other line, so every error and
-- debug.info line number is the file's own.
--
-- Semantics kept from Lune's require:
--   * relative paths resolve from the requiring file's folder (`./X`, `../src/shared/X`); `X.luau`, `X.lua`,
--     `X/init.luau`, `X/init.lua` in that order; `@lune/...` (and any other `@` alias) goes to Lune's own require;
--   * one instance per module file per process (the cache key is the repo-relative file path);
--   * a require cycle is an error naming the chain;
--   * errors name the repo-relative file and line (`tests/MatchSim.luau:120: ...`).
-- A chunk that requires this file (tests/Loader) gets this very module, never a second copy.
--
-- Tools: an entry script starts with
--     local Loader = require("../tests/Loader")
--     if Loader.boot() then
--         return
--     end
-- `boot` runs the calling script's own file again through the loader (so its body, and everything it requires, is
-- JIT-compiled with the Roblox types in scope) and returns true; inside that run it returns false and the body goes on.
-- Lune's `require` must not load src / tests modules in the outer run (two instances of one module otherwise).
-- tests/CoordFiles.spec's no-fenv row keeps `getfenv` / `setfenv` out of src/, tests/ and tools/.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any

local Loader = {}

-- T-139: `LUNE_NO_CODEGEN=1` loads every chunk in the interpreter (no native code), the way Roblox runs our modules
-- (no `--!native` in src). Only tools/perf_bench's interpreter rows use it; the default (unset) is native code, as before.
local CODEGEN = process.env.LUNE_NO_CODEGEN ~= "1"

local INJECTED =
	{ "require", "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange", "UDim2", "UDim" }
local PREFIX = "local " .. table.concat(INJECTED, ", ") .. " = ...; "
local EXTENSIONS = { ".luau", ".lua", "/init.luau", "/init.lua" }

local function slashes(p: string): string
	return (string.gsub(p, "\\", "/"))
end

-- "a/b/../c/./d" -> "a/c/d"; keeps a leading "/" or drive ("C:"); leading ".." past the start stay (outside the repo).
function Loader.normalize(path: string): string
	local out: { string } = {}
	local parts = string.split(slashes(path), "/")
	for i, part in parts do
		if part == "." or (part == "" and i > 1) then
			continue
		elseif part == ".." and #out > 0 and out[#out] ~= ".." and out[#out] ~= "" then
			table.remove(out)
		else
			table.insert(out, part)
		end
	end
	return table.concat(out, "/")
end

local function dirname(path: string): string
	local d = string.match(path, "^(.*)/[^/]*$")
	return d or "."
end

-- The repo root: this file is <root>/tests/Loader.luau (debug.info gives the absolute path without the extension).
local SELF_ABS = Loader.normalize(debug.info(1, "s"))
local ROOT = dirname(dirname(SELF_ABS))
local SELF_KEY = "tests/Loader.luau"

-- Absolute (or cwd-relative) path -> repo-relative when it is inside the repo; otherwise unchanged.
local function relative(path: string): string
	local p = Loader.normalize(path)
	local rootSlash = ROOT .. "/"
	if string.lower(string.sub(p, 1, #rootSlash)) == string.lower(rootSlash) then
		return string.sub(p, #rootSlash + 1)
	end
	return p
end

local function onDisk(key: string): string
	return if string.match(key, "^%a:/") or string.sub(key, 1, 1) == "/" then key else ROOT .. "/" .. key
end

-- A module path without its extension (repo-relative or absolute) -> the file's repo-relative key, or nil.
function Loader.resolve(base: string): string?
	local rel = relative(base)
	if string.match(rel, "%.luau?$") and fs.isFile(onDisk(rel)) then
		return rel
	end
	for _, ext in EXTENSIONS do
		if fs.isFile(onDisk(rel .. ext)) then
			return rel .. ext
		end
	end
	return nil
end

-- The prefix goes on the first line that isn't a `--!` hot comment, so `--!strict` / `--!native` stay first and no
-- line moves.
function Loader.prefixed(source: string): string
	local pos = 1
	while string.sub(source, pos, pos + 2) == "--!" do
		local nl = string.find(source, "\n", pos, true)
		if nl == nil then
			return source .. "\n" .. PREFIX -- only hot comments: nothing to run anyway
		end
		pos = nl + 1
	end
	return string.sub(source, 1, pos - 1) .. PREFIX .. string.sub(source, pos)
end

local cache: { [string]: any } = {}
local overrides: { [string]: any } = {}
local loading: { string } = {}
local booted = false

local load: (key: string) -> any

local function requirerFor(key: string): (string) -> any
	local dir = dirname(key)
	return function(path: string): any
		if type(path) ~= "string" then
			error(`require: {key} passed a {typeof(path)}; only string paths work under Lune`, 2)
		end
		if string.sub(path, 1, 1) == "@" then
			local o = overrides[path]
			if o ~= nil then
				return o
			end
			return (require :: any)(path)
		end
		local base = Loader.normalize(dir .. "/" .. path)
		local found = Loader.resolve(base)
		if found == nil then
			error(`require("{path}") from {key}: no module at {base}(.luau | .lua | /init.luau)`, 2)
		end
		return load(found)
	end
end

function load(key: string): any
	if key == SELF_KEY then
		return Loader
	end
	local hit = cache[key]
	if hit ~= nil then
		return hit
	end
	for i, k in loading do
		if k == key then
			local chain = table.move(loading, i, #loading, 1, {})
			table.insert(chain, key)
			error(`require cycle: {table.concat(chain, " -> ")}`, 0)
		end
	end
	local source = fs.readFile(onDisk(key))
	local chunk = luau.load(Loader.prefixed(source), { debugName = "@" .. key, codegenEnabled = CODEGEN })
	table.insert(loading, key)
	local ok, result = pcall(
		chunk,
		requirerFor(key),
		roblox.Vector3,
		roblox.Vector2,
		roblox.CFrame,
		roblox.Color3,
		roblox.Enum,
		roblox.NumberRange,
		roblox.UDim2,
		roblox.UDim
	)
	table.remove(loading)
	if not ok then
		error(result, 0)
	end
	-- Lune caches a module that returns nothing as `true`-ish too; keep one instance either way.
	local value = if result == nil then true else result
	cache[key] = value
	return value
end

-- Require a module by repo-relative (or absolute) path, with or without the extension.
function Loader.require(path: string): any
	local found = Loader.resolve(path)
	if found == nil then
		error(`Loader.require: no module at {path}`, 2)
	end
	return load(found)
end

-- From now on, a module this loader loads that requires `alias` (an `@` path, e.g. "@lune/fs") gets `value` instead
-- (nil = Lune's own again). Modules already loaded keep what they got. tests/run's --cache mode hands every spec
-- its recording @lune/fs / @lune/process this way (T-123 part 2 amendment). Returns the override it replaced, so a
-- caller can put it back (T-125: a spec that cleared it with nil took tests/run's recording tables away from every
-- spec after it).
function Loader.override(alias: string, value: any?): any?
	assert(string.sub(alias, 1, 1) == "@", "Loader.override takes an @ alias")
	local prev = overrides[alias]
	overrides[alias] = value
	return prev
end

-- True inside a booted run (the loader is executing the entry script).
function Loader.active(): boolean
	return booted
end

-- See the header. `script` overrides the caller's own file (tests only).
function Loader.boot(script: string?): boolean
	if booted then
		return false
	end
	local caller = script or debug.info(2, "s")
	local found = Loader.resolve(caller)
	if found == nil then
		error(`Loader.boot: can't find the entry script {caller}`, 2)
	end
	booted = true
	load(found)
	return true
end

return Loader

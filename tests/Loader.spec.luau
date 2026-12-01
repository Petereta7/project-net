--!strict
-- T-124: tests/Loader (the JIT-on module loader every Lune entry point uses) and the no-fenv lint.

local Loader = require("./Loader")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")
local fs = require("@lune/fs")
local luau = require("@lune/luau")

-- Fixture modules are written under .cache/ (gitignored) at run time.
local FIX = ".cache/loader-spec"

local function write(name: string, source: string)
	if not fs.isDir(FIX) then
		fs.writeDir(FIX)
	end
	fs.writeFile(`{FIX}/{name}.luau`, source)
end

-- Every .luau file under a folder, repo-relative.
local function luauFiles(dir: string, out: { string })
	for _, entry in fs.readDir(dir) do
		local p = `{dir}/{entry}`
		if fs.isDir(p) then
			luauFiles(p, out)
		elseif string.match(entry, "%.luau?$") then
			table.insert(out, p)
		end
	end
end

-- The code of a source without its comments (`--` to end of line and `--[[ ]]` blocks); good enough for a lint.
local function code(source: string): string
	local s = string.gsub(source, "%-%-%[(=*)%[.-%]%1%]", "")
	s = string.gsub(s, "%-%-[^\n]*", "")
	return s
end

-- Built from parts so this file doesn't match its own lint.
local FENV = { "get" .. "fenv", "set" .. "fenv" }

local function fenvHits(source: string): { string }
	local hits = {}
	local body = code(source)
	for _, name in FENV do
		if string.find(body, "%f[%w_]" .. name .. "%f[^%w_]") then
			table.insert(hits, name)
		end
	end
	return hits
end

local MATH_LOOP = [[
local t0 = os.clock()
local s = 0
for i = 1, 300000 do
	s += math.sqrt(i) * math.abs(math.sin(i))
end
return os.clock() - t0
]]

return function(test)
	test("no fenv calls (get / set) anywhere in src/, tests/, tools/ (comments do not count)", function()
		local files: { string } = {}
		for _, d in { "src", "tests", "tools" } do
			luauFiles(d, files)
		end
		expect.truthy(#files > 100, `found only {#files} files`)
		local bad: { string } = {}
		for _, f in files do
			local hits = fenvHits(fs.readFile(f))
			if #hits > 0 then
				table.insert(bad, `{f} ({table.concat(hits, ", ")})`)
			end
		end
		expect.equal(table.concat(bad, "; "), "", "calls that turn off the JIT and fastcalls")
	end)

	test("the lint catches a call and skips comments", function()
		expect.equal(#fenvHits("local g = " .. FENV[1] .. "()"), 1)
		expect.equal(#fenvHits(FENV[2] .. "(1, {})"), 1)
		expect.equal(#fenvHits("-- " .. FENV[1] .. "() was here"), 0)
		expect.equal(#fenvHits("--[[ " .. FENV[1] .. "() ]] local x = 1"), 0)
		expect.equal(#fenvHits("local my" .. FENV[1] .. "x = 1"), 0)
	end)

	test("this spec runs inside the loader (tests/run boots through it)", function()
		expect.truthy(Loader.active(), "tests/run must boot through tests/Loader")
		expect.equal(typeof(Vector3.new(1, 2, 3)), "Vector3")
		expect.equal(typeof(CFrame.new()), "CFrame")
	end)

	test(
		"a module required twice is one instance (relative require = Loader.require = the same table)",
		function()
			local a = Loader.require("src/shared/Tune")
			local b = Loader.require("src/shared/Tune.luau")
			expect.truthy(a == Tune, "the spec's require and Loader.require give different instances")
			expect.truthy(a == b, "with / without the extension")
			expect.truthy(
				require("./Loader") == Loader,
				"a chunk requiring tests/Loader gets the running loader"
			)
			write(
				"Count",
				"local n = (_G.__loaderSpecCount or 0) + 1\n_G.__loaderSpecCount = n\nreturn { n = n }\n"
			)
			local before = _G.__loaderSpecCount or 0
			local m1 = Loader.require(`{FIX}/Count`)
			local m2 = Loader.require(`{FIX}/Count`)
			expect.truthy(m1 == m2)
			expect.equal(_G.__loaderSpecCount, before + 1, "the module body ran more than once")
		end
	)

	test("a runtime error names the repo-relative file and its own line (hot comments and all)", function()
		write("BoomLoad", "--!strict\n--!optimize 2\nlocal x = 1\nerror('boom at load ' .. x)\nreturn {}\n")
		local ok, err = pcall(Loader.require, `{FIX}/BoomLoad`)
		expect.equal(ok, false)
		expect.truthy(
			string.find(tostring(err), `{FIX}/BoomLoad.luau:4: boom at load 1`, 1, true) ~= nil,
			tostring(err)
		)
		write("BoomCall", "--!strict\nlocal M = {}\nfunction M.f(t)\n\treturn t.x.y\nend\nreturn M\n")
		local m = Loader.require(`{FIX}/BoomCall`)
		local ok2, err2 = pcall(m.f, {})
		expect.equal(ok2, false)
		expect.truthy(string.find(tostring(err2), `{FIX}/BoomCall.luau:4:`, 1, true) ~= nil, tostring(err2))
		-- a missing module names the path tried and the requiring file
		write("Missing", "return require('./NoSuchModule')\n")
		local ok3, err3 = pcall(Loader.require, `{FIX}/Missing`)
		expect.equal(ok3, false)
		expect.truthy(string.find(tostring(err3), "NoSuchModule", 1, true) ~= nil, tostring(err3))
		expect.truthy(string.find(tostring(err3), `{FIX}/Missing.luau`, 1, true) ~= nil, tostring(err3))
	end)

	test("a require cycle is an error naming the chain", function()
		write("CycA", "return { b = require('./CycB') }\n")
		write("CycB", "return { a = require('./CycA') }\n")
		local ok, err = pcall(Loader.require, `{FIX}/CycA`)
		expect.equal(ok, false)
		expect.truthy(string.find(tostring(err), "require cycle", 1, true) ~= nil, tostring(err))
		expect.truthy(string.find(tostring(err), "CycA.luau -> ", 1, true) ~= nil, tostring(err))
	end)

	test("the prefix keeps hot comments first and moves no line", function()
		local src = "--!strict\n--!native\nlocal a = 1\nreturn a\n"
		local out = Loader.prefixed(src)
		local _, srcLines = string.gsub(src, "\n", "")
		local _, outLines = string.gsub(out, "\n", "")
		expect.equal(outLines, srcLines)
		expect.equal(string.sub(out, 1, 20), "--!strict\n--!native\n")
		expect.truthy(string.find(out, "\nlocal require, Vector3", 1, true) ~= nil)
		expect.equal(string.sub(Loader.prefixed("return 1"), 1, 14), "local require,")
	end)

	test(
		"override: a module loaded after it gets the stand-in for an @ alias; it returns the one it replaced; nil = Lune's",
		function()
			local stand = { tag = "stand-in" }
			write("UsesFs", "return require('@lune/fs')\n")
			write("UsesFs2", "return require('@lune/fs')\n")
			write("UsesFs3", "return require('@lune/fs')\n")
			-- T-125: under `tests/run --cache` an override is already set (the recording fs); put it back, never nil
			local prev = Loader.override("@lune/fs", stand)
			local ok, got = pcall(Loader.require, `{FIX}/UsesFs`)
			local okNil, gotNil = pcall(function()
				Loader.override("@lune/fs", nil)
				return Loader.require(`{FIX}/UsesFs3`)
			end)
			local back = Loader.override("@lune/fs", prev)
			expect.equal(ok, true, tostring(got))
			expect.truthy(got == stand, "the override wasn't used")
			expect.equal(okNil, true, tostring(gotNil))
			expect.truthy(
				gotNil ~= stand and type(gotNil.readFile) == "function",
				"nil didn't give Lune's module"
			)
			expect.equal(back, nil, "override returns the one it replaced (nil after the nil above)")
			expect.truthy(
				Loader.require(`{FIX}/UsesFs2`) == fs,
				"putting the previous override back gives what this spec itself got"
			)
			expect.truthy(
				Loader.require(`{FIX}/UsesFs`) == stand,
				"a loaded module keeps what it got (one instance)"
			)
			expect.throws(function()
				Loader.override("fs", stand)
			end)
		end
	)

	test("normalize / resolve", function()
		expect.equal(Loader.normalize("tests/../src/shared/./Tune"), "src/shared/Tune")
		expect.equal(Loader.normalize("a\\b\\..\\c"), "a/c")
		expect.equal(Loader.normalize("/x/y/../z"), "/x/z")
		expect.equal(Loader.normalize("../a"), "../a")
		expect.equal(Loader.resolve("src/shared/Tune"), "src/shared/Tune.luau")
		expect.equal(Loader.resolve("src/shared/NoSuchThing"), nil)
	end)

	test(
		"modules run with the JIT and fastcalls on (a math loop vs the same loop in an unsafe environment)",
		function()
			write("MathLoop", "return function()\n" .. MATH_LOOP .. "end\n")
			local fast = Loader.require(`{FIX}/MathLoop`) :: () -> number
			-- the pre-T-124 condition: a custom environment table (not a safe env) and no codegen
			local slow =
				luau.load(MATH_LOOP, { debugName = "slow", environment = {}, codegenEnabled = false })
			-- safe environment, interpreter only
			local interp = luau.load(MATH_LOOP, { debugName = "interp", codegenEnabled = false })
			local fastBest, slowBest, interpBest = math.huge, math.huge, math.huge
			for _ = 1, 3 do
				fastBest = math.min(fastBest, fast())
				slowBest = math.min(slowBest, (slow :: any)())
				interpBest = math.min(interpBest, (interp :: any)())
			end
			local text = string.format(
				"loader %.2f ms, safe interpreter %.2f ms, unsafe env %.2f ms",
				fastBest * 1000,
				interpBest * 1000,
				slowBest * 1000
			)
			-- measured ~25x and ~5x on the coders' PC; 3x and 2x are wide margins for a loaded machine
			expect.truthy(slowBest > 3 * fastBest, `fastcalls off? {text}`)
			expect.truthy(interpBest > 2 * fastBest, `JIT off? {text}`)
		end
	)
end

--!strict
-- T-138 (A-129): the 200-local compile gate (tests/CompileGate, tools/compile_gate) on synthetic modules.

local luau = require("@lune/luau")
local CompileGate = require("./CompileGate")
local expect = require("./expect")

local function compile(source: string): (boolean, string?)
	local ok, err = pcall(luau.compile, source)
	return ok, if ok then nil else tostring(err)
end

-- `n` live top-level locals (non-foldable), then an optional do block of `inner` more, then `return M`. Each local is
-- read once at the end of its block (A-163: Luau 0.743+ frees a local's register after its last use, so a local
-- that is never read takes none). `unused`: leave the top-level ones unread (the guard row).
local function module(n: number, inner: number?, unused: boolean?): string
	local lines = { "--!strict", "local M = {}" }
	for i = 1, n - 1 do
		table.insert(lines, `local v{i} = select("#")`)
	end
	if inner then
		table.insert(lines, "do")
		for i = 1, inner do
			table.insert(lines, `\tlocal w{i} = select("#")`)
		end
		for i = 1, inner do
			table.insert(lines, `\tM.w{i} = w{i}`)
		end
		table.insert(lines, "end")
	end
	if not unused then
		for i = 1, n - 1 do
			table.insert(lines, `M.v{i} = v{i}`)
		end
	end
	table.insert(lines, "return M")
	return table.concat(lines, "\n")
end

return function(test)
	test(
		"T-138: a module far under the limit passes; at the limit - 5 it compiles but fails the headroom",
		function()
			expect.equal(CompileGate.check("a.luau", module(150), compile), nil, "150 locals")
			local f = CompileGate.check("b.luau", module(195), compile)
			expect.truthy(f, "195 locals: no 10 of headroom")
			expect.equal((f :: CompileGate.Failure).kind, "headroom", "kind")
			expect.truthy((compile(module(195))), "195 locals compile as they are")
		end
	)

	test("T-138: a module over the limit fails as 'compile' with the compiler's own message", function()
		local f = CompileGate.check("c.luau", module(205), compile) :: CompileGate.Failure
		expect.equal(f.kind, "compile", "kind")
		expect.truthy(string.find(f.err, "exceeded limit 200", 1, true), f.err)
		local msg = CompileGate.message(f)
		expect.truthy(string.find(msg, "c.luau: does not compile", 1, true), msg)
	end)

	test("T-138: the extra locals count inside a top-level do block (a peak there is caught)", function()
		-- 150 + 45 = 195 live at the block's end; after it only 150 (+ M). Locals appended at the end of the
		-- file would see 151 and pass; inserted at the top they see the block's peak.
		local source = module(150, 45)
		expect.truthy((compile(source)), "compiles as it is")
		local f = CompileGate.check("d.luau", source, compile)
		expect.truthy(f, "the do block's peak has no 10 of headroom")
		expect.equal((f :: CompileGate.Failure).kind, "headroom", "kind")
		expect.equal(
			CompileGate.check("e.luau", module(150, 30), compile),
			nil,
			"a 30-local block leaves room"
		)
	end)

	test(
		"T-138: withHeadroom keeps --! directives first and works on a module that ends in return",
		function()
			local out = CompileGate.withHeadroom("--!strict\n--!native\nlocal M = {}\nreturn M", 2)
			local lines = string.split(out, "\n")
			expect.equal(lines[1], "--!strict", "line 1")
			expect.equal(lines[2], "--!native", "line 2")
			expect.equal(lines[3], 'local __headroom1 = select("#")', "line 3")
			expect.equal(lines[4], 'local __headroom2 = select("#")', "line 4")
			expect.equal(lines[5], "local M = {}", "line 5")
			expect.equal(lines[6], "__headroomKeep = __headroom1", "kept live before the return")
			expect.equal(lines[7], "__headroomKeep = __headroom2", "kept live before the return")
			expect.equal(lines[8], "return M", "return stays last")
			expect.equal(#lines, 8, "lines")
			expect.truthy((compile(out)), "compiles")
			expect.equal(CompileGate.withHeadroom("return 1", 0), "return 1", "n = 0 is the source")
			-- the last column-0 return, not a nested one; no return -> the uses go at the end
			local nested = CompileGate.withHeadroom("local function f()\n\treturn 1\nend\nreturn f", 1)
			expect.equal(
				nested,
				'local __headroom1 = select("#")\nlocal function f()\n\treturn 1\nend\n__headroomKeep = __headroom1\nreturn f',
				"nested return"
			)
			expect.equal(
				CompileGate.withHeadroom("print(1)", 1),
				'local __headroom1 = select("#")\nprint(1)\n__headroomKeep = __headroom1',
				"no return"
			)
			expect.truthy(
				(compile(CompileGate.withHeadroom("return {\n\ta = 1,\n}", 3))),
				"multi-line return"
			)
		end
	)

	test(
		"A-163: unused locals past 200 compile (Luau 0.743+ frees them); the same ones kept live don't",
		function()
			-- The guard: if this first half ever fails again (an older compiler), the second half alone is the old gate;
			-- if the second half passes, the gate is blind (its probe locals are no longer counted).
			expect.truthy((compile(module(205, nil, true))), "205 locals, never read: compile")
			local ok, err = compile(module(205))
			expect.equal(ok, false, "205 locals, each read at the end: don't compile")
			expect.truthy(string.find(err or "", "exceeded limit 200", 1, true), err)
			-- withHeadroom's locals count even though the module itself never reads them
			local f = CompileGate.check("g.luau", module(195, nil, true), compile)
			expect.equal(f, nil, "195 unread locals leave room on the new compiler")
			local h = CompileGate.check("h.luau", module(195), compile)
			expect.equal(h and h.kind, "headroom", "195 live locals + 10 kept-live headroom fail")
			expect.equal(CompileGate.maxHeadroom(module(195), compile), 5, "195 live leave 5")
		end
	)

	test("T-138: maxHeadroom is the last n that compiles; -1 for a module that doesn't", function()
		local source = module(150)
		local n = CompileGate.maxHeadroom(source, compile)
		expect.truthy(n >= 40 and n <= 50, `150 locals leave {n}`)
		expect.truthy((compile(CompileGate.withHeadroom(source, n))), "n compiles")
		expect.equal((compile(CompileGate.withHeadroom(source, n + 1))), false, "n + 1 doesn't")
		expect.equal(CompileGate.maxHeadroom(module(205), compile), -1, "over the limit")
		expect.equal(CompileGate.maxHeadroom(module(3), compile, 20), 20, "capped")
	end)

	test("T-138: the headroom message names the file, the limit and A-129", function()
		local f = CompileGate.check("src/x/Big.luau", module(195), compile) :: CompileGate.Failure
		local msg = CompileGate.message(f)
		expect.truthy(string.find(msg, "src/x/Big.luau", 1, true), msg)
		expect.truthy(string.find(msg, "200-local limit (A-129)", 1, true), msg)
		expect.truthy(string.find(msg, "do block / table / module", 1, true), msg)
		expect.equal(string.find(msg, "\n", 1, true), nil, "one line")
	end)

	test("T-138: topLevelLocals counts column-0 locals only", function()
		expect.equal(
			CompileGate.topLevelLocals(
				"local a = 1\nlocal function f()\n\tlocal b = 2\nend\ndo\n\tlocal c\nend"
			),
			2,
			"n"
		)
	end)
end

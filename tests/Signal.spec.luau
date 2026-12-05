--!strict
-- Signal (T-009).
--
-- Mutation notes (STANDBY, Coder C, Dec 5): 27 hand-written mutants of src/shared/Signal.luau, run against every spec that
-- requires it (Signal, UnfreezeOrder). 19 were killed by the old rows; the `mutation:` rows below kill 6 more -> 25 of 27.
-- Two are equivalent: `remove` without `table.remove`, and `remove`'s `if index` as `if not index` (with the index always
-- found, that also never removes). Both only keep a dead handler in the list; Fire skips it (Connected is false), so the
-- only effect is memory, and Lune has no full collectgarbage to see it.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local Signal = require("../src/shared/Signal")
local expect = require("./expect")

-- Signal.luau loaded with its own `warn`, so a row can see what Fire warns (the module's `warn` is the Lune global,
-- which a spec can't replace). A fresh environment is only slow for math loops (Loader.luau); this is one tiny chunk.
local function signalWithWarn(warned: { string }): typeof(Signal)
	local env = {
		warn = function(...: any)
			local parts = {}
			for i = 1, select("#", ...) do
				table.insert(parts, tostring((select(i, ...))))
			end
			table.insert(warned, table.concat(parts, " "))
		end,
		table = table,
		debug = debug,
		xpcall = xpcall,
		error = error,
		type = type,
	}
	local chunk =
		luau.load(fs.readFile("src/shared/Signal.luau"), { debugName = "SignalWarn", environment = env })
	return chunk()
end

return function(test)
	test("Fire passes every argument to every handler, in connection order", function()
		local s = Signal.new() :: Signal.Signal<string, boolean>
		local log = {}
		s:Connect(function(action, isDown)
			table.insert(log, `1:{action}:{isDown}`)
		end)
		s:Connect(function(action, isDown)
			table.insert(log, `2:{action}:{isDown}`)
		end)
		s:Fire("Jump", true)
		expect.equal(table.concat(log, ","), "1:Jump:true,2:Jump:true")
	end)

	test("Disconnect stops delivery and clears Connected", function()
		local s = Signal.new() :: Signal.Signal<number>
		local count = 0
		local conn = s:Connect(function(n)
			count += n
		end)
		expect.truthy(conn.Connected, "connected")
		s:Fire(2)
		conn:Disconnect()
		expect.equal(conn.Connected, false, "disconnected")
		s:Fire(5)
		expect.equal(count, 2)
		conn:Disconnect() -- second Disconnect is harmless
	end)

	test("Once fires a single time", function()
		local s = Signal.new() :: Signal.Signal<()>
		local count = 0
		local conn = s:Once(function()
			count += 1
		end)
		s:Fire()
		s:Fire()
		expect.equal(count, 1)
		expect.equal(conn.Connected, false)
	end)

	test(
		"disconnecting a later handler during Fire skips it; connecting during Fire waits for the next Fire",
		function()
			local s = Signal.new() :: Signal.Signal<()>
			local log = {}
			local second
			s:Connect(function()
				table.insert(log, "a")
				second:Disconnect()
				s:Connect(function()
					table.insert(log, "c")
				end)
			end)
			second = s:Connect(function()
				table.insert(log, "b")
			end)
			s:Fire()
			expect.equal(table.concat(log), "a", "b skipped, c not yet")
			s:DisconnectAll()
			s:Fire()
			expect.equal(table.concat(log), "a", "nothing after DisconnectAll")
		end
	)

	test("a handler error propagates to the caller", function()
		local s = Signal.new() :: Signal.Signal<()>
		s:Connect(function()
			error("boom")
		end)
		expect.throws(function()
			s:Fire()
		end)
	end)

	-- R-156: ActionController's Changed handler threw on every press and Fire stopped there, so CharacterController /
	-- CameraController (connected later) never saw Jump / Dive / ShiftLock.
	test(
		"R-156: a handler that errors doesn't stop later handlers; Fire still raises the first error",
		function()
			local s = Signal.new() :: Signal.Signal<string>
			local log = {}
			s:Connect(function(a)
				table.insert(log, `1:{a}`)
			end)
			s:Connect(function(_a)
				error("boom-first")
			end)
			s:Connect(function(a)
				table.insert(log, `3:{a}`)
			end)
			local ok, err = pcall(function()
				s:Fire("Jump")
			end)
			expect.equal(table.concat(log, ","), "1:Jump,3:Jump", "every handler ran")
			expect.equal(ok, false, "Fire raised")
			expect.truthy(string.find(tostring(err), "boom-first", 1, true) ~= nil, `first error kept: {err}`)
			-- two failing handlers: the first is raised, the rest still run
			local s2 = Signal.new() :: Signal.Signal<>
			local ran = 0
			s2:Connect(function()
				error("e1")
			end)
			s2:Connect(function()
				error("e2")
			end)
			s2:Connect(function()
				ran += 1
			end)
			local ok2, err2 = pcall(function()
				s2:Fire()
			end)
			expect.equal(ok2, false)
			expect.truthy(string.find(tostring(err2), "e1", 1, true) ~= nil, "first error raised")
			expect.equal(ran, 1, "the last handler ran")
		end
	)
	test(
		"R-159: a handler that errors with a table re-raises the same table; later handlers still run",
		function()
			local s = Signal.new() :: Signal.Signal<>
			local value = { code = 1 }
			local ran = 0
			s:Connect(function()
				error(value)
			end)
			s:Connect(function()
				ran += 1
			end)
			local ok, err = pcall(function()
				s:Fire()
			end)
			expect.equal(ok, false, "Fire raised")
			expect.truthy(rawequal(err, value), `same table re-raised (got {tostring(err)})`)
			expect.equal(ran, 1, "the later handler ran")
			-- a string error still carries its traceback
			local s2 = Signal.new() :: Signal.Signal<>
			s2:Connect(function()
				error("r159-string")
			end)
			local ok2, err2 = pcall(function()
				s2:Fire()
			end)
			expect.equal(ok2, false)
			expect.truthy(string.find(tostring(err2), "r159-string", 1, true) ~= nil, "message kept")
			expect.truthy(
				string.find(tostring(err2), string.char(10), 1, true) ~= nil,
				`traceback appended: {err2}`
			)
		end
	)

	test(
		"mutation: Once passes every argument, and runs once even when its handler fires the signal again",
		function()
			local s = Signal.new() :: Signal.Signal<string, number>
			local log = {}
			local refired = false
			s:Once(function(a, n)
				table.insert(log, `{a}:{n}`)
				if not refired then
					-- disconnected before fn runs, so this re-entrant Fire doesn't reach it (fired once only, so a
					-- broken Once logs "again:2" instead of recursing without end)
					refired = true
					s:Fire("again", 2)
				end
			end)
			s:Fire("first", 1)
			expect.equal(table.concat(log, ","), "first:1", "one call, with the arguments")
		end
	)

	test("mutation: a Once handler that errors is still disconnected", function()
		local s = Signal.new() :: Signal.Signal<>
		local count = 0
		local conn = s:Once(function()
			count += 1
			error("once-boom")
		end)
		expect.throws(function()
			s:Fire()
		end)
		expect.equal(conn.Connected, false, "disconnected although fn errored")
		s:Fire() -- must not raise again
		expect.equal(count, 1)
	end)

	test("mutation: DisconnectAll clears Connected on every connection", function()
		local s = Signal.new() :: Signal.Signal<>
		local a = s:Connect(function() end)
		local b = s:Once(function() end)
		s:DisconnectAll()
		expect.equal(a.Connected, false, "Connect")
		expect.equal(b.Connected, false, "Once")
		-- DisconnectAll from inside a Fire: the handlers after it in the snapshot are skipped
		local s2 = Signal.new() :: Signal.Signal<>
		local log = {}
		s2:Connect(function()
			table.insert(log, "a")
			s2:DisconnectAll()
		end)
		s2:Connect(function()
			table.insert(log, "b")
		end)
		s2:Fire()
		expect.equal(table.concat(log), "a", "b skipped")
	end)

	test(
		"mutation: Fire re-raises the first string error unprefixed (level 0), traceback from the handler",
		function()
			local s = Signal.new() :: Signal.Signal<>
			s:Connect(function()
				error("plain-msg", 0)
			end)
			local ok, err = pcall(function()
				s:Fire()
			end)
			expect.equal(ok, false)
			local text = tostring(err)
			expect.equal(string.sub(text, 1, #"plain-msg"), "plain-msg", `no position added in front: {text}`)
			-- debug.traceback level 2: the first frame is the erroring handler (this spec), not Signal's own traceback helper
			local firstFrame = string.split(text, string.char(10))[2] or ""
			expect.truthy(
				string.find(firstFrame, "Signal.spec", 1, true) ~= nil,
				`first frame is the handler: {firstFrame}`
			)
		end
	)

	test("mutation: every error after the first is warned, the first is not", function()
		local warned = {}
		local WarnSignal = signalWithWarn(warned)
		local s = WarnSignal.new() :: Signal.Signal<>
		s:Connect(function()
			error("w-first", 0)
		end)
		s:Connect(function()
			error("w-second", 0)
		end)
		s:Connect(function()
			error("w-third", 0)
		end)
		local ok, err = pcall(function()
			s:Fire()
		end)
		expect.equal(ok, false)
		expect.truthy(string.find(tostring(err), "w-first", 1, true) ~= nil, "the first is raised")
		expect.equal(#warned, 2, "two warnings")
		expect.truthy(string.find(warned[1], "Signal handler error: w-second", 1, true) ~= nil, warned[1])
		expect.truthy(string.find(warned[2], "Signal handler error: w-third", 1, true) ~= nil, warned[2])
		-- one failing handler: raised, nothing warned
		local warned2 = {}
		local s2 = signalWithWarn(warned2).new() :: Signal.Signal<>
		s2:Connect(function()
			error("only", 0)
		end)
		expect.throws(function()
			s2:Fire()
		end)
		expect.equal(#warned2, 0)
	end)
end

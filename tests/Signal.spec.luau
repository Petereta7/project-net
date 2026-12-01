--!strict
-- Signal (T-009).

local Signal = require("../src/shared/Signal")
local expect = require("./expect")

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
end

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
end

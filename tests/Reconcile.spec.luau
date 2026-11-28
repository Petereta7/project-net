--!strict
-- Reconcile (T-017): smoothstep blend from a predicted ball position to the server's.

local Reconcile = require("../src/shared/Reconcile")
local expect = require("./expect")

return function(test)
	test("smoothstep: 0 -> 0, 0.5 -> 0.5, 1 -> 1, clamped outside, flat at both ends", function()
		expect.equal(Reconcile.smoothstep(0), 0, "0")
		expect.equal(Reconcile.smoothstep(0.5), 0.5, "0.5")
		expect.equal(Reconcile.smoothstep(1), 1, "1")
		expect.equal(Reconcile.smoothstep(-3), 0, "below")
		expect.equal(Reconcile.smoothstep(7), 1, "above")
		expect.near(Reconcile.smoothstep(0.25), 0.15625, 1e-12, "0.25")
		local h = 1e-6
		expect.near((Reconcile.smoothstep(h) - Reconcile.smoothstep(0)) / h, 0, 1e-5, "zero slope at 0")
		expect.near((Reconcile.smoothstep(1) - Reconcile.smoothstep(1 - h)) / h, 0, 1e-5, "zero slope at 1")
	end)

	test("weight: elapsed / duration, duration <= 0 snaps", function()
		expect.equal(Reconcile.weight(0.05, 0.1), 0.5, "halfway")
		expect.equal(Reconcile.weight(0.2, 0.1), 1, "done")
		expect.equal(Reconcile.weight(0, 0), 1, "zero duration")
	end)

	test("blend: starts at from, ends at to, monotonic in between", function()
		local from, to = Vector3.new(0, 10, 0), Vector3.new(0.4, 10, 0.3)
		expect.vecNear(Reconcile.blend(from, to, 0, 0.1), from, 1e-6, "start")
		expect.vecNear(Reconcile.blend(from, to, 0.1, 0.1), to, 1e-6, "end")
		expect.vecNear(Reconcile.blend(from, to, 0.05, 0.1), Vector3.new(0.2, 10, 0.15), 1e-6, "middle")
		local last = -1
		for i = 0, 10 do
			local d = (Reconcile.blend(from, to, i / 100, 0.1) - from).Magnitude
			expect.truthy(d >= last, "monotonic")
			last = d
		end
	end)

	test(
		"R-072 offset catch-up: no snap at the start, on the path at the end, shrinking in between",
		function()
			local drawn, pathStart = Vector3.new(3, 12, -1), Vector3.new(-9, 10, 4)
			local offset = Reconcile.offsetFrom(drawn, pathStart)
			expect.vecNear(
				pathStart + Reconcile.offsetAt(offset, 0, 0.1),
				drawn,
				1e-9,
				"start = where it was drawn"
			)
			expect.vecNear(Reconcile.offsetAt(offset, 0.1, 0.1), Vector3.zero, 1e-12, "gone at the end")
			expect.vecNear(Reconcile.offsetAt(offset, 0.3, 0.1), Vector3.zero, 1e-12, "stays gone")
			expect.vecNear(Reconcile.offsetAt(offset, 0.05, 0.1), offset * 0.5, 1e-9, "half at the middle")
			expect.vecNear(Reconcile.offsetAt(offset, 0, 0), Vector3.zero, 1e-12, "zero duration snaps")
			local last = math.huge
			for i = 0, 10 do
				local m = Reconcile.offsetAt(offset, i / 100, 0.1).Magnitude
				expect.truthy(m <= last, "monotonic")
				last = m
			end
		end
	)
end

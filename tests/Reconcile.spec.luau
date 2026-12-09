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

	-- Mutation notes (STANDBY, Coder C, Dec 5): 41 hand-written mutants of src/shared/Reconcile.luau, run against every fast
	-- spec that reaches it (Reconcile, BlockReveal, CornerCatchup, FreezeBodies, FreezePredict, FreezeRemoteBall, ServeTossPredict,
	-- BlockResolve, AnimClockStall, AnimSource). 34 were killed before these rows; the rows below kill 4 of the 7 survivors
	-- (38 of 41).
	-- Equivalent (left alive): splitOffset's normal flipped to (dir.Z, 0, -dir.X), because n · (offset · n) is the same for n and -n;
	-- `m < 1e-6` -> `m <= 1e-6`, because no float32 Vector3 has a horizontal magnitude of exactly 1e-6 as a double.
	-- sideAt's `frames <= 0` -> `frames < 0`: at frames 0 the plain formula floors 1 - frame / 0 = -inf to 0 for every frame >= 1
	-- (the caller counts from 1), so it differs only at frame 0, which is never drawn.
	local function finite(v: Vector3): boolean
		return v.X == v.X
			and v.Y == v.Y
			and v.Z == v.Z
			and math.abs(v.X) < math.huge
			and math.abs(v.Y) < math.huge
			and math.abs(v.Z) < math.huge
	end

	test(
		"mutation: splitOffset with no horizontal direction (zero, straight up, NaN) keeps it all in the plane, no NaN",
		function()
			local offset = Vector3.new(1, 2, 3)
			local nan = 0 / 0
			for _, case in
				{
					{ Vector3.zero, "zero" },
					{ Vector3.new(0, -40, 0), "vertical" },
					{ Vector3.new(nan, 0, nan), "NaN" },
				}
			do
				local along, side = Reconcile.splitOffset(offset, case[1])
				expect.truthy(finite(along) and finite(side), case[2] .. ": finite")
				expect.vecNear(along, offset, 0, case[2] .. ": along = offset")
				expect.vecNear(side, Vector3.zero, 0, case[2] .. ": side = 0")
			end
		end
	)

	test(
		"mutation: splitOffset still splits a steep path with a small horizontal part (gate is 1e-6, not wider)",
		function()
			local along, side = Reconcile.splitOffset(Vector3.new(1, 2, 3), Vector3.new(1e-4, -50, 0))
			expect.vecNear(
				side,
				Vector3.new(0, 0, 3),
				1e-5,
				"sideways = the Z part (normal to an X-going plane)"
			)
			expect.vecNear(along, Vector3.new(1, 2, 0), 1e-5, "along keeps X and Y")
		end
	)

	test("mutation: sideAt with frames <= 0 is gone on every frame (negative frames too)", function()
		local side = Vector3.new(0, 0, 2)
		for _, frames in { 0, -1, -4 } do
			for _, frame in { 1, 2, 5 } do
				local v = Reconcile.sideAt(side, frame, frames)
				expect.truthy(finite(v), "finite")
				expect.vecNear(v, Vector3.zero, 0, `frames {frames} frame {frame}`)
			end
		end
	end)

	test(
		"mutation: splitOffsetAt draws the sideways part by frames, even after the along part is gone",
		function()
			local along, side = Vector3.new(4, 0, 0), Vector3.new(0, 0, 2)
			expect.vecNear(
				Reconcile.splitOffsetAt(along, side, 0, 0.1, 1, 4),
				Vector3.new(4, 0, 1.5),
				1e-9,
				"frame 1 of 4"
			)
			expect.vecNear(
				Reconcile.splitOffsetAt(along, side, 0.2, 0.1, 2, 4),
				Vector3.new(0, 0, 1),
				1e-9,
				"along done, side half"
			)
			expect.vecNear(
				Reconcile.splitOffsetAt(along, side, 0.2, 0.1, 4, 4),
				Vector3.zero,
				1e-9,
				"both gone"
			)
		end
	)
	-- R-243: a payload that isn't our answer while our touch's prediction is pending. Cases x t0 at startAt -2 / -1 /
	-- 0 / +1 / +3 frames at 30 / 60 / 144 fps (class F). keep = the prediction stays drawn; take = "another touch won".
	local KEEP_CASES: { { name: string, ours: boolean, undoable: boolean?, keep: { boolean } } } = {
		-- frames:                                          -2     -1     0      +1     +3
		{ name = "our answer", ours = true, undoable = nil, keep = { false, false, false, false, false } },
		{ name = "undoable event", ours = false, undoable = true, keep = { true, true, true, true, true } },
		{ name = "launch / serve", ours = false, undoable = nil, keep = { true, true, false, false, false } },
		{ name = "another touch", ours = false, undoable = nil, keep = { true, true, false, false, false } },
		{
			name = "undoable = false",
			ours = false,
			undoable = false,
			keep = { true, true, false, false, false },
		},
	}
	local KEEP_FRAMES = { -2, -1, 0, 1, 3 }

	test(
		"R-243 keepPrediction: answer / undoable event / launch / another touch x -2..+3 frames at 30 / 60 / 144",
		function()
			local startAt = 1234.5
			for _, fps in { 30, 60, 144 } do
				for _, c in KEEP_CASES do
					for i, frames in KEEP_FRAMES do
						local t0 = startAt + frames / fps
						expect.equal(
							Reconcile.keepPrediction(c.ours, t0, startAt, c.undoable),
							c.keep[i],
							`{c.name} at {frames} frames, {fps} fps`
						)
					end
				end
			end
		end
	)

	test(
		"R-243 pins: undoable event at +1 frame kept (N1); answer, another touch, launch at +1 frame taken",
		function()
			local startAt, frame = 50, 1 / 60
			expect.truthy(
				Reconcile.keepPrediction(false, startAt + frame, startAt, true),
				"N1: undoable bounce after our press"
			)
			expect.truthy(
				not Reconcile.keepPrediction(true, startAt + frame, startAt, true),
				"our answer is taken"
			)
			expect.truthy(
				not Reconcile.keepPrediction(false, startAt + frame, startAt, nil),
				"another touch won stays"
			)
			-- untrusted field: a non-boolean never holds the prediction
			local junk: any = "true"
			expect.truthy(
				not Reconcile.keepPrediction(false, startAt + frame, startAt, junk),
				"junk undoable"
			)
			-- the same-instant epsilon: t0 a hair before startAt is the same instant (taken)
			expect.truthy(
				not Reconcile.keepPrediction(false, startAt - Reconcile.SAME_TIME_EPSILON / 2, startAt, nil),
				"within epsilon"
			)
		end
	)

	test(
		"R-243 wiring: onTrajectory's pending branch asks keepPrediction; the server links the chain before the broadcast and sends undoable",
		function()
			local fs = require("@lune/fs")
			local renderer = fs.readFile("src/client/Controllers/BallRenderer.luau")
			local ball = fs.readFile("src/server/Services/BallService.luau")
			local fnAt = string.find(renderer, "local function onTrajectory", 1, true) :: number
			local fnEnd = string.find(renderer, "\nend\n", fnAt, true) :: number
			local body = string.sub(renderer, fnAt, fnEnd)
			local call = string.find(
				body,
				"if Reconcile.keepPrediction(isOurAnswer, payload.t0, p.startAt, payload.undoable) then",
				1,
				true
			)
			expect.truthy(call ~= nil, "pending branch calls keepPrediction")
			local auth = string.find(body, "authoritative = track", 1, true)
			expect.truthy(
				auth ~= nil and auth < (call :: number),
				"authoritative is set before the hold (exits blend to it)"
			)
			expect.truthy(
				string.find(renderer, "payload.t0 < p.startAt", 1, true) == nil,
				"no inline test left"
			)

			local tp = string.find(ball, "local function toPayload", 1, true) :: number
			local tpBody = string.sub(ball, tp, string.find(ball, "\nend\n", tp, true) :: number)
			expect.truthy(
				string.find(
					tpBody,
					"undoable = if state.prior ~= nil and state.eventTime ~= nil then true else nil",
					1,
					true
				) ~= nil,
				"toPayload writes undoable"
			)
			local ss = string.find(ball, "\nfunction setState(", 1, true) :: number
			local ssBody = string.sub(ball, ss, string.find(ball, "\nend\n", ss, true) :: number)
			local link = string.find(ssBody, "prior = if chain then chain.prior else nil", 1, true)
			local cast = string.find(ssBody, "broadcast(grade)", 1, true)
			expect.truthy(
				link ~= nil and cast ~= nil and link < cast,
				"setState links prior before it broadcasts"
			)
			for _, ev in { "netTime", "tapeTime" } do
				expect.truthy(
					string.find(ball, `\{ prior = state, eventTime = {ev} \}`, 1, true) ~= nil,
					`{ev} event chained through setState`
				)
			end
			expect.truthy(
				string.find(ball, "{ prior = state, eventTime = time }", 1, true) ~= nil,
				"antenna drop chained through setState"
			)
			expect.truthy(
				string.find(ball, "chainEvent(", 1, true) == nil,
				"no after-the-broadcast chaining left"
			)
		end
	)
end

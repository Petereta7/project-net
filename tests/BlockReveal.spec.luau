--!strict
-- R-062: BlockReveal, how a client draws a server-resolved block (the spike it stopped is in the Block payload).
-- Geometry = BlockResolve.spec: net plane X = 0, the hitter on side A (X < 0), a blocker mid-jump on side B at root
-- (1, ROOT_Y, 0) facing -X, ROOT_Y derived so the box top is at 12.7 (T-127: 9.1). The spike flies +60 studs/s in X
-- at y 11.5 (below the wipe band: a normal block, sent back) from X = -3.35 and enters the box 0.04 s after contact
-- (entry X = -0.95). The server resolves it at contact + 0.066 (bot rewind); the payload reaches the client
-- ~0.05 s later, so the reveal starts at contact + 0.116.

local BlockReveal = require("../src/shared/BlockReveal")
local Config = require("../src/shared/Config")
local Reconcile = require("../src/shared/Reconcile")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 500
local SPEED = 60
local ENTRY_X = -0.2 - Config.Ball.Diameter / 2
local LEAD = 0.04
local START_X = ENTRY_X - SPEED * LEAD
local ARRIVE = T0 + 0.116
local NET_X = 0
local DURATION = Config.Ball.ResolvedBlockBlend
local ROOT_Y = 12.7 - Config.Block.BoxUp - Config.Block.Height / 2

local function spike(): Trajectory.Trajectory
	return Trajectory.new(Vector3.new(START_X, 11.5, 0), Vector3.new(SPEED, 0, 0), T0, nil, 1e-3, 0)
end

local function block(): Trajectory.Trajectory
	local p = Vector3.new(1, ROOT_Y, 0)
	local traj, wipe =
		TouchMath.buildBlock(spike(), T0 + LEAD, CFrame.lookAt(p, p - Vector3.xAxis), 1, 1, "Spike")
	assert(not wipe, "geometry: the spike must meet the hands below the wipe band (a normal block)")
	return traj
end

local function payload(): { [string]: any }
	local s = spike()
	return {
		p0 = s.p0,
		v0 = s.v0,
		t0 = s.t0,
		gravity = s.gravity,
		drag = s.drag,
		kind = "Spike",
		toucher = -3,
		requestTime = T0 - 0.01,
	}
end

local function blockAt(b: Trajectory.Trajectory): (tau: number) -> Vector3
	return function(tau: number): Vector3
		return Trajectory.positionAt(b, tau)
	end
end

type Frame = { pos: Vector3, tau: number, t: number }

-- Frames from the arrival to past the end, at `fps`.
local function frames(r: BlockReveal.Reveal, b: Trajectory.Trajectory, fps: number): { Frame }
	local out = {}
	local n = math.ceil((DURATION + 0.05) * fps)
	for i = 0, n do
		local t = ARRIVE + i / fps
		local pos, tau = BlockReveal.position(r, t, blockAt(b))
		table.insert(out, { pos = pos, tau = tau, t = t })
	end
	return out
end

-- The largest frame step relative to the ball's own speed x dt (the R-062 bound is 1.5). `speedAt(t)` = the speed of
-- the path the ball should be on at real time t (the block path speeds up fast: gravity 108, 36 -> 70 studs/s in 0.5 s).
local function worstStepRatio(fs: { Frame }, speedAt: (t: number) -> number, fps: number): number
	local worst = 0
	for i = 2, #fs do
		local speed = math.max(speedAt(fs[i - 1].t), speedAt(fs[i].t))
		worst = math.max(worst, (fs[i].pos - fs[i - 1].pos).Magnitude / (speed / fps))
	end
	return worst
end

return function(test)
	test = require("./BallTime1")(test, {
		"payload after the net crossing -> blend from the drawn ball onto the block path within the blend time",
	})
	test("spikeFromPayload: a well-formed spike -> its trajectory, kind, hitter, requestTime", function()
		local s = BlockReveal.spikeFromPayload(payload())
		expect.truthy(s, "parsed")
		local sp = s :: BlockReveal.Spike
		expect.vecNear(sp.traj.p0, spike().p0, 1e-9, "p0")
		expect.equal(sp.traj.t0, T0, "t0")
		expect.equal(sp.kind, "Spike", "kind")
		expect.equal(sp.toucher, -3, "toucher")
		expect.equal(sp.requestTime, T0 - 0.01, "requestTime")
		local noRequest = payload()
		noRequest.requestTime = nil
		expect.truthy(BlockReveal.spikeFromPayload(noRequest), "requestTime is optional (Stillpoint pick)")
		local feint = payload()
		feint.kind = "Feint"
		expect.truthy(BlockReveal.spikeFromPayload(feint), "Feint")
		local curved = payload()
		curved.curves = { { amplitude = Vector3.new(0, 0, 0.5), frequency = 2, phase = 0 } }
		expect.truthy(BlockReveal.spikeFromPayload(curved), "lateral curve")
	end)

	test("spikeFromPayload: malformed -> nil (block only), never an error", function()
		local NAN = 0 / 0
		local rows: { { name: string, field: string?, value: any } } = {
			{ name = "p0 NaN", field = "p0", value = Vector3.new(NAN, 0, 0) },
			{ name = "p0 string", field = "p0", value = "x" },
			{ name = "v0 inf", field = "v0", value = Vector3.new(math.huge, 0, 0) },
			{ name = "t0 NaN", field = "t0", value = NAN },
			{ name = "t0 missing", field = "t0", value = nil },
			{ name = "gravity 0", field = "gravity", value = 0 },
			{ name = "drag -1", field = "drag", value = -1 },
			{ name = "kind Set", field = "kind", value = "Set" },
			{ name = "toucher 1.5", field = "toucher", value = 1.5 },
			{ name = "toucher missing", field = "toucher", value = nil },
			{ name = "requestTime NaN", field = "requestTime", value = NAN },
			{ name = "curves string", field = "curves", value = "c" },
			{
				name = "curve vertical",
				field = "curves",
				value = { { amplitude = Vector3.new(0, 1, 0), frequency = 1, phase = 0 } },
			},
			{ name = "curve not a table", field = "curves", value = { 3 } },
		}
		for _, row in rows do
			local p = payload()
			p[row.field :: string] = row.value
			expect.equal(BlockReveal.spikeFromPayload(p), nil, row.name)
		end
		expect.equal(BlockReveal.spikeFromPayload(nil), nil, "nil")
		expect.equal(BlockReveal.spikeFromPayload(7), nil, "number")
		local many = payload()
		local list = {}
		for _ = 1, 9 do
			table.insert(list, { amplitude = Vector3.new(0, 0, 0.1), frequency = 1, phase = 0 })
		end
		many.curves = list
		expect.equal(BlockReveal.spikeFromPayload(many), nil, "too many curves")
	end)

	test(
		"payload before the net crossing -> spike segment (contact -> entry), then the block path",
		function()
			local b = block()
			-- the drawn set ball 1.2 studs past the contact, still on the hitter's side
			local drawn = Vector3.new(START_X + 1.2, 11.7, 0)
			local r = BlockReveal.plan(drawn, spike(), b, ARRIVE, NET_X, DURATION)
			expect.truthy(r.viaSpike, "via the spike")
			expect.equal(r.tau0, T0, "starts at the contact")
			for _, fps in { 60, 144 } do
				local fs = frames(r, b, fps)
				expect.vecNear(fs[1].pos, drawn, 1e-9, `{fps} fps: first frame = the drawn ball (no snap)`)
				local sawSpike, sawBlock, lastTau = false, false, -math.huge
				for _, f in fs do
					expect.truthy(f.tau >= lastTau, `{fps} fps: tau never runs backwards`)
					lastTau = f.tau
					if f.tau < r.entry then
						expect.truthy(not sawBlock, `{fps} fps: spike frames come before block frames`)
						sawSpike = true
					else
						sawBlock = true
					end
					expect.truthy(f.pos.X <= NET_X + 0.3, `{fps} fps: never more than 0.3 stud over the net`)
				end
				expect.truthy(sawSpike and sawBlock, `{fps} fps: spike segment, then block`)
				local last = fs[#fs]
				expect.vecNear(
					last.pos,
					Trajectory.positionAt(b, last.t),
					1e-9,
					`{fps} fps: ends on the block path`
				)
				-- frame steps stay within 2.5 x the spike's speed x dt (the spike plays a little fast while catching up)
				local ratio = worstStepRatio(fs, function(_t: number): number
					return SPEED
				end, fps)
				expect.truthy(ratio <= 2.5, `{fps} fps: no frame jump (got {ratio})`)
			end
		end
	)

	test(
		"payload after the net crossing -> blend from the drawn ball onto the block path within the blend time",
		function()
			local b = block()
			-- Studio @ 951433e: the drawn set was 1.7-1.9 studs past the block contact, over the net
			local drawn = Vector3.new(ENTRY_X + 1.8, 11.8, 0.2)
			local r = BlockReveal.plan(drawn, spike(), b, ARRIVE, NET_X, DURATION)
			expect.truthy(not r.viaSpike, "past the net: no spike replay")
			expect.equal(r.tau0, r.entry, "starts at the entry")
			expect.truthy(DURATION <= 0.3, "blend time")
			for _, fps in { 60, 144 } do
				local fs = frames(r, b, fps)
				expect.vecNear(fs[1].pos, drawn, 1e-9, `{fps} fps: first frame = the drawn ball`)
				for _, f in fs do
					expect.truthy(f.tau >= r.entry, `{fps} fps: block path only`)
					expect.truthy(
						f.pos.X <= drawn.X + 1e-9,
						`{fps} fps: never further over the net than drawn`
					)
					if BlockReveal.done(r, f.t) then
						expect.vecNear(
							f.pos,
							Trajectory.positionAt(b, f.t),
							1e-9,
							`{fps} fps: on the block path when done`
						)
					end
				end
				local ratio = worstStepRatio(fs, function(t: number): number
					return Trajectory.velocityAt(b, t).Magnitude
				end, fps)
				expect.truthy(ratio <= 1.5, `{fps} fps: frame step <= block speed x dt x 1.5 (got {ratio})`)
			end
		end
	)

	test("renderTime: catches up to real time exactly at the end, monotone", function()
		local b = block()
		local r = BlockReveal.plan(Vector3.new(1, 11, 0), spike(), b, ARRIVE, NET_X, DURATION)
		expect.near(BlockReveal.renderTime(r, ARRIVE), r.entry, 1e-9, "starts at the entry")
		expect.near(
			BlockReveal.renderTime(r, ARRIVE + DURATION),
			ARRIVE + DURATION,
			1e-9,
			"real time at the end"
		)
		expect.near(BlockReveal.renderTime(r, ARRIVE + 2), ARRIVE + 2, 1e-9, "real time after")
		expect.truthy(not BlockReveal.done(r, ARRIVE + DURATION * 0.99), "not done before")
		expect.truthy(BlockReveal.done(r, ARRIVE + DURATION), "done at the end")
		expect.near(
			r.offset.Magnitude * (1 - Reconcile.weight(DURATION / 2, DURATION)),
			r.offset.Magnitude / 2,
			1e-9,
			"offset half gone halfway"
		)
	end)

	test("a payload that arrives before the entry (clock skew) never starts in the future", function()
		local b = block()
		local early = T0 + 0.02
		local r = BlockReveal.plan(Vector3.new(1, 11, 0), spike(), b, early, NET_X, DURATION)
		expect.truthy(r.tau0 <= early, "tau0 <= now")
		expect.truthy(r.lag >= 0, "lag >= 0")
	end)
	test("isOwnBlock: the local block check never fires on our own block (reveal or prediction)", function()
		local me = 4668
		expect.equal(BlockReveal.isOwnBlock("Block", me, me), true, "our server-resolved / predicted block")
		expect.equal(BlockReveal.isOwnBlock("Block", 77, me), false, "someone else's block")
		expect.equal(BlockReveal.isOwnBlock("Block", -1, me), false, "a bot's block")
		expect.equal(BlockReveal.isOwnBlock("Spike", me, me), false, "our own spike (not a block)")
		expect.equal(BlockReveal.isOwnBlock("Spike", 77, me), false, "an incoming spike")
		expect.equal(BlockReveal.isOwnBlock("Block", nil, me), false, "no toucher")
		expect.equal(BlockReveal.isOwnBlock(nil, nil, me), false, "no ball drawn")
	end)
end

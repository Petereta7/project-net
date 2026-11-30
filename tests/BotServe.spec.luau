--!strict
-- BotServe (T-102): serve with intent. Seams, the weakest passer, the hitter, honest line risk, the style by depth,
-- mixing + the anti-pattern term, the pass memory, and the Bot.ServeIntent 0 switch (the old serve, pinned).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotServe = require("../src/shared/BotServe")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local MatchSim = require("./MatchSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local SIDE = -1 -- the server is on side A; the receivers on +X
local SPOT = Vector3.new(-(Court.halfLength() + Config.Serve.BaselineGap), STAND, 3)

local function recv(x: number, z: number, extra: { [string]: any }?): BotServe.Receiver
	local r: BotServe.Receiver =
		{ pos = Vector3.new(x, STAND, z), speed = Config.Movement.SprintSpeed, delay = BotLimits.reaction() }
	if extra then
		for k, v in extra do
			(r :: any)[k] = v
		end
	end
	return r
end

-- A receive formation mirrored in Z (index i and i + 1 are twins for odd i).
local function formation(): { BotServe.Receiver }
	return {
		recv(14, 14, { id = 1 }),
		recv(14, -14, { id = 2 }),
		recv(34, 18, { id = 3 }),
		recv(34, -18, { id = 4 }),
		recv(46, 6, { id = 5 }),
		recv(46, -6, { id = 6 }),
	}
end

local function sampler(seed: number): () -> number
	local r = BotBrain.rng(seed)
	return function(): number
		return BotBrain.next(r)
	end
end

-- The receiver that owns `cell` (fastest to it).
local function ownerOf(rs: { BotServe.Receiver }, cell: Vector3): BotServe.Receiver
	local _, _, owner = BotServe.parts(cell, { receivers = rs }, SIDE, 1)
	return owner :: BotServe.Receiver
end

-- Share of `n` choices whose target each receiver owns, by id.
local function ownerShares(view: BotServe.View, n: number, level: number?): { [number]: number }
	local u = sampler(77)
	local out: { [number]: number } = {}
	for _ = 1, n do
		local c = BotServe.choose(u, SIDE, SPOT, BotBrain.netFacing(SIDE), view, level or 1)
		local id = ownerOf(view.receivers, c.target).id :: number
		out[id] = (out[id] or 0) + 1 / n
	end
	return out
end

local function landsOut(contact: Vector3, aim: Vector3, speedPower: number): boolean
	local traj =
		Trajectory.new(contact, TouchMath.spikeVelocity(aim, 1, speedPower), 0, nil, BallSim.feelFor("Spike"))
	local _, p = Trajectory.landing(traj, BallSim.floorContactY())
	return not Court.isIn(p) or p.X * SIDE > 0
end

-- The pre-T-102 serveTask outputs (captured at 54f5938 with the code below the switch): seed, level, style, aim, tossAt.
local PINS = {
	{ 1, 1, "jump", 0.90630781650543213, 0, 0.42261826992034912, 3.1423202635183189 },
	{ 1, 0.5, "jump", 0.91247516870498657, 0, 0.4091322124004364, 3.1423202635183189 },
	{ 123456789, 0.5, "jump", 0.89945524930953979, 0, 0.43701291084289551, 3.0446208478367147 },
	{ 22932, 1, "floater", 0.90630781650543213, 0, 0.42261826992034912, 2.4153019404181295 },
	{ 22932, 0.5, "floater", 0.90231651067733765, 0, 0.43107417225837708, 2.4153019404181295 },
	{ 24926, 0.5, "floater", 0.89942747354507446, 0, 0.43707007169723511, 2.5086046950040428 },
}
local PIN_RECEIVERS = { { 30, 15 }, { 30, -15 }, { 50, 0 }, { 12, 8 }, { 45, -20 }, { 20, -2 } }

return function(test)
	test(
		"Bot.ServeIntent 0: serveTask is the pre-T-102 serve exactly (pinned draws), with or without an intent view",
		function()
			local defs = {}
			for _, p in PIN_RECEIVERS do
				table.insert(defs, {
					pos = Vector3.new(p[1], STAND, p[2]),
					speed = Config.Movement.SprintSpeed,
					delay = BotLimits.reaction(),
				})
			end
			expect.equal(
				Tune.get("Bot.ServeIntent"),
				0,
				"the default stays off until the call sites are wired"
			)
			for _, pin in PINS do
				for _, intent in { false, true } do
					local view = if intent then { receivers = formation() } else nil
					local t = Tune.withOverrides({ ["Bot.ServeIntent"] = 0 }, function()
						return BotBrain.serveTask(
							BotBrain.rng(pin[1] :: number),
							SIDE,
							2,
							SPOT,
							defs,
							pin[2] :: number,
							view
						)
					end)
					local a = t.aim :: Vector3
					local tag = `seed {pin[1]} level {pin[2]}`
					expect.equal(t.style, pin[3], tag)
					expect.equal(a.X, pin[4], tag)
					expect.equal(a.Y, pin[5], tag)
					expect.equal(a.Z, pin[6], tag)
					expect.equal(t.tossAt, pin[7], tag)
				end
			end
		end
	)

	test("Bot.ServeIntent 1: a deterministic task, floaters land in, both styles appear", function()
		local defs = {}
		for _, r in formation() do
			table.insert(defs, { pos = r.pos, speed = r.speed, delay = r.delay })
		end
		local styles: { [string]: number } = {}
		Tune.withOverrides({ ["Bot.ServeIntent"] = 1 }, function()
			local facing = BotBrain.netFacing(SIDE)
			local contact = TouchMath.serveHand(CFrame.lookAt(SPOT, SPOT + facing), 1)
			for seed = 1, 60 do
				local a = BotBrain.serveTask(BotBrain.rng(seed * 7919), SIDE, 2, SPOT, defs, 1)
				local b = BotBrain.serveTask(BotBrain.rng(seed * 7919), SIDE, 2, SPOT, defs, 1)
				expect.equal(a.aim, b.aim, "same seed, same aim")
				expect.equal(a.style, b.style)
				expect.equal(a.kind, "serve")
				expect.equal(a.targetSide, -SIDE)
				local target = TouchMath.serveTarget(contact, a.aim :: Vector3, facing, SIDE, 1)
				expect.truthy(Court.isIn(target) and target.X > 0, `in: {target}`)
				styles[a.style :: string] = (styles[a.style :: string] or 0) + 1
			end
		end)
		expect.truthy((styles.jump or 0) > 0 and (styles.floater or 0) > 0, "both styles")
	end)

	test(
		"T-102 part 3: BotServe.uses reads Bot.ServeIntentParts' bits, only with Bot.ServeIntent on",
		function()
			expect.equal(Tune.get("Bot.ServeIntentParts"), 7, "the default = all parts (the part 2 on hash)")
			for mask = 0, 15 do
				for _, on in { 0, 1 } do
					Tune.withOverrides(
						{ ["Bot.ServeIntent"] = on, ["Bot.ServeIntentParts"] = mask },
						function()
							local tag = `intent {on} parts {mask}`
							expect.equal(BotServe.uses("style"), on == 1 and mask % 2 == 1, tag)
							expect.equal(
								BotServe.uses("float"),
								on == 1 and math.floor(mask / 2) % 2 == 1,
								tag
							)
							expect.equal(
								BotServe.uses("jump"),
								on == 1 and math.floor(mask / 4) % 2 == 1,
								tag
							)
							expect.equal(
								BotServe.uses("jitter"),
								on == 1 and math.floor(mask / 8) % 2 == 1,
								tag
							)
						end
					)
				end
			end
		end
	)

	test(
		"T-102 part 3 arms: parts 7 = the full intent, style only = T-083's aim + pJump, floater aim only = T-083's coin + BotServe's aim, jump only = the old serveTask",
		function()
			local defs = {}
			for _, r in formation() do
				table.insert(defs, { pos = r.pos, speed = r.speed, delay = r.delay })
			end
			local view = { receivers = formation() }
			local pj = BotServe.pJump(view, SIDE)
			local function task(intent: number, parts: number, seed: number)
				return Tune.withOverrides(
					{ ["Bot.ServeIntent"] = intent, ["Bot.ServeIntentParts"] = parts },
					function()
						return BotBrain.serveTask(BotBrain.rng(seed), SIDE, 2, SPOT, defs, 0.8, view)
					end
				)
			end
			local jumps, floatDiffers = 0, 0
			for i = 1, 80 do
				local seed = i * 7919 -- spread seeds: small seeds' first draws sit near 0
				local off = task(0, 7, seed)
				local full = task(1, 7, seed)
				-- parts 7 is the part 2 code: the same task as BotServe.choose on the same draws.
				local choice = BotServe.choose(sampler(seed), SIDE, SPOT, BotBrain.netFacing(SIDE), view, 0.8)
				expect.equal(full.style, choice.style, `full style {seed}`)
				expect.equal(full.aim, choice.aim, `full aim {seed}`)
				-- the jump aim alone changes nothing in the serve task.
				local jumpOnly = task(1, 4, seed)
				expect.equal(jumpOnly.style, off.style, `jump-only style {seed}`)
				expect.equal(jumpOnly.aim, off.aim, `jump-only aim {seed}`)
				expect.equal(jumpOnly.tossAt, off.tossAt)
				-- the style alone: T-083's seam aim (same draws), the style from pJump on the first draw.
				local styleOnly = task(1, 1, seed)
				expect.equal(styleOnly.aim, off.aim, `style-only aim {seed}`)
				local first = BotBrain.next(BotBrain.rng(seed))
				expect.equal(
					styleOnly.style,
					if first < pj then "jump" else "floater",
					`style-only style {seed}`
				)
				if styleOnly.style == "jump" then
					jumps += 1
				end
				-- the floater aim alone: T-083's coin (same first draw as off), BotServe's aim.
				local floatOnly = task(1, 2, seed)
				expect.equal(floatOnly.style, off.style, `float-only style {seed}`)
				if floatOnly.aim ~= off.aim then
					floatDiffers += 1
				end
			end
			expect.truthy(math.abs(jumps / 80 - pj) < 0.2, `style-only jump share {jumps / 80} vs pJump {pj}`)
			expect.truthy(floatDiffers >= 60, `float-only aims differ from T-083's: {floatDiffers} / 80`)
		end
	)

	test(
		"T-102 part 3 step 2b (Q-046): bit 8 = T-083's aim + the intent floater's yaw error; with the floater aim on it changes nothing",
		function()
			local defs = {}
			for _, r in formation() do
				table.insert(defs, { pos = r.pos, speed = r.speed, delay = r.delay })
			end
			local view = { receivers = formation() }
			local function task(intent: number, parts: number, seed: number, level: number)
				return Tune.withOverrides(
					{ ["Bot.ServeIntent"] = intent, ["Bot.ServeIntentParts"] = parts },
					function()
						return BotBrain.serveTask(BotBrain.rng(seed), SIDE, 2, SPOT, defs, level, view)
					end
				)
			end
			local function yawOf(v: Vector3): number
				return math.deg(math.atan2(v.Z, v.X))
			end
			for _, level in { 0.3, 0.8, 1 } do
				local e = BotLimits.get("ServeAimErrorMin") + Tune.get("Bot.ServeAimError") * (1 - level)
				local moved, maxDev = 0, 0
				for i = 1, 80 do
					local seed = i * 7919
					local off = task(0, 7, seed, level)
					local ctrl = task(1, 8, seed, level)
					local tag = `level {level} seed {seed}`
					-- the control arm is T-083's serve on the same draws; only the aim's yaw moves, within +- e.
					expect.equal(ctrl.style, off.style, `style {tag}`)
					expect.equal(ctrl.tossAt, off.tossAt, `tossAt {tag}`)
					expect.near(ctrl.aim.Magnitude, off.aim.Magnitude, 1e-5, `aim length {tag}`)
					expect.near(ctrl.aim.Y, off.aim.Y, 1e-5, `pitch kept {tag}`)
					local dev = math.abs((yawOf(ctrl.aim) - yawOf(off.aim) + 180) % 360 - 180)
					expect.truthy(dev <= e + 1e-3, `yaw error {dev} <= {e} ({tag})`)
					maxDev = math.max(maxDev, dev)
					if dev > 1e-6 then
						moved += 1
					end
					-- with the floater aim on, bit 8 is a no-op (the BotServe.choose path already has its error).
					expect.equal(
						task(1, 10, seed, level).aim,
						task(1, 2, seed, level).aim,
						`parts 10 = 2 {tag}`
					)
					expect.equal(
						task(1, 15, seed, level).aim,
						task(1, 7, seed, level).aim,
						`parts 15 = 7 {tag}`
					)
				end
				if e <= 0 then
					-- T-116: limits off, level 1 has no aim error, so the control arm's aim is T-083's exactly
					expect.equal(moved, 0, `no yaw error at level {level}`)
				else
					expect.truthy(moved >= 76, `the yaw error moves the aim: {moved} / 80 at level {level}`)
					expect.truthy(
						maxDev >= 0.6 * e,
						`the error spans its range: max {maxDev} vs {e} at level {level}`
					)
				end
			end
		end
	)

	test("T-102 part 3: MatchSim's jump-serve aim follows the jump bit only", function()
		local function jumpAims(parts: number): number
			local stats = Tune.withOverrides(
				{ ["Bot.ServeIntent"] = 1, ["Bot.ServeIntentParts"] = parts },
				function()
					return MatchSim.run({ fps = 60, teamSize = 6, seed = 4242, difficulty = 0.7 }, 20)
				end
			)
			return stats.serveIntentJump or 0
		end
		expect.equal(jumpAims(3), 0, "style + floater aim, no jump bit: no BotServe.jumpAim")
		expect.truthy(jumpAims(4) > 0, "the jump bit alone: jump serves aim through BotServe.jumpAim")
	end, { slow = true })

	test(
		"seams: both nearest receivers over SeamTime and within SeamTie; on a receiver or an empty corner is no seam",
		function()
			local rs = { recv(30, 15), recv(30, -15) }
			local view = { receivers = rs }
			local mid = BotServe.parts(Vector3.new(30, 0, 0), view, SIDE, 1)
			local t = BotLimits.reaction() + 15 / Config.Movement.SprintSpeed
			expect.truthy(t > Tune.get("Bot.SeamTime"), `the test layout needs t {t} > SeamTime`)
			expect.equal(mid.seam, Tune.get("Bot.ServeSeamGain"), "the midpoint is a seam")
			expect.near(mid.reach, t, 1e-9)
			expect.equal(BotServe.parts(Vector3.new(30, 0, 14), view, SIDE, 1).seam, 0, "on a receiver")
			expect.equal(
				BotServe.parts(Vector3.new(55, 0, 25), view, SIDE, 1).seam,
				0,
				"a corner one receiver owns"
			)
			-- the share of seam targets the serve picks: up with the seam gain, mutation: gain 0 picks fewer.
			local function seamShare(gain: number): number
				return Tune.withOverrides({ ["Bot.ServeSeamGain"] = gain }, function()
					local u = sampler(5)
					local n, seams = 200, 0
					for _ = 1, n do
						local c = BotServe.choose(
							u,
							SIDE,
							SPOT,
							BotBrain.netFacing(SIDE),
							{ receivers = formation() },
							1
						)
						local p = BotServe.parts(c.target, { receivers = formation() }, SIDE, 1)
						if p.seam > 0 then
							seams += 1
						end
					end
					return seams / n
				end)
			end
			local on, off = seamShare(0.3), seamShare(0)
			expect.truthy(on > off + 0.15, `seam share {on} vs {off} without the gain`)
		end
	)

	test("the weakest passer: targets its zone far more than its mirror twin (gain 0 = even)", function()
		local rs = formation()
		for _, r in rs do
			r.pass = if r.id == 3 then 0.2 else 0.8
		end
		local view = { receivers = rs }
		local on = ownerShares(view, 300)
		local off = Tune.withOverrides({ ["Bot.ServeWeakGain"] = 0 }, ownerShares, view, 300)
		expect.truthy((on[3] or 0) > (on[4] or 0) + 0.2, `weak {on[3]} vs twin {on[4]}`)
		expect.truthy(math.abs((off[3] or 0) - (off[4] or 0)) < 0.15, `no gain: {off[3]} vs {off[4]}`)
		-- one pass seen in the team is no comparison: no weak term
		local lone = formation()
		lone[1].pass = 0
		expect.equal(BotServe.parts(lone[1].pos, { receivers = lone }, SIDE, 1).weak, 0)
	end, { slow = true })

	test("the hitter about to attack: its zone is served more than its twin's", function()
		local rs = formation()
		rs[3].hitter = true
		local on = ownerShares({ receivers = rs }, 300)
		expect.truthy((on[3] or 0) > (on[4] or 0) + 0.05, `hitter {on[3]} vs twin {on[4]}`)
		local p = BotServe.parts(rs[3].pos, { receivers = rs }, SIDE, 1)
		expect.equal(p.hitter, Tune.get("Bot.ServeHitterGain"))
	end, { slow = true })

	test(
		"line risk: the real out rate rises as the margin shrinks and as the difficulty falls; risk prices it",
		function()
			local contact = Vector3.new(-57, 15, 0) -- a jump serve's contact (the toss is ahead of the spot)
			local power = 1
			local function outRate(cell: Vector3, level: number): number
				local built, why = TouchMath.buildSpikeTo(contact, cell, power, SIDE)
				expect.truthy(built ~= nil, `reachable {cell}: {why}`)
				local traj = built :: Trajectory.Trajectory
				local u = sampler(31)
				local n, out = 400, 0
				for _ = 1, n do
					if landsOut(contact, BotServe.withError(u, traj.v0.Unit, level), power) then
						out += 1
					end
				end
				return out / n
			end
			local hl, hw = Court.halfLength(), Court.halfWidth()
			local tight = Vector3.new(30, 0, hw - 0.5)
			local mid = Vector3.new(30, 0, hw - 3)
			local wide = Vector3.new(30, 0, 0)
			local t0, t1, m0, w0 = outRate(tight, 0), outRate(tight, 1), outRate(mid, 0), outRate(wide, 0)
			expect.truthy(t0 > m0 and m0 >= w0, `out: tight {t0} > mid {m0} >= wide {w0}`)
			expect.truthy(t0 > t1, `difficulty 0 {t0} > max {t1}`)
			-- T-116: limits off, max difficulty has no aim error and never goes out; the on-file floor gives a few
			expect.equal(t1, 0, "no errors at max difficulty with the limits off")
			local t1On = Tune.withOverrides({ ["Bot.HumanLimits"] = 1 }, function()
				return outRate(tight, 1)
			end)
			expect.truthy(
				t1On > 0 and t0 > t1On,
				`a few errors at max difficulty with the limits on ({t1On})`
			)
			expect.equal(w0, 0, "a wide margin never goes out")
			-- the score prices it: risk falls with the margin; no margin = no risk (a floater)
			local view = { receivers = formation() }
			local r1 = BotServe.parts(tight, view, SIDE, 0, 0.5, 120).risk
			local r2 = BotServe.parts(tight, view, SIDE, 0, 3, 120).risk
			local r3 = BotServe.parts(tight, view, SIDE, 0, 12, 120).risk
			expect.truthy(r1 > r2 and r2 >= r3, `risk {r1} > {r2} >= {r3}`)
			expect.equal(BotServe.parts(tight, view, SIDE, 0).risk, 0)
			-- jumpAim at difficulty 0: the chosen margin is wider with the error cost than without (mutation: cost 0)
			local function meanMargin(cost: number): number
				return Tune.withOverrides({ ["Bot.ServeErrorCost"] = cost }, function()
					local u = sampler(9)
					local sum, n = 0, 60
					for _ = 1, n do
						local _, cell = BotServe.jumpAim(u, 0, contact, power, SIDE, view)
						local c = cell :: Vector3
						sum += math.min(hl - math.abs(c.X), hw - math.abs(c.Z))
					end
					return sum / n
				end)
			end
			local priced, free = meanMargin(4), meanMargin(0)
			expect.truthy(priced > free, `margin {priced} with the cost vs {free} without`)
		end,
		{ slow = true }
	)

	test(
		"the style: shallow back line -> jump serves, deep -> floats, never under ServeJumpMin of either",
		function()
			local hl = Court.halfLength()
			local m = Tune.get("Bot.ServeJumpMin")
			local shallow = { receivers = { recv(10, 10), recv(10, -10), recv(hl - 30, 0) } }
			local deep = { receivers = { recv(10, 10), recv(10, -10), recv(hl - 2, 0) } }
			expect.near(BotServe.pJump(shallow, SIDE), 1 - m, 1e-12)
			expect.near(BotServe.pJump(deep, SIDE), m, 1e-12)
			local function jumpShare(view: BotServe.View): number
				local u = sampler(3)
				local n, j = 200, 0
				for _ = 1, n do
					if BotServe.choose(u, SIDE, SPOT, BotBrain.netFacing(SIDE), view, 1).style == "jump" then
						j += 1
					end
				end
				return j / n
			end
			local js, jd = jumpShare(shallow), jumpShare(deep)
			expect.truthy(js > 0.7 and jd < 0.3 and jd > 0, `jump share shallow {js}, deep {jd}`)
		end
	)

	test(
		"mixing + anti-pattern: repeats of the best zone push the argmax elsewhere; penalty 0 keeps it",
		function()
			local facing = BotBrain.netFacing(SIDE)
			Tune.withOverrides({ ["Bot.ServeTemperature"] = 0, ["Bot.ServeAimErrorMin"] = 0 }, function()
				local first = BotServe.choose(sampler(1), SIDE, SPOT, facing, { receivers = formation() }, 1)
				local recent = { first.key, first.key, first.key }
				local again = BotServe.choose(
					sampler(1),
					SIDE,
					SPOT,
					facing,
					{ receivers = formation(), recent = recent },
					1
				)
				expect.truthy(again.key ~= first.key, `moved off {first.key}`)
				expect.near(again.parts.repeats, 0, 1e-12)
				local kept = Tune.withOverrides({ ["Bot.ServeRepeatPenalty"] = 0 }, function()
					return BotServe.choose(
						sampler(1),
						SIDE,
						SPOT,
						facing,
						{ receivers = formation(), recent = recent },
						1
					)
				end)
				expect.equal(kept.key, first.key)
			end)
			-- at the default temperature the serve mixes: several zones over 100 serves
			local u = sampler(11)
			local zones: { [string]: boolean } = {}
			local count = 0
			for _ = 1, 100 do
				local k = BotServe.choose(u, SIDE, SPOT, facing, { receivers = formation() }, 1).key
				if not zones[k] then
					zones[k] = true
					count += 1
				end
			end
			expect.truthy(count >= 2, `{count} zones`)
		end
	)

	test(
		"memory: pass means per team and receiver, the view fills them, recent zones capped at ServeMemory",
		function()
			local mem = BotServe.newMemory()
			expect.equal(BotServe.passOf(mem, "B", 3), nil)
			BotServe.notePass(mem, "B", 3, 0.5)
			BotServe.notePass(mem, "B", 3, 1.5) -- clamped to 1
			BotServe.notePass(mem, "A", 3, 0)
			expect.near(BotServe.passOf(mem, "B", 3) :: number, 0.75, 1e-12)
			expect.near(BotServe.passOf(mem, "A", 3) :: number, 0, 1e-12)
			for i = 1, Config.Bot.ServeMemory + 3 do
				BotServe.noteServe(mem, "A", `k{i}`)
			end
			local recent = BotServe.recentOf(mem, "A")
			expect.equal(#recent, Config.Bot.ServeMemory)
			expect.equal(recent[#recent], `k{Config.Bot.ServeMemory + 3}`)
			local v = BotServe.view(mem, "A", "B", formation())
			expect.near(v.receivers[3].pass :: number, 0.75, 1e-12)
			expect.equal(v.receivers[4].pass, nil)
			expect.equal(#(v.recent :: { string }), Config.Bot.ServeMemory)
			local target = Vector3.new(20, 0, 4)
			expect.near(BotServe.passQuality(target, target), 1, 1e-12)
			expect.near(BotServe.passQuality(target + Vector3.new(0, 5, 6), target), 0.5, 1e-12)
			expect.equal(BotServe.passQuality(target + Vector3.new(50, 0, 0), target), 0)
		end
	)

	test("zones: 3 x 3 in the receiving half, deep / lateral thirds", function()
		local hl, hw = Court.halfLength(), Court.halfWidth()
		expect.equal(BotServe.zone(Vector3.new(1, 0, 0), SIDE), "d01")
		expect.equal(BotServe.zone(Vector3.new(hl - 1, 0, hw - 1), SIDE), "d20")
		expect.equal(BotServe.zone(Vector3.new(hl - 1, 0, -(hw - 1)), SIDE), "d22")
		expect.equal(BotServe.zone(Vector3.new(-(hl - 1), 0, hw - 1), 1), "d22")
	end, { slow = true })

	test(
		"T-102 part 2: receiversFrom keeps the defenders' order, adds ids + hitter flags, skips the other team",
		function()
			local bodies: { BotServe.Body } = {
				{ id = 11, team = "B", role = "setter", slot = 1, position = 2 }, -- front setter: no option
				{ id = 99, team = "A", role = "outside", slot = 2, position = 2 }, -- serving team
				{ id = 12, team = "B", role = "outside", slot = 2, position = 3 }, -- front outside
				{ id = 13, team = "B", role = "outside", slot = 5, position = 6 }, -- back outside = pipe
				{ id = 14, team = "B", role = "middle", slot = 3, position = 5 }, -- back middle: no option
				{ id = 15, team = "B", role = "opposite", slot = 4, position = 4 }, -- front opposite
				{ id = 16, team = "B", role = "hitter", slot = 2 }, -- a smaller team's hitter (position = slot)
				{ id = 17, team = "B", role = "def", slot = 3 },
			}
			local defs: { BotTeam.Defender } = {}
			for i = 1, 7 do
				table.insert(defs, { pos = Vector3.new(10 + i, STAND, 0), speed = 20 + i, delay = 0.1 * i })
			end
			local rs = BotServe.receiversFrom(bodies, "B", defs)
			expect.equal(#rs, 7)
			local ids, hitters = {}, {}
			for i, r in rs do
				ids[i], hitters[i] = r.id, r.hitter
				expect.equal(r.pos, defs[i].pos)
				expect.equal(r.speed, defs[i].speed)
				expect.equal(r.delay, defs[i].delay)
			end
			expect.equal(table.concat(ids, ","), "11,12,13,14,15,16,17")
			local flags = {}
			for i, h in hitters do
				flags[i] = if h then "h" else "-"
			end
			expect.equal(table.concat(flags), "-hh-hh-")
			-- Fewer defenders than bodies: stops at the last defender.
			expect.equal(#BotServe.receiversFrom(bodies, "B", { defs[1], defs[2] }), 2)
		end
	)

	test(
		"T-102 part 2: the serve -> pass tracker fills the memory (set contact vs setter target; errors 0; aces nothing)",
		function()
			local mem, tr = BotServe.newMemory(), BotServe.newTrack()
			local serveFrom = Vector3.new(-(Court.halfLength() + 2), 8, 0) -- A serves from -X; B receives on +X
			local landing = Vector3.new(Court.halfLength() - 3, 0, Court.halfWidth() - 3)
			local target = BotTeam.setterTarget(1)
			-- 1) serve, receive by 21, set by 22 right on the setter target: quality 1; the serve zone is noted.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			expect.equal(BotServe.recentOf(mem, "A")[1], BotServe.zone(landing, -1))
			BotServe.onTouch(mem, tr, "B", 21, false, Vector3.new(40, 4, 10))
			expect.equal(BotServe.passOf(mem, "B", 21), nil) -- read at the next touch
			BotServe.onTouch(mem, tr, "B", 22, false, target)
			expect.near(BotServe.passOf(mem, "B", 21) :: number, 1, 1e-12)
			expect.equal(BotServe.passOf(mem, "B", 22), nil) -- the setter isn't the passer
			-- Later touches in the rally note nothing.
			BotServe.onTouch(mem, tr, "B", 23, false, Vector3.new(5, 10, 0))
			BotServe.onTouch(mem, tr, "A", 2, false, Vector3.new(-5, 10, 0))
			expect.near(BotServe.passOf(mem, "B", 21) :: number, 1, 1e-12)
			-- 2) the set played half a scale away: quality 0.5.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "B", 24, false, Vector3.new(40, 4, 10))
			BotServe.onTouch(
				mem,
				tr,
				"B",
				22,
				false,
				target + Vector3.new(0, 3, Tune.get("Bot.ServePassScale") / 2)
			)
			expect.near(BotServe.passOf(mem, "B", 24) :: number, 0.5, 1e-9)
			-- 3) the pass goes straight back over (the serving team touches next): 0.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "B", 25, false, Vector3.new(40, 4, 10))
			BotServe.onTouch(mem, tr, "A", 3, false, Vector3.new(-3, 9, 0))
			expect.near(BotServe.passOf(mem, "B", 25) :: number, 0, 1e-12)
			-- 4) the pass hits the floor (the next serve flushes it): 0. B serves from +X now; A receives.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "B", 26, false, Vector3.new(40, 4, 10))
			BotServe.onTouch(
				mem,
				tr,
				"B",
				7,
				true,
				Vector3.new(Court.halfLength() + 2, 8, 0),
				Vector3.new(-30, 0, 0)
			)
			expect.near(BotServe.passOf(mem, "B", 26) :: number, 0, 1e-12)
			-- ... and A's pass is read against A's setter target (side -1).
			BotServe.onTouch(mem, tr, "A", 31, false, Vector3.new(-40, 4, 0))
			BotServe.onTouch(mem, tr, "A", 32, false, BotTeam.setterTarget(-1))
			expect.near(BotServe.passOf(mem, "A", 31) :: number, 1, 1e-12)
			-- 5) an ace (the next serve with no receiving touch) blames nobody.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			local n = 0
			for _ in mem.passes.B do
				n += 1
			end
			expect.equal(n, 4) -- 21, 24, 25, 26
			expect.equal(#BotServe.recentOf(mem, "A"), math.min(6, Config.Bot.ServeMemory))
		end
	)

	test(
		"T-102 part 2: MatchSim with Bot.ServeIntent 1 — the memory fills, jump serves aim through BotServe.jumpAim, matches run clean",
		function()
			local stats, sim = Tune.withOverrides({ ["Bot.ServeIntent"] = 1 }, function()
				return MatchSim.run({ fps = 60, teamSize = 6, seed = 4242, difficulty = 0.7 }, 30)
			end)
			expect.truthy((stats.serves or 0) >= 30, `serves {stats.serves}`)
			expect.truthy((stats.serveIntentJump or 0) > 0, "a jump serve aimed through BotServe.jumpAim")
			local passes = 0
			for _, team in { "A", "B" } do
				for _, e in (sim.serveMem.passes[team] or {}) :: { [number]: { sum: number, n: number } } do
					passes += e.n
				end
			end
			expect.truthy(passes >= 10, `passes noted {passes}`)
			expect.truthy(#BotServe.recentOf(sim.serveMem, "A") + #BotServe.recentOf(sim.serveMem, "B") > 0)
			-- Off (the default): the memory still fills (it changes nothing), and the serve aims the old way.
			local _, simOff = MatchSim.run({ fps = 60, teamSize = 6, seed = 4242, difficulty = 0.7 }, 30)
			expect.truthy(next(simOff.serveMem.passes) ~= nil)
		end,
		{ slow = true }
	)
end

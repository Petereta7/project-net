--!strict
-- T-067 Stillpoint part 1: FreezeClock (real -> game time across freezes), the ball's trajectory pausing through a
-- freeze, and the activation validation table (TechniqueMath).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local FreezeClock = require("../src/shared/FreezeClock")
local TechniqueMath = require("../src/shared/TechniqueMath")
local Trajectory = require("../src/shared/Trajectory")
local Zone = require("../src/shared/Zone")
local expect = require("./expect")

local function near(a: number, b: number, eps: number?, msg: string?)
	expect.truthy(math.abs(a - b) <= (eps or 1e-9), `{msg or ""}: {a} vs {b}`)
end

return function(test)
	test("FreezeClock: game time stands still during a freeze and resumes without a jump", function()
		local c = FreezeClock.new()
		near(FreezeClock.shift(c, 5), 5, nil, "no freeze = real time")
		expect.truthy(FreezeClock.begin(c, 10, 12), "begin")
		near(FreezeClock.shift(c, 9.5), 9.5, nil, "before")
		near(FreezeClock.shift(c, 10), 10, nil, "at the start")
		near(FreezeClock.shift(c, 11), 10, nil, "inside")
		expect.truthy(FreezeClock.isFrozen(c, 11), "frozen at 11")
		near(FreezeClock.finish(c, 11.5) :: number, 1.5, nil, "duration")
		expect.equal(FreezeClock.isFrozen(c, 11.6), false, "unfrozen")
		near(FreezeClock.shift(c, 11.5), 10, nil, "at the stop")
		near(FreezeClock.shift(c, 13), 11.5, nil, "after")
		near(FreezeClock.toReal(c, 11.5), 13, nil, "inverse after")
		near(FreezeClock.toReal(c, 9), 9, nil, "inverse before")
		near(FreezeClock.toReal(c, 10), 10, nil, "the frozen instant maps to the start")
		near(FreezeClock.totalFinished(c), 1.5, nil, "total")
		near(FreezeClock.frozenBetween(c, 0, 20), 1.5, nil, "frozenBetween all")
		near(FreezeClock.frozenBetween(c, 11, 20), 0.5, nil, "frozenBetween part")
	end)

	test(
		"FreezeClock: a running freeze ends at untilT for the clock (late finish can't stretch it)",
		function()
			local c = FreezeClock.new()
			FreezeClock.begin(c, 10, 12)
			expect.equal(FreezeClock.isFrozen(c, 12), false, "over at untilT")
			near(FreezeClock.shift(c, 12.5), 10.5, nil, "resumed at untilT before finish")
			near(FreezeClock.finish(c, 12.5) :: number, 2, nil, "finish clamps to untilT")
			near(FreezeClock.shift(c, 12.5), 10.5, nil, "same reading after finish")
		end
	)

	test(
		"FreezeClock: game time never steps back by float noise at a freeze start (T-083, 6v6 seed 2)",
		function()
			-- The 6v6 bot match (seed 2, 60 fps) saw 112.58333333332983 -> 112.58333333332982 when this freeze began:
			-- inside a freeze the clock must return the freeze's game instant exactly.
			local c = FreezeClock.new()
			for _, f in
				{
					{ start = 4.7166666666666552, untilT = 6.7166666666666552, stop = 6.0833333333333171 },
					{ start = 13.983333333333558, untilT = 15.983333333333558, stop = 14.550000000000253 },
					{ start = 21.699999999999982, untilT = 23.699999999999982, stop = 22.699999999999925 },
					{ start = 30.483333333332929, untilT = 32.483333333332929, stop = 31.266666666666218 },
					{ start = 43.016666666665778, untilT = 45.016666666665778, stop = 44.366666666665701 },
					{ start = 51.699999999998731, untilT = 53.699999999998731, stop = 53.4166666666653 },
					{ start = 60.383333333331684, untilT = 62.383333333331684, stop = 61.399999999998293 },
					{ start = 68.733333333331331, untilT = 70.733333333331331, stop = 70.633333333331223 },
					{ start = 78.266666666664236, untilT = 80.266666666664236, stop = 78.916666666664199 },
					{ start = 86.349999999997223, untilT = 88.349999999997223, stop = 86.499999999997215 },
					{ start = 94.016666666663568, untilT = 96.016666666663568, stop = 95.68333333333014 },
					{ start = 103.18333333332983, untilT = 105.18333333332983, stop = 104.46666666666309 },
					{ start = 110.99999999999616, untilT = 112.99999999999616, stop = 111.74999999999612 },
					{ start = 118.83333333332916, untilT = 120.83333333332916, stop = 120.43333333332907 },
				}
			do
				table.insert(c.freezes, { start = f.start, untilT = f.untilT, stop = f.stop })
			end
			local start = 128.38333333332906
			local before = FreezeClock.shift(c, start)
			expect.truthy(FreezeClock.begin(c, start, start + 2), "begin")
			local prev = before
			for k = 0, 130 do
				local g = FreezeClock.shift(c, start + k / 60)
				if k / 60 < 2 then
					expect.equal(g, before, `frame {k} holds the instant`)
				end
				expect.truthy(g >= prev, `frame {k}: {prev} -> {g}`)
				prev = g
			end
		end
	)

	test("FreezeClock: nested and back-to-back freezes are rejected; a later one stacks", function()
		local c = FreezeClock.new()
		expect.truthy(FreezeClock.begin(c, 10, 12), "first")
		local ok, reason = FreezeClock.begin(c, 11, 13)
		expect.equal(ok, false, "nested")
		expect.equal(reason, "frozen", "nested reason")
		FreezeClock.finish(c, 11)
		ok, reason = FreezeClock.begin(c, 11, 13)
		expect.equal(ok, false, "back-to-back")
		expect.equal(reason, "overlap", "back-to-back reason")
		ok, reason = FreezeClock.begin(c, 12, 12)
		expect.equal(reason, "bad_until", "empty freeze")
		expect.truthy(FreezeClock.begin(c, 20, 22), "a later freeze")
		FreezeClock.finish(c, 21)
		near(FreezeClock.shift(c, 30), 28, nil, "two freezes: 1 s + 1 s")
		near(FreezeClock.toReal(c, 28), 30, nil, "inverse")
		local instants = FreezeClock.instants(c)
		near(instants[1], 10, nil, "instant 1")
		near(instants[2], 19, nil, "instant 2 (game)")
		expect.truthy(FreezeClock.insideFreeze(c, 19), "a frozen reading is inside")
		expect.equal(FreezeClock.insideFreeze(c, 19.01), false, "a normal time is not")
		expect.equal(FreezeClock.finish(c, 40), nil, "nothing to finish")
	end)

	test("replicated clock text keeps full precision at real server times", function()
		local text = FreezeClock.encode(3.25, 1795674281.968123, 1795674283.968123)
		local total, start, untilT = FreezeClock.decode(text)
		near(total :: number, 3.25, 1e-6, "total")
		near(start :: number, 1795674281.968123, 1e-5, "start")
		near(untilT :: number, 1795674283.968123, 1e-5, "untilT")
		expect.equal(FreezeClock.decode("1,2"), nil, "malformed")
		expect.equal(FreezeClock.decode(5), nil, "not text")
	end)

	test("ball trajectory pauses: same positions before and after, shifted by the freeze", function()
		local traj =
			Trajectory.new(Vector3.new(0, 12, 5), Vector3.new(30, -8, 2), 100, nil, Config.Ball.Gravity, 0.2)
		local c = FreezeClock.new()
		FreezeClock.begin(c, 100.4, 102.4)
		local held = Trajectory.positionAt(traj, FreezeClock.shift(c, 100.4))
		for _, real in { 100.5, 101.3, 102.3 } do
			local p = Trajectory.positionAt(traj, FreezeClock.shift(c, real))
			expect.truthy((p - held).Magnitude < 1e-9, `held at real {real}`)
		end
		FreezeClock.finish(c, 102.4)
		for _, dt in { 0.05, 0.2, 0.6 } do
			local unfrozen = Trajectory.positionAt(traj, FreezeClock.shift(c, 102.4 + dt))
			local never = Trajectory.positionAt(traj, 100.4 + dt)
			expect.truthy(
				(unfrozen - never).Magnitude < 1e-6,
				`+{dt} s after the unfreeze = +{dt} s with no freeze`
			)
		end
		-- A touch from before the freeze (game clientTime 100.3) arriving after it is judged at its own game time.
		local requestGame = 100.3
		near(FreezeClock.toReal(c, requestGame), 100.3, nil, "pre-freeze request keeps its time")
		expect.equal(FreezeClock.insideFreeze(c, requestGame), false, "not inside")
	end)

	test("activation validation table", function()
		local base: TechniqueMath.StillpointFacts = {
			enabled = true,
			slot = 1,
			cooldownLeft = 0,
			frozen = false,
			contactReason = nil,
		}
		local function with(over: { [string]: any }): TechniqueMath.StillpointFacts
			local f = table.clone(base) :: any
			for k, v in over do
				f[k] = v
			end
			return f
		end
		local rows: { { over: { [string]: any }, want: string? } } = {
			{ over = {}, want = nil },
			{ over = { enabled = false }, want = "disabled" },
			{ over = { slot = 2 }, want = "wrong_slot" },
			{ over = { cooldownLeft = 12.5 }, want = "cooldown" },
			{ over = { contactReason = "not_airborne" }, want = "not_airborne" },
			{ over = { contactReason = "out_of_range" }, want = "out_of_range" },
			{ over = { frozen = true }, want = "frozen" },
			{ over = { frozen = true, cooldownLeft = 3 }, want = "frozen" },
			{ over = { cooldownLeft = 3, contactReason = "out_of_range" }, want = "cooldown" },
		}
		for i, row in rows do
			expect.equal(TechniqueMath.stillpointReason(with(row.over)), row.want, `row {i}`)
		end
	end)

	test("cooldowns: 90 s normally, the practice cooldown while practising; readout text", function()
		local sp = Config.Techniques.Stillpoint
		expect.equal(sp.Cooldown, 90, "cooldown")
		expect.equal(Config.Techniques.Cooldowns.Stillpoint, 90, "table")
		expect.equal(sp.FreezeTime, 2, "freeze time")
		expect.equal(TechniqueMath.cooldownFor(false, sp.Cooldown, sp.PracticeCooldown), 90, "match")
		expect.equal(TechniqueMath.cooldownFor(true, sp.Cooldown, sp.PracticeCooldown), 3, "practice")
		expect.equal(TechniqueMath.cooldownLeft(nil, 50), 0, "never used")
		near(TechniqueMath.cooldownLeft(140, 52.5), 87.5, nil, "left")
		expect.equal(TechniqueMath.cooldownLeft(40, 52.5), 0, "ready")
		expect.equal(
			TechniqueMath.readout("accepted", 90),
			"[NET] Stillpoint accepted (cooldown left 90.0 s)",
			"accepted"
		)
		expect.equal(
			TechniqueMath.readout("out_of_range", 0),
			"[NET] Stillpoint rejected out_of_range (cooldown left 0.0 s)",
			"rejected"
		)
		expect.equal(TechniqueMath.rateLimited(nil, 5, 0.2), false, "first")
		expect.equal(TechniqueMath.rateLimited(5, 5.1, 0.2), true, "too soon")
		expect.equal(TechniqueMath.rateLimited(5, 5.25, 0.2), false, "ok")
	end)

	-- R-039: each way a freeze ends (or doesn't): anchors, drop, spike lost.
	test("freeze exits (class D table)", function()
		-- { event, sameBall, unfreeze, anchorNew, drop, spikeLost }
		local rows: { { any } } = {
			{ "pick", true, true, false, false, false },
			{ "timeout", true, true, false, true, true },
			{ "timeout", false, true, false, false, false }, -- a new ball launched during the freeze: not dropped
			{ "left", true, true, false, true, true }, -- hitter died / character removed / left
			{ "left", false, true, false, false, false },
			{ "practice", true, true, false, true, true },
			{ "practice", false, true, false, false, false },
			{ "other_respawn", true, false, true, false, false },
			{ "other_join", true, false, true, false, false },
		}
		for _, row in rows do
			local e = TechniqueMath.freezeExit(row[1], row[2])
			local label = `{row[1]} sameBall={row[2]}`
			expect.equal(e.unfreeze, row[3], label .. " unfreeze")
			expect.equal(e.anchorNew, row[4], label .. " anchorNew")
			expect.equal(e.drop, row[5], label .. " drop")
			expect.equal(e.spikeLost, row[6], label .. " spikeLost")
		end
	end)

	-- R-203: the pick's Zone power and stamina cost read the Zone at the rewound press (pressT), as spike() does
	-- (R-037), not at the freeze instant gameT. With TechniqueMath.freezeShift the freeze holds the game instant the
	-- request arrived (gameT = gR), d = gR - pressT later than the press, so a Zone ending in between differs.
	test("R-203: Zone at the press, not at the arrival (power and stamina cost)", function()
		local cfg = Config.Zone :: any
		local function at(zoneEnd: number, latency: number): (Zone.Multipliers, Zone.Multipliers)
			local pressT = 10
			local gR = pressT + latency -- game time when the request arrives (the freeze instant)
			local d = TechniqueMath.freezeShift(pressT, gR, 100, 2, Config.Net.MaxRewind)
			local gameT = pressT + d
			local z = Zone.new(cfg)
			z.activeUntil = zoneEnd
			return Zone.multipliers(z, pressT), Zone.multipliers(z, gameT)
		end
		-- The Zone ends 0.1 s after the press; the request arrives 0.15 s after the press.
		local press, arrival = at(10.1, 0.15)
		expect.equal(
			press.power,
			cfg.PowerMultiplier,
			"ending between press and arrival: Zone power at the press"
		)
		expect.equal(press.staminaCost, cfg.StaminaCostMultiplier, "ending between: Zone cost at the press")
		expect.equal(arrival.power, 1, "the arrival (gameT) would have lost it: why pressT, not gameT")
		expect.equal(arrival.staminaCost, 1, "the arrival would bill the non-Zone cost")
		-- Ending before the press: no Zone either way.
		local before = at(9.95, 0.15)
		expect.equal(before.power, 1, "ending before the press: power 1.0")
		expect.equal(before.staminaCost, 1, "ending before the press: full cost")
		-- Still on at the arrival: Zone both ways.
		local still = at(11, 0.15)
		expect.equal(still.power, cfg.PowerMultiplier, "still on: Zone power")
	end)

	-- R-203 source rows: the server passes the press time on every Zone read of the pick. Mutation (any `t` / `pressT`
	-- dropped, or gameT passed instead) fails here.
	test("R-203: StillpointPower / StillpointSpike read the Zone at the rewound press (source)", function()
		local touch = fs.readFile("src/server/Services/TouchService.luau")
		local tech = fs.readFile("src/server/Services/TechniqueService.luau")
		local function has(src: string, needle: string, what: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, `{what}: missing {needle}`)
		end
		-- Each function's own body (the same calls with `t` appear in spike() / receive(), so a file-wide find
		-- would miss a dropped argument here).
		local function body(src: string, header: string): string
			local i = string.find(src, header, 1, true)
			expect.truthy(i ~= nil, `missing {header}`)
			local j = string.find(src, "\nend", i :: number, true)
			return string.sub(src, i :: number, j or #src)
		end
		local power = body(touch, "function TouchService:StillpointPower(")
		has(
			power,
			"function TouchService:StillpointPower(player: Actor, t: number): number",
			"StillpointPower signature"
		)
		has(power, "PlayerStateService:GetZoneMultipliers(player, t)", "StillpointPower Zone at t")
		local pick = body(touch, "function TouchService:StillpointSpike(")
		expect.truthy(string.find(pick, "%spressT: number[,%s]") ~= nil, "StillpointSpike takes pressT")
		has(
			pick,
			"PlayerStateService:SpendForTouch(player, Config.Stamina.SpikeCost, pressT)",
			"pick cost at pressT"
		)
		has(
			tech,
			"power = TouchService:StillpointPower(player, pressT)",
			"startFreeze reads the power at pressT"
		)
		has(tech, "pressT = pressT,", "FreezeState keeps pressT")
		expect.truthy(
			string.find(tech, "state%.power,%s+state%.pressT,%s+requestTime%s*%)") ~= nil,
			"pick passes state.pressT"
		)
	end)
end

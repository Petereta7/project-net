--!strict
-- T-072: the input-window matrix (tests/InputWindows) has no "fail" cell, and the pure InputLogic helpers.
-- T-079: the matrix runs at 30, 60 and 144 fps.
local InputLogic = require("../src/shared/InputLogic")
local StillpointMath = require("../src/shared/StillpointMath")
local TechniqueMath = require("../src/shared/TechniqueMath")
local Sim = require("./InputSim")
local Windows = require("./InputWindows")
local expect = require("./expect")

-- T-079 class F: cells whose decision may differ from 60 fps because the window is defined in seconds and the frame
-- falls outside it at that rate ("<case id> <fps> <offset>" -> reason). Otherwise at 30 and 144 fps every cell gives the
-- 60 fps decision (−3 … +3 frames stay inside Spike.TakeoffGrace 0.15 s even at 30 fps, where 3 frames = 0.1 s).
local SECONDS_CELLS: { [string]: string } = {
	-- R-032: the sim's dive has 12 frames (0.2 s) between the hit window's end and the dive end; at 30 fps w + 3 is
	-- 0.1 s before the end = inside Dive.PressCarry, so the press carries to the dive-end frame instead of staying locked
	["set_x_divewindow 30 +3"] = "Dive.PressCarry 0.1 s = 3 frames at 30 fps",
}

return function(test)
	for _, fps in Windows.RATES do
		for _, row in Windows.evaluate(fps) do
			test(
				string.format("T-072 window @%d fps: %s x %s", fps, row.case.input, row.case.transition),
				function()
					for _, cell in row.cells do
						if cell.status == "fail" then
							error(
								string.format(
									"%s %d fps %+d frames: %s",
									row.case.id,
									fps,
									cell.offset,
									cell.note or "?"
								)
							)
						end
					end
				end
			)
		end
	end
	Sim.setFps(60)

	test("T-079 class F: every window cell at 30 / 144 fps gives the 60 fps decision", function()
		local base: { [string]: string } = {}
		for _, row in Windows.evaluate(60) do
			for _, cell in row.cells do
				base[row.case.id .. " " .. cell.offset] = cell.status
			end
		end
		local diffs: { string } = {}
		for _, fps in { 30, 144 } do
			for _, row in Windows.evaluate(fps) do
				for _, cell in row.cells do
					local want = base[row.case.id .. " " .. cell.offset]
					local key = string.format("%s %d %+d", row.case.id, fps, cell.offset)
					if cell.status ~= want and not SECONDS_CELLS[key] then
						table.insert(diffs, string.format("%s: %s (60 fps: %s)", key, cell.status, want))
					end
				end
			end
		end
		Sim.setFps(60)
		expect.equal(#diffs, 0, table.concat(diffs, "; "))
	end)

	test("T-072: insideOwnTakeoff", function()
		local f = 1 / 60
		expect.equal(InputLogic.insideOwnTakeoff(nil, false, false, 1, 0.15), false, "no release (walk-off)")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, false, 1, 0.15), true, "release frame")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, false, 1 + 3 * f, 0.15), true, "+3 frames")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, true, 1 + 3 * f, 0.15), false, "airborne")
		expect.equal(InputLogic.insideOwnTakeoff(1, true, false, 1.5, 0.15), false, "landed")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, false, 1.2, 0.15), false, "grace over")
	end)

	test("T-072: jumpMayCharge / jumpResumes / diveDecision", function()
		expect.equal(InputLogic.jumpMayCharge(true, false, false, false), true)
		expect.equal(InputLogic.jumpMayCharge(false, false, false, false), false, "air")
		expect.equal(InputLogic.jumpMayCharge(true, true, false, false), false, "take-off frames")
		expect.equal(InputLogic.jumpMayCharge(true, false, true, false), false, "recharging")
		expect.equal(InputLogic.jumpMayCharge(true, false, false, true), false, "diving")
		expect.equal(InputLogic.jumpResumes(true, true, false, true, false, false, false), true)
		expect.equal(InputLogic.jumpResumes(true, false, false, true, false, false, false), false, "released")
		expect.equal(
			InputLogic.jumpResumes(false, true, false, true, false, false, false),
			false,
			"not pending"
		)
		expect.equal(
			InputLogic.jumpResumes(true, true, true, true, false, false, false),
			false,
			"already charging"
		)
		expect.equal(InputLogic.diveDecision(true, false, false), "now")
		expect.equal(InputLogic.diveDecision(false, false, false), "queue")
		expect.equal(InputLogic.diveDecision(true, true, false), "queue", "take-off frames")
		expect.equal(InputLogic.diveDecision(true, false, true), "none")
		-- T-253 part C: a press inside the dive lockout does nothing, grounded or in the air (no queue)
		expect.equal(InputLogic.diveDecision(true, false, false, true), "none", "lockout, grounded")
		expect.equal(InputLogic.diveDecision(false, false, false, true), "none", "lockout, air: no queue")
		expect.equal(InputLogic.diveDecision(true, false, false, false), "now", "lockout over")
	end)

	test("R-084: queuedDiveStep", function()
		expect.equal(InputLogic.queuedDiveStep(0, 5, true, false), "expire", "nothing queued")
		expect.equal(select(1, InputLogic.queuedDiveStep(5.1, 5, false, false)), "wait", "air")
		expect.equal(select(2, InputLogic.queuedDiveStep(5.1, 5, false, false)), 5.1, "air keeps the queue")
		expect.equal(select(1, InputLogic.queuedDiveStep(5.1, 5, true, true)), "wait", "take-off frames")
		expect.equal(select(1, InputLogic.queuedDiveStep(5.1, 5, true, false)), "fire", "touchdown")
		expect.equal(select(2, InputLogic.queuedDiveStep(5.1, 5, true, false)), 0, "fire always clears")
		expect.equal(
			select(1, InputLogic.queuedDiveStep(5.1, 5.2, true, false)),
			"expire",
			"LandBuffer passed"
		)
	end)

	-- R-084 rows: Q queued in the air at -3 / -1 frames before touchdown (world frame T), at 30 / 60 / 144 fps.
	for _, fps in Windows.RATES do
		for _, lead in { 3, 1 } do
			test(string.format("R-084 queued dive @%d fps, Q at -%d frames", fps, lead), function()
				Sim.setFps(fps)
				local T = Sim.frames60(30)
				local q = { frame = T - lead, action = "Dive", down = true }
				local where = string.format("%d fps -%d", fps, lead)
				-- (a) affordable: dives on the touchdown frame, exactly once
				local r = Sim.run({ frames = T + Sim.frames60(20), airborneUntil = T, inputs = { q } })
				expect.equal(#r.dives, 1, "(a) one dive " .. where)
				expect.equal(r.dives[1], T, "(a) on the touchdown frame " .. where)
				-- (b) not affordable at touchdown, affordable from +2: refused once, no dive later in the window
				r = Sim.run({
					frames = T + Sim.frames60(20),
					airborneUntil = T,
					diveAffordable = function(f)
						return f >= T + 2
					end,
					inputs = { q },
				})
				expect.equal(#r.dives, 0, "(b) no late dive " .. where)
				local refused = Sim.frames(r, "DiveRefused")
				expect.equal(#refused, 1, "(b) refused once " .. where)
				expect.equal(refused[1], T, "(b) refused on the touchdown frame " .. where)
				-- (c) Recharge held at touchdown: refused, `recharging` sent the same frame
				r = Sim.run({
					frames = T + Sim.frames60(20),
					airborneUntil = T,
					inputs = { { frame = 0, action = "Recharge", down = true }, q },
				})
				expect.equal(#r.dives, 0, "(c) no dive " .. where)
				expect.equal(Sim.frames(r, "DiveRefused")[1], T, "(c) refused at touchdown " .. where)
				expect.equal(
					Sim.frames(r, "SendRecharging")[1],
					T,
					"(c) recharging sent at touchdown " .. where
				)
				-- (d) Space held from the air plus a refused queued dive: the jump charge starts on the touchdown frame
				r = Sim.run({
					frames = T + Sim.frames60(20),
					airborneUntil = T,
					diveAffordable = function()
						return false
					end,
					inputs = { { frame = T - 5, action = "Jump", down = true }, q },
				})
				expect.equal(#r.dives, 0, "(d) no dive " .. where)
				expect.equal(Sim.frames(r, "JumpCharge")[1], T, "(d) jumpResumes at touchdown " .. where)
				-- (e) the queue expires in the air (LandBuffer passed): nothing on landing
				local early = T - math.ceil(Sim.LAND_BUFFER * fps) - 2
				r = Sim.run({
					frames = T + Sim.frames60(20),
					airborneUntil = T,
					inputs = { { frame = early, action = "Dive", down = true } },
				})
				expect.equal(#r.dives, 0, "(e) no dive " .. where)
				expect.equal(#Sim.frames(r, "DiveRefused"), 0, "(e) no attempt " .. where)
			end)
		end
	end
	Sim.setFps(60)

	test("R-033 Fix 1: pending serve toss edge cases", function()
		Sim.setFps(60)
		local T = 30
		local hold = { from = 0, to = 90 }
		local spikes = { "SpikeStart", "SpikeStartTakeoffPress", "SpikeFromTakeoff" }
		-- 0.30 s before touchdown: expired (design), and no spike charge either
		for _, a in { "PrimaryHit", "BumpStance" } do
			local r = Sim.run({
				frames = 90,
				airborneUntil = T,
				holdingServe = hold,
				inputs = { { frame = T - 18, action = a, down = true } },
			})
			expect.equal(#Sim.framesAny(r, { "TossFloater", "TossJump" }), 0, a .. " 0.30 s early: no toss")
			expect.equal(#Sim.framesAny(r, spikes), 0, a .. " 0.30 s early: no spike charge")
		end
		-- exactly at the buffer edge (0.12 s = 7.2 frames -> 7 frames early) still tosses on the touchdown frame
		local r = Sim.run({
			frames = 90,
			airborneUntil = T,
			holdingServe = hold,
			inputs = { { frame = T - 7, action = "PrimaryHit", down = true } },
		})
		expect.equal(
			table.concat(Sim.frames(r, "TossFloater"), ","),
			tostring(T),
			"7 frames early -> touchdown frame"
		)
		-- the ball taken away in the air before touchdown -> no toss
		r = Sim.run({
			frames = 90,
			airborneUntil = T,
			holdingServe = { from = 0, to = T - 1 },
			inputs = { { frame = T - 2, action = "PrimaryHit", down = true } },
		})
		expect.equal(#Sim.framesAny(r, { "TossFloater", "TossJump" }), 0, "ball taken away: no toss")
		-- last press wins: LMB then RMB in the air -> one jump toss
		r = Sim.run({
			frames = 90,
			airborneUntil = T,
			holdingServe = hold,
			inputs = {
				{ frame = T - 3, action = "PrimaryHit", down = true },
				{ frame = T - 2, action = "BumpStance", down = true },
			},
		})
		expect.equal(#Sim.frames(r, "TossFloater"), 0, "last press wins: no floater")
		expect.equal(table.concat(Sim.frames(r, "TossJump"), ","), tostring(T), "last press wins: jump toss")
		expect.equal(r.state.tossRmbHeld, true, "RMB still held after the jump toss")
		-- RMB released before touchdown: the toss still fires, but no stale tossRmbHeld (the stance works next time)
		r = Sim.run({
			frames = 90,
			airborneUntil = T,
			holdingServe = hold,
			inputs = {
				{ frame = T - 2, action = "BumpStance", down = true },
				{ frame = T - 1, action = "BumpStance", down = false },
			},
		})
		expect.equal(table.concat(Sim.frames(r, "TossJump"), ","), tostring(T), "released early: jump toss")
		expect.equal(r.state.tossRmbHeld, false, "released early: tossRmbHeld cleared")
		expect.equal(r.state.pendingToss, nil, "pending cleared")
		-- reset clears a pending toss
		local s = InputLogic.new()
		s.pendingToss = { kind = "Floater", at = 1 }
		InputLogic.reset(s)
		expect.equal(s.pendingToss, nil, "reset clears pendingToss")
	end)

	test("T-072: reset clears everything", function()
		local s = InputLogic.new()
		s.spikeCharging, s.blockHeld, s.jumpReleasedAt, s.spikeTakeoffAt = true, true, 3, 3
		InputLogic.reset(s)
		expect.equal(s.spikeCharging, false)
		expect.equal(s.blockHeld, false)
		expect.equal(s.jumpReleasedAt, nil)
		expect.equal(s.spikeTakeoffAt, nil)
	end)

	-- T-067 / T-068 freeze edge: the hitter's pick arriving -3 … +3 frames around untilT. Server frame: the pick remote
	-- and the Heartbeat timeout check run in either order; exactly one outcome, spike to the pick before untilT, spike
	-- lost from untilT on (pickReason "late" at realNow >= untilT, so a pick in the timeout frame is late either way).
	test(
		"T-067 window: Stillpoint pick x timeout (exactly one of: spike to the pick, spike lost) @30/60/144",
		function()
			for _, fps in Windows.RATES do
				local dt = 1 / fps
				local T = math.round(30 * fps / 60)
				local untilT = T * dt
				for _, o in Windows.OFFSETS do
					for _, pickFirst in { true, false } do
						local frozen = true
						local outcomes: { string } = {}
						for f = 0, T + 10 do
							local now = f * dt
							local function heartbeat()
								if frozen and now >= untilT then
									frozen = false
									local e = TechniqueMath.freezeExit("timeout", true)
									table.insert(
										outcomes,
										if e.drop and e.spikeLost then "lost" else "timeout?"
									)
								end
							end
							local function pick()
								if f ~= T + o then
									return
								end
								local reason = StillpointMath.pickReason({
									frozen = frozen,
									isHitter = true,
									realNow = now,
									untilT = untilT,
									targetReason = nil,
									hasPath = true,
								})
								if reason == nil then
									frozen = false
									local e = TechniqueMath.freezeExit("pick", true)
									table.insert(outcomes, if e.drop or e.spikeLost then "pick?" else "spike")
								end
							end
							if pickFirst then
								pick()
								heartbeat()
							else
								heartbeat()
								pick()
							end
						end
						local label = string.format(
							"%d fps %+d frames, pick %s",
							fps,
							o,
							if pickFirst then "first" else "after the timeout check"
						)
						expect.equal(#outcomes, 1, label .. ": one outcome")
						expect.equal(outcomes[1], if o < 0 then "spike" else "lost", label)
					end
				end
			end
		end
	)

	-- R-246 item 5: the deadline at the click. The hitter clicks -3 … +3 frames around untilT; the client sends only a click
	-- before untilT (StillpointMath.clickTooLate) with its stamp; the server clamps the stamp (pickStamp) and judges late on
	-- it or on arrival (K3's bound). Every click before untilT -> picked; every click at / after -> late on the client
	-- (not sent) and late on the server too when sent anyway (a forged client); a forged early stamp gains nothing past
	-- K3's grace. The delay estimate is this click's uplink or 0.1 above it (a jittery link: this click was quick); in-row
	-- mutant: late on arrival only -> the quick post-untilT honest-stamp rows are picked.
	test(
		"R-246 item 5 window: click -3..+3 frames around untilT x uplink x 30/60/144, stamped deadline",
		function()
			local R = 0.25 -- Config.Net.MaxRewind
			local start = 0
			local mutantPicks = 0
			for _, fps in Windows.RATES do
				local dt = 1 / fps
				local T = math.round(30 * fps / 60)
				local untilT = T * dt
				for _, uplink in { 0, 0.1, 0.2, 0.3 } do
					for _, extra in { 0, 0.1 } do
						local grace = StillpointMath.pickGrace(uplink, uplink + extra, R)
						for _, o in Windows.OFFSETS do
							local click = (T + o) * dt
							local arrive = click + uplink
							local label = string.format(
								"%d fps uplink %.1f estimate +%.1f %+d frames",
								fps,
								uplink,
								extra,
								o
							)
							local function judge(raw: unknown, arrivalOnly: boolean): string?
								local stamp = StillpointMath.pickStamp(raw, start, arrive, R)
								return StillpointMath.pickReason({
									frozen = arrive < untilT + grace, -- the server's timeout at holdUntil ends the freeze
									isHitter = true,
									realNow = arrive,
									untilT = untilT,
									grace = grace,
									stamp = if arrivalOnly then nil else stamp,
									targetReason = nil,
									hasPath = true,
								})
							end
							local sent = not StillpointMath.clickTooLate(click, untilT)
							expect.equal(sent, o < 0, label .. ": sent only before untilT")
							local honest = judge(click, false)
							if o < 0 then
								if uplink <= R then
									expect.equal(honest, nil, label .. ": a pre-deadline click is picked")
								end
							else
								expect.truthy(
									honest ~= nil,
									label .. ": a post-deadline click sent anyway is refused"
								)
							end
							-- a forged early stamp: clamped to arrive - R, never accepted where the unstamped pick isn't
							if judge(nil, false) ~= nil then
								expect.truthy(
									judge(-1e9, false) ~= nil,
									label .. ": a forged early stamp gains nothing"
								)
							end
							-- the in-row mutant (late on arrival only) picks the quick post-untilT click refused above
							if o >= 0 and arrive < untilT + grace - 1e-9 then
								mutantPicks += 1
								expect.equal(
									judge(click, true),
									nil,
									label .. ": mutant (arrival only) would pick it"
								)
							end
						end
					end
				end
			end
			expect.truthy(mutantPicks >= 12, `rows where the arrival-only mutant differs ({mutantPicks})`)
		end
	)

	-- T-268 K3: the hitter clicks -3 … +3 frames around its countdown's end (untilT); the click reaches the server one
	-- uplink later (0 / 0.1 / 0.2 / 0.3 s); the server's timeout and "late" both sit at holdUntil = untilT + grace. Exactly
	-- one outcome; a click before untilT is a spike whenever the uplink fits the grace (<= MaxRewind), and a click at or
	-- after untilT is lost. Mutant: grace 0 (the old deadline) loses the pre-deadline clicks at lag > 0.
	test("T-268 K3 window: pick clicked around the countdown's end x uplink x timeout @30/60/144", function()
		local R = 0.25 -- Config.Net.MaxRewind
		for _, fps in Windows.RATES do
			local dt = 1 / fps
			local T = math.round(30 * fps / 60)
			local untilT = T * dt
			for _, uplink in { 0, 0.1, 0.2, 0.3 } do
				for _, mutant in { false, true } do
					local grace = if mutant then 0 else StillpointMath.pickGrace(uplink, uplink, R)
					local holdUntil = untilT + grace
					for _, o in Windows.OFFSETS do
						for _, pickFirst in { true, false } do
							-- the click lands in the first server frame at or after its arrival (frame index, no float drift)
							local landF = math.ceil(T + o + uplink / dt - 1e-6)
							local frozen = true
							local outcomes: { string } = {}
							for f = 0, T + math.ceil((R + 0.4) / dt) do
								local now = f * dt
								local function heartbeat()
									if frozen and now >= holdUntil then
										frozen = false
										table.insert(outcomes, "lost")
									end
								end
								local function pick()
									if f ~= landF then
										return
									end
									local reason = StillpointMath.pickReason({
										frozen = frozen,
										isHitter = true,
										realNow = now,
										untilT = untilT,
										grace = grace,
										targetReason = nil,
										hasPath = true,
									})
									if reason == nil then
										frozen = false
										table.insert(outcomes, "spike")
									end
								end
								if pickFirst then
									pick()
									heartbeat()
								else
									heartbeat()
									pick()
								end
							end
							local label = string.format(
								"%d fps uplink %.1f %+d frames%s, pick %s",
								fps,
								uplink,
								o,
								if mutant then " (mutant grace 0)" else "",
								if pickFirst then "first" else "after the timeout check"
							)
							expect.equal(#outcomes, 1, label .. ": one outcome")
							local inTime = landF * dt < holdUntil - 1e-9
							expect.equal(outcomes[1], if inTime then "spike" else "lost", label)
							if not mutant and o < 0 and uplink <= R then
								expect.equal(outcomes[1], "spike", label .. ": a pre-deadline click counts")
							end
							if o >= 0 and not mutant then
								-- a click at / after the countdown's end can still land inside the grace only when
								-- the real uplink is shorter than the estimate; here they're equal, so it's lost
								expect.equal(outcomes[1], "lost", label .. ": a post-deadline click is lost")
							end
							if mutant and o < 0 and uplink >= 3 * dt then
								expect.equal(outcomes[1], "lost", label .. ": the old deadline drops it")
							end
						end
					end
				end
			end
		end
	end)
end

--!strict
-- T-187 part 4 (Coder A), item 7: failure feedback in matches (GAMEFEEL_RESPONSIVENESS §3). A whiff swishes and says
-- EARLY / LATE 40 ms, a rejected touch fizzles with its reason, low stamina pulses the stamina bar red, and the T-165
-- timing grade is shown on the fire frame (predicted with the server's rule on the drawn path) and corrected by the
-- server's echo. Client presentation only: the hash doesn't move.
-- Rows:
--   1. whiffSide / whiffText / whiff: lateness known -> "LATE <ms>", ball coming -> EARLY, going -> LATE, no ball -> no
--      text (the swish still plays);
--   2. reject reasons in words, unknown reasons spelled out, the non-failures (spectator / ignored) show nothing;
--   3. graded: text + colour per grade; gradeKind maps Set / BackSet, Spike / Feint, nothing for Block / Dive / Serve;
--   4. predictGrade = the server's rule (TouchMath.gradeTouch on serverSweepSegment, Net.HitTolerance) at every
--      1/240 s across a pass through each kind's hitbox; perfect at the closest approach; a late-grace receive is late;
--      no path / before the path -> nil;
--   5. the pending table: right prediction -> nothing new; wrong -> the server's grade; no prediction + a server grade
--      -> shown; unknown / repeated echo -> nothing; a reject replaces the prediction and clears it; expire;
--   6. sounds: x master (0 silent, clamped at 1), perfect blip highest, every callout sound quieter than the spike
--      thump;
--   7. lowPulse: 0 at or above Stamina.SpikeCost, 0..1 sine at HUD.LowPulseRate below it, 0 Hz = steady; look: pops
--      from PopScale on the show frame, settles to 1, fades over the last FadeTime, gone at CalloutLife; time-based
--      (30 / 60 / 144 fps sample the same curve);
--   8. wiring (no feedback waits on the server): the controller shows a whiff and a predicted grade inside the report
--      handler (no task. / wait( / remote calls), the echo / reject only correct; ActionController predicts the grade
--      in fireReceive (late grace) / fireSet / fireSpike (not on a fault) and the whiff side in reportWhiff; HUD pulse;
--      ContactFeedback's callout sound honours the replay mute; setting + menu row + TuneList.
--   9. placement (T-187 Studio row, Dec 5): at 0.56 the ball clipped the text on a set and a spike (ball measured at
--      48-55 % of the screen height through the callout's life, 1408 x 564 viewport). The popped text stays below 0.56 +
--      a margin, the settled text clears the toast (Toast.luau, 0.62, 30 px) and the popped text stays above the charge
--      bar, on 360 / 564 / 720 / 1080 px tall screens.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) whiffSide with the dot sign flipped: row 1 fails.
--   (m2) rejectText without the spelled-out fallback (unknown -> nil): row 2 fails.
--   (m3) predictGrade without the late-grace branch: row 4 fails.
--   (m4) onEcho showing the server grade even when it equals the prediction: row 5 fails.
--   (m5) lowPulse ignoring the SpikeCost threshold: row 7 fails.
--   (m6) the controller's onReport not showing the predicted grade (waiting for the echo): row 8 fails.
--   (m7) HUD.Callout.Y back to 0.56: row 9 fails (ball band).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local TouchCallout = require("../src/shared/TouchCallout")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 500
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- facing +X
local SPEED = 30
local LEAD = 20
local STEP = 1 / 240

local function line(centre: Vector3, dir: Vector3): Trajectory.Trajectory
	return Trajectory.new(centre - dir.Unit * LEAD, dir.Unit * SPEED, T0, nil, 1e-9, 0)
end

local function serverGrade(
	kind: TouchMath.GradeKind,
	traj: Trajectory.Trajectory,
	t: number
): TouchMath.TimingGrade?
	local a, b = TouchMath.serverSweepSegment(traj, t)
	return TouchMath.gradeTouch(kind, ROOT, 1, a, b, TouchMath.sweepMid(traj, t), Config.Net.HitTolerance)
end

local function read(path: string): string
	return fs.readFile(path)
end

local function contains(src: string, needle: string): number?
	return string.find(src, needle, 1, true)
end

-- The body of `local function <name>(` up to the next top-level `end`.
local function fnBody(src: string, name: string): string
	local at = contains(src, "local function " .. name .. "(")
	assert(at, name)
	local stop = contains(string.sub(src, at), "\nend\n")
	assert(stop, name .. " end")
	return string.sub(src, at, at + stop)
end

return function(test)
	test("T-187 item 7 row 1: whiff side and text (LATE ms, EARLY, LATE, no ball)", function()
		local root = Vector3.new(0, 3, 0)
		local ball = Vector3.new(10, 6, 0)
		local coming = Vector3.new(-20, -2, 0)
		local going = Vector3.new(20, 2, 0)
		expect.equal(TouchCallout.whiffSide(0.04, ball, going, root), "late", "known lateness wins")
		expect.equal(TouchCallout.whiffSide(nil, ball, coming, root), "early", "ball still coming in")
		expect.equal(TouchCallout.whiffSide(nil, ball, going, root), "late", "ball going away")
		expect.equal(TouchCallout.whiffSide(nil, nil, nil, root), nil, "no ball in play")
		expect.equal(TouchCallout.whiffSide(nil, ball, coming, nil), nil, "no root")
		expect.equal(TouchCallout.whiffText(0.04, "late"), "LATE 40 ms", "ms text")
		expect.equal(TouchCallout.whiffText(0.0396, "late"), "LATE 40 ms", "rounded ms")
		expect.equal(TouchCallout.whiffText(nil, "early"), "EARLY", "early")
		expect.equal(TouchCallout.whiffText(nil, "late"), "LATE", "late without ms")
		expect.equal(TouchCallout.whiffText(nil, nil), nil, "no ball: no text")
		local quiet = TouchCallout.whiff(nil, nil)
		expect.equal(quiet.text, nil, "no-ball whiff has no text")
		expect.equal(quiet.sound, "swish", "but still swishes")
		local w = TouchCallout.whiff(0.04, "late")
		expect.equal(w.text, "LATE 40 ms", "whiff text")
		expect.equal(w.colour, "Whiff", "whiff colour")
		expect.truthy((Config.HUD.Callout.Colours :: any)[w.colour] ~= nil, "colour exists")
	end)

	test("T-187 item 7 row 2: reject reasons in words", function()
		expect.equal(TouchCallout.rejectText("out_of_range"), "OUT OF REACH", "out_of_range")
		expect.equal(TouchCallout.rejectText("own_touch"), "DOUBLE TOUCH", "own_touch")
		expect.equal(TouchCallout.rejectText("foot_fault"), "FOOT FAULT", "foot_fault")
		expect.equal(TouchCallout.rejectText("stale"), "BALL ALREADY TAKEN", "stale")
		expect.equal(TouchCallout.rejectText("brand_new_reason"), "BRAND NEW REASON", "unknown spelled out")
		expect.equal(TouchCallout.rejectText(""), nil, "empty reason: nothing")
		expect.equal(TouchCallout.rejectText("spectator"), nil, "spectator: nothing")
		expect.equal(TouchCallout.rejectText("ignored"), nil, "ignored: nothing")
		expect.equal(TouchCallout.rejected("spectator"), nil, "no callout either")
		local r = TouchCallout.rejected("out_of_range") :: TouchCallout.Callout
		expect.equal(r.sound, "fizzle", "fizzle")
		expect.equal(r.colour, "Rejected", "red")
		-- Every reason the server sends today has words (none falls through to nil by accident).
		local server = read("src/server/Services/TouchService.luau")
		for reason in string.gmatch(server, 'reject%(player, request, "([%w_]+)"%)') do
			if reason ~= "spectator" and reason ~= "ignored" then
				expect.truthy(TouchCallout.rejectText(reason) ~= nil, `server reason {reason} has words`)
			end
		end
	end)

	test("T-187 item 7 row 3: graded callouts and grade kinds", function()
		local texts = { perfect = "PERFECT", good = "GOOD", early = "EARLY", late = "LATE" }
		for grade, text in texts do
			local c = TouchCallout.graded(grade :: any)
			expect.equal(c.text, text, grade)
			expect.equal(c.sound, "grade", grade .. " sound")
			expect.equal(c.grade, grade, grade .. " pitch key")
			expect.truthy((Config.HUD.Callout.Colours :: any)[c.colour] ~= nil, grade .. " colour")
		end
		expect.truthy(
			TouchCallout.graded("perfect").colour ~= TouchCallout.graded("good").colour,
			"perfect stands out"
		)
		expect.equal(TouchCallout.gradeKind("Receive"), "Receive", "Receive")
		expect.equal(TouchCallout.gradeKind("Set"), "Set", "Set")
		expect.equal(TouchCallout.gradeKind("BackSet"), "Set", "BackSet")
		expect.equal(TouchCallout.gradeKind("Spike"), "Spike", "Spike")
		expect.equal(TouchCallout.gradeKind("Feint"), "Spike", "Feint")
		for _, k in { "Block", "Dive", "Serve", "Toss", "JumpToss" } do
			expect.equal(TouchCallout.gradeKind(k), nil, k .. " has no grade")
		end
	end)

	test("T-187 item 7 row 4: predictGrade = the server's rule across a pass", function()
		Tune.resetAll()
		local passes: { { kind: string, gk: TouchMath.GradeKind, dir: Vector3 } } = {
			{ kind = "Receive", gk = "Receive", dir = Vector3.new(-1, 0, 0) },
			{ kind = "Set", gk = "Set", dir = Vector3.new(0, -1, 0) },
			{ kind = "Spike", gk = "Spike", dir = Vector3.new(-0.3, -1, 0) },
			{ kind = "Feint", gk = "Spike", dir = Vector3.new(0, 0, 1) },
		}
		for _, p in passes do
			local traj = line(TouchMath.hitShape(p.gk, ROOT, 1).centre, p.dir)
			local graded = 0
			local t = T0
			while t <= T0 + 2 * LEAD / SPEED do
				local predicted = TouchCallout.predictGrade(p.kind, traj, t, ROOT, 1, false)
				expect.equal(predicted, serverGrade(p.gk, traj, t), `{p.kind} t {t - T0}`)
				if predicted then
					graded += 1
				end
				t += STEP
			end
			expect.truthy(graded > 10, p.kind .. " graded through the pass")
			expect.equal(
				TouchCallout.predictGrade(p.kind, traj, T0 + LEAD / SPEED, ROOT, 1, false),
				"perfect",
				p.kind .. " perfect at the closest approach"
			)
		end
		local traj = line(TouchMath.hitShape("Receive", ROOT, 1).centre, Vector3.new(-1, 0, 0))
		expect.equal(
			TouchCallout.predictGrade("Receive", traj, T0 + LEAD / SPEED, ROOT, 1, true),
			"late",
			"late-grace receive is late"
		)
		expect.equal(
			TouchCallout.predictGrade("Receive", nil, T0, ROOT, 1, true),
			"late",
			"late even with no path"
		)
		expect.equal(TouchCallout.predictGrade("Receive", nil, T0, ROOT, 1, false), nil, "no path")
		expect.equal(
			TouchCallout.predictGrade("Receive", traj, T0 - 0.1, ROOT, 1, false),
			nil,
			"before the path"
		)
		expect.equal(
			TouchCallout.predictGrade("Block", traj, T0 + 0.5, ROOT, 1, false),
			nil,
			"Block: no grade"
		)
	end)

	test("T-187 item 7 row 5: prediction corrected by the echo, replaced by a reject", function()
		local pending = TouchCallout.newPending()
		TouchCallout.remember(pending, 10, "good")
		expect.equal(TouchCallout.onEcho(pending, 10, "good"), nil, "right prediction: nothing new")
		expect.equal(TouchCallout.onEcho(pending, 10, "late"), nil, "answered once only")

		TouchCallout.remember(pending, 11, "good")
		local fix = TouchCallout.onEcho(pending, 11, "late") :: TouchCallout.Callout
		expect.equal(fix.text, "LATE", "wrong prediction: the server's grade")

		TouchCallout.remember(pending, 12, nil)
		local shown = TouchCallout.onEcho(pending, 12, "perfect") :: TouchCallout.Callout
		expect.equal(shown.text, "PERFECT", "no prediction: the server's grade shows")

		TouchCallout.remember(pending, 13, "good")
		expect.equal(TouchCallout.onEcho(pending, 13, nil), nil, "server sends none (blocked spike): keep")
		expect.equal(TouchCallout.onEcho(pending, 99, "good"), nil, "unknown echo")
		expect.equal(TouchCallout.onEcho(pending, nil, "good"), nil, "no requestTime")

		TouchCallout.remember(pending, 14, "perfect")
		local rej = TouchCallout.onReject(pending, 14, "out_of_range") :: TouchCallout.Callout
		expect.equal(rej.text, "OUT OF REACH", "reject replaces the grade")
		expect.equal(pending[14], nil, "and clears it")
		expect.equal(TouchCallout.onEcho(pending, 14, "good"), nil, "a late echo after the reject: nothing")
		expect.truthy(TouchCallout.onReject(pending, 77, "foot_fault") ~= nil, "a reject we did not predict")

		TouchCallout.remember(pending, 20, "good")
		TouchCallout.remember(pending, 25, "good")
		TouchCallout.expire(pending, 26, 2)
		expect.equal(pending[20], nil, "old prediction expired")
		expect.equal(pending[25], "good", "recent kept")
	end)

	test("T-187 item 7 row 6: callout sounds", function()
		local thump = Config.Feedback.Kinds.Spike.Volume
		for _, kind in { "swish", "fizzle", "grade" } do
			local v, pitch, id = TouchCallout.sound(kind :: any, "good", 1)
			expect.truthy(v > 0 and v < thump, kind .. " quieter than the spike thump")
			expect.truthy(pitch > 0, kind .. " pitch")
			expect.truthy(string.sub(id, 1, 11) == "rbxasset://", kind .. " built-in asset")
			expect.equal((TouchCallout.sound(kind :: any, "good", 0)), 0, kind .. " master 0 silent")
			expect.near((TouchCallout.sound(kind :: any, "good", 5)), v, 1e-9, kind .. " master clamped at 1")
		end
		local _, perfect = TouchCallout.sound("grade", "perfect", 1)
		local _, good = TouchCallout.sound("grade", "good", 1)
		local _, early = TouchCallout.sound("grade", "early", 1)
		local _, late = TouchCallout.sound("grade", "late", 1)
		expect.truthy(perfect > good and good > early and good > late, "perfect highest, off-grades lowest")
	end)

	test("T-187 item 7 row 7: low-stamina pulse and the callout's look", function()
		Tune.resetAll()
		local cost = Config.Stamina.SpikeCost
		local rate = Tune.get("HUD.LowPulseRate")
		expect.truthy(rate > 0, "pulses by default")
		for _, now in { 0, 0.13, 0.25, 1.7 } do
			expect.equal(TouchCallout.lowPulse(cost, now), 0, "at SpikeCost: no pulse")
			expect.equal(TouchCallout.lowPulse(cost + 20, now), 0, "full: no pulse")
		end
		local lo, hi = math.huge, -math.huge
		for i = 0, 600 do
			local p = TouchCallout.lowPulse(cost - 1, i / 600 / rate)
			lo, hi = math.min(lo, p), math.max(hi, p)
		end
		expect.near(lo, 0, 1e-6, "pulse reaches 0")
		expect.near(hi, 1, 1e-6, "pulse reaches 1")
		expect.near(TouchCallout.lowPulse(cost - 1, 0.5 / rate), 1, 1e-9, "peak at half a period")
		Tune.withOverrides({ ["HUD.LowPulseRate"] = 0 }, function()
			expect.equal(TouchCallout.lowPulse(0, 0.37), 0, "0 Hz: steady red")
		end)

		local c = Config.HUD.Callout
		local life = Tune.get("HUD.CalloutLife")
		local s0, tr0 = TouchCallout.look(0)
		expect.near(s0 :: number, c.PopScale, 1e-9, "pops on the show frame")
		expect.equal(tr0, 0, "fully visible on the show frame")
		local sPop = TouchCallout.look(c.PopTime)
		expect.near(sPop :: number, 1, 1e-9, "settled after PopTime")
		local _, trMid = TouchCallout.look(life - c.FadeTime)
		expect.equal(trMid, 0, "held until the fade")
		local _, trFade = TouchCallout.look(life - c.FadeTime / 2)
		expect.near(trFade, 0.5, 1e-9, "half faded")
		expect.equal((TouchCallout.look(life)), nil, "gone at the end of its life")
		expect.equal((TouchCallout.look(-0.01)), nil, "not before it was shown")
		-- frame-rate independence: the scale only depends on the age, and shrinks monotonically to 1
		for _, fps in { 30, 60, 144 } do
			local last = math.huge
			for f = 0, math.floor(c.PopTime * fps) + 1 do
				local s = TouchCallout.look(f / fps) :: number
				expect.truthy(s <= last + 1e-12, `{fps} fps scale monotone`)
				last = s
			end
			expect.near(last, 1, 1e-9, `{fps} fps settled`)
		end
		expect.truthy(c.FadeTime < life and c.PopTime < life - c.FadeTime, "pop, hold, fade fit in the life")
	end)

	test("T-187 item 7 row 8: wiring, and no feedback waits on the server", function()
		local ctl = read("src/client/Controllers/TouchCalloutController.luau")
		local onReport = fnBody(ctl, "onReport")
		expect.truthy(
			contains(onReport, "show(TouchCallout.whiff(report.late, report.side))") ~= nil,
			"whiff shown"
		)
		expect.truthy(
			contains(onReport, "show(TouchCallout.graded(report.grade))") ~= nil,
			"predicted grade shown"
		)
		expect.truthy(
			contains(onReport, "TouchCallout.remember(pending, clientTime, report.grade)") ~= nil,
			"pending"
		)
		for _, bad in { "task.", "wait(", "FireServer", "InvokeServer" } do
			expect.equal(contains(ctl, bad), nil, `controller has no {bad}`)
		end
		expect.truthy(contains(fnBody(ctl, "onTrajectory"), "TouchCallout.onEcho(") ~= nil, "echo corrects")
		expect.truthy(contains(fnBody(ctl, "onRejected"), "TouchCallout.onReject(") ~= nil, "reject replaces")
		expect.truthy(
			contains(fnBody(ctl, "show"), 'ClientSettings.get("TouchCallouts")') == nil,
			"via enabled()"
		)
		expect.truthy(
			contains(fnBody(ctl, "enabled"), 'ClientSettings.get("TouchCallouts")') ~= nil,
			"setting read"
		)

		local ac = read("src/client/Controllers/ActionController.luau")
		expect.truthy(
			contains(
				fnBody(ac, "fireReceive"),
				'predictGrade("Receive", old, root, clientTime, predictAt ~= nil)'
			) ~= nil,
			"receive grade, late grace"
		)
		expect.truthy(
			contains(fnBody(ac, "fireSet"), 'predictGrade("Set", old, root, clientTime, false)') ~= nil,
			"set"
		)
		local spike = fnBody(ac, "fireSpike")
		expect.truthy(
			contains(spike, "if fault then nil else predictGrade(payload.kind, old, root, clientTime, false)")
				~= nil,
			"spike / feint grade, none on a fault"
		)
		-- the grade is predicted from the path the touch was fired on: before the prediction replaces it
		for _, name in { "fireReceive", "fireSet", "fireSpike" } do
			local body = fnBody(ac, name)
			local report = contains(body, "reportRequest(") :: number
			local predict = contains(body, "predictTouch(") :: number
			expect.truthy(
				report ~= nil and predict ~= nil and report < predict,
				name .. " reports before predicting"
			)
		end
		local whiff = fnBody(ac, "reportWhiff")
		expect.truthy(contains(whiff, "side = TouchCallout.whiffSide(") ~= nil, "whiff side")

		local hud = read("src/client/Controllers/HUDController.luau")
		expect.truthy(contains(hud, "TouchCallout.lowPulse(predicted, now)") ~= nil, "HUD pulse")
		local cf = read("src/client/Controllers/ContactFeedback.luau")
		local cs = string.sub(cf, contains(cf, "function ContactFeedback:CalloutSound(") :: number)
		local muteAt = contains(cs, "if muted then") :: number
		local playAt = contains(cs, ":Play()") :: number
		expect.truthy(
			muteAt ~= nil and playAt ~= nil and muteAt < playAt,
			"callout sound honours the replay mute"
		)

		expect.equal(Config.Settings.Defaults.TouchCallouts, true, "setting on by default")
		local menu = read("src/client/Controllers/SettingsMenuController.luau")
		expect.truthy(contains(menu, '"TouchCallouts")') ~= nil, "menu row")
		expect.truthy(Tune.isListed("HUD.CalloutLife") and Tune.isListed("HUD.LowPulseRate"), "TuneList")
	end)
	test("T-187 item 7 row 9: the callout sits clear of the ball, the toast and the bars", function()
		local C = Config.HUD.Callout
		local HUD = Config.HUD
		-- the lowest ball edge seen under a callout in the Studio row (set and spike), as a fraction of the height
		local BALL_LOW = 0.552
		local toast = read("src/client/Toast.luau")
		expect.truthy(contains(toast, "UDim2.fromScale(0.5, 0.62)") ~= nil, "toast line at 0.62")
		expect.truthy(contains(toast, "UDim2.fromOffset(0, 30)") ~= nil, "toast 30 px tall")
		local ctl = read("src/client/Controllers/TouchCalloutController.luau")
		expect.truthy(contains(ctl, "label.AnchorPoint = Vector2.new(0.5, 0.5)") ~= nil, "centred on C.Y")
		expect.truthy(contains(ctl, "label.Position = UDim2.fromScale(0.5, C.Y)") ~= nil, "placed at C.Y")
		for _, h in { 360, 564, 720, 1080 } do
			local centre = C.Y * h
			local half, popped = C.Height / 2, C.Height * C.PopScale / 2
			expect.truthy(centre - popped >= (BALL_LOW + 0.02) * h, `{h} px: popped text below the ball band`)
			expect.truthy(centre - half >= 0.62 * h + 15, `{h} px: settled text below the toast`)
			local chargeTop = h - HUD.BottomOffset - HUD.StaminaHeight - HUD.ChargeGap - HUD.ChargeHeight
			expect.truthy(centre + popped <= chargeTop - 4, `{h} px: popped text above the charge bar`)
		end
	end)
end

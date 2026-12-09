--!strict
-- T-134: the B self-toss practice ball (SelfToss + InputLogic's practice branch + the client wiring).
--   * the B gate: every refusal with its reason, the order (rate limit, then a second press removes, then the
--     refusals), and the match ball landing at -3..+3 frames (live before, given after) at 30 / 60 / 144 fps;
--   * charge -> height: the table, the clamps, the built toss's apex above the hand (Toss feel, straight up);
--   * release timing: LMB pressed on the ground while holding, released at ChargeTime -3..+3 frames: exactly one toss,
--     the charge rising to full, no spike / receive / serve effect; an air press, a release after the ball went away and a
--     forced release toss nothing;
--   * the end rules: a rally start wins, our serve hold, a respawn, LandLinger after the landing at -3..+3 frames;
--   * ownership: the ball exists only on the owner's client (nothing in src/server reads it; a touch on it is never
--     sent, the one FireServer goes through sendTouch); a new match path ends it at once;
--   * the binding: PracticeBall = B, a Controls row, bindable; TuneList rows + the Min / Max pair.
--   * R-240 item 3: the toss charge ends with its ball: held -> charging kept; the ball ending -1 / 0 / +1 frames before
--     the release (30 / 60 / 144 fps) -> charging false and the charge bar at 0 on that frame, no PracticeToss; the HUD's
--     GetCharge reads the Toss charge only while the ball is held.
-- Mutations: an end rule that ignores the rally start, a gate without the live-ball refusal, and a step without
-- R-240's charge clear, are caught (checked here on copies).

local fs = require("@lune/fs")

local Actions = require("../src/shared/Actions")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local SelfToss = require("../src/shared/SelfToss")
local SettingsSchema = require("../src/shared/SettingsSchema")
local Trajectory = require("../src/shared/Trajectory")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local RATES = { 30, 60, 144 }
local OFFSETS = { -3, -2, -1, 0, 1, 2, 3 }
local C = Config.SelfToss

local function world(over: { [string]: any }?): SelfToss.PressWorld
	local w: SelfToss.PressWorld = {
		now = 100,
		lastPressAt = nil,
		active = false,
		hasRoot = true,
		holdingServe = false,
		ballLive = false,
		diving = false,
	}
	for k, v in over or {} do
		(w :: any)[k] = v
	end
	return w
end

local function env(now: number, hold: boolean, airborne: boolean?): InputLogic.Env
	return {
		now = now,
		airborne = airborne == true,
		holdingServe = false,
		ownTossLive = false,
		diving = false,
		primaryDown = false,
		bumpDown = false,
		grace = 0.15,
		tossLandBuffer = 0.12,
		practiceHold = hold,
	}
end

local function has(fx: { string }, name: string): boolean
	return table.find(fx, name) ~= nil
end

-- every effect a practice LMB must never produce
local TOUCH_FX = {
	"SpikeStart",
	"SpikeStartTakeoffPress",
	"SpikeRelease",
	"ReceiveStart",
	"ReceiveRelease",
	"TossFloater",
	"TossJump",
	"TryServe",
}

local function noTouchFx(fx: { string }, label: string)
	for _, name in TOUCH_FX do
		expect.equal(has(fx, name), false, `{label}: no {name}`)
	end
end

type EndFn = (SelfToss.EndWorld) -> SelfToss.EndReason?
type StepFn = (InputLogic.State, InputLogic.Env) -> { string }

-- R-240 item 3 rows; true when every row holds for `step`. Press at t 1 holding the ball, release at 1.5 (frame-aligned),
-- the ball gone from frame (release - back) on; each frame runs step, then the release event on the release frame.
local function chargeRowsHold(step: StepFn): boolean
	for _, fps in RATES do
		local dt = 1 / fps
		local releaseFrame = math.floor(0.5 * fps + 0.5)
		for _, back in { -1, 0, 1, 99 } do -- -1 = the ball ends a frame AFTER the release (control); 99 = never
			local endFrame = if back == 99 then math.huge else releaseFrame - back
			local s = InputLogic.new()
			InputLogic.onInput(s, "PrimaryHit", true, env(1, true))
			local cancelled, tossed = 0, false
			for i = 1, releaseFrame do
				local t = 1 + i * dt
				local hold = i < endFrame
				local fx = step(s, env(t, hold))
				if has(fx, "PracticeChargeCancel") then
					cancelled += 1
				end
				local barOn = InputLogic.practiceChargeAt(s, t) > 0
				if hold then
					if not s.practiceCharging or not barOn then
						return false -- held: charging kept, the bar on
					end
				elseif s.practiceCharging or barOn then
					return false -- gone: cleared on that very frame, the bar off
				end
				if i == releaseFrame then
					local rel = InputLogic.onInput(s, "PrimaryHit", false, env(t, hold))
					tossed = has(rel, "PracticeToss")
					for _, name in TOUCH_FX do
						if has(rel, name) then
							return false
						end
					end
				end
			end
			local gone = back >= 0 and back ~= 99
			if tossed == gone or cancelled ~= (if gone then 1 else 0) then
				return false
			end
		end
	end
	return true
end
type PressFn = (SelfToss.PressWorld) -> SelfToss.PressResult

-- The end-rule rows; true when every row holds for `ending`.
local function endRowsHold(ending: EndFn): boolean
	local base: SelfToss.EndWorld =
		{ serverPath = false, holdingServe = false, respawned = false, landTime = nil, now = 50 }
	local function w(over: { [string]: any }): SelfToss.EndWorld
		local c = table.clone(base)
		for k, v in over do
			(c :: any)[k] = v
		end
		return c
	end
	local rows: { { any } } = {
		{ base, nil },
		{ w({ serverPath = true }), "rally" },
		{ w({ serverPath = true, holdingServe = true, respawned = true, landTime = 0 }), "rally" },
		{ w({ holdingServe = true }), "serve_given" },
		{ w({ holdingServe = true, respawned = true }), "serve_given" },
		{ w({ respawned = true }), "respawn" },
		{ w({ landTime = 49 }), "landed" }, -- 1 s ago = LandLinger
		{ w({ landTime = 49.5 }), nil },
	}
	for _, row in rows do
		if ending(row[1]) ~= row[2] then
			return false
		end
	end
	return true
end

-- The gate rows; true when every row holds for `press`.
local function gateRowsHold(press: PressFn): boolean
	local rows: { { any } } = {
		{ world(), "give" },
		{ world({ hasRoot = false }), "no_character" },
		{ world({ holdingServe = true }), "serve_held" },
		{ world({ ballLive = true }), "rally_live" },
		{ world({ diving = true }), "diving" },
		{ world({ active = true }), "remove" },
		{ world({ active = true, ballLive = true }), "remove" }, -- B again always takes ours away
		{ world({ lastPressAt = 100 - C.PressCooldown / 2 }), "ignored" },
		{ world({ lastPressAt = 100 - C.PressCooldown / 2, active = true }), "ignored" },
		{ world({ lastPressAt = 100 - C.PressCooldown }), "give" },
		{ world({ hasRoot = false, ballLive = true }), "no_character" },
		{ world({ holdingServe = true, ballLive = true }), "serve_held" },
		{ world({ ballLive = true, diving = true }), "rally_live" },
	}
	for _, row in rows do
		if press(row[1]) ~= row[2] then
			return false
		end
	end
	return true
end

return function(test)
	test(
		"T-134: the B gate: every refusal with its reason, in order; a second press removes; the rate limit",
		function()
			expect.truthy(gateRowsHold(SelfToss.press), "gate rows")
			-- mutation: a gate without the live-ball refusal is caught
			local mutant: PressFn = function(w: SelfToss.PressWorld): SelfToss.PressResult
				local c = table.clone(w)
				c.ballLive = false
				return SelfToss.press(c)
			end
			expect.equal(gateRowsHold(mutant), false, "mutation (no rally_live) caught")
		end
	)

	test(
		"T-134: the match ball landing at -3..+3 frames: B refused while it flies, given from the landing frame",
		function()
			local traj = Trajectory.new(
				Vector3.new(0, 10, 5),
				Vector3.new(0, 20, 0),
				3,
				nil,
				BallSim.feelFor("Receive")
			)
			local land = BallSim.plan(traj).landTime
			expect.truthy(land > 3, "a real landing")
			for _, fps in RATES do
				local dt = 1 / fps
				for _, k in OFFSETS do
					local now = land + k * dt
					local live = SelfToss.ballLive(land, now)
					local got = SelfToss.press(world({ now = now, ballLive = live }))
					local label = `{fps} fps {k}f`
					expect.equal(got, if k < 0 then "rally_live" else "give", label)
				end
			end
			expect.equal(SelfToss.ballLive(nil, 5), false, "no match path = not live")
		end
	)

	test("T-134: B rate limit at PressCooldown -3..+3 frames (30 / 60 / 144 fps)", function()
		for _, fps in RATES do
			local dt = 1 / fps
			for _, k in OFFSETS do
				local got = SelfToss.press(world({ now = 100 + C.PressCooldown + k * dt, lastPressAt = 100 }))
				expect.equal(got, if k < 0 then "ignored" else "give", `{fps} fps {k}f`)
			end
		end
	end)

	test(
		"T-134: charge -> height table and the built toss (straight up, apex above the hand, Toss feel)",
		function()
			expect.equal(C.MinHeight, 8, "Min 8 (the human's video)")
			expect.equal(C.MaxHeight, 22, "Max 22")
			local rows = {
				{ -0.5, C.MinHeight },
				{ 0, C.MinHeight },
				{ 0.25, C.MinHeight + 0.25 * (C.MaxHeight - C.MinHeight) },
				{ 0.5, (C.MinHeight + C.MaxHeight) / 2 },
				{ 1, C.MaxHeight },
				{ 2, C.MaxHeight },
			}
			local hand = Vector3.new(-30, 4.3, 7)
			local g, k = BallSim.feelFor("Toss")
			for _, row in rows do
				local charge, want = row[1], row[2]
				expect.near(SelfToss.height(charge), want, 1e-9, `height({charge})`)
				local traj = SelfToss.build(hand, charge, 12)
				expect.vecNear(traj.p0, hand, 1e-9, "starts at the hand")
				expect.equal(traj.t0, 12, "t0")
				expect.equal(traj.gravity, g, "Toss gravity")
				expect.equal(traj.drag, k, "Toss drag")
				expect.near(traj.v0.X, 0, 1e-12, "no X drift")
				expect.near(traj.v0.Z, 0, 1e-12, "no Z drift")
				local apex = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
				expect.near(apex.Y - hand.Y, want, 1e-3, `apex above the hand at charge {charge}`)
				expect.near(apex.X, hand.X, 1e-9, "apex straight above X")
				expect.near(apex.Z, hand.Z, 1e-9, "apex straight above Z")
			end
			-- held time -> charge
			expect.equal(SelfToss.charge(0), 0, "tap")
			expect.near(SelfToss.charge(C.ChargeTime / 2), 0.5, 1e-9, "half")
			expect.equal(SelfToss.charge(C.ChargeTime), 1, "full")
			expect.equal(SelfToss.charge(C.ChargeTime * 3), 1, "clamped")
			expect.equal(SelfToss.charge(-1), 0, "never negative")
		end
	)

	test(
		"T-134: release at ChargeTime -3..+3 frames: one toss, charge rising to full, no touch effect",
		function()
			for _, fps in RATES do
				local dt = 1 / fps
				local P = 20
				local full = math.ceil(C.ChargeTime * fps - 1e-6) -- the first frame at or past ChargeTime
				local last = -1
				for _, k in OFFSETS do
					local s = InputLogic.new()
					local label = `{fps} fps {k}f`
					local down = InputLogic.onInput(s, "PrimaryHit", true, env(P * dt, true))
					expect.truthy(
						has(down, "PracticeChargeStart"),
						label .. ": charge starts on the press frame"
					)
					noTouchFx(down, label .. " press")
					local mid = InputLogic.practiceChargeAt(s, (P + 1) * dt)
					expect.truthy(mid > 0 and mid < 1, label .. ": the HUD charge runs")
					local r = P + full + k
					local up = InputLogic.onInput(s, "PrimaryHit", false, env(r * dt, true))
					expect.equal(#up, 1, label .. ": one effect")
					expect.truthy(has(up, "PracticeToss"), label .. ": tossed")
					noTouchFx(up, label .. " release")
					local charge = s.practiceTossCharge
					expect.near(charge, math.min(1, (r - P) * dt / C.ChargeTime), 1e-9, label .. ": charge")
					expect.truthy(charge >= last, label .. ": charge never falls with a later release")
					last = charge
					if k >= 0 then
						expect.near(charge, 1, 1e-9, label .. ": full from ChargeTime")
					end
					expect.equal(s.practiceCharging, false, label .. ": charge over")
					expect.equal(InputLogic.practiceChargeAt(s, r * dt), 0, label .. ": HUD charge gone")
					-- a second release tosses nothing
					expect.equal(
						#InputLogic.onInput(s, "PrimaryHit", false, env((r + 1) * dt, true)),
						0,
						label .. ": once"
					)
				end
			end
		end
	)

	test(
		"T-134: an air press, a release after the ball went away and a forced release toss nothing",
		function()
			local s = InputLogic.new()
			local air = InputLogic.onInput(s, "PrimaryHit", true, env(1, true, true))
			expect.equal(#air, 0, "air press: nothing")
			expect.equal(
				#InputLogic.onInput(s, "PrimaryHit", false, env(1.5, true, true)),
				0,
				"air release: nothing"
			)

			s = InputLogic.new()
			InputLogic.onInput(s, "PrimaryHit", true, env(1, true))
			local gone = InputLogic.onInput(s, "PrimaryHit", false, env(1.5, false)) -- second B / a rally ended it
			expect.equal(#gone, 0, "released after the ball went away: nothing")
			expect.equal(s.practiceCharging, false, "charge cleared")

			s = InputLogic.new()
			InputLogic.onInput(s, "PrimaryHit", true, env(1, true))
			local forced = InputLogic.onEvent(s, "PrimaryHit", false, "forced", env(1.5, true))
			expect.equal(has(forced, "PracticeToss"), false, "forced release: no toss")
			expect.equal(s.practiceCharging, false, "forced release: charge cleared")

			-- control: without the practice ball the ground LMB is the normal (take-off) press
			s = InputLogic.new()
			local plain = InputLogic.onInput(s, "PrimaryHit", true, env(1, false))
			expect.equal(has(plain, "PracticeChargeStart"), false, "no practice ball: no toss charge")
			expect.equal(s.lmbHeldFromGround, true, "no practice ball: LMB held from the ground (T-052)")
			-- and the reset clears a running toss charge (CharacterAdded)
			s = InputLogic.new()
			InputLogic.onInput(s, "PrimaryHit", true, env(1, true))
			InputLogic.reset(s)
			expect.equal(s.practiceCharging, false, "reset clears it")
		end
	)

	test(
		"R-240 item 3: the toss charge ends with its ball (-1 / 0 / +1 frames before the release, 30 / 60 / 144 fps)",
		function()
			expect.truthy(chargeRowsHold(InputLogic.step), "charge rows")
			local mutant: StepFn = function(st: InputLogic.State, e: InputLogic.Env): { string }
				local was = st.practiceCharging
				local fx = InputLogic.step(st, e)
				st.practiceCharging = was -- the clear dropped
				local i = table.find(fx, "PracticeChargeCancel")
				if i then
					table.remove(fx, i)
				end
				return fx
			end
			expect.equal(chargeRowsHold(mutant), false, "mutation (no clear) caught")
			-- the HUD: GetCharge reads the Toss charge only while the ball is in the hand
			local ac = fs.readFile("src/client/Controllers/ActionController.luau"):gsub("\r", "")
			expect.truthy(
				string.find(ac, "if st.practiceCharging and BallRenderer:IsPracticeHold() then", 1, true)
					~= nil,
				"GetCharge gated on IsPracticeHold"
			)
		end
	)

	test(
		"T-134: the end rules (rally start wins; serve hold; respawn; LandLinger after landing at -3..+3 frames)",
		function()
			expect.truthy(endRowsHold(SelfToss.ending), "end rows")
			local mutant: EndFn = function(w: SelfToss.EndWorld): SelfToss.EndReason?
				local c = table.clone(w)
				c.serverPath = false
				return SelfToss.ending(c)
			end
			expect.equal(endRowsHold(mutant), false, "mutation (rally start ignored) caught")
			for _, fps in RATES do
				local dt = 1 / fps
				for _, k in OFFSETS do
					local got = SelfToss.ending({
						serverPath = false,
						holdingServe = false,
						respawned = false,
						landTime = 20,
						now = 20 + C.LandLinger + k * dt,
					})
					expect.equal(got, if k < 0 then nil else "landed", `{fps} fps {k}f`)
				end
			end
			expect.equal(
				SelfToss.ending({
					serverPath = false,
					holdingServe = false,
					respawned = false,
					landTime = nil,
					now = 1e6,
				}),
				nil,
				"a held ball never lands"
			)
		end
	)

	test("T-134: ownership: the ball lives on the owner's client only; its touches are never sent", function()
		-- nothing on the server knows it (no remote, no bot read): no other player or bot can touch it, it never scores
		for _, path in
			{
				"src/server",
				"src/shared/BotBrain.luau",
				"src/shared/BotTeam.luau",
				"src/shared/BotDriver.luau",
			}
		do
			local files = if fs.isDir(path) then fs.readDir(path) else { "" }
			for _, name in files do
				local file = if name == "" then path else `{path}/{name}`
				if fs.isFile(file) then
					local src = fs.readFile(file)
					expect.equal(string.find(src, "SelfToss", 1, true), nil, file .. " reads no SelfToss")
					expect.equal(
						string.find(src, "PracticeBall", 1, true),
						nil,
						file .. " reads no PracticeBall"
					)
				end
			end
		end
		for _, name in fs.readDir("src/server/Services") do
			local src = fs.readFile(`src/server/Services/{name}`)
			expect.equal(string.find(src, "SelfToss", 1, true), nil, name .. " reads no SelfToss")
		end
		local action = fs.readFile("src/client/Controllers/ActionController.luau")
		local _, fires = string.gsub(action, "requestRemote:FireServer%(", "")
		expect.equal(fires, 1, "one touch send, in sendTouch")
		expect.truthy(
			string.find(
				action,
				"local function sendTouch%(payload: Types.TouchRequestPayload%)\n\tif BallRenderer:IsPractice%(%) then\n\t\treturn\n\tend\n.-\tflagFlush%(%)[^\n]*\n\trequestRemote:FireServer%(payload%)"
			),
			"sendTouch returns before the send on the practice ball"
		)
		local _, predicts = string.gsub(action, "BallRenderer:Predict%(", "")
		expect.equal(predicts, 1, "one Predict call, in predictTouch")
		expect.truthy(
			string.find(action, "BallRenderer:PracticeTouch%(\n\t\t\ttraj,\n\t\t\tkind,"), -- T-262: + the grade
			"practice touches drawn locally"
		)
		local _, sends = string.gsub(action, "sendTouch%(payload%)", "")
		expect.equal(sends, 6, "receive / set / serve / spike / block / dive all go through sendTouch")
		local renderer = fs.readFile("src/client/Controllers/BallRenderer.luau")
		expect.truthy(
			string.find(renderer, "if practice or practiceHold then\n\t\t-- T-134: a rally starts", 1, true),
			"a new match path ends the practice ball at once"
		)
		expect.truthy(
			string.find(renderer, "if not authoritative or practice then", 1, true),
			"no server prediction on the practice ball"
		)
	end)

	test("T-134: PracticeBall = B, a Controls row, bindable; TuneList rows + the height pair", function()
		expect.truthy(table.find(Actions.List, "PracticeBall"), "an action")
		expect.equal(Actions.DefaultBindings.PracticeBall[1], Enum.KeyCode.B, "default B")
		expect.equal(Actions.Labels.PracticeBall, "Practice ball", "label")
		expect.truthy(table.find(SettingsSchema.ControlsRows, "PracticeBall"), "Controls row")
		expect.truthy(SettingsSchema.isBindable("PracticeBall"), "bindable")
		for action, list in Actions.DefaultBindings do
			if action ~= "PracticeBall" then
				expect.equal(table.find(list, Enum.KeyCode.B), nil, `B not also bound to {action}`)
			end
		end
		local listed: { [string]: boolean } = {}
		for _, e in TuneList.Entries do
			listed[e.path] = true
		end
		for _, path in
			{ "SelfToss.ChargeTime", "SelfToss.MinHeight", "SelfToss.MaxHeight", "SelfToss.LandLinger" }
		do
			expect.truthy(listed[path], path .. " in TuneList")
		end
		local paired = false
		for _, p in TuneList.Pairs do
			if p.low == "SelfToss.MinHeight" and p.high == "SelfToss.MaxHeight" then
				paired = true
			end
		end
		expect.truthy(paired, "Min <= Max pair")
	end)
end

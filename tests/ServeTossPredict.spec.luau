--!strict
-- R-035: the local serve toss is predicted. The client builds the toss with the server's own builder
-- (TouchMath.buildToss) from its root at the press and draws it at once (BallRenderer:PredictToss, the held ball hidden
-- by HeldBalls.ownTossOverride); a Player's toss starts on the server at TouchMath.tossStart(clientTime) (clamped to
-- now - Net.MaxRewind .. now), echoes requestTime = clientTime and is issued at t0; every refusal answers TouchRejected
-- kind Toss / JumpToss with a toss_* reason; a cancelled toss prediction is hidden (Reconcile.tossCancelTarget), not
-- left drawn as a ghost.
-- Rows: buildToss = the old server construction field by field (level / 30 deg yaw, both kinds, standY nil / set);
-- tossStart table + the lag table (correction 0 at one-way 0 / 0.05 / 0.13 / 0.25; > 0 past MaxRewind; mutation
-- t0 = receipt -> studs off); the serve hit window with issuedAt = t0 vs receipt (mutation -> stale); tossStandY;
-- tossCancelTarget; ownTossOverride sequence; FeedbackMath skips a toss echo; source rows (server reasons, rewind,
-- echo; client predict; cancel hides; BodyAnimator ends on the refusal).

local fs = require("@lune/fs")

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local FeedbackMath = require("../src/shared/FeedbackMath")
local HeldBalls = require("../src/shared/HeldBalls")
local Reconcile = require("../src/shared/Reconcile")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000
local MAX_REWIND = Config.Net.MaxRewind
local LEVEL = CFrame.lookAt(Vector3.new(-48, 4.65, 0), Vector3.new(-47, 4.65, 0))
local YAWED = CFrame.lookAt(Vector3.new(-46, 4.9, 3), Vector3.new(-46 + math.cos(math.rad(30)), 4.9, 3 + 0.5))
local REASONS = {
	"toss_waiting",
	"toss_kind",
	"toss_not_holding",
	"toss_replay",
	"toss_spectator",
	"toss_rate",
	"toss_not_grounded",
}

-- The server's construction before R-035 (ServeService onToss, inline), kept here as the reference.
local function oldServerToss(based: CFrame, standY: number?, kind: string, t: number): Trajectory.Trajectory
	local origin = TouchMath.serveTossOrigin(based, standY)
	local p0 = TouchMath.serveHoldPoint(origin)
	local v0 = if kind == "Jump"
		then TouchMath.jumpToss(p0, origin.LookVector)
		else TouchMath.floaterTossVelocity(origin)
	local g, k = BallSim.feelFor("Toss")
	return Trajectory.new(p0, v0, t, nil, g, k)
end

-- How far the server's toss is from the client's prediction at server time `at` (the reconcile log's correction).
local function correction(predicted: Trajectory.Trajectory, server: Trajectory.Trajectory, at: number): number
	return (Trajectory.positionAt(server, at) - Trajectory.positionAt(predicted, at)).Magnitude
end

local function has(s: string, needle: string, label: string)
	expect.truthy(string.find(s, needle, 1, true) ~= nil, `{label}: {needle}`)
end

return function(test)
	test("buildToss = the old server construction, field by field", function()
		for _, root in { LEVEL, YAWED } do
			for _, kind in { "Floater", "Jump" } do
				for _, standY in { 4.5, -1 } do
					local y: number? = if standY < 0 then nil else standY
					local tag = `{kind} root=({root.Position}) standY={y}`
					local a = TouchMath.buildToss(root, y, kind, T0)
					local b = oldServerToss(root, y, kind, T0)
					expect.vecNear(a.p0, b.p0, 0, `{tag}: p0`)
					expect.vecNear(a.v0, b.v0, 0, `{tag}: v0`)
					expect.equal(a.t0, b.t0, `{tag}: t0`)
					expect.equal(a.gravity, b.gravity, `{tag}: gravity`)
					expect.equal(a.drag, b.drag, `{tag}: drag`)
				end
			end
		end
		local f, j =
			TouchMath.buildToss(LEVEL, nil, "Floater", T0), TouchMath.buildToss(LEVEL, nil, "Jump", T0)
		expect.truthy((f.v0 - j.v0).Magnitude > 1, "Floater and Jump v0 differ (the kind is read)")
		local level, yawed =
			TouchMath.buildToss(LEVEL, nil, "Jump", T0), TouchMath.buildToss(YAWED, nil, "Jump", T0)
		expect.truthy(math.abs(level.v0.Z - yawed.v0.Z) > 0.1, "the yawed root tosses along its facing")
	end)

	test("tossStart table", function()
		local f = TouchMath.tossStart
		local now = T0
		expect.equal(MAX_REWIND, 0.25, "Net.MaxRewind")
		expect.equal(f(nil, now, MAX_REWIND), now, "no clientTime -> now")
		expect.equal(f(0 / 0, now, MAX_REWIND), now, "NaN -> now")
		expect.equal(f(math.huge, now, MAX_REWIND), now, "inf -> now")
		expect.equal(f(-math.huge, now, MAX_REWIND), now, "-inf -> now")
		expect.equal(f(now - 0.13, now, MAX_REWIND), now - 0.13, "one trip back -> the press")
		expect.equal(f(now - MAX_REWIND, now, MAX_REWIND), now - MAX_REWIND, "exactly MaxRewind -> the press")
		expect.equal(
			f(now - MAX_REWIND - 0.01, now, MAX_REWIND),
			now - MAX_REWIND,
			"older -> now - MaxRewind"
		)
		expect.equal(f(now + 0.05, now, MAX_REWIND), now, "a future press -> now")
	end)

	test(
		"lag table: the server's toss = the prediction up to MaxRewind; mutation t0 = receipt is off",
		function()
			for _, kind in { "Floater", "Jump" } do
				local press = T0
				local predicted = TouchMath.buildToss(LEVEL, 4.5, kind, press)
				for _, oneWay in { 0, 0.05, 0.13, 0.25, 0.4 } do
					local receipt = press + oneWay
					local server =
						TouchMath.buildToss(LEVEL, 4.5, kind, TouchMath.tossStart(press, receipt, MAX_REWIND))
					local at = receipt + oneWay -- when the answer reaches the tosser
					local c = correction(predicted, server, at)
					local old = correction(predicted, oldServerToss(LEVEL, 4.5, kind, receipt), at)
					print(
						string.format(
							"  R-035 %s one-way %.2f s: correction %.3f studs (t0 = receipt: %.3f)",
							kind,
							oneWay,
							c,
							old
						)
					)
					if oneWay <= MAX_REWIND then
						expect.near(c, 0, 1e-9, `{kind} one-way {oneWay}: correction`)
					else
						expect.truthy(c > 0, `{kind} one-way {oneWay}: past MaxRewind the clamp shows`)
					end
					if oneWay >= 0.05 then
						expect.truthy(
							old > 0.5,
							`{kind} one-way {oneWay}: mutation (t0 = receipt) is {old} studs off`
						)
					end
				end
			end
		end
	)

	test(
		"serve hit window: issued at t0 keeps an early hit live; mutation issuedAt = receipt -> stale",
		function()
			local press, receipt = T0, T0 + 0.13
			local toss =
				TouchMath.buildToss(LEVEL, 4.5, "Floater", TouchMath.tossStart(press, receipt, MAX_REWIND))
			local landTime = BallSim.plan(toss).landTime
			local hit = press + 0.1 -- a hit pressed before the toss reached the server
			expect.equal(
				TouchMath.touchWindowReason(hit, toss.t0, landTime, toss.t0),
				nil,
				"issued at t0 -> live"
			)
			expect.equal(
				TouchMath.touchWindowReason(hit, toss.t0, landTime, receipt),
				"stale",
				"mutation -> stale"
			)
			expect.equal(
				TouchMath.touchWindowReason(press, toss.t0, landTime, toss.t0),
				"stale",
				"at t0 itself -> stale"
			)
		end
	)

	test("tossStandY", function()
		expect.equal(TouchMath.tossStandY(5.3, nil, 2, 1), 5.3, "no floor hit -> the root's Y")
		expect.equal(TouchMath.tossStandY(5.3, 0.5, 2, 1), 3.5, "floor + hip + half")
	end)

	test("tossCancelTarget", function()
		expect.equal(Reconcile.tossCancelTarget(false), "hide", "no server path (a toss) -> hide, no ghost")
		expect.equal(Reconcile.tossCancelTarget(true), "server", "a touch over a server path -> blend back")
	end)

	test("ownTossOverride: predict -> hidden until the hold clears; cancel gives the ball back", function()
		local f = HeldBalls.ownTossOverride
		local on = f(true, true)
		expect.equal(on, true, "press, still holding -> our held ball hidden")
		on = f(on, false)
		expect.equal(on, false, "hold cleared -> override off")
		on = f(on, true)
		expect.equal(on, false, "next GiveBall -> the held ball is drawn again")
		expect.equal(f(false, true), false, "cancelled while holding -> drawn")
		expect.equal(f(false, false), false, "off stays off")
	end)

	test("FeedbackMath: a toss echo is not a touch (no thump / puff)", function()
		local played = FeedbackMath.newPlayed()
		for _, kind in { "Toss", "JumpToss" } do
			local other =
				FeedbackMath.shouldPlayTouch({ toucher = 7, requestTime = 1, kind = kind }, 9, played)
			expect.equal(other, false, `{kind} by someone else`)
			local own = FeedbackMath.shouldPlayTouch({ toucher = 9, requestTime = 1, kind = kind }, 9, played)
			expect.equal(own, false, `{kind} by us`)
		end
		local spike =
			FeedbackMath.shouldPlayTouch({ toucher = 7, requestTime = 1, kind = "Spike" }, 9, played)
		expect.equal(spike, true, "a spike still plays")
	end)

	test("source: ServeService answers every refusal, rewinds a Player's toss, echoes the press", function()
		local s = fs.readFile("src/server/Services/ServeService.luau")
		for _, reason in REASONS do
			has(s, `refuse("{reason}")`, "ServeService")
		end
		-- every bare return in onToss is a refusal with a reason, the payload type check, or the ground re-check wait
		local body = string.match(s, "local function onToss%(.-\nend\n")
		expect.truthy(body ~= nil, "onToss found")
		local returns, refusals = 0, 0
		for _, line in string.split(body :: string, "\n") do
			if string.match(line, "^%s*return%s*$") or string.match(line, "^%s*return %-%-") then
				returns += 1
			end
			if string.find(line, 'refuse("toss_', 1, true) then
				refusals += 1
			end
		end
		expect.equal(refusals, #REASONS, "one refuse per reason")
		-- R-214: the third silent return is the re-check for an actor who left during the wait (no one to answer)
		expect.equal(
			returns,
			#REASONS + 3,
			"no silent return besides the type check, the ground wait and the departed actor's re-check"
		)
		expect.truthy(
			string.find(body :: string, "if not ServeHold%.resume%(state, player%) then%s+return %-%- R%-214")
				~= nil,
			"onToss: the re-check is cancelled when the actor left"
		)
		has(s, "TouchMath.tossStart(clientTime, t, Config.Net.MaxRewind)", "ServeService")
		has(s, "TouchMath.buildToss(based, standY, kind :: string, t0)", "ServeService")
		has(s, "local requestTime = if asPlayer then clientTime else nil", "ServeService")
		has(s, "if requestTime then t0 else nil", "ServeService")
		expect.truthy(
			string.find(s, "Trajectory.new(", 1, true) == nil,
			"ServeService builds no toss of its own"
		)
		local b = fs.readFile("src/server/Services/BallService.luau")
		has(b, "local issued = issuedAt or if requestTime then GameClock.now() else traj.t0", "BallService")
	end)

	test(
		"source: the client predicts with the shared builder, cancels by hiding, ends the pose on a refusal",
		function()
			local a = fs.readFile("src/client/Controllers/ActionController.luau")
			has(a, "BallRenderer:PredictToss(", "ActionController")
			has(a, "TouchMath.buildToss(", "ActionController")
			has(a, "TouchMath.tossStandY(origin.Y", "ActionController")
			has(a, "ActionController.TossRefused:Fire()", "ActionController")
			local r = fs.readFile("src/client/Controllers/BallRenderer.luau")
			has(r, 'if Reconcile.tossCancelTarget(auth ~= nil) == "hide" then', "BallRenderer")
			has(
				r,
				"ownTossOverride = HeldBalls.ownTossOverride(ownTossOverride, own ~= nil and isHolding(own))",
				"BallRenderer"
			)
			has(
				r,
				"ownTossOverride = false -- R-035: a cancelled toss gives the held ball back",
				"BallRenderer"
			)
			local body = string.match(r, "function BallRenderer:PredictToss%(.-\nend\n")
			expect.truthy(body ~= nil, "PredictToss found")
			has(body :: string, "ownTossOverride = true", "PredictToss")
			expect.truthy(
				string.find(body :: string, "ContactFeedback", 1, true) == nil,
				"PredictToss: no contact feedback"
			)
			local anim = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			has(anim, "ownTossRefused -- R-035", "BodyAnimator")
			has(anim, "ActionController.TossRefused:Connect(", "BodyAnimator")
		end
	)
end

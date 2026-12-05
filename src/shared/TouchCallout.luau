--!strict
-- TouchCallout (T-187 item 7): the pure rules behind the failure / timing feedback in matches (TouchCalloutController).
-- No Instances, no clock reads: every time is passed in.
--
--   * A whiff (ActionController.TouchReport outcome "whiff") -> a swish + "LATE 40 ms" when the ball left the hitbox
--     just before the release, "EARLY" when the drawn ball is still on its way in, "LATE" when it is already going away,
--     and no text when no ball is in play (the swish still plays: the arm moved through air).
--   * A rejected touch (Net.TouchRejected for our request) -> a fizzle + the reason in words (rejectText).
--   * A fired Receive / Set / Spike / Feint -> the timing grade (T-165), predicted on the fire frame from the drawn path
--     with the server's own rule (predictGrade = TouchMath.gradeTouch on serverSweepSegment), then corrected when the
--     server's echo carries a different grade (or replaced by the reject line). Nothing waits on the server.
--   * Low stamina (HUDMath.staminaColourState "low") pulses the stamina bar red (lowPulse).

local Config = require("./Config")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")

local TouchCallout = {}

export type Sound = "swish" | "fizzle" | "grade"
export type Callout = {
	text: string?, -- nil = sound only
	colour: string, -- a key of Config.HUD.Callout.Colours
	sound: Sound?,
	grade: TouchMath.TimingGrade?, -- the grade a "grade" sound is pitched for
}

-- Which side of the ball a whiff missed on.
--   late    s between the ball last touching that hitbox and the release (TouchReadout.lateBy), nil = not recently
--   ball    the drawn ball's position now (nil = no ball in play), vel its velocity, root our root position
function TouchCallout.whiffSide(
	late: number?,
	ball: Vector3?,
	vel: Vector3?,
	root: Vector3?
): ("early" | "late")?
	if late ~= nil then
		return "late"
	end
	if ball == nil or vel == nil or root == nil then
		return nil
	end
	if (root - ball):Dot(vel) > 0 then
		return "early"
	end
	return "late"
end

-- The whiff's text: "LATE 40 ms" (rounded ms) with a known lateness, "EARLY" / "LATE" from the ball's direction, nil
-- with no ball in play.
function TouchCallout.whiffText(late: number?, side: ("early" | "late")?): string?
	if late ~= nil then
		return string.format("LATE %d ms", math.round(late * 1000))
	end
	if side == "early" then
		return "EARLY"
	elseif side == "late" then
		return "LATE"
	end
	return nil
end

function TouchCallout.whiff(late: number?, side: ("early" | "late")?): Callout
	return { text = TouchCallout.whiffText(late, side), colour = "Whiff", sound = "swish" }
end

-- Server reject reasons (TouchService / ServeService) in words. A reason not listed here is shown as its own words
-- ("some_reason" -> "SOME REASON"); the listed `false` ones show nothing (not a failure the player caused).
local REASONS: { [string]: string | false } = {
	out_of_range = "OUT OF REACH",
	no_ball = "NO BALL",
	stale = "BALL ALREADY TAKEN",
	own_touch = "DOUBLE TOUCH",
	foot_fault = "FOOT FAULT",
	not_grounded = "NOT ON THE GROUND",
	airborne = "NOT ON THE GROUND",
	not_in_stance = "NOT IN STANCE",
	not_airborne = "NOT IN THE AIR",
	too_far_from_net = "TOO FAR FROM THE NET",
	already_blocked = "ALREADY BLOCKED",
	not_blocking = "NOT BLOCKING",
	wrong_direction = "WRONG DIRECTION",
	root_mismatch = "OUT OF SYNC",
	spike_lost = "SPIKE LOST",
	not_diving = "DIVE OVER",
	dive_used = "DIVE USED",
	spectator = false,
	ignored = false,
}

function TouchCallout.rejectText(reason: string): string?
	local known = REASONS[reason]
	if known == false then
		return nil
	elseif type(known) == "string" then
		return known
	end
	local words = string.upper((string.gsub(reason, "_", " ")))
	return if words == "" then nil else words
end

-- The rejected touch's callout; nil when the reason shows nothing (rejectText nil).
function TouchCallout.rejected(reason: string): Callout?
	local text = TouchCallout.rejectText(reason)
	if text == nil then
		return nil
	end
	return { text = text, colour = "Rejected", sound = "fizzle" }
end

local GRADE_TEXT: { [string]: string } = {
	perfect = "PERFECT",
	good = "GOOD",
	early = "EARLY",
	late = "LATE",
}

function TouchCallout.graded(grade: TouchMath.TimingGrade): Callout
	local colour = if grade == "perfect" then "Perfect" elseif grade == "good" then "Good" else "Off"
	return { text = GRADE_TEXT[grade], colour = colour, sound = "grade", grade = grade }
end

-- The touch kinds that carry a grade (the server grades the same: TouchService gradeOf) and the hitbox they use.
function TouchCallout.gradeKind(kind: string): TouchMath.GradeKind?
	if kind == "Receive" then
		return "Receive"
	elseif kind == "Set" or kind == "BackSet" then
		return "Set"
	elseif kind == "Spike" or kind == "Feint" then
		return "Spike"
	end
	return nil
end

-- The grade predicted on the fire frame: the server's rule (TouchMath.gradeTouch on serverSweepSegment around `t`,
-- grown by Net.HitTolerance) on the drawn path `traj`, against our hitbox at `root`. A late-grace receive is "late"
-- by definition (as on the server). nil for a kind with no grade or a touch before the path's start.
function TouchCallout.predictGrade(
	kind: string,
	traj: Trajectory.Trajectory?,
	t: number,
	root: CFrame,
	hitboxMult: number,
	lateReceive: boolean?
): TouchMath.TimingGrade?
	local gradeKind = TouchCallout.gradeKind(kind)
	if gradeKind == nil then
		return nil
	end
	if lateReceive and gradeKind == "Receive" then
		return "late"
	end
	if traj == nil or t < traj.t0 then
		return nil
	end
	local a, b = TouchMath.serverSweepSegment(traj, t)
	return TouchMath.gradeTouch(
		gradeKind :: TouchMath.GradeKind,
		root,
		hitboxMult,
		a,
		b,
		TouchMath.sweepMid(traj, t),
		Config.Net.HitTolerance
	)
end

-- Our predicted grades waiting for the server's word, keyed by the request's clientTime (the server echoes it).
export type Pending = { [number]: TouchMath.TimingGrade | false } -- false = fired with no predicted grade

function TouchCallout.newPending(): Pending
	return {}
end

-- Remember a fired request's predicted grade (nil = none) until its echo / reject.
function TouchCallout.remember(pending: Pending, clientTime: number, grade: TouchMath.TimingGrade?)
	pending[clientTime] = grade or false
end

-- The server's echo of our request `clientTime` carries `serverGrade` (nil = none: a blocked spike, a bot, a kind
-- with no grade). Returns the callout to show now, or nil to keep what is shown (the prediction was right, or there is
-- nothing to say). An echo we did not fire (or already answered) changes nothing.
function TouchCallout.onEcho(
	pending: Pending,
	clientTime: number?,
	serverGrade: TouchMath.TimingGrade?
): Callout?
	if clientTime == nil then
		return nil
	end
	local predicted = pending[clientTime]
	if predicted == nil then
		return nil
	end
	pending[clientTime] = nil
	if serverGrade == nil or serverGrade == predicted then
		return nil
	end
	return TouchCallout.graded(serverGrade)
end

-- The server rejected our request `clientTime`: the reject line replaces any predicted grade. A request we did not
-- fire (a toss, an unpredicted one) still shows its reason.
function TouchCallout.onReject(pending: Pending, clientTime: number?, reason: string): Callout?
	if clientTime ~= nil then
		pending[clientTime] = nil
	end
	return TouchCallout.rejected(reason)
end

-- Forget predictions older than `maxAge` s before `now` (same clock as the clientTimes): their answer is lost.
function TouchCallout.expire(pending: Pending, now: number, maxAge: number)
	for t in pending do
		if now - t > maxAge then
			pending[t] = nil
		end
	end
end

-- The callout sound's (volume x master, pitch, SoundId). The grade blip's pitch is per grade (perfect highest);
-- master 0 = silent, like the thumps.
function TouchCallout.sound(
	kind: Sound,
	grade: TouchMath.TimingGrade?,
	master: number
): (number, number, string)
	local f = Config.Feedback.Callout
	local m = math.clamp(master, 0, 1)
	if kind == "swish" then
		return f.SwishVolume * m, f.SwishPitch, f.SwishSoundId
	elseif kind == "fizzle" then
		return f.FizzleVolume * m, f.FizzlePitch, f.FizzleSoundId
	end
	local pitch = if grade then (f.GradePitch :: any)[grade] or 1 else 1
	return f.GradeVolume * m, pitch, f.GradeSoundId
end

-- Low-stamina pulse 0..1 at `now` (s, any steady clock): 0 when stamina is not low (< Stamina.SpikeCost, as the bar's
-- red fill), else a 0..1 sine at HUD.LowPulseRate Hz (0 Hz = 0: the steady red fill).
function TouchCallout.lowPulse(stamina: number, now: number): number
	if stamina >= Config.Stamina.SpikeCost then
		return 0
	end
	local rate = Tune.get("HUD.LowPulseRate")
	return 0.5 - 0.5 * math.cos(2 * math.pi * rate * now)
end

-- The callout's look over its life `age` (s since shown): (scale, transparency). It pops from HUD.Callout.PopScale to
-- 1 over the first PopTime, holds, then fades out over the last FadeTime of Life; nil once Life is over.
function TouchCallout.look(age: number): (number?, number)
	local c = Config.HUD.Callout
	local life = Tune.get("HUD.CalloutLife")
	if age < 0 or age >= life then
		return nil, 1
	end
	local pop = math.clamp(age / c.PopTime, 0, 1)
	local scale = c.PopScale + (1 - c.PopScale) * (1 - (1 - pop) * (1 - pop))
	local fadeStart = life - c.FadeTime
	local transparency = if age <= fadeStart then 0 else math.clamp((age - fadeStart) / c.FadeTime, 0, 1)
	return scale, transparency
end

return TouchCallout

--!strict
-- Autopilot (T-117 part 2, item 4): a bot brain's task for the human's character, turned into the keys a person would
-- press for it. The Studio harness (the `autopilot` debug op, next slice) asks BotService for the task a bot in the
-- human's slot would get and plays it on the client through NetDebugClient.InputInject: the same actions, the same
-- InputLogic decisions, the same request path and windows as real input. No debug touch bridge, no root write.
--
-- Human timing (the T-117 rule "no frame-perfect shortcuts"):
--   * a charge is a held key: down `charge × ChargeTime` before the planned release (the bot's pressAt / jumpAt), up at
--     the release. The shortest hold is one 60 fps frame (Autopilot.TAP, the "1-frame tap" the jump heights were fit
--     to), so a bot's charge 0 becomes a tap: the release instant stays the plan's, the down moves one tap earlier;
--   * `Autopilot.due` fires a press on the first client frame at or after its instant, never before (a frame late at
--     most, like a person on that frame rate); a press already past when the task arrives fires on the arrival frame;
--   * one action is never pressed twice without a release between; a down is always before its up.
--
-- What each task kind presses (Actions; PrimaryHit = LMB, BumpStance = RMB):
--   receive  BumpStance down at the charge start (stanceFrom if earlier), PrimaryHit held for the charge, released at
--            pressAt (the T-021 buffer arms it); BumpStance held through Receive.BufferTime after the release
--   set      SetForward (SetBackward when `back`) held for the charge, released at pressAt
--   attack   Sprint from runFrom when running (up at the take-off); Jump held for jumpCharge, released at jumpAt;
--            PrimaryHit down at max(jumpAt, pressAt − charge × Spike.ChargeTime) (at the take-off = the T-052 take-off
--            press), released at pressAt
--   block    Sprint / Jump as attack; BumpStance down at the take-off, held until the landing (`untilLanded`)
--   dive     Dive tapped at diveAt (the move input points along diveDir from the dive frame: Autopilot.move)
--   serve    floater: PrimaryHit tap at tossAt (the toss), PrimaryHit tap at pressAt (the hit). jump: BumpStance tap at
--            tossAt (the jump toss), Jump held for jumpCharge to jumpAt, PrimaryHit held for the charge to pressAt
--   base / free / other: no keys, only the move toward the goal
-- Not here (later slices, they need the client): the harness look (aim / set direction), Stillpoint, the feint.

local BotDriver = require("./BotDriver")
local BotBrain = require("./BotBrain")
local Tune = require("./Tune")

local Autopilot = {}

-- The shortest key hold: one frame at 60 fps (a harness constant, not a gameplay number: real keys can't be shorter).
Autopilot.TAP = 1 / 60

export type Press = {
	at: number, -- game time of the edge
	action: string, -- an Actions name
	isDown: boolean,
	untilLanded: boolean?, -- a release with this flag waits for the first grounded frame after `at` (block)
}

export type Timing = {
	jump: number, -- Jump.ChargeTime
	spike: number, -- Spike.ChargeTime
	receive: number, -- Receive.ChargeTime
	set: number, -- Set.ChargeTime
	receiveBuffer: number, -- Receive.BufferTime
}

-- The live (tuned) charge times.
function Autopilot.timing(): Timing
	return {
		jump = Tune.get("Jump.ChargeTime"),
		spike = Tune.get("Spike.ChargeTime"),
		receive = Tune.get("Receive.ChargeTime"),
		set = Tune.get("Set.ChargeTime"),
		receiveBuffer = Tune.get("Receive.BufferTime"),
	}
end

-- How long a key is held for `charge` (0..1) of a `chargeTime` charge: at least one tap.
function Autopilot.holdFor(charge: number?, chargeTime: number): number
	return math.max(math.clamp(charge or 0, 0, 1) * chargeTime, Autopilot.TAP)
end

type Task = BotBrain.Task

local function add(out: { Press }, at: number, action: string, isDown: boolean, untilLanded: boolean?)
	table.insert(out, { at = at, action = action, isDown = isDown, untilLanded = untilLanded })
end

-- Sprint (running take-off) + the charged jump released at jumpAt.
local function jumpKeys(out: { Press }, task: Task, tm: Timing)
	local jumpAt = task.jumpAt :: number
	local down = jumpAt - Autopilot.holdFor(task.jumpCharge, tm.jump)
	if task.running then
		add(out, math.min(task.runFrom or down, down), "Sprint", true)
		add(out, jumpAt + Autopilot.TAP, "Sprint", false) -- let go just after the take-off frame (the run-up counts)
	end
	add(out, down, "Jump", true)
	add(out, jumpAt, "Jump", false)
end

-- The spike's LMB: down at the take-off at the earliest (a press on the ground before it would be a held-from-ground
-- press: the charge then counts from the take-off anyway), released at pressAt.
local function spikeKeys(out: { Press }, task: Task, tm: Timing, jumpAt: number)
	local pressAt = task.pressAt :: number
	local down = math.max(jumpAt, pressAt - Autopilot.holdFor(task.charge, tm.spike))
	add(out, down, "PrimaryHit", true)
	add(out, math.max(pressAt, down + Autopilot.TAP), "PrimaryHit", false)
end

-- The key schedule for `task`, sorted by time (ties keep the order written: the stance before the LMB it enables, a
-- release before a later press). Empty when the task has nothing to press.
function Autopilot.presses(task: Task, tm: Timing): { Press }
	local out: { Press } = {}
	local kind = task.kind
	local pressAt = task.pressAt
	if kind == "receive" and pressAt then
		local hold = Autopilot.holdFor(task.charge, tm.receive)
		local down = pressAt - hold
		add(out, math.min(task.stanceFrom or down, down), "BumpStance", true)
		add(out, down, "PrimaryHit", true)
		add(out, pressAt, "PrimaryHit", false)
		add(out, pressAt + tm.receiveBuffer, "BumpStance", false)
	elseif kind == "set" and pressAt then
		local key = if Autopilot.setBack(task) then "SetBackward" else "SetForward"
		add(out, pressAt - Autopilot.holdFor(task.charge, tm.set), key, true)
		add(out, pressAt, key, false)
	elseif kind == "attack" and task.jumpAt then
		jumpKeys(out, task, tm)
		if pressAt then
			spikeKeys(out, task, tm, task.jumpAt)
		end
	elseif kind == "block" and task.jumpAt then
		jumpKeys(out, task, tm)
		add(out, task.jumpAt, "BumpStance", true)
		add(out, task.jumpAt, "BumpStance", false, true)
	elseif kind == "dive" and task.diveAt then
		add(out, task.diveAt, "Dive", true)
		add(out, task.diveAt + Autopilot.TAP, "Dive", false)
	elseif kind == "serve" and task.tossAt then
		if task.style == "jump" then
			add(out, task.tossAt, "BumpStance", true)
			add(out, task.tossAt + Autopilot.TAP, "BumpStance", false)
			if task.jumpAt then
				jumpKeys(out, task, tm)
				if pressAt then
					spikeKeys(out, task, tm, task.jumpAt)
				end
			end
		else
			add(out, task.tossAt, "PrimaryHit", true)
			add(out, task.tossAt + Autopilot.TAP, "PrimaryHit", false)
			if pressAt then
				local hitAt = math.max(pressAt, task.tossAt + 2 * Autopilot.TAP)
				add(out, hitAt, "PrimaryHit", true)
				add(out, hitAt + Autopilot.TAP, "PrimaryHit", false)
			end
		end
	end
	for i, p in out do
		(p :: any)._i = i
	end
	table.sort(out, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return (a :: any)._i < (b :: any)._i
	end)
	for _, p in out do
		(p :: any)._i = nil
	end
	return out
end

-- A set task goes backward when its aim is behind the facing (R mirrors the look's horizontal part, GDD 3.5).
function Autopilot.setBack(task: Task): boolean
	local aim = task.aim
	if not aim then
		return false
	end
	local to = Vector3.new(aim.X - task.goal.X, 0, aim.Z - task.goal.Z)
	local f = Vector3.new(task.facing.X, 0, task.facing.Z)
	return to:Dot(f) < 0
end

-- The schedule's human-timing problems (empty = fine): a press before its own down, a hold shorter than a tap, an
-- action pressed twice without a release, a down never released.
function Autopilot.problems(presses: { Press }): { string }
	local out: { string } = {}
	local downAt: { [string]: number } = {}
	local last = -math.huge
	for _, p in presses do
		if p.at < last then
			table.insert(out, `out of order at {p.action} {p.at}`)
		end
		last = p.at
		local d = downAt[p.action]
		if p.isDown then
			if d then
				table.insert(out, `{p.action} pressed twice at {p.at}`)
			end
			downAt[p.action] = p.at
		else
			if not d then
				table.insert(out, `{p.action} released without a press at {p.at}`)
			elseif not p.untilLanded and p.at - d < Autopilot.TAP - 1e-9 then
				table.insert(out, `{p.action} held {p.at - d} s < one tap`)
			end
			downAt[p.action] = nil
		end
	end
	for action in downAt do
		table.insert(out, `{action} never released`)
	end
	table.sort(out)
	return out
end

export type Cursor = { next: number, waiting: Press? }

function Autopilot.cursor(): Cursor
	return { next = 1, waiting = nil }
end

-- The presses to fire on the client frame at game time `now` (in order): every press whose instant is <= now, never
-- one before its instant. A release flagged `untilLanded` waits (and holds back everything after it) until a frame at /
-- after its instant where `grounded` is true and the body has been airborne since (`airSince`: the caller's flag).
function Autopilot.due(
	presses: { Press },
	c: Cursor,
	now: number,
	grounded: boolean,
	airSince: boolean
): { Press }
	local out: { Press } = {}
	while true do
		local p = presses[c.next]
		if not p or p.at > now + 1e-9 then
			break
		end
		if p.untilLanded and not (grounded and airSince) then
			break
		end
		table.insert(out, p)
		c.next += 1
	end
	return out
end

-- The move input this frame toward the task's goal (flat unit, or zero when there), and whether to sprint (the bot's
-- own speed rule, BotDriver.moveToward: faster than walk = sprint). A dive points the move along diveDir from the
-- dive's instant (the dive goes along MoveDirection, CharacterController).
function Autopilot.move(
	task: Task,
	pos: Vector3,
	now: number,
	dt: number,
	stamina: number
): (Vector3, boolean)
	if task.kind == "dive" and task.diveAt and task.diveDir and now >= task.diveAt - dt then
		local d = Vector3.new(task.diveDir.X, 0, task.diveDir.Z)
		return if d.Magnitude > 1e-6 then d.Unit else Vector3.zero, false
	end
	local v = BotDriver.moveToward(pos, task.goal, task.goalAt, now, dt, stamina, false)
	local speed = v.Magnitude
	if speed <= 1e-6 then
		return Vector3.zero, false
	end
	return v.Unit, speed > Tune.get("Movement.WalkSpeed") + 1e-6
end

return Autopilot

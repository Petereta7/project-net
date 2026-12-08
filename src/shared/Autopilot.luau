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
--            press; at the take-off when the task has no charge = the bot's charge-from-take-off), released at pressAt
--   block    Sprint / Jump as attack; BumpStance down at the take-off, held until the landing (`untilLanded`)
--   dive     Dive tapped at diveAt (the move input points along diveDir from the dive frame: Autopilot.move)
--   serve    floater: PrimaryHit tap at tossAt (the toss), PrimaryHit tap at pressAt (the hit). jump: BumpStance tap at
--            tossAt (the jump toss), Jump held for jumpCharge to jumpAt, PrimaryHit held for the charge to pressAt
--   base / free / other: no keys, only the move toward the goal
--   serve (hit stage: no tossAt, a pressAt) PrimaryHit tap at pressAt (the floater hit on the tossed ball)
-- The look (aim / set direction) is Autopilot.look; the client sets it as the harness look (CameraLook) each frame.
-- Not here: Stillpoint, the feint.

local BotDriver = require("./BotDriver")
local BotBrain = require("./BotBrain")
local Trajectory = require("./Trajectory")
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

export type Task = BotBrain.Task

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
-- press: the charge then counts from the take-off anyway), released at pressAt. A task without a spike `charge` (every
-- bot attack / jump-serve task: BotBrain's attackTask has none, the bot's charge runs from its take-off, BotDriver
-- `spikeFrom`) holds the LMB from the take-off, so the human's spike gets the bot's charge spikeCharge(pressAt - jumpAt);
-- reading the missing charge as 0 made every autopilot spike a one-tap charge 0.04 (Studio batch part 2).
local function spikeKeys(out: { Press }, task: Task, tm: Timing, jumpAt: number)
	local pressAt = task.pressAt :: number
	local down = if task.charge == nil
		then jumpAt
		else math.max(jumpAt, pressAt - Autopilot.holdFor(task.charge, tm.spike))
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
	elseif kind == "serve" and not task.tossAt and pressAt then
		-- the serve's second stage (T-117 slice 2): the toss is done, the hit is planned on the tossed ball (floater)
		add(out, pressAt, "PrimaryHit", true)
		add(out, pressAt + Autopilot.TAP, "PrimaryHit", false)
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
	local f = Vector3.new(task.facing.X, 0, task.facing.Z)
	return Vector3.new(aim.X, 0, aim.Z):Dot(f) < 0
end

-- The harness look for the task (the look the game reads for the character's aim / facing while locked, T-117 item 2):
-- a set aims along `aim`, and a back set presses R, which mirrors the look's horizontal part, so its look is the
-- mirrored aim; a receive / attack / serve aims along `aim` when it has one; everything else looks along the facing.
function Autopilot.look(task: Task): Vector3
	local aim = task.aim
	if aim and aim.Magnitude > 1e-6 then
		local a = aim.Unit
		if task.kind == "set" and Autopilot.setBack(task) then
			return Vector3.new(-a.X, a.Y, -a.Z)
		end
		return a
	end
	local f = Vector3.new(task.facing.X, 0, task.facing.Z)
	return if f.Magnitude > 1e-6 then f.Unit else Vector3.new(0, 0, -1)
end

-- The harness look at game time `now`: a receive faces along `facing` (its box is in front of the body) and turns to
-- the aim one tap before the release (the release reads the look); an attack with a committed aim (R-170: `aimAt` =
-- the commit's game time) faces along `facing` before the commit and looks along the aim from it; every other kind
-- looks along Autopilot.look.
function Autopilot.lookAt(task: Task, now: number): Vector3
	local faceUntil = if task.kind == "receive" and task.pressAt
		then task.pressAt - Autopilot.TAP
		elseif task.kind == "attack" then (task :: any).aimAt
		else nil
	if faceUntil and now < faceUntil - 1e-9 then
		local f = Vector3.new(task.facing.X, 0, task.facing.Z)
		if f.Magnitude > 1e-6 then
			return f.Unit
		end
	end
	return Autopilot.look(task)
end

-- R-170: the autopiloted human slot's spike aim. A bot commits its aim late on its body (BotDriver.commitAim, A-054);
-- the human slot has no body, so the server runs the same commit for the slot's planned attack `task` (side `side`,
-- the slot's facing `facing`) with the slot's adapter (its own aim RNG, so no bot draw moves). When it commits (the
-- same due rule, once per task: task.aimCommit is set), returns the spike direction a bot's press would use at the
-- predicted contact (BotBrain.committedAim at the commit's contact and speed) and the commit's game time; else nil.
function Autopilot.commitAim(
	task: Task,
	side: number,
	facing: Vector3,
	a: BotDriver.AimAdapter,
	g: number
): (Vector3?, number?)
	local params: { [string]: any }? = nil
	local wrapped = table.clone(a)
	wrapped.committed = function(commit, p, covered)
		params = p
		a.committed(commit, p, covered)
	end
	local body = { task = task, side = side, facing = facing, passive = false, spikeFrom = nil }
	if not BotDriver.commitAim(body :: any, wrapped, g) then
		return nil, nil
	end
	local commit = task.aimCommit :: BotBrain.AimCommit
	local p = params :: { [string]: any }
	local traj = commit.traj
	if not traj then
		return commit.aim, g
	end
	local contact = Trajectory.positionAt(traj, p.tc)
	return BotBrain.committedAim(commit, contact, p.speedPower, side), g
end

-- R-170: the wire task carrying a committed aim (a copy: the server's planned task is not changed).
function Autopilot.withAim(task: Task, aim: Vector3, at: number): Task
	local out: { [string]: any } = table.clone(task) :: any
	out.aim = aim
	out.aimAt = at
	return out :: any
end

-- How long a release flagged untilLanded waits for a take-off that never came (a refused or missed jump) before it
-- counts as landed: a harness bound (no key stays down forever), not a gameplay number.
Autopilot.LAND_TIMEOUT = 2

-- The `airSince` flag for Autopilot.due, updated on each client frame: true once the body is airborne; back to false
-- while grounded before the next untilLanded release's instant (an older jump doesn't count for this block); true
-- LAND_TIMEOUT after that instant even if the body never left the ground.
function Autopilot.airSince(prev: boolean, airborne: boolean, nextPress: Press?, now: number): boolean
	if airborne then
		return true
	end
	if nextPress and nextPress.untilLanded then
		if now < nextPress.at - 1e-9 then
			return false
		end
		if now > nextPress.at + Autopilot.LAND_TIMEOUT then
			return true
		end
	end
	return prev
end

-- A look as the camera's (yaw, pitch) in degrees (CameraMath.lookVector's inverse), pitch clamped to +-maxPitch.
function Autopilot.angles(look: Vector3, maxPitch: number): (number, number)
	local u = if look.Magnitude > 1e-6 then look.Unit else Vector3.new(0, 0, -1)
	local yaw = math.deg(math.atan2(-u.X, -u.Z))
	local pitch = math.deg(math.asin(math.clamp(u.Y, -1, 1)))
	return yaw, math.clamp(pitch, -maxPitch, maxPitch)
end

-- The task fields the client's schedule reads (the wire form; aimCommit / blockCross / ... stay on the server).
local WIRE_VECTORS = { "goal", "facing", "aim", "diveDir" }
local WIRE_NUMBERS = {
	"goalAt",
	"pressAt",
	"charge",
	"stanceFrom",
	"jumpAt",
	"jumpCharge",
	"runFrom",
	"diveAt",
	"tossAt",
	"aimAt",
}
local WIRE_KINDS: { [string]: boolean } = {
	base = true,
	receive = true,
	set = true,
	attack = true,
	block = true,
	dive = true,
	serve = true,
	free = true,
	backup = true,
	predive = true,
}

-- The task as the debug remote sends it (only the wire fields).
function Autopilot.encode(task: Task): { [string]: any }
	local out: { [string]: any } = { kind = task.kind }
	for _, k in WIRE_VECTORS do
		out[k] = (task :: any)[k]
	end
	for _, k in WIRE_NUMBERS do
		out[k] = (task :: any)[k]
	end
	out.running = task.running
	out.style = task.style
	return out
end

local function finite(x: unknown): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function finiteVector(v: unknown): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	local u = v :: Vector3
	return finite(u.X) and finite(u.Y) and finite(u.Z)
end

-- The client's check of a wire task (the remote is server -> client and Studio-only, but a payload is still never
-- trusted): kind known, goal / facing / goalAt present, every field of the right type and finite, charges in 0..1.
-- Returns the task, or nil and the reason.
function Autopilot.decode(payload: unknown): (Task?, string?)
	if type(payload) ~= "table" then
		return nil, "not a table"
	end
	local p = payload :: { [string]: unknown }
	local kind = p.kind
	if type(kind) ~= "string" or not WIRE_KINDS[kind] then
		return nil, "kind"
	end
	local out: { [string]: any } = { kind = kind }
	for _, k in WIRE_VECTORS do
		local v = p[k]
		if v ~= nil and not finiteVector(v) then
			return nil, k
		end
		out[k] = v
	end
	for _, k in WIRE_NUMBERS do
		local v = p[k]
		if v ~= nil and not finite(v) then
			return nil, k
		end
		out[k] = v
	end
	if out.goal == nil or out.facing == nil or out.goalAt == nil then
		return nil, "missing goal / facing / goalAt"
	end
	for _, k in { "charge", "jumpCharge" } do
		if out[k] ~= nil then
			out[k] = math.clamp(out[k], 0, 1)
		end
	end
	if p.running ~= nil and type(p.running) ~= "boolean" then
		return nil, "running"
	end
	out.running = p.running
	if p.style ~= nil and p.style ~= "floater" and p.style ~= "jump" then
		return nil, "style"
	end
	out.style = p.style
	return out :: any, nil
end

local function sortStable(out: { Press })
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
end

-- A new task replaces the schedule (T-117 part 2 slice 2: the server sends the human's task on every replan). The new
-- schedule starts at `now` with a fresh cursor; the old one leaves only what a person would still be doing:
--   * every key the old schedule pressed (cursor `c`) and hasn't released keeps its release (same instant, same
--     untilLanded): nobody lets go of a key mid-move because the plan changed;
--   * a new down + up pair whose release is already past is skipped (a missed press is not made up late); one whose
--     down is past but release isn't starts now (a later start = a shorter charge, at least a tap);
--   * a new pair on a key still held from the old schedule (released after the new down, or untilLanded) is skipped:
--     the person is still busy with that key.
-- Returns the merged schedule (sorted, fresh press tables) and how many new pairs were skipped.
function Autopilot.switch(old: { Press }, c: Cursor, new: { Press }, now: number): ({ Press }, number)
	local held: { [string]: boolean } = {}
	for i = 1, math.min(c.next - 1, #old) do
		local p = old[i]
		held[p.action] = p.isDown
	end
	local out: { Press } = {}
	local carried: { [string]: Press } = {}
	for i = c.next, #old do
		local p = old[i]
		if not p.isDown and held[p.action] then
			local q = table.clone(p)
			q.at = math.max(q.at, now) -- an untilLanded release still waiting may be past its instant
			table.insert(out, q)
			carried[p.action] = q
			held[p.action] = false
		end
	end
	-- pair each new down with the next up of the same action (presses() writes them in pairs)
	local skipped = 0
	local openDown: { [string]: Press } = {}
	local pairs_: { { down: Press, up: Press } } = {}
	for _, p in new do
		if p.isDown then
			openDown[p.action] = p
		else
			local d = openDown[p.action]
			if d then
				table.insert(pairs_, { down = d, up = p })
				openDown[p.action] = nil
			end
		end
	end
	for _, pr in pairs_ do
		local down, up = table.clone(pr.down), table.clone(pr.up)
		local busy = carried[down.action]
		local missed = if up.untilLanded
			then down.at < now - 1e-9 -- a block's hold whose take-off is gone: never pressed on the ground
			else up.at < now - 1e-9
		local stillHeld = busy ~= nil and (busy.untilLanded or busy.at >= math.max(down.at, now) - 1e-9)
		if missed or stillHeld then
			skipped += 1
		else
			if down.at < now then
				down.at = now
				if not up.untilLanded then
					up.at = math.max(up.at, now + Autopilot.TAP)
				end
			end
			table.insert(out, down)
			table.insert(out, up)
		end
	end
	sortStable(out)
	return out, skipped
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
-- T-255 part C (1d): the keys whose charge is read at the release (a release at charge 0 does nothing for a set /
-- receive).
local CHARGE_KEYS = table.freeze({ PrimaryHit = true, SetForward = true, SetBackward = true })

-- T-255 part C (1d): is `action` pressed down among `fired` (this frame's batch)?
function Autopilot.pressedIn(fired: { Press }, action: string): boolean
	for _, q in fired do
		if q.isDown and q.action == action then
			return true
		end
	end
	return false
end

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
		-- T-255 part C (1d): a touch key's release never shares the frame of its own press (a tap shorter than the frame,
		-- e.g. TAP at 30 fps): the charge would read 0 and a set / receive released at 0 does nothing. It waits one frame
		-- (late by one frame, never dropped) and holds back what follows it, so the order stays.
		if not p.isDown and CHARGE_KEYS[p.action] and Autopilot.pressedIn(out, p.action) then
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

-- R-126: who the autopilot is on for (server, BotService). `on` = the players it drives; `serve` = a human's serve task
-- until its toss. The autopilot drives only a player who plays a slot: the role "Player" (RoleRules) in a running Bots
-- match. Every exit turns it off; the caller sends `false` to each client `off` / `offAll` names (the client lets go of
-- every key and stops moving).
-- `attack` (R-170) = a player's last sent attack task, until the server commits its aim (BotService commitAims).
export type Switches = { on: { [number]: boolean }, serve: { [number]: Task }, attack: { [number]: Task } }

function Autopilot.switches(): Switches
	return { on = {}, serve = {}, attack = {} }
end

-- Turn it off for `id`. True when it was on (send that client `false`).
function Autopilot.off(s: Switches, id: number): boolean
	local was = s.on[id] == true
	s.on[id] = nil
	s.serve[id] = nil
	s.attack[id] = nil
	return was
end

-- Turn it off for everyone (the Bots mode stopped / changed, the practice mode changed). The ids it was on for, sorted.
function Autopilot.offAll(s: Switches): { number }
	local ids: { number } = {}
	for id in s.on do
		table.insert(ids, id)
	end
	table.sort(ids)
	table.clear(s.on)
	table.clear(s.serve)
	table.clear(s.attack)
	return ids
end

-- `id`'s role changed (RoleService.RoleChanged): any role but "Player" turns it off. True = send that client `false`.
function Autopilot.onRole(s: Switches, id: number, role: string): boolean
	if role == "Player" then
		return false
	end
	return Autopilot.off(s, id)
end

-- May the server send `id` a task now? Only while it is on and the player's role is "Player": a Spectator that still
-- holds its slot until the hand-off (T-118) gets nothing.
function Autopilot.sends(s: Switches, id: number, role: string): boolean
	return s.on[id] == true and role == "Player"
end

-- R-126 (client): why the client's autopilot must stop now (nil = it keeps playing). Checked every frame and on every
-- task: the input lock off (standing rule 8), the local role not "Player" (even if the server's `false` is late), no
-- living character.
function Autopilot.clientStop(locked: boolean, role: string, alive: boolean): string?
	if not locked then
		return "input lock off"
	end
	if role ~= "Player" then
		return "role " .. role
	end
	if not alive then
		return "no character"
	end
	return nil
end

-- The releases a stop injects: every held key up, in name order.
function Autopilot.releases(held: { [string]: boolean }, now: number): { Press }
	local names: { string } = {}
	for action in held do
		table.insert(names, action)
	end
	table.sort(names)
	local out: { Press } = {}
	for _, action in names do
		table.insert(out, { at = now, action = action, isDown = false })
	end
	return out
end

return Autopilot

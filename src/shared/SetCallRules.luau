--!strict
-- T-136 part 1 (human 9:5x PM PST Nov 30, confirmed): the C call wheel's rules, pure (no Roblox services) so the Lune
-- specs cover every decision. The set target maths is SetCall (part 2); this module is the player / server side:
--
--   * wheelPick(dx, dy): the released wheel offset (screen pixels from the wheel centre, +y down) -> the called tempo.
--     Thirds of 120 degrees: top-left = Quick, top-right = Medium, bottom-middle = High (the boundaries sit at 90
--     (straight up), 210 and 330 degrees, maths angle with +y up). Inside the dead zone = no call. A release past the
--     wheel's rim still counts as the third it points at ("drag toward a third").
--   * wheelMove(offset, delta): the virtual cursor (mouse deltas, so it works with the mouse locked at the centre),
--     clamped to Config.SetCall.WheelMaxDrag so coming back to the centre is quick. T-245: wheelInput(open, locked,
--     type, delta) = the share of one real InputChanged event (MouseMovement only, never under the test input lock).
--   * window(ctx): may this player call now? (ok) or (false, reason). T-237 (human 2:13 AM PST Dec 7: "when i use C to
--     call a set it can be from any point in the game not just when the ball is on my side"): a call is accepted at any
--     moment of a match (rally live or dead, either serve, their possession, after our set) and waits for our team's
--     next set. Refused only: "no_team" (not in a bots match), "back_row" (6 v 6 only: a back-row player is not a
--     hitter). (The remote's own refusals: "malformed", "rate".)
--   * replanNow(ctx): does a new call change the plan on the ball in the air now? (the pre-T-237 window: our
--     possession before the set and not our serve, or their ball on our side). Only then BotService re-plans the
--     caller's team on the live ball; a call made at any other moment reaches the bots for their next plan.
--   * parse(payload): the remote's payload { tempo = "Quick" | "Medium" | "High" } -> tempo, nil when malformed.
--   * The call state, one call per team (the latest wins): place / afterTouch / deadBall / moveTeam / clearAll /
--     clearCaller. T-237: a call is used by the touch that takes OUR team's count from below 2 to 2 (the set; a call
--     made after our set waits for the next possession, so the test is the transition, not touches >= 2); a newer
--     call replaces it; the caller leaving / losing the team clears it (clearCaller); the match stopping clears all
--     (clearAll "mode"). A dead ball and the ball going over no longer clear it: a call kept across a dead ball
--     applies to the next rally; a side swap (sets) moves it to the team's new label (moveTeam).
--   * T-230 (A-215 item 4): parseActive(a) reads the server's { active } on the client (junk -> nil; a junk `point` -> no
--     point, the call kept); pointDue decides when the server re-sends the setter's re-aimed point (a note change goes at
--     once; a point that moved more than Config.SetCall.MarkerResendDist at most every MarkerResendInterval, the last one
--     always sent by the next due check).
--   * A-232 (Q-180): the active call also carries `human` (the team's setter for that ball is a human: setterHuman)
--     and `open` (replanNow on the caller's context now); a waiting call with a human setter draws the disc at
--     SetCall.target while `open` (SetCall.marker). The server re-sends when either flag changes (flagsDue).

local Config = require("./Config")

local SetCallRules = {}

local C = Config.SetCall

-- The refusal reasons the server sends back (and the toast text the caller sees).
SetCallRules.REASON_TEXT = table.freeze({
	no_team = "Call: not in a match",
	back_row = "Call: back row can't call a set",
	malformed = "Call: bad request",
	rate = "Call: too fast",
} :: { [string]: string })

-- Wheel ------------------------------------------------------------------------------------------------------------

-- The tempo for a wheel offset (dx right, dy DOWN, screen pixels); nil inside the dead zone.
function SetCallRules.wheelPick(dx: number, dy: number, deadZone: number?): string?
	local dz = deadZone or C.WheelDeadZone
	if dx * dx + dy * dy < dz * dz then
		return nil
	end
	local deg = math.deg(math.atan2(-dy, dx)) % 360 -- 0 = right, 90 = up
	if deg >= 90 and deg < 210 then
		return "Quick" -- top-left third
	elseif deg >= 210 and deg < 330 then
		return "High" -- bottom-middle third
	end
	return "Medium" -- top-right third (330 .. 90 through 0)
end

-- T-245: the wheel's share of one real UserInputService.InputChanged event (the InputObject's UserInputType and
-- Delta) -> the cursor delta in pixels, or nil. Only MouseMovement while the wheel is open and the T-107 test input
-- lock is off; no button or MouseBehavior gate (the camera captures the mouse while the wheel is open, so these deltas
-- flow in every mode: CameraMath.mouseRule).
function SetCallRules.wheelInput(
	open: boolean,
	inputLocked: boolean,
	inputType: any,
	delta: Vector3?
): (number?, number?)
	if not open or inputLocked or inputType ~= Enum.UserInputType.MouseMovement or delta == nil then
		return nil, nil
	end
	return delta.X, delta.Y
end

-- The virtual cursor after one mouse delta, clamped to `maxDrag` pixels from the centre.
function SetCallRules.wheelMove(
	x: number,
	y: number,
	dx: number,
	dy: number,
	maxDrag: number?
): (number, number)
	local m = maxDrag or C.WheelMaxDrag
	local nx, ny = x + dx, y + dy
	local r = math.sqrt(nx * nx + ny * ny)
	if r > m and r > 0 then
		return nx * m / r, ny * m / r
	end
	return nx, ny
end

-- Call window ------------------------------------------------------------------------------------------------------

-- What the server knows about a caller when the request arrives (BotService:CallContext + the ball's side).
export type Context = {
	team: string,
	side: number, -- the caller's court side (X sign: -1 / 1)
	front: boolean, -- a front-row hitter (always true below 6 v 6)
	live: boolean, -- a rally ball is in play (served, not dead); replanNow only
	possession: string?, -- Rules.RallyState.possession
	touches: number, -- Rules.RallyState.touches
	servingTeam: string,
	serveLive: boolean,
	ballSide: number?, -- the X sign of the ball now (nil = no ball); replanNow only
}

function SetCallRules.window(ctx: Context?): (boolean, string?)
	if ctx == nil then
		return false, "no_team"
	end
	if not ctx.front then
		return false, "back_row"
	end
	return true, nil
end

-- True when an accepted call can change the plan on the ball in the air now (the pre-T-237 window).
function SetCallRules.replanNow(ctx: Context): boolean
	if not ctx.live then
		return false
	end
	if ctx.possession == ctx.team then
		return not (ctx.serveLive and ctx.servingTeam == ctx.team) and ctx.touches < 2
	end
	return ctx.ballSide == ctx.side
end

-- Payload ----------------------------------------------------------------------------------------------------------

-- The tempo in a client's request, or nil (anything but a plain table with a valid tempo string).
function SetCallRules.parse(payload: unknown): string?
	if type(payload) ~= "table" then
		return nil
	end
	local tempo = (payload :: { [any]: any }).tempo
	if tempo == "Quick" or tempo == "Medium" or tempo == "High" then
		return tempo
	end
	return nil
end

-- True when a request at `now` comes sooner than `interval` after the last accepted-or-refused one (`last`).
function SetCallRules.rateLimited(last: number?, now: number, interval: number?): boolean
	return last ~= nil and now - last < (interval or C.MinInterval)
end

-- Call state -------------------------------------------------------------------------------------------------------

export type TeamCall = {
	caller: number,
	tempo: string,
	at: number,
	-- T-237: our team's touch count last seen in our possession (-1 = not our possession / a new rally). The set is the
	-- touch that brings it to 2 from below, so a call made after our set (seen 2) waits for the next possession.
	seen: number,
}
export type State = { [string]: TeamCall }
export type Cleared = { team: string, caller: number, reason: string }

function SetCallRules.newState(): State
	return {}
end

-- Mutation hooks (tests only): the pre-T-237 clear test (touches >= 2, no transition) / the dead-ball clear back.
SetCallRules._clearAtAnyCountForTests = false
SetCallRules._clearAtDeadForTests = false

-- Place `team`'s call (the latest call wins; one per team). `possession` / `touches` = the rally's state now.
function SetCallRules.place(
	state: State,
	team: string,
	caller: number,
	tempo: string,
	at: number,
	possession: string?,
	touches: number
)
	state[team] =
		{ caller = caller, tempo = tempo, at = at, seen = if possession == team then touches else -1 }
end

-- After a touch was applied to the rally (`possession` / `touches` = Rules.RallyState after it): the calls it uses
-- (reason "set": our team's count reached 2 on this touch). Every other call waits.
function SetCallRules.afterTouch(state: State, possession: string?, touches: number): { Cleared }
	local out: { Cleared } = {}
	for team, call in state do
		if possession == team then
			local isSet = if SetCallRules._clearAtAnyCountForTests
				then touches >= 2
				else touches == 2 and call.seen < 2
			if isSet then
				table.insert(out, { team = team, caller = call.caller, reason = "set" })
			else
				call.seen = touches
			end
		else
			call.seen = -1
		end
	end
	for _, c in out do
		state[c.team] = nil
	end
	table.sort(out, function(a: Cleared, b: Cleared): boolean
		return a.team < b.team
	end)
	return out
end

-- A dead ball (the rally over): every call waits for its team's next set (T-237); the next rally starts its count
-- fresh. Returns the calls cleared (none; the old dead-ball clear only under its mutation hook).
function SetCallRules.deadBall(state: State): { Cleared }
	if SetCallRules._clearAtDeadForTests then
		return SetCallRules.clearAll(state, "dead")
	end
	for _, call in state do
		call.seen = -1
	end
	return {}
end

-- A side swap relabelled `from`'s team as `to`: its call moves with it (a call already on `to` is replaced: the
-- teams' labels traded places). True when a call moved.
function SetCallRules.moveTeam(state: State, from: string, to: string): boolean
	local call = state[from]
	if call == nil or from == to then
		return false
	end
	state[from] = nil
	state[to] = call
	return true
end

-- Clear every call (`reason`: "mode" when the match stops).
function SetCallRules.clearAll(state: State, reason: string): { Cleared }
	local out: { Cleared } = {}
	for team, call in state do
		table.insert(out, { team = team, caller = call.caller, reason = reason })
	end
	table.clear(state)
	table.sort(out, function(a: Cleared, b: Cleared): boolean
		return a.team < b.team
	end)
	return out
end

-- Clear the call `caller` made (left the game / the match, lost the team).
function SetCallRules.clearCaller(state: State, caller: number, reason: string): { Cleared }
	local out: { Cleared } = {}
	for team, call in state do
		if call.caller == caller then
			table.insert(out, { team = team, caller = caller, reason = reason })
		end
	end
	for _, c in out do
		state[c.team] = nil
	end
	return out
end

-- Marker payload (T-230) ----------------------------------------------------------------------------------------------

-- What the client keeps of an { active } message (SetCall.marker reads side / tempo / note / point).
export type Active = {
	caller: number,
	name: string,
	tempo: string,
	side: number,
	note: string?,
	point: Vector3?,
	human: boolean, -- A-232: the team's setter for that ball is a human (junk -> false)
	open: boolean, -- A-232: the call can change the live ball's plan now (replanNow; junk -> false)
}

local function finite(x: unknown): boolean
	return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end

-- A planned point from the server, or nil: a Vector3 with finite parts within MarkerPointLimit studs of the court
-- centre on each axis.
function SetCallRules.parsePoint(v: unknown): Vector3?
	if typeof(v) ~= "Vector3" then
		return nil
	end
	local p = v :: Vector3
	local m = C.MarkerPointLimit
	if not (finite(p.X) and finite(p.Y) and finite(p.Z)) then
		return nil
	end
	if math.abs(p.X) > m or math.abs(p.Y) > m or math.abs(p.Z) > m then
		return nil
	end
	return p
end

-- The client's view of an { active } table, or nil when it isn't one (a valid tempo, a finite caller id, a side of
-- -1 / 1). A missing / junk name reads "?", a junk note is dropped, a junk point is dropped (SetCall.marker then draws
-- the pre-plan spot).
function SetCallRules.parseActive(a: unknown): Active?
	if type(a) ~= "table" then
		return nil
	end
	local t = a :: { [any]: any }
	local tempo, caller, side = t.tempo, t.caller, t.side
	if not (tempo == "Quick" or tempo == "Medium" or tempo == "High") then
		return nil
	end
	if not finite(caller) or (side ~= -1 and side ~= 1) then
		return nil
	end
	return {
		caller = caller,
		name = if type(t.name) == "string" then t.name else "?",
		tempo = tempo :: string,
		side = side,
		note = if type(t.note) == "string" then t.note else nil,
		point = SetCallRules.parsePoint(t.point),
		human = t.human == true,
		open = t.open == true,
	}
end

-- A-232: one teammate as the server sees it for "who sets this ball": `setting` = a bot holding the set task on the
-- live ball; `role` = the lineup / spot-lock role ("setter" = the designated setter).
export type SetterSeat = { human: boolean, role: string?, setting: boolean }

-- A-232: is the team's setter for that ball a human? The one holding the set task decides; with no set task yet the
-- designated setter role does; nobody in it -> false.
function SetCallRules.setterHuman(seats: { SetterSeat }): boolean
	for _, s in seats do
		if s.setting then
			return s.human
		end
	end
	for _, s in seats do
		if s.role == "setter" then
			return s.human
		end
	end
	return false
end

-- A-232: whether the server re-sends the active call because its `human` / `open` flags changed since the last send
-- (`sent` nil = never sent with flags).
export type Flags = { human: boolean, open: boolean }
function SetCallRules.flagsDue(now: Flags, sent: Flags?): boolean
	return sent == nil or sent.human ~= now.human or sent.open ~= now.open
end

-- Whether the server sends the team's planned point again: `point` = the setter's latest, `sent` / `sentAt` = the
-- last one sent and when (real time), `now` = real time. A point that appeared or went away is due at once; a moved
-- one when it moved more than MarkerResendDist and MarkerResendInterval has passed since the last send.
function SetCallRules.pointDue(point: Vector3?, sent: Vector3?, sentAt: number?, now: number): boolean
	if point == nil or sent == nil then
		return point ~= sent
	end
	if (point - sent).Magnitude <= C.MarkerResendDist then
		return false
	end
	return sentAt == nil or now - sentAt >= C.MarkerResendInterval
end

-- The marker label a teammate sees ("Name: Quick", with the bot setter's fall-back note when there is one).
function SetCallRules.label(name: string, tempo: string, note: string?): string
	if note then
		return `{name}: {note}`
	end
	return `{name}: {tempo}`
end

return SetCallRules

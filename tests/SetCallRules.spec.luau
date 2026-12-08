--!strict
-- T-136 part 1: the C call wheel's rules (SetCallRules) and the wiring around them.
--   * wheel sector maths: every 5 degrees at three radii -> the third (top-left Quick, top-right Medium, bottom High),
--     the boundaries, the dead zone, a release past the rim; the virtual cursor clamp;
--   * the call window (T-237: any moment of a match): every phase -> accepted; refused only no_team / back_row; the
--     pre-T-237 window kept as replanNow (when the bots re-plan the live ball on a new call); a call at -3..+3 frames
--     around our set touch at 30 / 60 / 144 fps is accepted and used by the right set;
--   * server validation: parse (type / malformed), the rate limit, and the service's order (rate, parse, window,
--     then place) with every S -> C message team-private;
--   * the call state: the latest call wins; used exactly by the touch that brings our count to 2; survives a dead
--     ball, their touches and our attack crossing; a call after our set waits for the next possession's set; the
--     caller leaving / the mode clears; a side swap moves it (moveTeam);
--   * the marker target: SetCall.target at the caller's lateral, clamped, never deep, tracking him along the net;
--   * the binding: CallSet = C, a Controls row, bindable, C bound to nothing else; the remote is reliable.
--   * T-245: the camera's mouse rule (an open wheel captures a free mouse: LockCurrentPosition, hidden; shift lock keeps
--     LockCenter); C + a 60 px move + release calls each third through the real InputChanged event in every mouse mode
--     (shift lock on / off, RMB up / down) at 30 / 60 / 144 under the published client's "no delta from a free cursor";
--     the mode's own rule back after any close; wheelInput's event filter; the wiring. The pre-T-245 rule fails the row.
-- Mutations: a swapped wheel (top-left Medium), the pre-T-237 window, the pre-T-237 clear test (touches >= 2) and the
-- dead-ball clear back are caught (copies / the module's test hooks).

local fs = require("@lune/fs")

local Actions = require("../src/shared/Actions")
local CameraMath = require("../src/shared/CameraMath")
local Config = require("../src/shared/Config")
local NetNames = require("../src/shared/NetNames")
local SetCall = require("../src/shared/SetCall")
local SetCallRules = require("../src/shared/SetCallRules")
local SettingsSchema = require("../src/shared/SettingsSchema")
local expect = require("./expect")

local C = Config.SetCall

type PickFn = (dx: number, dy: number, dz: number?) -> string?
type WindowFn = (ctx: SetCallRules.Context?) -> (boolean, string?)

-- The expected third for a maths angle (degrees, +y up).
local function thirdOf(deg: number): string
	local d = deg % 360
	if d >= 90 and d < 210 then
		return "Quick"
	elseif d >= 210 and d < 330 then
		return "High"
	end
	return "Medium"
end

-- True when `pick` maps every angle / radius as the spec says.
local function wheelRowsHold(pick: PickFn): boolean
	for _, r in { C.WheelDeadZone + 0.01, 60, 500 } do -- just outside the dead zone, inside, far past the rim
		for deg = 0, 355, 5 do
			local dx, dy = r * math.cos(math.rad(deg)), -r * math.sin(math.rad(deg))
			-- exact boundary angles: floating point can land a hair either side; test them on their own below
			if deg % 30 ~= 0 or (deg ~= 90 and deg ~= 210 and deg ~= 330) then
				if pick(dx, dy) ~= thirdOf(deg) then
					return false
				end
			end
		end
	end
	-- the named directions
	if pick(-50, -50) ~= "Quick" or pick(50, -50) ~= "Medium" or pick(0, 60) ~= "High" then
		return false
	end
	-- straight up is the Quick / Medium boundary: it belongs to Quick (deg >= 90); a hair right of it is Medium
	if pick(0, -60) ~= "Quick" or pick(0.01, -60) ~= "Medium" then
		return false
	end
	-- the dead zone: nothing inside, a call from the rim on
	if pick(0, 0) ~= nil or pick(C.WheelDeadZone - 0.01, 0) ~= nil or pick(0, C.WheelDeadZone) ~= "High" then
		return false
	end
	return true
end

-- T-245: the published Roblox client (the human, 8:22 AM PST Dec 8: the wheel "wasn't tracking my mouse" unless RMB
-- was held; "in studio it worked when published it didn't"): InputChanged MouseMovement carries the hand's motion
-- as Delta only while the mouse is locked; a free cursor (MouseBehavior Default) gives the wheel nothing.
local function publishedDelta(behavior: string, hand: Vector3): Vector3
	return if behavior == "Default" then Vector3.zero else hand
end

type RuleFn = (lock: boolean, dragTurn: boolean, captured: boolean) -> (string, boolean)

-- One call through real frames: C opens the wheel at frame 0, the hand moves (hx, hy) pixels evenly over `frames`
-- frames (each frame: the camera's rule, then the InputChanged event the hand fires), then C is released. Returns
-- the tempo sent, whether every open frame hid the cursor, and the rule / icon on the frame after the close.
local function wheelCall(
	rule: RuleFn,
	shiftLock: boolean,
	rmb: boolean,
	hx: number,
	hy: number,
	frames: number
): (string?, boolean, string, boolean)
	local cx, cy = 0, 0
	local hidden = true
	local lock = shiftLock -- wantsLock: shift lock on, FreeMouse up, input free
	local drag = not lock and rmb -- wantsDragTurn
	for _ = 1, frames do
		local behavior, icon = rule(lock, drag, true)
		hidden = hidden and not icon
		local dx, dy = SetCallRules.wheelInput(
			true,
			false,
			Enum.UserInputType.MouseMovement,
			publishedDelta(behavior, Vector3.new(hx / frames, hy / frames, 0))
		)
		if dx and dy then
			cx, cy = SetCallRules.wheelMove(cx, cy, dx, dy)
		end
	end
	local after, afterIcon = rule(lock, drag, false)
	return SetCallRules.wheelPick(cx, cy), hidden, after, afterIcon
end

-- The pre-T-245 camera rule: the open wheel didn't change the mouse (lock or RMB drag only).
local function preT245Rule(lock: boolean, dragTurn: boolean, _captured: boolean): (string, boolean)
	if lock then
		return "LockCenter", false
	elseif dragTurn then
		return "LockCurrentPosition", true
	end
	return "Default", true
end

-- 60 px up-left / up-right / straight down, in 0.1 s of frames at 30 / 60 / 144 fps, in every mouse mode
local MOVES = {
	{ hx = -60 / math.sqrt(2), hy = -60 / math.sqrt(2), want = "Quick" },
	{ hx = 60 / math.sqrt(2), hy = -60 / math.sqrt(2), want = "Medium" },
	{ hx = 0, hy = 60, want = "High" },
}
local MODES = {
	{
		name = "shift lock off, no button",
		shiftLock = false,
		rmb = false,
		after = "Default",
		afterIcon = true,
	},
	{
		name = "shift lock on, no button",
		shiftLock = true,
		rmb = false,
		after = "LockCenter",
		afterIcon = false,
	},
	{
		name = "shift lock off, RMB held",
		shiftLock = false,
		rmb = true,
		after = "LockCurrentPosition",
		afterIcon = true,
	},
	{
		name = "shift lock on, RMB held",
		shiftLock = true,
		rmb = true,
		after = "LockCenter",
		afterIcon = false,
	},
}

local function freeMouseRowsHold(rule: RuleFn): boolean
	for _, mode in MODES do
		for _, fps in { 30, 60, 144 } do
			local frames = math.max(1, math.round(0.1 * fps))
			for _, mv in MOVES do
				local tempo = wheelCall(rule, mode.shiftLock, mode.rmb, mv.hx, mv.hy, frames)
				if tempo ~= mv.want then
					return false
				end
			end
		end
	end
	return true
end

local function ctx(over: { [string]: any }?): SetCallRules.Context
	local c: SetCallRules.Context = {
		team = "A",
		side = -1,
		front = true,
		live = true,
		possession = "A",
		touches = 1,
		servingTeam = "B",
		serveLive = false,
		ballSide = -1,
	}
	for k, v in over or {} do
		(c :: any)[k] = v
	end
	return c
end

-- T-237: every phase of a match, each with what replanNow says (the pre-T-237 window: may the call change the live
-- ball's plan). The caller is team A on side -1.
local function phases(): { { name: string, c: SetCallRules.Context, replan: boolean } }
	local noBall = ctx({ live = false, possession = nil, touches = 0 })
	noBall.ballSide = nil
	return {
		{ name = "dead ball, no ball", c = noBall, replan = false },
		{
			name = "dead ball, ball on our side",
			c = ctx({ live = false, possession = nil, touches = 0 }),
			replan = false,
		},
		{
			name = "our serve in flight",
			c = ctx({ possession = "A", touches = 0, servingTeam = "A", serveLive = true, ballSide = 1 }),
			replan = false,
		},
		{
			name = "their serve, their side",
			c = ctx({ possession = "B", touches = 0, servingTeam = "B", serveLive = true, ballSide = 1 }),
			replan = false,
		},
		{
			name = "their serve in flight, our side",
			c = ctx({ possession = "B", touches = 0, servingTeam = "B", serveLive = true, ballSide = -1 }),
			replan = true,
		},
		{
			name = "their possession, their side",
			c = ctx({ possession = "B", touches = 2, ballSide = 1 }),
			replan = false,
		},
		{
			name = "their possession, our side",
			c = ctx({ possession = "B", touches = 3, ballSide = -1 }),
			replan = true,
		},
		{ name = "our 1st touch", c = ctx(), replan = true },
		{ name = "our own block touch", c = ctx({ touches = 0 }), replan = true },
		{ name = "after our set", c = ctx({ touches = 2 }), replan = false },
		{ name = "after our attack (3 touches)", c = ctx({ touches = 3, ballSide = 1 }), replan = false },
		{ name = "our attack crossed", c = ctx({ touches = 3, ballSide = 1 }), replan = false },
	}
end

local function windowRowsHold(window: WindowFn): boolean
	for _, row in phases() do
		local ok, reason = window(row.c)
		if ok ~= true or reason ~= nil then
			return false
		end
		-- a back-row player is refused in every phase (6 v 6)
		local back = table.clone(row.c)
		back.front = false
		local ok2, reason2 = window(back)
		if ok2 ~= false or reason2 ~= "back_row" then
			return false
		end
	end
	local ok, reason = window(nil)
	return ok == false and reason == "no_team"
end

-- The call-state scenes (T-237). Returns the first failing scene's name, nil when all hold.
local function stateRowsFail(): string?
	local R = SetCallRules
	-- 1. called during their possession: survives their touches and a dead ball, used by our next set only
	local s = R.newState()
	R.place(s, "A", 7, "High", 0, "B", 1)
	if #R.afterTouch(s, "B", 2) ~= 0 or #R.afterTouch(s, "B", 3) ~= 0 then
		return "their touches"
	end
	if #R.deadBall(s) ~= 0 or s.A == nil then
		return "survives the dead ball"
	end
	if #R.afterTouch(s, "A", 0) ~= 0 then -- the next rally: our serve
		return "our serve"
	end
	if #R.afterTouch(s, "B", 1) ~= 0 or #R.afterTouch(s, "A", 1) ~= 0 then -- their pass over, our dig
		return "next rally's first touches"
	end
	local c = R.afterTouch(s, "A", 2)
	if not (#c == 1 and c[1].reason == "set" and c[1].caller == 7 and s.A == nil) then
		return "used at our next set"
	end
	-- 2. called after our set: survives our attack crossing, used by the NEXT possession's set
	s = R.newState()
	R.place(s, "A", 8, "Quick", 0, "A", 2)
	if #R.afterTouch(s, "A", 2) ~= 0 then -- the set's own (deferred) re-read after the call
		return "the set it was called after"
	end
	if #R.afterTouch(s, "A", 3) ~= 0 or s.A == nil then
		return "survives our attack"
	end
	if #R.afterTouch(s, "B", 1) ~= 0 or #R.afterTouch(s, "B", 2) ~= 0 or #R.afterTouch(s, "B", 3) ~= 0 then
		return "survives the crossing + their touches"
	end
	if #R.afterTouch(s, "A", 1) ~= 0 then
		return "our next pass"
	end
	c = R.afterTouch(s, "A", 2)
	if not (#c == 1 and c[1].reason == "set" and s.A == nil) then
		return "used at the next possession's set"
	end
	-- 3. called after our set, the rally ends (our kill): the next rally's set uses it
	s = R.newState()
	R.place(s, "A", 9, "Medium", 0, "A", 2)
	R.afterTouch(s, "A", 3)
	R.deadBall(s)
	if s.A == nil then
		return "a waiting call survives the dead ball"
	end
	R.afterTouch(s, "B", 0) -- their serve
	R.afterTouch(s, "A", 1)
	c = R.afterTouch(s, "A", 2)
	if not (#c == 1 and c[1].caller == 9) then
		return "next rally's set after a dead ball"
	end
	-- 4. a block touch keeps our count: a block at 0 then the pass, the set at 2
	s = R.newState()
	R.place(s, "A", 5, "High", 0, "B", 3)
	R.afterTouch(s, "A", 0) -- our block touch (not counted)
	R.afterTouch(s, "A", 1)
	c = R.afterTouch(s, "A", 2)
	if not (#c == 1 and c[1].reason == "set") then
		return "block, pass, set"
	end
	return nil
end

return function(test)
	test("T-136: wheel thirds every 5 deg at 3 radii, boundaries, dead zone, past the rim", function()
		expect.truthy(wheelRowsHold(SetCallRules.wheelPick), "wheel rows")
		-- mutation: the top thirds swapped is caught
		local mutant: PickFn = function(dx: number, dy: number, dz: number?): string?
			local t = SetCallRules.wheelPick(dx, dy, dz)
			return if t == "Quick" then "Medium" elseif t == "Medium" then "Quick" else t
		end
		expect.equal(wheelRowsHold(mutant), false, "mutation (top thirds swapped) caught")
	end)

	test("T-136: the virtual cursor moves by mouse deltas and stops at WheelMaxDrag", function()
		local x, y = SetCallRules.wheelMove(0, 0, 30, -40)
		expect.near(x, 30, 1e-9, "x")
		expect.near(y, -40, 1e-9, "y")
		x, y = SetCallRules.wheelMove(x, y, 1000, 0)
		expect.near(math.sqrt(x * x + y * y), C.WheelMaxDrag, 1e-9, "clamped to the max drag")
		expect.truthy(x > 0 and y < 0, "direction kept")
		-- coming back from the clamp to the other third takes at most 2 x max drag of mouse travel
		local bx, by = SetCallRules.wheelMove(x, y, -2 * C.WheelMaxDrag, 0)
		expect.equal(SetCallRules.wheelPick(bx, by), "Quick", "back across to the left")
		expect.truthy(
			C.WheelDeadZone < C.WheelRadius and C.WheelRadius < C.WheelMaxDrag,
			"dead zone < radius < drag"
		)
	end)

	test(
		"T-237: the call window: every phase accepted, only no_team / back_row refuse; replanNow = the old window",
		function()
			expect.truthy(windowRowsHold(SetCallRules.window), "window rows")
			for _, row in phases() do
				expect.equal(SetCallRules.replanNow(row.c), row.replan, `replanNow: {row.name}`)
			end
			-- mutation: the pre-T-237 window (accept only where the live ball's plan can change) is caught
			local mutant: WindowFn = function(c: SetCallRules.Context?): (boolean, string?)
				local ok, reason = SetCallRules.window(c)
				if ok and c and not SetCallRules.replanNow(c) then
					return false, "not_our_ball"
				end
				return ok, reason
			end
			expect.equal(windowRowsHold(mutant), false, "mutation (the old window) caught")
		end
	)

	test("T-237: a call at -3..+3 frames around our set touch at 30 / 60 / 144 fps", function()
		for _, fps in { 30, 60, 144 } do
			local dt = 1 / fps
			local touchAt = 2.0
			for off = -3, 3 do
				local t = touchAt + off * dt
				-- the rally state the server holds at t: the set touch is applied on its frame
				local touches = if t >= touchAt - 1e-9 then 2 else 1
				local ok = SetCallRules.window(ctx({ touches = touches }))
				expect.truthy(ok, `{fps} fps frame {off}: accepted`)
				local s = SetCallRules.newState()
				SetCallRules.place(s, "A", 1, "Quick", t, "A", touches)
				local c = SetCallRules.afterTouch(s, "A", 2) -- the set touch's (deferred) read
				if off < 0 then
					expect.equal(#c, 1, `{fps} fps frame {off}: used by this set`)
					expect.equal(c[1].reason, "set", "reason")
				else
					expect.equal(#c, 0, `{fps} fps frame {off}: after the set -> waits`)
					SetCallRules.afterTouch(s, "A", 3)
					SetCallRules.afterTouch(s, "B", 1)
					SetCallRules.afterTouch(s, "A", 1)
					local d = SetCallRules.afterTouch(s, "A", 2)
					expect.equal(#d, 1, `{fps} fps frame {off}: used by the next possession's set`)
				end
			end
		end
	end)

	test("T-136: server validation: parse, rate limit, malformed payloads", function()
		local bad: { any } = {
			0,
			"Quick",
			true,
			{},
			{ tempo = "quick" },
			{ tempo = 1 },
			{ tempo = { "Quick" } },
			{ "Quick" },
			{ tempo = "Fast" },
		}
		for i, p in bad do
			expect.equal(SetCallRules.parse(p), nil, `malformed row {i}`)
		end
		expect.equal(SetCallRules.parse(nil), nil, "nil")
		for _, t in SetCall.TEMPOS do
			expect.equal(SetCallRules.parse({ tempo = t }), t, t)
		end
		expect.equal(SetCallRules.parse({ tempo = "High", extra = 1 }), "High", "extra keys ignored")
		expect.equal(SetCallRules.rateLimited(nil, 10), false, "first request")
		expect.equal(SetCallRules.rateLimited(10, 10 + C.MinInterval / 2), true, "too soon")
		expect.equal(SetCallRules.rateLimited(10, 10 + C.MinInterval), false, "at the interval")
		for key in SetCallRules.REASON_TEXT do
			expect.truthy(#SetCallRules.REASON_TEXT[key] > 0, key)
		end
		for _, r in
			{
				"no_team",
				"back_row",
				"malformed",
				"rate",
			}
		do
			expect.truthy(SetCallRules.REASON_TEXT[r], `text for {r}`)
		end
		-- T-237: the removed refusals' toasts are gone
		for _, r in { "no_rally", "set_made", "our_serve", "not_our_ball" } do
			expect.equal(SetCallRules.REASON_TEXT[r], nil, `no text for {r}`)
		end
	end)

	test("T-136: SetCallService order (rate, parse, window, place) and team-private messages", function()
		local src = fs.readFile("src/server/Services/SetCallService.luau")
		local body = string.match(src, "local function onRequest(.-)\nend\n") :: string
		expect.truthy(body, "onRequest found")
		local function at(s: string): number
			return (string.find(body, s, 1, true)) or math.huge
		end
		expect.truthy(at("SetCallRules.parse") < at("SetCallRules.place"), "parse before place")
		expect.truthy(at("rateLimited") < at("SetCallRules.window"), "rate before window")
		expect.truthy(at("if not tempo") < at("SetCallRules.window"), "malformed refused before the window")
		expect.truthy(at("SetCallRules.window") < at("SetCallRules.place"), "window before place")
		-- A-232: onRequest reads the context through contextOf (BotService:CallContext + the ball's side)
		expect.truthy(at("contextOf(player)") < at("SetCallRules.window"), "context from the server's state")
		local ctxBody = string.match(src, "local function contextOf(.-)\nend\n") :: string
		expect.truthy(
			ctxBody and string.find(ctxBody, "BotService:CallContext(player)", 1, true),
			"contextOf reads BotService:CallContext"
		)
		expect.truthy(at("BotService:SetCall") < math.huge, "the bots get the call")
		-- the team comes from the server, never the payload
		expect.equal(string.find(body, "payload.team", 1, true), nil, "no payload team")
		expect.equal(string.find(src, "FireAllClients", 1, true), nil, "no broadcast to everyone")
		expect.truthy(
			string.find(src, "TeamOfPlayer(p) == team", 1, true),
			"toTeam filters by the server's team"
		)
		-- every clear path tells the bots
		expect.truthy(string.find(src, "BotService:SetCall(c.team, nil)", 1, true), "clears reach the bots")
		for _, hook in
			{ "Landed.Event:Connect", "ModeChanged:Connect", "PlayerRemoving:Connect", "Changed:Connect" }
		do
			expect.truthy(string.find(src, hook, 1, true), hook)
		end
		-- T-237: a dead ball clears nothing; the bots re-plan only when replanNow; a swap moves the call
		expect.equal(string.find(src, 'clearAll(state, "dead")', 1, true), nil, "no dead-ball clear")
		expect.truthy(string.find(src, "SetCallRules.deadBall(state)", 1, true), "Landed -> deadBall")
		expect.truthy(
			string.find(body, "SetCallRules.replanNow(ctx)", 1, true),
			"replan only when it can change the plan"
		)
		expect.truthy(string.find(src, "SetCallRules.moveTeam(", 1, true), "followSwap moves the call")
		local flush = string.match(src, "local function flushPoints(.-)\nend\n") :: string
		expect.truthy(
			flush and string.find(flush, "followSwap()", 1, true),
			"followSwap runs every Heartbeat"
		)
		local bot = fs.readFile("src/server/Services/BotService.luau")
		local setCall = string.match(bot, "function BotService:SetCall(.-)\nend\n") :: string
		expect.truthy(
			setCall and string.find(setCall, "if replanLive ~= false then", 1, true),
			"BotService:SetCall marks the re-plan only unless replanLive == false"
		)
	end)

	test(
		"T-237: call state: latest wins, used at our next set (the transition), survives dead / crossing, caller left",
		function()
			expect.equal(stateRowsFail(), nil, "state scenes")
			-- mutation: the pre-T-237 clear test (touches >= 2) is caught (a call after our set dies at our attack)
			SetCallRules._clearAtAnyCountForTests = true
			local m1 = stateRowsFail()
			SetCallRules._clearAtAnyCountForTests = false
			expect.truthy(m1 ~= nil, "mutation (touches >= 2) caught")
			print(`    >= 2 mutant fails at: {m1}`)
			-- mutation: the dead-ball clear back is caught
			SetCallRules._clearAtDeadForTests = true
			local m2 = stateRowsFail()
			SetCallRules._clearAtDeadForTests = false
			expect.truthy(m2 ~= nil, "mutation (dead clear) caught")
			print(`    dead-clear mutant fails at: {m2}`)

			local s = SetCallRules.newState()
			SetCallRules.place(s, "A", 1, "Quick", 0, "A", 1)
			SetCallRules.place(s, "A", 2, "High", 0.5, "A", 1) -- a second front-row hitter: the latest wins
			expect.equal(s.A.caller, 2, "latest caller")
			expect.equal(s.A.tempo, "High", "latest tempo")
			SetCallRules.place(s, "B", 9, "Medium", 0.6, "A", 1)
			expect.equal(s.A.caller, 2, "one call per team")
			-- the ball goes over: no call clears (A's waits for A's next set, B's is used at B's)
			expect.equal(#SetCallRules.afterTouch(s, "B", 1), 0, "nothing cleared on the crossing")
			local b = SetCallRules.afterTouch(s, "B", 2)
			expect.truthy(#b == 1 and b[1].team == "B" and s.A ~= nil, "B's set uses B's call only")
			-- the match stops: everything clears ("mode")
			SetCallRules.place(s, "B", 3, "Quick", 1, "B", 3)
			local d = SetCallRules.clearAll(s, "mode")
			expect.equal(#d, 2, "both cleared")
			expect.equal(d[1].team, "A", "sorted")
			expect.equal(next(s), nil, "empty")
			-- a side swap moves the call to the new label (and only a real move counts)
			SetCallRules.place(s, "A", 4, "Medium", 2, "A", 3)
			expect.equal(SetCallRules.moveTeam(s, "A", "A"), false, "same label")
			expect.equal(SetCallRules.moveTeam(s, "B", "A"), false, "no call on B")
			expect.equal(SetCallRules.moveTeam(s, "A", "B"), true, "moved")
			expect.truthy(s.A == nil and s.B and s.B.caller == 4 and s.B.tempo == "Medium", "on B now")
			SetCallRules.deadBall(s)
			SetCallRules.afterTouch(s, "B", 1)
			expect.equal(
				#SetCallRules.afterTouch(s, "B", 2),
				1,
				"the moved call is used at its team's next set"
			)
			-- the caller leaves
			SetCallRules.place(s, "A", 4, "Medium", 2, "A", 1)
			expect.equal(#SetCallRules.clearCaller(s, 5, "left"), 0, "someone else leaving")
			local l = SetCallRules.clearCaller(s, 4, "left")
			expect.equal(#l, 1, "caller left")
			expect.equal(s.A, nil, "cleared")
			-- the label
			expect.equal(SetCallRules.label("Pat", "Quick", nil), "Pat: Quick", "label")
			expect.equal(
				SetCallRules.label("Pat", "Quick", "Called Quick → Medium"),
				"Pat: Called Quick → Medium",
				"note"
			)
		end
	)

	test("T-136: the marker target tracks the caller along the net, clamped, never deep", function()
		local m = SetCall.maxLateral()
		for _, side in { -1, 1 } do
			for _, tempo in SetCall.TEMPOS do
				local depth = SetCall.depth(tempo)
				-- the caller walks along the net and then far back: the target follows Z only
				for i = 0, 20 do
					local z = -40 + i * 4
					for _, x in { side * 3, side * 20, side * 55 } do
						local t = SetCall.target(side, Vector3.new(x, 5, z), tempo)
						expect.near(t.X, side * depth, 1e-9, `{tempo} depth (caller at X {x})`)
						expect.near(t.Z, math.clamp(z, -m, m), 1e-9, `{tempo} lateral {z}`)
						expect.truthy(math.abs(t.X) <= 7 + 1e-9, "never deep")
					end
				end
			end
		end
	end)

	test(
		"T-245: the camera's mouse rule: an open wheel captures a free mouse (hidden, kept where it is)",
		function()
			for _, lock in { false, true } do
				for _, drag in { false, true } do
					for _, captured in { false, true } do
						local rule, icon = CameraMath.mouseRule(lock, drag, captured)
						local want, wantIcon = "Default", true
						if lock then
							want, wantIcon = "LockCenter", false
						elseif captured then
							want, wantIcon = "LockCurrentPosition", false
						elseif drag then
							want, wantIcon = "LockCurrentPosition", true
						end
						local tag = `lock {lock} drag {drag} wheel {captured}`
						expect.equal(rule, want, tag)
						expect.equal(icon, wantIcon, tag .. " icon")
						expect.truthy((Enum.MouseBehavior :: any)[rule] ~= nil, rule .. " is a MouseBehavior")
					end
				end
			end
		end
	)

	test(
		"T-245: C + a 60 px move + release calls each third with no button held, in every mouse mode",
		function()
			expect.truthy(
				freeMouseRowsHold(CameraMath.mouseRule :: any),
				"every mode x 30 / 60 / 144 x each third"
			)
			for _, mode in MODES do
				local tempo, hidden =
					wheelCall(CameraMath.mouseRule :: any, mode.shiftLock, mode.rmb, -42.43, -42.43, 6)
				expect.equal(tempo, "Quick", mode.name)
				expect.truthy(
					hidden,
					mode.name .. ": the cursor is hidden while open (the dot is the cursor)"
				)
			end
			-- mutant: the pre-T-245 rule (deltas only from shift lock or RMB) -> a free mouse never moves the wheel
			expect.equal(freeMouseRowsHold(preT245Rule), false, "the old delta-only path fails the row")
			expect.equal(
				wheelCall(preT245Rule, false, false, -42.43, -42.43, 6),
				nil,
				"old path: no call, no button held"
			)
		end
	)

	test(
		"T-245: the mode's own mouse rule is back on the frame after the wheel closes (a call or a forced close)",
		function()
			for _, mode in MODES do
				local _, _, after, afterIcon =
					wheelCall(CameraMath.mouseRule :: any, mode.shiftLock, mode.rmb, 0, 60, 6)
				expect.equal(after, mode.after, mode.name)
				expect.equal(afterIcon, mode.afterIcon, mode.name .. " icon")
			end
			-- every close (a call or forced: menu / test lock / freeze) releases the hold before anything else
			local client = fs.readFile("src/client/Controllers/SetCallController.luau")
			local close =
				string.match(client, "local function closeWheel%(send: boolean%): string%?(.-)\nend")
			expect.truthy(close ~= nil, "closeWheel found")
			local hold = string.find(close :: string, "HoldTurn(HOLD_OWNER, false)", 1, true)
			local pick = string.find(close :: string, "wheelPick", 1, true)
			expect.truthy(
				hold ~= nil and pick ~= nil and hold < pick,
				"the hold is released whether or not a call is sent"
			)
		end
	)

	test(
		"T-245: the wheel reads the real InputChanged event; the locked-mode delta path is unchanged",
		function()
			local mm = Enum.UserInputType.MouseMovement
			local dx, dy = SetCallRules.wheelInput(true, false, mm, Vector3.new(3.25, -7.5, 0))
			expect.equal(dx, 3.25, "dx passes exactly")
			expect.equal(dy, -7.5, "dy passes exactly")
			expect.equal(
				SetCallRules.wheelInput(false, false, mm, Vector3.new(3, 3, 0)),
				nil,
				"closed: nothing"
			)
			expect.equal(
				SetCallRules.wheelInput(true, true, mm, Vector3.new(3, 3, 0)),
				nil,
				"T-107 test lock: nothing"
			)
			for _, t in
				{
					Enum.UserInputType.MouseButton1,
					Enum.UserInputType.MouseButton2,
					Enum.UserInputType.MouseWheel,
					Enum.UserInputType.Keyboard,
				}
			do
				expect.equal(SetCallRules.wheelInput(true, false, t, Vector3.new(3, 3, 0)), nil, tostring(t))
			end
			-- shift lock on: LockCenter whether or not the wheel is open (the delta source it always had)
			expect.equal((CameraMath.mouseRule(true, false, true)), "LockCenter", "shift lock + wheel")
			expect.equal((CameraMath.mouseRule(true, false, false)), "LockCenter", "shift lock")
			-- the wiring: the controller feeds the real event's type and Delta, with no button / MouseBehavior gate
			local client = fs.readFile("src/client/Controllers/SetCallController.luau")
			local handler = string.match(
				client,
				"UserInputService%.InputChanged:Connect%(function%(input: InputObject%)(.-)\n\tend%)"
			)
			expect.truthy(handler ~= nil, "the InputChanged handler")
			local h = handler :: string
			expect.truthy(
				string.find(
					h,
					"SetCallRules.wheelInput(isOpen, InputController:IsInputLocked(), input.UserInputType, input.Delta)",
					1,
					true
				),
				"wheelInput gets the event"
			)
			for _, gate in { "IsMouseButtonPressed", "MouseBehavior", "GetMouseLocation", "MouseButton2" } do
				expect.equal(string.find(h, gate, 1, true), nil, "no " .. gate .. " gate")
			end
			local camera = fs.readFile("src/client/Controllers/CameraController.luau")
			expect.truthy(
				string.find(camera, "CameraMath.mouseRule(lockActive, dragTurn, wheelCaptures())", 1, true),
				"the aim camera uses the rule"
			)
			expect.truthy(
				string.find(camera, "UserInputService.MouseBehavior = MOUSE_BEHAVIOR[rule]", 1, true),
				"applied"
			)
			expect.truthy(
				string.find(camera, "return next(turnHeldBy) ~= nil and inputFree()", 1, true),
				"the wheel's hold captures the mouse"
			)
		end
	)

	test("T-136: CallSet = C, a Controls row, bindable; the SetCall remote is reliable", function()
		expect.truthy(table.find(Actions.List, "CallSet"), "an action")
		expect.equal(Actions.DefaultBindings.CallSet[1], Enum.KeyCode.C, "default C")
		expect.equal(Actions.Labels.CallSet, "Call set", "label")
		expect.truthy(table.find(SettingsSchema.ControlsRows, "CallSet"), "Controls row")
		expect.truthy(SettingsSchema.isBindable("CallSet"), "bindable")
		for action, list in Actions.DefaultBindings do
			if action ~= "CallSet" then
				expect.equal(table.find(list, Enum.KeyCode.C), nil, `C not also bound to {action}`)
			end
		end
		expect.truthy(table.find(NetNames.Names, "SetCall"), "remote listed")
		expect.equal(NetNames.isUnreliable("SetCall"), false, "reliable")
		local client = fs.readFile("src/client/Controllers/SetCallController.luau")
		expect.truthy(string.find(client, 'tag ~= "forced"', 1, true), "a forced release sends no call")
		expect.truthy(string.find(client, "HoldTurn(HOLD_OWNER, true)", 1, true), "camera held while open")
		expect.truthy(string.find(client, "HoldTurn(HOLD_OWNER, false)", 1, true), "camera released on close")
	end)
end

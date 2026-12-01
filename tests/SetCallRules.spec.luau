--!strict
-- T-136 part 1: the C call wheel's rules (SetCallRules) and the wiring around them.
--   * wheel sector maths: every 5 degrees at three radii -> the third (top-left Quick, top-right Medium, bottom High),
--     the boundaries, the dead zone, a release past the rim; the virtual cursor clamp;
--   * the call window: each state -> allowed / the refusal reason, in order; the set touch at -3..+3 frames at
--     30 / 60 / 144 fps (before: allowed; from the touch frame: set_made);
--   * server validation: parse (type / malformed), the rate limit, and the service's order (rate, parse, window,
--     then place) with every S -> C message team-private;
--   * the call state: the latest call wins, clears at the set touch / the ball gone over / dead ball / the caller
--     leaving; an incoming-ball call survives the other team's touches;
--   * the marker target: SetCall.target at the caller's lateral, clamped, never deep, tracking him along the net;
--   * the binding: CallSet = C, a Controls row, bindable, C bound to nothing else; the remote is reliable.
-- Mutations: a swapped wheel (top-left Medium), a window without set_made and a call state without the `had` rule are
-- caught (checked here on copies).

local fs = require("@lune/fs")

local Actions = require("../src/shared/Actions")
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

local function windowRowsHold(window: WindowFn): boolean
	local noBall = ctx({ possession = "B" })
	noBall.ballSide = nil
	local rows: { { any } } = {
		{ ctx(), true, nil }, -- our pass made, the set not yet
		{ ctx({ touches = 0 }), true, nil }, -- our own block touch, ball ours
		{ ctx({ possession = "B", touches = 3, ballSide = -1 }), true, nil }, -- their attack on our side: incoming
		{
			ctx({ possession = "B", touches = 0, serveLive = true, servingTeam = "B", ballSide = -1 }),
			true,
			nil,
		}, -- their serve, our side
		{ ctx({ touches = 2 }), false, "set_made" },
		{ ctx({ touches = 3 }), false, "set_made" },
		{ ctx({ possession = "B", touches = 1, ballSide = 1 }), false, "not_our_ball" },
		{ noBall, false, "not_our_ball" }, -- no ball at all
		{
			ctx({ possession = "A", touches = 0, servingTeam = "A", serveLive = true, ballSide = -1 }),
			false,
			"our_serve",
		},
		{ ctx({ live = false, possession = nil, touches = 0 }), false, "no_rally" },
		{ ctx({ front = false }), false, "back_row" },
		{ ctx({ front = false, live = false }), false, "no_rally" }, -- order: no_rally before back_row
		{ ctx({ front = false, touches = 2 }), false, "back_row" }, -- order: back_row before set_made
	}
	for _, row in rows do
		local ok, reason = window(row[1])
		if ok ~= row[2] or reason ~= row[3] then
			return false
		end
	end
	local ok, reason = window(nil)
	return ok == false and reason == "no_team"
end

-- One incoming-ball call that must survive the other team's touches, then clear at our set.
local function stateRowsHold(afterTouch: typeof(SetCallRules.afterTouch)): boolean
	local s = SetCallRules.newState()
	SetCallRules.place(s, "A", 7, "High", 0, "B") -- called while their attack comes over
	if #afterTouch(s, "B", 3) ~= 0 or s.A == nil then -- a late re-read of their touch: still on
		return false
	end
	if #afterTouch(s, "A", 1) ~= 0 then -- our pass
		return false
	end
	local c = afterTouch(s, "A", 2) -- our set
	return #c == 1 and c[1].reason == "set" and s.A == nil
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

	test("T-136: the call window: each state -> allowed / reason, in order", function()
		expect.truthy(windowRowsHold(SetCallRules.window), "window rows")
		-- mutation: a window without the set_made refusal is caught
		local mutant: WindowFn = function(c: SetCallRules.Context?): (boolean, string?)
			if c and c.possession == c.team and c.touches >= 2 then
				local copy = table.clone(c)
				copy.touches = 1
				return SetCallRules.window(copy)
			end
			return SetCallRules.window(c)
		end
		expect.equal(windowRowsHold(mutant), false, "mutation (no set_made) caught")
	end)

	test("T-136: a call at -3..+3 frames around our set touch at 30 / 60 / 144 fps", function()
		for _, fps in { 30, 60, 144 } do
			local dt = 1 / fps
			local touchAt = 2.0
			for off = -3, 3 do
				local t = touchAt + off * dt
				-- the rally state the server holds at t: the set touch is applied on its frame
				local touches = if t >= touchAt - 1e-9 then 2 else 1
				local ok, reason = SetCallRules.window(ctx({ touches = touches }))
				if off < 0 then
					expect.truthy(ok, `{fps} fps frame {off}: allowed before the set`)
					-- and that call clears on the touch frame
					local s = SetCallRules.newState()
					SetCallRules.place(s, "A", 1, "Quick", t, "A")
					local c = SetCallRules.afterTouch(s, "A", 2)
					expect.equal(#c, 1, `{fps} fps frame {off}: cleared at the set`)
					expect.equal(c[1].reason, "set", "reason")
				else
					expect.equal(ok, false, `{fps} fps frame {off}: refused from the touch frame`)
					expect.equal(reason, "set_made", "reason")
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
				"no_rally",
				"back_row",
				"set_made",
				"our_serve",
				"not_our_ball",
				"malformed",
				"rate",
			}
		do
			expect.truthy(SetCallRules.REASON_TEXT[r], `text for {r}`)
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
		expect.truthy(
			at("BotService:CallContext") < at("SetCallRules.window"),
			"context from the server's state"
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
	end)

	test(
		"T-136: call state: latest wins, clears at set / over / dead / caller left; incoming survives",
		function()
			expect.truthy(stateRowsHold(SetCallRules.afterTouch), "state rows")
			-- mutation: clearing on any possession but ours (no `had` rule) is caught
			local mutant = function(
				s: SetCallRules.State,
				possession: string?,
				touches: number
			): { SetCallRules.Cleared }
				for _, call in s do
					call.had = true
				end
				return SetCallRules.afterTouch(s, possession, touches)
			end
			expect.equal(stateRowsHold(mutant), false, "mutation (no had rule) caught")

			local s = SetCallRules.newState()
			SetCallRules.place(s, "A", 1, "Quick", 0, "A")
			SetCallRules.place(s, "A", 2, "High", 0.5, "A") -- a second front-row hitter: the latest wins
			expect.equal(s.A.caller, 2, "latest caller")
			expect.equal(s.A.tempo, "High", "latest tempo")
			SetCallRules.place(s, "B", 9, "Medium", 0.6, "A")
			expect.equal(s.A.caller, 2, "one call per team")
			-- the ball goes over after we had it: A's call clears, B's (incoming) stays and becomes theirs
			local c = SetCallRules.afterTouch(s, "B", 1)
			expect.equal(#c, 1, "one cleared")
			expect.equal(c[1].team, "A", "A's")
			expect.equal(c[1].reason, "over", "over")
			expect.truthy(s.B and s.B.had, "B's call kept, B has the ball")
			-- dead ball clears everything
			SetCallRules.place(s, "A", 3, "Quick", 1, "B")
			local d = SetCallRules.clearAll(s, "dead")
			expect.equal(#d, 2, "both cleared")
			expect.equal(d[1].team, "A", "sorted")
			expect.equal(next(s), nil, "empty")
			-- the caller leaves
			SetCallRules.place(s, "A", 4, "Medium", 2, "A")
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

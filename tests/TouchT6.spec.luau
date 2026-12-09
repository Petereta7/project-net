--!strict
-- T-268 T6 (docs/research/PUBLISHED_ONLY_AUDIT.md T6, P3):
--   item 1: a touch request's `root` is the body at its `clientTime` (an entry time inside the last drawn frame), not
--           the frame-end root (TouchMath.rootAtTime, ActionController sendTouch);
--   item 2: the toucher's own requested path counts as issued at its t0 for him, so a legal own re-touch after his own
--           client-requested Block is not `stale` (TouchMath.issuedFor, BallService:IsLiveOwnRequest, TouchService
--           liveBallAndSample); everyone else keeps R-004's issued-at-arrival.
--   item 3 (rootAt holding the newest report past t + HitSweepTime): audit "harmless", no code (STATUS-B).

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local ACTION = "src/client/Controllers/ActionController.luau"
local TOUCH_SERVICE = "src/server/Services/TouchService.luau"
local BALL_SERVICE = "src/server/Services/BallService.luau"

local function stripComments(src: string): string
	src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

local function body(src: string, header: string): string?
	local s = string.find(src, header, 1, true)
	if not s then
		return nil
	end
	local e = string.find(src, "\nend\n", s, true)
	return string.sub(src, s, e or #src)
end

local function find(text: string, needle: string): number?
	return (string.find(text, needle, 1, true))
end

return function(test)
	-- item 2 ------------------------------------------------------------------------------------------------------
	test("issuedFor: t0 only for the live path's own requester", function()
		local t0, issued = 10.0, 10.12
		expect.equal(TouchMath.issuedFor(issued, t0, 7, 7, true), t0, "own requested path -> t0")
		expect.equal(TouchMath.issuedFor(issued, t0, 7, 8, true), issued, "another player -> arrival")
		expect.equal(TouchMath.issuedFor(issued, t0, 7, 7, false), issued, "server-resolved / no request")
		expect.equal(TouchMath.issuedFor(issued, t0, nil, 7, true), issued, "no toucher")
		-- R-035's serve toss is issued at its t0 already; never later than the arrival
		expect.equal(TouchMath.issuedFor(t0, t0, 7, 7, true), t0, "already t0")
		expect.equal(TouchMath.issuedFor(9.9, t0, 7, 7, true), 9.9, "min, never later")
	end)

	-- The audit's case at one-way 0.1: the blocker's own Block (t0 = 10.0) arrives at 10.1; his own receive of the
	-- blocked ball at 10.05 (his screen drew the block from 10.0) is legal; anyone else's 10.05 is still aimed at the
	-- old ball (R-004); after the arrival both are judged as before.
	test("own re-touch inside (t0, issuedAt): legal for him, stale for others", function()
		local t0, issued, land = 10.0, 10.1, 12.0
		local blocker, other = 7, 8
		local function reason(userId: number, ownRequest: boolean, t: number): string?
			return TouchMath.touchWindowReason(
				t,
				t0,
				land,
				TouchMath.issuedFor(issued, t0, blocker, userId, ownRequest)
			)
		end
		expect.equal(reason(blocker, true, 10.05), nil, "own re-touch after his requested block")
		expect.equal(reason(other, true, 10.05), "stale", "a mate's / opponent's press on the old ball")
		expect.equal(reason(blocker, false, 10.05), "stale", "server-resolved block: he never drew it early")
		expect.equal(reason(blocker, true, 10.0), "stale", "t == t0 still stale (the path starts there)")
		expect.equal(reason(blocker, true, 9.99), "stale", "before t0")
		expect.equal(reason(other, true, 10.2), nil, "after the arrival: unchanged")
		expect.equal(reason(blocker, true, 12.0), "no_ball", "landing unchanged")
		-- own_touch (R-086) still refuses a double press on his own non-Block path, whatever the window says; on his
		-- own Block it is a legal play
		expect.equal(
			TouchMath.ownRetouch("Spike", blocker, blocker, "Receive", 10.05, t0),
			true,
			"double press on his own spike -> own_touch"
		)
		expect.equal(
			TouchMath.ownRetouch("Block", blocker, blocker, "Receive", 10.05, t0),
			false,
			"his own block: a legal re-touch"
		)
	end)

	-- item 1 ------------------------------------------------------------------------------------------------------
	test("rootAtTime: the body at the entry time, orientation kept", function()
		local prev = Vector3.new(0, 3, 0)
		local now = CFrame.lookAt(Vector3.new(0.8, 3, 0), Vector3.new(10, 3, 5)) -- sprint 24 studs/s at 30 fps
		local a, b = 5.0, 5.0 + 1 / 30
		local function at(t: number): CFrame
			return TouchMath.rootAtTime(now, prev, a, b, t)
		end
		expect.vecNear(at(a).Position, prev, 1e-5, "alpha 0 -> previous root")
		expect.vecNear(at(a + 0.25 / 30).Position, Vector3.new(0.2, 3, 0), 1e-5, "alpha 0.25")
		expect.vecNear(at(a + 0.5 / 30).Position, Vector3.new(0.4, 3, 0), 1e-5, "alpha 0.5")
		expect.equal(at(b), now, "alpha 1 -> unchanged")
		expect.equal(at(b + 0.01), now, "immediate fire past toT -> unchanged")
		expect.vecNear(at(a - 0.01).Position, prev, 1e-5, "clamped at the earlier frame")
		expect.vecNear(at(a + 0.5 / 30).LookVector, now.LookVector, 1e-5, "orientation is rootNow's")
		expect.equal(TouchMath.rootAtTime(now, nil, a, b, a), now, "no previous root")
		expect.equal(TouchMath.rootAtTime(now, prev, nil, b, a), now, "no times")
		expect.equal(TouchMath.rootAtTime(now, prev, b, b, b), now, "empty frame")
		local far = Vector3.new(0.8 - Config.Net.MaxRootStep - 1, 3, 0)
		expect.equal(TouchMath.rootAtTime(now, far, a, b, a), now, "teleport step: unchanged (world sweep)")
	end)

	-- The sent pair (t, root) agrees with the client's own hit test: the ball at the swept fraction of its world move,
	-- minus the root at the same time, is the body-relative hit point the client found (relativeSegment on rootNow).
	test("rootAtTime agrees with the client's body-relative sweep at every fraction", function()
		local prev = Vector3.new(-2, 3, 1)
		local now = CFrame.new(Vector3.new(-1.2, 3.4, 1.3))
		local from, to = Vector3.new(4, 9, 2), Vector3.new(1, 6, 2.5)
		local a, b = 3.0, 3.0 + 1 / 30
		local relFrom, relTo = TouchMath.relativeSegment(from, to, prev, now.Position)
		for i = 0, 10 do
			local f = i / 10
			local t = TouchMath.entryTime(a, b, f)
			local root = TouchMath.rootAtTime(now, prev, a, b, t)
			local worldBall = from:Lerp(to, f)
			local relHit = relFrom:Lerp(relTo, f) - now.Position
			expect.vecNear(worldBall - root.Position, relHit, 1e-5, `fraction {f}`)
			-- the old frame-end root was off by the root's move after t
			local stale = (worldBall - now.Position) - relHit
			expect.vecNear(stale, (prev - now.Position) * (1 - f), 1e-5, `old error at {f}`)
		end
	end)

	-- wiring ------------------------------------------------------------------------------------------------------
	test("wiring: sendTouch, liveBallAndSample, IsLiveOwnRequest", function()
		local action = stripComments(fs.readFile(ACTION))
		local send = body(action, "local function sendTouch(") :: string
		expect.truthy(send, "sendTouch")
		expect.truthy(find(send, "TouchMath.rootAtTime("), "sendTouch: rootAtTime")
		expect.truthy(find(send, "BallRenderer:GetPreviousRootPosition()"), "sendTouch: previous root")
		expect.truthy(find(send, "BallRenderer:GetBallTimes()"), "sendTouch: drawn times")
		expect.truthy(find(send, "payload.clientTime"), "sendTouch: at the request time")
		local fire = find(send, "requestRemote:FireServer(payload)") :: number
		expect.truthy(
			fire and fire > (find(send, "TouchMath.rootAtTime(") :: number),
			"rewritten before the send"
		)

		local touch = stripComments(fs.readFile(TOUCH_SERVICE))
		local live = body(touch, "local function liveBallAndSample(") :: string
		expect.truthy(live, "liveBallAndSample")
		expect.truthy(find(live, "TouchMath.issuedFor("), "issuedFor")
		expect.truthy(find(live, "BallService:IsLiveOwnRequest()"), "own request")
		expect.truthy(find(live, "Actors.userId(player)"), "the requester")
		expect.truthy(
			find(live, "TouchMath.touchWindowReason(t, traj.t0, landTime, issued)"),
			"the window reads the per-player issuedAt"
		)

		local ball = stripComments(fs.readFile(BALL_SERVICE))
		local own = body(ball, "function BallService:IsLiveOwnRequest()") :: string
		expect.truthy(own, "IsLiveOwnRequest")
		expect.truthy(find(own, "viewed()"), "the viewed path (T2 / R-241)")
		expect.truthy(find(own, "state.requestTime ~= nil"), "requested")
		expect.truthy(find(own, "state.serverResolved ~= true"), "not server-resolved")
		expect.truthy(find(own, "not state.landed"), "live")
	end)
end

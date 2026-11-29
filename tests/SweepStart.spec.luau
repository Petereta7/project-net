--!strict
-- R-095 (A's T-104 part 2 Studio row: a glided bot Block refused `stale`, 0 in the sim): a bot's touch sweep starts no
-- earlier than the live trajectory's issuedAt. A spike goes live on the frame the server processes it, one trip after
-- its rewound t0; BotService swept from max(gPrev, t0) = gPrev < issuedAt, so a blocker whose box already held the ball
-- entered at fraction 0 and sent t = gPrev, which touchWindowReason refuses as stale. Pure rows, the Studio geometry
-- rebuilt offline, and a wiring row on BotService.detectAll.

local fs = require("@lune/fs")

local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

-- Source text without comments (so a row can't pass on a comment that names the code).
local function code(src: string): string
	local out = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	out = string.gsub(out, "%-%-[^\n]*", "")
	return out
end

return function(test)
	test("sweepStart: never before t0, gPrev or issuedAt", function()
		-- a spike issued inside the frame: the sweep starts at issuedAt, not at the frame start
		expect.equal(TouchMath.sweepStart(100.055, 100.0, 100.067), 100.067, "issued after gPrev")
		-- a trajectory issued in an earlier frame: the whole frame, as before
		expect.equal(TouchMath.sweepStart(100.1, 100.0, 100.067), 100.1, "issued before gPrev")
		-- a bounce / serve (issuedAt = t0) that starts inside the frame: from t0, as before
		expect.equal(TouchMath.sweepStart(100.055, 100.06, 100.06), 100.06, "t0 = issuedAt inside the frame")
		-- the first entry the sweep can report is never stale (t >= issuedAt, t > t0 once the sweep has length)
		for _, c in { { 100.055, 100.0, 100.067 }, { 100.1, 100.0, 100.067 }, { 100.055, 100.0, 100.055 } } do
			local a = TouchMath.sweepStart(c[1], c[2], c[3])
			expect.equal(
				TouchMath.touchWindowReason(a, c[2], 101, c[3]),
				nil,
				`start {a} of {c[1]}/{c[2]}/{c[3]}`
			)
		end
	end)

	test(
		"R-095 Studio geometry: a glided box already on the ball at the issue frame blocks at issuedAt",
		function()
			-- Bot2's spike (rewound t0), issued one VirtualLatency trip + a frame later; a blocker on the other side whose
			-- glide put its box onto the path before the ball became live to it.
			local t0, issuedAt, landTime = 353.28, 353.348 + 0.004, 354.2
			local gPrev, g = issuedAt - 0.012, issuedAt + 1 / 60 - 0.012
			local traj = Trajectory.new(Vector3.new(1.5, 11, -4), Vector3.new(45, -12, 3), t0)
			local facing = -Vector3.xAxis -- the blocker faces the net from the +x side
			local at = Trajectory.positionAt(traj, issuedAt)
			local rootPos = at
				- Vector3.yAxis * Tune.get("Block.BoxUp")
				- facing * Tune.get("Block.BoxForward")
				- facing:Cross(Vector3.yAxis) * Tune.get("Block.BoxSide")
			local root = CFrame.new(rootPos, rootPos + facing)
			local function firstEntry(a: number): number?
				local bt = TouchMath.sweepEnd(a, g, landTime) :: number
				local frac = TouchMath.blockSweepFraction(
					Trajectory.positionAt(traj, a),
					Trajectory.positionAt(traj, bt),
					root,
					1,
					0,
					nil
				)
				return if frac then TouchMath.entryTime(a, bt, frac) else nil
			end
			-- the old start: the ball is already in the box at gPrev, so the Block goes out at gPrev and is refused
			local old = firstEntry(math.max(gPrev, t0)) :: number
			expect.truthy(old ~= nil, "old sweep finds the box")
			expect.near(old, gPrev, 1e-9, "old entry = frame start")
			expect.equal(
				TouchMath.touchWindowReason(old, t0, landTime, issuedAt),
				"stale",
				"old Block refused stale"
			)
			-- the new start: the same box, entry at issuedAt, inside the touch window
			local new = firstEntry(TouchMath.sweepStart(gPrev, t0, issuedAt)) :: number
			expect.truthy(new ~= nil, "new sweep finds the box")
			expect.near(new, issuedAt, 1e-9, "new entry = issuedAt")
			expect.equal(
				TouchMath.touchWindowReason(new, t0, landTime, issuedAt),
				nil,
				"new Block judged on its box"
			)
		end
	)

	test(
		"wiring: BotService.detectAll starts its sweep with TouchMath.sweepStart (issuedAt from the live ball)",
		function()
			local src = code(fs.readFile("src/server/Services/BotService.luau"))
			local body = string.match(src, "local function detectAll%(.-\nend\n") or ""
			expect.truthy(body ~= "", "detectAll found")
			expect.truthy(
				string.find(body, "local traj, landTime, issuedAt = BallService:GetLiveTrajectory()", 1, true)
					~= nil,
				"issuedAt read"
			)
			expect.truthy(
				string.find(body, "local a = TouchMath.sweepStart(gPrev, traj.t0, issuedAt)", 1, true) ~= nil,
				"sweep starts at sweepStart"
			)
			expect.equal(
				string.find(src, "math.max(gPrev, traj.t0)", 1, true),
				nil,
				"no sweep from max(gPrev, t0)"
			)
		end
	)
end

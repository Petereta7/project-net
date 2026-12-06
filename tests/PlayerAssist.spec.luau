--!strict
-- T-133 player assists (players only; bots stay godly): Receive.LateGrace (a release up to 0.08 s after the ball left
-- the receive box still receives) and Dive.PlayerExtraWindow (a player's dive box stays live 0.1 s past
-- HitWindowAfter). Pure rows: the client's late fire (TouchMath.lateReceiveFire, fed the way ActionController feeds it)
-- and the server's scan back (TouchMath.lateContactTime with the real receive box + Net.HitTolerance), -3..+3 frames
-- around the box exit at 30 / 60 / 144 fps, with and without grace, a bot (no grace), the dive window, the clamps, and
-- the source wiring (TouchService / ActionController / HitboxVisualizer).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 1000
local SPEED = 40 -- studs/s, sideways through the 9.2-wide box (a receive); FAST = a spike-speed ball
local FAST = 100
local ROOT = CFrame.lookAt(Vector3.new(0, 3, 0), Vector3.new(10, 3, 0)) -- facing +X
local START_Z = -12

-- A ball crossing the receive box sideways (along the box's width) through its centre, almost straight (tiny gravity).
local function crossing(speed: number?): Trajectory.Trajectory
	local box = TouchMath.receiveBox(ROOT, 1)
	local c = box.Position
	return Trajectory.new(Vector3.new(c.X, c.Y, START_Z), Vector3.new(0, 0, speed or SPEED), T0, nil, 1e-3, 0)
end

-- The server's test at a time: the sweep at tau against the box (+ HitTolerance), no body motion.
local function serverHits(traj: Trajectory.Trajectory, tau: number): boolean
	local a, b = TouchMath.serverSweepSegment(traj, tau)
	return TouchMath.receiveSweepHit(a, b, ROOT, 1, Config.Net.HitTolerance)
end

-- TouchService.receive's decision for a request at t: the normal test at t, else the late scan. Returns the contact
-- time or nil (out_of_range).
local function serverReceive(traj: Trajectory.Trajectory, t: number, isBot: boolean): number?
	if serverHits(traj, t) then
		return t
	end
	return TouchMath.lateContactTime(
		t,
		traj.t0,
		TouchMath.receiveLateGrace(isBot),
		function(tau: number): boolean
			return serverHits(traj, tau)
		end
	)
end

type Frame = { time: number, sweep: number?, insideNow: boolean }

-- The drawn frames at `fps` (client sweep, tolerance 0, as ActionController's receiveBoxFraction).
local function frames(traj: Trajectory.Trajectory, fps: number, phase: number?): { Frame }
	local out = {}
	local dt = 1 / fps
	local start = T0 + (phase or 0) * dt -- `phase` (0..1) shifts the frame grid against the exit
	local prev = Trajectory.positionAt(traj, start)
	for i = 1, math.floor(0.8 * fps) do
		local t = start + i * dt
		local pos = Trajectory.positionAt(traj, t)
		table.insert(out, {
			time = t,
			sweep = TouchMath.receiveSweepFraction(prev, pos, ROOT, 1, 0),
			insideNow = TouchMath.receiveSweepFraction(pos, pos, ROOT, 1, 0) ~= nil,
		})
		prev = pos
	end
	return out
end

-- ActionController.trackInside's lastReceiveInside over frames 1..upTo: the frame time when the ball is inside at the
-- frame, else the interpolated entry time on that move (never later than the real exit). `exitAt` (mutation) = use the
-- frame time on every touching move.
local function lastInsideUpTo(fs_: { Frame }, upTo: number, mutateFrameTime: boolean?): number?
	local last = nil
	for i = 1, upTo do
		local f = fs_[i]
		if f.sweep then
			local fromT = if i > 1 then fs_[i - 1].time else fs_[i].time - (fs_[2].time - fs_[1].time)
			last = if f.insideNow or mutateFrameTime
				then f.time
				else TouchMath.entryTime(fromT, f.time, f.sweep)
		end
	end
	return last
end

-- The client at a release just after frame `i`'s render (InputEnded comes before the next render step): immediate
-- fire (R-130), else T-133's late fire, else nil (arm). Returns (clientTime, path) or nil.
local function clientRelease(fs_: { Frame }, i: number, grace: number, mutate: boolean?): (number?, string?)
	local f = fs_[i]
	local fromT = if i > 1 then fs_[i - 1].time else fs_[i].time - (fs_[2].time - fs_[1].time)
	local now = f.time + 0.25 / 60 -- the release lands a little after the frame
	local immediate = TouchMath.immediateFire(f.insideNow, f.sweep, fromT, f.time)
	if immediate then
		return immediate, "immediate"
	end
	local late = TouchMath.lateReceiveFire(lastInsideUpTo(fs_, i, mutate), now, grace)
	if late then
		return late, "late"
	end
	return nil, nil
end

-- The first frame whose drawn position is outside after one inside (the box exit frame).
local function exitFrame(fs_: { Frame }): number
	local seen = false
	for i, f in fs_ do
		if f.insideNow then
			seen = true
		elseif seen then
			return i
		end
	end
	error("ball never left the box")
end

-- The exact time the ball leaves the box (client box, tolerance 0): bisection on the point test.
local function exactExit(traj: Trajectory.Trajectory): number
	local v = Trajectory.velocityAt(traj, T0).Magnitude
	local lo, hi = T0 - START_Z / v, T0 + 0.8 -- the box centre, well past the exit
	local function inside(t: number): boolean
		local p = Trajectory.positionAt(traj, t)
		return TouchMath.receiveSweepFraction(p, p, ROOT, 1, 0) ~= nil
	end
	assert(inside(lo) and not inside(hi), "bracket")
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		if inside(mid) then
			lo = mid
		else
			hi = mid
		end
	end
	return lo
end

return function(test)
	test(
		"T-133 Config + TuneList: LateGrace 0.08, PlayerExtraWindow 0.1, both listed, step grid overlaps the sweep",
		function()
			expect.near(Config.Receive.LateGrace, 0.08, 1e-12, "Receive.LateGrace")
			expect.near(Config.Dive.PlayerExtraWindow, 0.1, 1e-12, "Dive.PlayerExtraWindow")
			expect.truthy(Tune.isListed("Receive.LateGrace"), "LateGrace live-tunable (T-126)")
			expect.truthy(Tune.isListed("Dive.PlayerExtraWindow"), "PlayerExtraWindow live-tunable (T-126)")
			expect.truthy(
				Config.Net.LateGraceStep < 2 * Config.Net.HitSweepTime,
				"scan step < sweep length: no gap"
			)
			expect.truthy(Config.Receive.LateGrace < Config.Net.MaxRewind, "grace inside the rewind clamp")
		end
	)

	test("T-133 grace per toucher: players get Tune's value live, bots 0", function()
		Tune.resetAll()
		expect.near(TouchMath.receiveLateGrace(false), 0.08, 1e-12, "player")
		expect.equal(TouchMath.receiveLateGrace(true), 0, "bot")
		expect.near(DiveMath.playerExtraWindow(false), 0.1, 1e-12, "player dive")
		expect.equal(DiveMath.playerExtraWindow(true), 0, "bot dive")
		Tune.set("Receive.LateGrace", 0.12)
		Tune.set("Dive.PlayerExtraWindow", 0.2)
		expect.near(TouchMath.receiveLateGrace(false), 0.12, 1e-12, "owner raised it live")
		expect.near(DiveMath.playerExtraWindow(false), 0.2, 1e-12, "owner raised dive live")
		expect.equal(TouchMath.receiveLateGrace(true), 0, "bot still 0")
		expect.equal(DiveMath.playerExtraWindow(true), 0, "bot dive still 0")
		local ok = Tune.set("Receive.LateGrace", -1)
		expect.truthy(TouchMath.receiveLateGrace(false) >= 0, `never negative (set ok={ok})`)
		Tune.resetAll()
	end)

	test(
		"T-133 lateReceiveFire: nil / future / outside grace / zero grace refused; inside grace sends the release time",
		function()
			expect.equal(TouchMath.lateReceiveFire(nil, 10, 0.08), nil, "never inside")
			expect.equal(TouchMath.lateReceiveFire(10.01, 10, 0.08), nil, "inside time after the release")
			expect.equal(TouchMath.lateReceiveFire(9.9, 10, 0.08), nil, "0.1 > grace")
			expect.equal(TouchMath.lateReceiveFire(9.95, 10, 0), nil, "no grace")
			expect.equal(TouchMath.lateReceiveFire(9.95, 10, 0.08), 10, "0.05 late")
			expect.equal(TouchMath.lateReceiveFire(9.92, 10, 0.08), 10, "exactly the grace")
		end
	)

	test(
		"T-133 lateContactTime: scans back on the grid, newest hit first, floor and zero grace respected",
		function()
			local calls = {}
			local tau = TouchMath.lateContactTime(10, 0, 0.08, function(x: number): boolean
				table.insert(calls, x)
				return x <= 9.95
			end)
			expect.truthy(
				tau ~= nil and tau <= 9.95 and tau > 9.95 - Config.Net.LateGraceStep - 1e-9,
				`newest hit {tau}`
			)
			expect.truthy(calls[1] < 10, "t itself is not re-tested")
			expect.equal(
				TouchMath.lateContactTime(10, 0, 0, function()
					return true
				end),
				nil,
				"zero grace: no scan"
			)
			local lowest = math.huge
			local none = TouchMath.lateContactTime(10, 9.97, 0.08, function(x: number): boolean
				lowest = math.min(lowest, x)
				return false
			end)
			expect.equal(none, nil, "no hit")
			expect.near(lowest, 9.97, 1e-9, "floor (trajectory t0 / now - MaxRewind) tested, never below")
			expect.equal(
				TouchMath.lateContactTime(10, 10, 0.08, function()
					return true
				end),
				nil,
				"floor at t: nothing to scan"
			)
			expect.near(
				TouchMath.lateContactTime(10, 0, 0.08, function(x: number): boolean
					return x <= 9.92 + 1e-9
				end) :: number,
				9.92,
				1e-9,
				"the window's far end itself"
			)
		end
	)

	test(
		"T-133 frame table: -3..+3 frames around the box exit at 30 / 60 / 144 fps, with and without grace",
		function()
			Tune.resetAll()
			local grace = Config.Receive.LateGrace
			for _, speed in { SPEED, FAST } do
				local traj = crossing(speed)
				local exitT = exactExit(traj)
				for _, fps in { 30, 60, 144 } do
					for _, phase in { 0, 0.37, 0.71 } do
						local fs_ = frames(traj, fps, phase)
						local e = exitFrame(fs_)
						for k = -3, 3 do
							local i = e + k
							local releaseT = fs_[i].time + 0.25 / 60
							for _, g in { grace, 0 } do
								local label = `speed {speed} {fps} fps phase {phase} k {k} grace {g}`
								local sent, path = clientRelease(fs_, i, g)
								if k < 0 then
									expect.equal(path, "immediate", `{label}: inside -> immediate`)
								end
								if g == 0 and k >= 0 then
									expect.equal(
										sent,
										nil,
										`{label}: no grace -> armed (a whiff), nothing sent`
									)
								end
								if sent then
									-- every request the client sends is one the server accepts (no predicted pass snapped back)
									local contact = serverReceive(traj, sent, false)
									expect.truthy(
										contact ~= nil,
										`{label}: server accepts the client's {path} fire`
									)
									if path == "late" then
										expect.truthy(
											sent - (contact :: number) <= g + 1e-9,
											`{label}: contact within the grace`
										)
										expect.truthy(
											serverHits(traj, contact :: number),
											`{label}: the ball touches the box at the contact`
										)
									end
								end
								if g > 0 and k >= 0 then
									-- with grace: a release less than grace - one frame after the exit always receives (the client
									-- only gives up the part of a frame it can't see); one later than the grace never does
									local late = releaseT - exitT
									if late <= g - 1 / fps then
										expect.equal(
											path,
											"late",
											`{label}: {string.format("%.3f", late)} s late -> receives`
										)
									elseif late > g then
										expect.equal(
											sent,
											nil,
											`{label}: {string.format("%.3f", late)} s late -> whiff`
										)
									end
								end
							end
						end
					end
				end
			end
		end
	)

	test("T-133 a bot gets no grace: the server refuses a release the player's would accept", function()
		Tune.resetAll()
		local traj = crossing()
		local exitT = exactExit(traj)
		-- 0.07 s after the exit: past the server's own sweep pad (HitSweepTime + HitTolerance / speed ~ 0.042 s)
		local t = exitT + 0.07
		expect.truthy(not serverHits(traj, t), "no normal hit at t")
		expect.truthy(serverReceive(traj, t, false) ~= nil, "player: late receive")
		expect.equal(serverReceive(traj, t, true), nil, "bot: out_of_range")
		-- and past the grace even a player misses
		expect.equal(
			serverReceive(traj, exitT + 0.08 + 0.05, false),
			nil,
			"player past grace + pad: out_of_range"
		)
		-- mutation: a server that gives bots the player's grace is caught by this row
		local mutated = TouchMath.lateContactTime(t, traj.t0, TouchMath.receiveLateGrace(false), function(x)
			return serverHits(traj, x)
		end)
		expect.truthy(
			mutated ~= nil,
			"mutation (bot given grace) would receive: the bot row above catches it"
		)
	end)

	test(
		"T-133 mutation: the client's last-inside at the frame time (not the entry) over-fires (a spike-speed ball at 30 / 20 fps)",
		function()
			-- With the frame time of a move that left the box, a 30 fps client thinks the ball was inside up to a frame
			-- later than it was; somewhere in the table it sends a late receive the server refuses. The real rule never does.
			Tune.resetAll()
			local traj = crossing(FAST)
			local caught = false
			for _, fps in { 30, 20 } do
				for phase = 0, 0.9, 0.1 do
					local fs_ = frames(traj, fps, phase)
					local e = exitFrame(fs_)
					for k = 0, 4 do
						for _, g in { 0.04, 0.06, 0.07, 0.08 } do
							Tune.set("Receive.LateGrace", g)
							local sent, path = clientRelease(fs_, e + k, g, true)
							if path == "late" and serverReceive(traj, sent :: number, false) == nil then
								caught = true
							end
							local sentReal, pathReal = clientRelease(fs_, e + k, g)
							if pathReal == "late" then
								expect.truthy(
									serverReceive(traj, sentReal :: number, false) ~= nil,
									"real rule: accepted"
								)
							end
						end
					end
				end
			end
			Tune.resetAll()
			expect.truthy(caught, "mutation caught: an over-firing client gets refused late receives")
		end
	)

	test(
		"T-133 dive window: a player's box stays live PlayerExtraWindow longer, a bot's doesn't, edges exact",
		function()
			Tune.resetAll()
			local d, after, extra =
				Config.Dive.Duration, Config.Dive.HitWindowAfter, Config.Dive.PlayerExtraWindow
			local endBot = T0 + d + after
			local endPlayer = endBot + extra
			for _, fps in { 30, 60, 144 } do
				for k = -3, 3 do
					local tb = endBot + k / fps
					expect.equal(
						DiveMath.inHitWindow(tb, T0, DiveMath.playerExtraWindow(true)),
						tb <= endBot + 1e-12,
						`bot {fps} fps k {k}`
					)
					local tp = endPlayer + k / fps
					expect.equal(
						DiveMath.inHitWindow(tp, T0, DiveMath.playerExtraWindow(false)),
						tp <= endPlayer + 1e-12,
						`player {fps} fps k {k}`
					)
				end
			end
			expect.truthy(
				DiveMath.inHitWindow(endBot + 0.05, T0, DiveMath.playerExtraWindow(false)),
				"player inside extra"
			)
			expect.truthy(
				not DiveMath.inHitWindow(endBot + 0.05, T0, DiveMath.playerExtraWindow(true)),
				"bot not"
			)
			expect.truthy(
				not DiveMath.inHitWindow(endBot + 0.05, T0),
				"default (sim / diving set / Stillpoint) unchanged"
			)
			expect.truthy(not DiveMath.inHitWindow(T0 - 0.01, T0, 0.1), "before the dive: still refused")
			expect.truthy(
				DiveMath.inHitWindow(endBot, T0, -5),
				"a negative extra never shrinks the plain window ..."
			)
			expect.truthy(not DiveMath.inHitWindow(endBot + 0.001, T0, -5), "... nor widens it")
			expect.truthy(
				endPlayer - T0 < Config.Dive.Duration + Config.Dive.Recovery,
				"extra window ends inside the recovery"
			)
		end
	)

	test(
		"T-133 source wiring: server applies the assists by the toucher being a player; clients pass the player value",
		function()
			local function strip(src: string): string
				return (string.gsub(src, "%-%-[^\n]*", ""))
			end
			local touch = strip(fs.readFile("src/server/Services/TouchService.luau"))
			expect.truthy(
				string.find(touch, "TouchMath.receiveLateGrace(Actors.isBot(player))", 1, true) ~= nil,
				"receive grace keyed on Actors.isBot"
			)
			expect.truthy(
				string.find(touch, "DiveMath.playerExtraWindow(Actors.isBot(player))", 1, true) ~= nil,
				"dive window keyed on Actors.isBot"
			)
			expect.truthy(
				string.find(touch, "TouchMath.lateReceiveFloor(traj, t, historyOldest(player))", 1, true)
					~= nil,
				"scan floor = path t0, t - MaxRewind and the history (R-202)"
			)
			expect.truthy(
				string.find(touch, "TouchMath.buildReceive(traj, contactT,", 1, true) ~= nil,
				"late receive builds from the found contact"
			)
			local _, nIsBotLiteral = string.gsub(touch, "receiveLateGrace%(true%)", "")
			expect.equal(nIsBotLiteral, 0, "no hard-coded grace choice on the server")
			local action = strip(fs.readFile("src/client/Controllers/ActionController.luau"))
			expect.truthy(
				string.find(
					action,
					"TouchMath.lateReceiveFire(last.t, releaseT, TouchMath.receiveLateGrace(false))",
					1,
					true
				) ~= nil,
				"client late fire"
			)
			local _, nDive =
				string.gsub(action, "DiveMath%.inHitWindow%([^\n]-DiveMath%.playerExtraWindow%(false%)%)", "")
			expect.equal(nDive, 3, "stepDive x2 + IsDiveBoxActive use the player window")
			local vis = strip(fs.readFile("src/client/Controllers/HitboxVisualizer.luau"))
			expect.truthy(
				string.find(vis, "DiveMath.playerExtraWindow(false)", 1, true) ~= nil,
				"visualizer matches"
			)
			-- bots and the sim never get the assists
			for _, path in
				{ "src/server/Services/BotService.luau", "src/shared/BotBrain.luau", "tests/MatchSim.luau" }
			do
				local src = fs.readFile(path)
				expect.equal(
					string.find(src, "playerExtraWindow", 1, true),
					nil,
					`{path}: no player dive window`
				)
				expect.equal(string.find(src, "receiveLateGrace", 1, true), nil, `{path}: no late grace`)
			end
		end
	)
end

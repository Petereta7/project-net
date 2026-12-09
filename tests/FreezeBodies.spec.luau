--!strict
-- R-038 slice 3 (A-110 §1 last bullet + R-038 fix 3): the server holds the human hitter at the root resolved at the press
-- (TechniqueMath.hitterAnchor, velocity from the history around t), and every other client blends the held bodies
-- into the server's anchor over Stillpoint.BodyBlendTime (FreezeBodies) instead of snapping.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local FreezeBodies = require("../src/shared/FreezeBodies")
local HistoryStamp = require("../src/shared/HistoryStamp")
local TechniqueMath = require("../src/shared/TechniqueMath")
local expect = require("./expect")

local BLEND = Config.Techniques.Stillpoint.BodyBlendTime
local WAIT = Config.Net.MaxRewind -- R-151: how long an anchor without a freeze is held before it pops
local NAN = 0 / 0
local INF = math.huge

local function functionBody(path: string, header: string): string
	local src = fs.readFile(path)
	local a = string.find(src, header, 1, true)
	assert(a, header .. " not found")
	local b = string.find(src, "\nend\n", a, true)
	assert(b, header .. " end not found")
	return string.sub(src, a, b)
end

local function has(body: string, needle: string): boolean
	return string.find(body, needle, 1, true) ~= nil
end

-- A jumping hitter's root (run along +X at 16 studs/s, jump 50 up, g 196.2) at game time τ after take-off at 0.
local G = 196.2
local function hitterAt(tau: number): Vector3
	return Vector3.new(-20 + 16 * tau, 5 + 50 * tau - 0.5 * G * tau * tau, 3)
end

-- Drive one body through FreezeBodies at `fps`: free frames along `path`, then the server's anchor `target` lands on
-- frame `anchorFrame` (read = target from then on, or what we wrote). Returns the drawn positions per frame.
local function run(
	fps: number,
	path: (number) -> CFrame,
	target: CFrame,
	anchorFrame: number,
	frames: number,
	moveTo: CFrame?,
	moveFrame: number?
): { Vector3 }
	local s = FreezeBodies.new()
	local key = {}
	local dt = 1 / fps
	local local_: CFrame? = nil -- the client's local write (persists until the server changes the value)
	local replicated = target
	local drawn = {}
	for i = 1, frames do
		local at = 100 + i * dt
		local anchored = i >= anchorFrame
		local read: CFrame
		if not anchored then
			read = path(at)
		else
			if moveTo and moveFrame and i == moveFrame then
				replicated = moveTo
				local_ = nil -- the server's change overwrites our local write
			end
			read = local_ or replicated
		end
		local w = FreezeBodies.step(s, key, read, anchored, at, BLEND, anchored, WAIT)
		if w then
			local_ = w
		end
		table.insert(drawn, (w or read).Position)
	end
	return drawn
end

-- R-151: one body at `fps` whose anchor lands on frame `anchorFrame` with no freeze, or with the freeze signal from
-- frame `signalFrame` (nil = never). `moves` = { [frame] = CFrame }: the server re-places the anchored body then (its
-- change overwrites our local write). Returns the drawn positions and the writes (false = nothing written) per frame.
local function runSignal(
	fps: number,
	path: (number) -> CFrame,
	target: CFrame,
	anchorFrame: number,
	signalFrame: number?,
	frames: number,
	moves: { [number]: CFrame }?
): ({ Vector3 }, { CFrame | false })
	local s = FreezeBodies.new()
	local key = {}
	local dt = 1 / fps
	local local_: CFrame? = nil
	local replicated = target
	local drawn, writes = {}, {}
	for i = 1, frames do
		local at = 100 + i * dt
		local anchored = i >= anchorFrame
		local read: CFrame
		if not anchored then
			read = path(at)
		else
			if moves and moves[i] then
				replicated = moves[i]
				local_ = nil
			end
			read = local_ or replicated
		end
		local seen = signalFrame ~= nil and i >= signalFrame
		local w = FreezeBodies.step(s, key, read, anchored, at, BLEND, seen, WAIT)
		if w then
			local_ = w
		end
		table.insert(drawn, (w or read).Position)
		table.insert(writes, w or false)
	end
	return drawn, writes
end

return function(test)
	test("hitterAnchor: the resolved root and the given velocity; nil for non-finite or no root", function()
		local cf = CFrame.new(1, 2, 3) * CFrame.Angles(0, 0.4, 0)
		local a, v = TechniqueMath.hitterAnchor(cf, Vector3.new(15, -30, 0))
		expect.truthy(a == cf, "anchor = the resolved root")
		expect.vecNear(v :: Vector3, Vector3.new(15, -30, 0), 1e-9, "velocity")
		local _, vn = TechniqueMath.hitterAnchor(cf, nil)
		expect.equal(vn, nil, "no velocity = keep the receipt reading")
		local _, vi = TechniqueMath.hitterAnchor(cf, Vector3.new(INF, 0, 0))
		expect.equal(vi, nil, "inf velocity = none")
		local _, vnan = TechniqueMath.hitterAnchor(cf, Vector3.new(0, NAN, 0))
		expect.equal(vnan, nil, "NaN velocity = none")
		local an, vv = TechniqueMath.hitterAnchor(CFrame.new(NAN, 0, 0), Vector3.one)
		expect.equal(an, nil, "NaN root = no anchor")
		expect.equal(vv, nil, "no anchor = no velocity")
		local none = TechniqueMath.hitterAnchor(nil, Vector3.one)
		expect.equal(none, nil, "no root")
	end)

	-- R-150: the hitter's reports at 60 Hz along the parabola, stamped on the client clock (take-off at 0).
	local W = Config.Techniques.Stillpoint.AnchorVelocityWindow
	local limits = HistoryStamp.limits(G)
	local function history(upTo: number): HistoryStamp.State
		local st = HistoryStamp.new()
		for k = 0, math.floor(upTo * 60 + 1e-6) do
			local tau = k / 60
			table.insert(st.reports, { time = tau, cframe = CFrame.new(hitterAt(tau)) })
		end
		return st
	end

	test(
		"R-150 velocityAt: backward from t over the reports that have arrived (online: none past t)",
		function()
			for _, d in { 0.05, 0.1, 0.25 } do
				local t = 12 / 60 -- the press, rising (a report frame: the press frame's own report)
				-- online: the request is handled d after the press; the reports past t haven't arrived
				local v = HistoryStamp.velocityAt(history(t), t, limits, W)
				expect.truthy(v ~= nil, `a velocity, d {d}`)
				local vt = Vector3.new(16, 50 - G * t, 0)
				local got = v :: Vector3
				expect.near(got.X, vt.X, 1e-3, `horizontal = v(t), d {d}`)
				expect.near(got.Z, vt.Z, 1e-3, `side = v(t), d {d}`)
				expect.truthy(
					math.abs(got.Y - vt.Y) <= G * W / 2 + 1e-3,
					`vertical within g x window / 2 of v(t), d {d}: {got.Y} vs {vt.Y}`
				)
				-- later reports present (they arrived before the request): the same result, they're not read
				local later = HistoryStamp.velocityAt(history(t + d), t, limits, W)
				expect.vecNear(later :: Vector3, got, 1e-9, `reports past t not used, d {d}`)
				-- the old reading (a window centred on t, `after` = the newest report <= t, span = the full window):
				-- about half the speed, so a mutation back to it goes red here
				local before = hitterAt(t - W / 2)
				local old = (hitterAt(t) - before) / W
				expect.truthy(math.abs(old.X - vt.X) > 1, `the old centred pair reads {old.X} (not {vt.X})`)
			end
		end
	)

	test("R-150 velocityAt: nil without a fresh pair; one report; bad window spacing", function()
		expect.equal(HistoryStamp.velocityAt(HistoryStamp.new(), 1, limits, W), nil, "no reports")
		local one = HistoryStamp.new()
		table.insert(one.reports, { time = 0, cframe = CFrame.new(0, 5, 0) })
		expect.equal(HistoryStamp.velocityAt(one, 0.01, limits, W), nil, "one report")
		-- a gap > fresh between the pair
		local gap = HistoryStamp.new()
		table.insert(gap.reports, { time = 0, cframe = CFrame.new(0, 5, 0) })
		table.insert(gap.reports, { time = limits.fresh + 0.05, cframe = CFrame.new(3, 5, 0) })
		expect.equal(HistoryStamp.velocityAt(gap, limits.fresh + 0.05, limits, W), nil, "a gap > fresh")
		-- the newest report <= t older than fresh
		local st = history(0.2)
		expect.equal(HistoryStamp.velocityAt(st, 0.2 + limits.fresh + 0.01, limits, W), nil, "stale")
		-- t before every report
		expect.equal(HistoryStamp.velocityAt(st, -0.1, limits, W), nil, "before the oldest")
	end)

	test("R-150 source: CheckSpikeContact takes the velocity backward from t, no t + half sample", function()
		-- R-241: the checks run in spikeContactAt, inside CheckSpikeContact's view at t
		local check = functionBody("src/server/Services/TouchService.luau", "local function spikeContactAt(")
		expect.truthy(
			has(check, "TechniqueMath.hitterAnchor(contact.root, RootReportService:VelocityAt(player, t))"),
			"the velocity is RootReportService:VelocityAt"
		)
		expect.truthy(not has(check, "t + half"), "no sample past t")
		local rr = functionBody(
			"src/server/Services/RootReportService.luau",
			"function RootReportService:VelocityAt"
		)
		expect.truthy(has(rr, "HistoryStamp.velocityAt("), "VelocityAt = HistoryStamp.velocityAt")
		expect.truthy(has(rr, "AnchorVelocityWindow"), "over the anchor window")
	end)

	for _, fps in { 30, 60, 144 } do
		test(`FreezeBodies: no snap, smooth, ends exactly on the server anchor ({fps} fps)`, function()
			local dt = 1 / fps
			local function path(at: number): CFrame
				return CFrame.new(hitterAt(at - 100))
			end
			local anchorFrame = 10
			local lastFree = hitterAt(100 + (anchorFrame - 1) * dt - 100)
			local target = CFrame.new(hitterAt(100 + anchorFrame * dt - 100 - 0.1 - 0.1)) -- d 0.1 + interp 0.1 behind
			local frames = anchorFrame + math.ceil(BLEND * fps) + 5
			local drawn = run(fps, path, target, anchorFrame, frames)
			-- first anchored frame draws where the body was last drawn (no snap)
			expect.vecNear(drawn[anchorFrame], lastFree, 1e-9, "first held frame = last free frame")
			local gap = (lastFree - target.Position).Magnitude
			expect.truthy(gap > 1, `a real gap to blend ({gap})`)
			-- every step is at most the smoothstep's peak rate (1.5 x gap / blend) x dt (+ eps)
			for i = anchorFrame + 1, frames do
				local step = (drawn[i] - drawn[i - 1]).Magnitude
				expect.truthy(step <= 1.5 * gap / BLEND * dt + 1e-6, `smooth at frame {i}: {step}`)
			end
			-- done within BlendTime (+ one frame), then exactly on the anchor and nothing more written
			local doneBy = anchorFrame + math.ceil(BLEND * fps) + 1
			for i = doneBy, frames do
				expect.vecNear(drawn[i], target.Position, 1e-9, `on the anchor at frame {i}`)
			end
		end)

		test(
			`FreezeBodies: the server moves the anchor mid-blend -> retarget, no snap ({fps} fps)`,
			function()
				local dt = 1 / fps
				local function path(at: number): CFrame
					return CFrame.new(hitterAt(at - 100))
				end
				local target = CFrame.new(0, 5, 0)
				local moveTo = CFrame.new(-3, 5, 1)
				local anchorFrame = 5
				local moveFrame = anchorFrame + math.max(2, math.floor(BLEND * fps / 2))
				local frames = moveFrame + math.ceil(BLEND * fps) + 5
				local drawn = run(fps, path, target, anchorFrame, frames, moveTo, moveFrame)
				local before = drawn[moveFrame - 1]
				expect.vecNear(
					drawn[moveFrame],
					before,
					1e-9,
					"the retarget frame starts where the body was drawn"
				)
				expect.vecNear(drawn[frames], moveTo.Position, 1e-9, "ends on the moved anchor")
				local gap = (before - moveTo.Position).Magnitude
				for i = moveFrame + 1, frames do
					local step = (drawn[i] - drawn[i - 1]).Magnitude
					expect.truthy(step <= 1.5 * gap / BLEND * dt + 1e-6, `smooth after the move at frame {i}`)
				end
			end
		)
	end

	for _, fps in { 30, 60, 144 } do
		test(
			`R-151 park: anchored with no freeze -> held, then exactly the park spot; never in between ({fps} fps)`,
			function()
				local dt = 1 / fps
				local function path(at: number): CFrame
					return CFrame.new(hitterAt(at - 100))
				end
				local anchorFrame = 6
				local lastFree = hitterAt(100 + (anchorFrame - 1) * dt - 100)
				local park = CFrame.new(40, 3, -30) -- by the antenna, ~35+ studs off
				local popFrame = anchorFrame + math.floor(WAIT * fps + 1e-6) + 1 -- the first frame past the wait
				local frames = popFrame + 10
				local drawn, writes = runSignal(fps, path, park, anchorFrame, nil, frames)
				for i = anchorFrame, popFrame - 1 do
					expect.vecNear(drawn[i], lastFree, 1e-9, `held where drawn at frame {i}`)
				end
				for i = popFrame, frames do
					expect.vecNear(drawn[i], park.Position, 1e-9, `on the park spot at frame {i}`)
				end
				expect.truthy(writes[popFrame] ~= false, "the pop writes the replicated spot once")
				for i = popFrame + 1, frames do
					expect.truthy(writes[i] == false, `nothing written after the pop (frame {i})`)
				end
				-- a later re-place (Tune.Changed) and a freeze over the parked body: nothing written
				local replace = CFrame.new(40, 3, -27)
				local moves = { [popFrame + 3] = replace }
				local d2, w2 = runSignal(fps, path, park, anchorFrame, popFrame + 6, frames, moves)
				for i = popFrame + 1, frames do
					expect.truthy(
						w2[i] == false,
						`re-place / freeze over a parked body: no write (frame {i})`
					)
				end
				expect.vecNear(d2[popFrame + 3], replace.Position, 1e-9, "the re-place shows at once")
				-- a re-place inside the wait: the pop goes to the newest spot
				local d3 =
					runSignal(fps, path, park, anchorFrame, nil, frames, { [anchorFrame + 1] = replace })
				expect.vecNear(d3[anchorFrame + 1], lastFree, 1e-9, "still held inside the wait")
				expect.vecNear(d3[popFrame], replace.Position, 1e-9, "pops to the re-placed spot")
			end
		)

		for _, late in { 1, 2, 3 } do
			test(
				`R-151 the anchor {late} frame(s) before the freeze signal: no snap, blended ({fps} fps)`,
				function()
					local dt = 1 / fps
					local function path(at: number): CFrame
						return CFrame.new(hitterAt(at - 100))
					end
					local anchorFrame = 10
					local signalFrame = anchorFrame + late
					local lastFree = hitterAt(100 + (anchorFrame - 1) * dt - 100)
					local target = CFrame.new(hitterAt(100 + anchorFrame * dt - 100 - 0.2))
					local frames = signalFrame + math.ceil(BLEND * fps) + 5
					local drawn = runSignal(fps, path, target, anchorFrame, signalFrame, frames)
					for i = anchorFrame, signalFrame do
						expect.vecNear(drawn[i], lastFree, 1e-9, `no snap at frame {i}`)
					end
					local gap = (lastFree - target.Position).Magnitude
					expect.truthy(gap > 1, `a real gap ({gap})`)
					for i = signalFrame + 1, frames do
						local step = (drawn[i] - drawn[i - 1]).Magnitude
						expect.truthy(step <= 1.5 * gap / BLEND * dt + 1e-6, `smooth at frame {i}: {step}`)
					end
					local doneBy = signalFrame + math.ceil(BLEND * fps) + 1
					expect.truthy(
						doneBy <= anchorFrame + (BLEND + WAIT) * fps + 1,
						"within BlendTime + the wait + 1 frame"
					)
					for i = doneBy, frames do
						expect.vecNear(drawn[i], target.Position, 1e-9, `on the anchor at frame {i}`)
					end
				end
			)
		end
	end

	test(
		"FreezeBodies: no blend within Epsilon; unanchor clears; a late server move from a plain hold blends",
		function()
			local s = FreezeBodies.new()
			local key = {}
			local here = CFrame.new(1, 2, 3)
			expect.equal(
				FreezeBodies.step(s, key, here, false, 0, BLEND, true, WAIT),
				nil,
				"free: nothing written"
			)
			expect.equal(
				FreezeBodies.step(s, key, here + Vector3.new(0, 0, 1e-4), true, 0.01, BLEND, true, WAIT),
				nil,
				"same place"
			)
			-- the server moves it later (e.g. a second packet): blend from the held place
			local moved = CFrame.new(1, 2, 6)
			local w = FreezeBodies.step(s, key, moved, true, 0.02, BLEND, true, WAIT)
			expect.truthy(w ~= nil, "a write")
			expect.vecNear(
				(w :: CFrame).Position,
				here.Position + Vector3.new(0, 0, 1e-4),
				1e-9,
				"from the held place"
			)
			-- unfreeze: free again, nothing written, blend gone
			expect.equal(FreezeBodies.step(s, key, moved, false, 0.03, BLEND, true, WAIT), nil, "free again")
			expect.equal(s.blends[key], nil, "blend cleared")
			-- no free frame ever seen (joined anchored): drawn as replicated
			local s2 = FreezeBodies.new()
			expect.equal(
				FreezeBodies.step(s2, key, moved, true, 0, BLEND, true, WAIT),
				nil,
				"no last drawn = no blend"
			)
			FreezeBodies.forget(s, key)
			expect.equal(s.last[key], nil, "forgotten")
		end
	)

	test("FreezeBodies: a turned body blends its rotation too", function()
		local s = FreezeBodies.new()
		local key = {}
		local a = CFrame.new(0, 5, 0)
		local b = CFrame.new(0, 5, 0) * CFrame.Angles(0, math.rad(40), 0)
		FreezeBodies.step(s, key, a, false, 0, BLEND, true, WAIT)
		local w = FreezeBodies.step(s, key, b, true, 0.01, BLEND, true, WAIT)
		expect.truthy(w ~= nil, "rotation alone starts a blend")
		expect.vecNear((w :: CFrame).LookVector, a.LookVector, 1e-9, "starts at the old facing")
	end)

	test(
		"R-038 slice 3 source: the anchor reaches the hold; other clients blend through FreezeBodies",
		function()
			local check = functionBody(
				"src/server/Services/TouchService.luau",
				"function TouchService:CheckSpikeContact"
			)
			-- R-241: built in spikeContactAt (judged in the view at t), returned by CheckSpikeContact
			local at = functionBody("src/server/Services/TouchService.luau", "local function spikeContactAt(")
			expect.truthy(has(at, "TechniqueMath.hitterAnchor("), "CheckSpikeContact builds the anchor")
			expect.truthy(has(check, "return true, nil, t, anchor, velocity"), "and returns it")
			local svc = "src/server/Services/TechniqueService.luau"
			local req = functionBody(svc, "local function onRequest(")
			expect.truthy(
				has(req, "startFreeze(player, pressT or GameClock.now(), anchor, anchorVel)"),
				"onRequest passes it"
			)
			local start = functionBody(svc, "local function startFreeze(")
			expect.truthy(
				has(start, "anchorHitter(state.held, player, anchor, anchorVel)"),
				"startFreeze holds the hitter there"
			)
			expect.truthy(has(start, "hitterRoot = hitterAnchor"), "Net.Freeze carries it")
			local anchorFn = functionBody(svc, "local function anchorHitter(")
			expect.truthy(has(anchorFn, "h.root.CFrame = anchor"), "the root moves to the anchor")
			local ctl = fs.readFile("src/client/Controllers/FreezeController.luau")
			local flat = string.gsub(ctl, "%s+", "")
			expect.truthy(
				has(
					flat,
					"FreezeBodies.step(bodies,root,root.CFrame,root.Anchored,at,blendTime,freezeSeen,pendingMax)"
				),
				"blend wired (R-151: with the freeze signal and the wait)"
			)
			expect.truthy(
				has(flat, "localfreezeSeen=GameClock.isFrozen()orfreezeSignal"),
				"freezeSeen = clock or signal"
			)
			expect.truthy(has(flat, "freezeSignal=payload.active==true"), "the signal follows Net.Freeze")
			expect.truthy(has(ctl, "p ~= player"), "own root excluded (the prediction holds it)")
		end
	)

	-- T-268 B2 (audit B2): a non-hitter human is held at his newest RootReport carried to the freeze, not at the
	-- server's copy (a trip behind), because the anchored root is server-owned and his own client snaps to it.
	test(
		"T-268 B2 defenderHold: the reported root carried, facing from the report, floor clamp; else the server",
		function()
			local server = CFrame.new(1, 3, 2) * CFrame.Angles(0, 1.1, 0)
			local facing = CFrame.new(9, 9, 9) * CFrame.Angles(0, -0.5, 0)
			local h, v =
				TechniqueMath.defenderHold(server, Vector3.new(5, 3.2, -4), Vector3.new(16, 0, 2), facing, 3)
			expect.vecNear(h.Position, Vector3.new(5, 3.2, -4), 1e-9, "held at the reported root")
			expect.vecNear(h.LookVector, facing.LookVector, 1e-9, "facing from the newest report")
			expect.vecNear(
				v :: Vector3,
				Vector3.new(16, 0, 2),
				1e-9,
				"the reported velocity comes back at the unfreeze"
			)
			local hn, vn = TechniqueMath.defenderHold(server, Vector3.new(5, 3.2, -4), nil, nil, 3)
			expect.vecNear(hn.LookVector, server.LookVector, 1e-9, "no report facing = the server's")
			expect.equal(vn, nil, "no velocity = keep the reading at the anchoring")
			local _, vi =
				TechniqueMath.defenderHold(server, Vector3.new(5, 3.2, -4), Vector3.new(INF, 0, 0), facing, 3)
			expect.equal(vi, nil, "inf velocity = none")
			local nanTurn = CFrame.new(0, 0, 0, NAN, 0, 0, 0, 1, 0, 0, 0, 1) -- NaN right axis
			local hf = TechniqueMath.defenderHold(server, Vector3.new(5, 3.2, -4), nil, nanTurn, 3)
			expect.vecNear(hf.LookVector, server.LookVector, 1e-9, "NaN report facing = the server's")
			local low = TechniqueMath.defenderHold(server, Vector3.new(5, 1.5, -4), nil, facing, 3)
			expect.near(low.Position.Y, 3, 1e-9, "a carried root below the standing root is lifted to it")
			for _, bad in { nil :: Vector3?, Vector3.new(NAN, 0, 0), Vector3.new(0, INF, 0) } do
				local hb, vb = TechniqueMath.defenderHold(server, bad, Vector3.one, facing, 3)
				expect.truthy(hb == server, "no / non-finite report = the server copy")
				expect.equal(vb, nil, "and no velocity")
			end
			local hy = TechniqueMath.defenderHold(server, Vector3.new(5, 3.2, -4), nil, facing, NAN)
			expect.truthy(hy == server, "non-finite floor = the server copy")
		end
	)

	test(
		"T-268 B2 sprint at one-way d: the snap back halves (server copy 2vd -> vd); mutant: the server copy",
		function()
			local speed = 16
			local standY = 3
			local function at(tau: number): Vector3
				return Vector3.new(-20 + speed * tau, standY, 3)
			end
			for _, d in { 0.05, 0.1, 0.15 } do
				local now = 1.0 -- the server's game time at the freeze
				local st = HistoryStamp.new()
				-- reports at 60 Hz stamped on the client clock; those sent before now - d have arrived
				for k = 0, math.floor((now - d) * 60 + 1e-9) do
					table.insert(st.reports, { time = k / 60, cframe = CFrame.new(at(k / 60)) })
				end
				local newest = st.reports[#st.reports].time
				local serverCopy = CFrame.new(at(newest)) -- replicated physics: the same trip behind
				local pos, vel = HistoryStamp.latest(st, now, limits)
				local hold = TechniqueMath.defenderHold(serverCopy, pos, vel, CFrame.new(at(newest)), standY)
				local client = at(now + d) -- where his client anchors when Net.Freeze arrives
				local bar = speed * d + 0.05
				local snap = (hold.Position - client).Magnitude
				print(
					string.format(
						"[B2] d %.2f: snap %.3f (server copy %.3f), bar %.3f",
						d,
						snap,
						(serverCopy.Position - client).Magnitude,
						bar
					)
				)
				expect.truthy(snap <= bar, `held within v*d of his client, d {d}: {snap}`)
				expect.vecNear(hold.Position, at(now), 1e-6, `held where he is at the freeze, d {d}`)
				-- in-row mutant: hold at the server copy (the old freeze) misses the bar
				expect.truthy(
					(serverCopy.Position - client).Magnitude > bar,
					`mutant (server copy) fails, d {d}`
				)
			end
		end
	)

	test(
		"T-268 B2 source: holdRoots holds each un-anchored player at his carried report; liveNow before the freeze",
		function()
			local svc = "src/server/Services/TechniqueService.luau"
			local hold = functionBody(svc, "local function holdRoots(liveNow: number)")
			local one = functionBody(svc, "local function holdOne(h: HeldRoot, liveNow: number)") -- R-251
			expect.truthy(
				has(one, "RootReportService:Latest(p, liveNow)"),
				"the newest report carried to liveNow"
			)
			expect.truthy(has(one, "TechniqueMath.defenderHold("), "the pure hold")
			expect.truthy(has(one, "RootReportService:RootAt(p, liveNow)"), "facing from the report")
			expect.truthy(has(hold, "holdOne(h, liveNow)"), "holdRoots holds through holdOne")
			expect.truthy(has(hold, "root.CFrame = hold"), "the root moves there")
			expect.truthy(has(hold, "if not h.wasAnchored"), "a root someone else anchored stays put")
			expect.truthy(
				has(one, "if h.wasAnchored or not character"),
				"holdOne: an anchored root stays put"
			)
			local start = functionBody(svc, "local function startFreeze(")
			local a = string.find(start, "local liveNow = GameClock.now()", 1, true)
			local b = string.find(start, "GameClock.freeze(holdUntil, shift)", 1, true) -- T-268 K3: the hold end
			local c = string.find(start, "held = holdRoots(liveNow)", 1, true)
			local e = string.find(start, "anchorHitter(state.held, player, anchor, anchorVel)", 1, true)
			expect.truthy(a and b and a < b, "liveNow read before the freeze moves game time")
			expect.truthy(b and c and b < c, "roots held after the freeze starts")
			expect.truthy(c and e and c < e, "the hitter's press anchor wins over his report")
		end
	)

	-- R-244: a diver's client lowers HipHeight (DiveMath.diveRootY), so his report sits 0.8 studs under the standing root;
	-- the floor clamp is the root height he really has (TechniqueMath.holdFloorY), not the standing root.
	test(
		"R-244 holdFloorY: a diver is held at his reported (lowered) root; a non-diver still lifted",
		function()
			local server = CFrame.new(1, 3, 2)
			local standY, hip = 3, 2
			local diveY = DiveMath.diveRootY(standY, hip)
			expect.near(diveY, 2.2, 1e-9, "the lowered dive root (HipHeight x 0.6)")
			expect.near(TechniqueMath.holdFloorY(standY, hip, true), diveY, 1e-12, "diving: the dive root")
			expect.equal(
				TechniqueMath.holdFloorY(standY, hip, false),
				standY,
				"not diving: the standing root"
			)
			for _, y in { 2.2, 2.6 } do -- the lowered root, and mid-fall of the lowering
				local h = TechniqueMath.defenderHold(
					server,
					Vector3.new(5, y, -4),
					nil,
					nil,
					TechniqueMath.holdFloorY(standY, hip, true)
				)
				expect.near(h.Position.Y, y, 1e-6, `diver report at y {y}: held there`)
				-- mutant: the standing clamp for divers lifts him
				local m = TechniqueMath.defenderHold(server, Vector3.new(5, y, -4), nil, nil, standY)
				expect.truthy(
					math.abs(m.Position.Y - y) > 0.3,
					`mutant (standing clamp) lifts the diver at y {y}`
				)
			end
			local nd = TechniqueMath.defenderHold(
				server,
				Vector3.new(5, 2.4, -4),
				nil,
				nil,
				TechniqueMath.holdFloorY(standY, hip, false)
			)
			expect.near(nd.Position.Y, 3, 1e-6, "a non-diver's carried root at 2.4 is lifted to 3.0")
		end
	)

	test("R-244 source: holdRoots clamps on playerDive at liveNow", function()
		local svc = "src/server/Services/TechniqueService.luau"
		local hold = functionBody(svc, "local function holdOne(h: HeldRoot, liveNow: number)") -- R-251: moved here
		expect.truthy(has(hold, "local standY, hip = standingY(character, root)"), "standing root + hip")
		expect.truthy(has(hold, "playerDive(p, liveNow, standY, hip)"), "the dive at liveNow")
		expect.truthy(has(hold, "TechniqueMath.holdFloorY(standY, hip, diving)"), "the pure clamp")
		local src = fs.readFile(svc)
		local d = string.find(src, "local function playerDive(", 1, true)
		local h = string.find(src, "local function holdOne(", 1, true)
		local r = string.find(src, "local function holdRoots(", 1, true)
		expect.truthy(d and h and d < h, "playerDive is declared before holdOne")
		expect.truthy(h and r and h < r, "holdOne is declared before holdRoots")
	end)

	-- R-251 N10b: a freeze ~0.1 s after a dive ended (HipHeight back, root still rising at 2.474) clamps him to the
	-- standing root; the release must start flat there, not restore the rise (A: 3.31 / 3.50 / 3.63 hop).
	test(
		"R-251 N10b defenderHold: a lifted hold returns no upward velocity; above the floor / diving kept",
		function()
			local server = CFrame.new(1, 3, 2)
			local standY, hip = 3, 2
			local h, v, lifted = TechniqueMath.defenderHold(
				server,
				Vector3.new(5, 2.474, -4),
				Vector3.new(3, 8, -1),
				nil,
				TechniqueMath.holdFloorY(standY, hip, false)
			)
			expect.near(h.Position.Y, 3.0, 1e-6, "rising at 2.474, not diving: held at the standing root")
			expect.truthy(lifted, "lifted")
			expect.vecNear(v :: Vector3, Vector3.new(3, 0, -1), 1e-6, "velocity Y 0, X / Z kept")
			-- mutant: velocity not zeroed on a lift -> the release keeps +8 (fails the row above)
			expect.truthy(
				math.abs(Vector3.new(3, 8, -1).Y - (v :: Vector3).Y) > 1,
				"mutant (rise kept) differs"
			)
			local hu, vu, lu = TechniqueMath.defenderHold(
				server,
				Vector3.new(5, 3.2, -4),
				Vector3.new(3, 8, -1),
				nil,
				standY
			)
			expect.near(hu.Position.Y, 3.2, 1e-6, "above the floor: held at the report")
			expect.truthy(not lu, "not lifted")
			expect.vecNear(vu :: Vector3, Vector3.new(3, 8, -1), 1e-6, "rising velocity kept")
			local hd, vd, ld = TechniqueMath.defenderHold(
				server,
				Vector3.new(5, 2.2, -4),
				Vector3.new(20, 1, 0),
				nil,
				TechniqueMath.holdFloorY(standY, hip, true)
			)
			expect.near(hd.Position.Y, 2.2, 1e-6, "diving at 2.2 with the dive clamp: held there")
			expect.truthy(not ld, "a diver at his dive root is not lifted")
			expect.vecNear(vd :: Vector3, Vector3.new(20, 1, 0), 1e-6, "velocity kept")
			local _, ve, le =
				TechniqueMath.defenderHold(server, Vector3.new(5, 2.9995, -4), Vector3.new(0, 4, 0), nil, 3)
			expect.truthy(not le, "within 0.001 of the floor: not lifted")
			expect.near((ve :: Vector3).Y, 4, 1e-6, "and the velocity kept")
			local _, vn, ln = TechniqueMath.defenderHold(server, Vector3.new(5, 2.474, -4), nil, nil, 3)
			expect.truthy(
				ln and vn == nil,
				"lifted with no report velocity: nil (the service flattens its reading)"
			)
			local falling = Vector3.new(1, -6, 2)
			expect.truthy(TechniqueMath.noRiseAfterLift(falling, true) == falling, "lifted but falling: kept")
			expect.vecNear(
				TechniqueMath.noRiseAfterLift(Vector3.new(1, 6, 2), true),
				Vector3.new(1, 0, 2),
				1e-6,
				"lifted and rising: flat"
			)
			expect.vecNear(
				TechniqueMath.noRiseAfterLift(Vector3.new(1, 6, 2), false),
				Vector3.new(1, 6, 2),
				1e-6,
				"not lifted: kept"
			)
			local _, _, lb = TechniqueMath.defenderHold(server, nil, Vector3.one, nil, 3)
			expect.truthy(not lb, "no report: not lifted (the server copy)")
		end
	)

	-- R-251 N10 (class K): a dive pressed within one uplink before the freeze reaches the server after holdRoots, so
	-- the diver was clamped to 3.0; its acceptance during the freeze re-runs his hold, only ever lower.
	test(
		"R-251 N10 lateDiveRehold: lowered when live and lower; never a lift, an anchored root or a bot",
		function()
			local R = TechniqueMath.lateDiveRehold
			expect.truthy(R(3.0, 2.2, true, false, false), "late dive busy at liveNow: lowered to 2.2")
			expect.truthy(
				not R(3.0, 2.2, false, false, false),
				"the dive's busy window ended at liveNow: unchanged"
			)
			expect.truthy(not R(2.2, 3.0, true, false, false), "a would-be lift: unchanged")
			expect.truthy(not R(3.0, 3.0, true, false, false), "the same height: unchanged")
			expect.truthy(not R(3.0, 2.2, true, true, false), "an already-anchored root: unchanged")
			expect.truthy(not R(3.0, 2.2, true, false, true), "a bot: unchanged")
			expect.truthy(not R(3.0, 0 / 0, true, false, false), "NaN hold: unchanged")
			-- mutant: the re-hold allowed to lift (busy and live only) would move 2.2 -> 3.0
			local function lifting(heldY: number, newY: number, busy: boolean): boolean
				return busy and newY ~= heldY
			end
			expect.truthy(
				lifting(2.2, 3.0, true),
				"mutant (lift allowed) re-holds the lift row (fails above)"
			)
		end
	)

	test(
		"R-251 N10 grid: dive 1-3 frames before the freeze x 30 / 60 / 144 fps x uplink 0.05 / 0.1 / 0.2",
		function()
			local standY, hip = 3, 2
			local diveY = DiveMath.diveRootY(standY, hip)
			local server = CFrame.new(4, standY, 6)
			local reportedDive = Vector3.new(5, diveY, 6) -- A's row: his report already said 2.2
			local liveNow = 50.0 -- the server's game time at the freeze (held there: FreezeClock)
			local lateRows, earlyRows = 0, 0
			for _, fps in { 30, 60, 144 } do
				for _, up in { 0.05, 0.1, 0.2 } do
					for k = 1, 3 do
						local claimed = liveNow - k / fps -- the client pressed Dive k frames before the freeze
						local arrival = claimed + up
						-- holdRoots at liveNow: the dive is known only if it arrived by then
						local knownAtFreeze = arrival <= liveNow
						local first = TechniqueMath.defenderHold(
							server,
							reportedDive,
							nil,
							nil,
							TechniqueMath.holdFloorY(standY, hip, knownAtFreeze)
						)
						local heldY = first.Position.Y
						local label = `fps {fps} up {up} k {k}`
						if knownAtFreeze then
							earlyRows += 1
							expect.near(
								heldY,
								diveY,
								1e-6,
								`{label}: known at the freeze, held at the dive root`
							)
						else
							lateRows += 1
							expect.near(heldY, standY, 1e-6, `{label}: late, first hold clamped to 3.0 (N10)`)
							-- startDive during the freeze: game time is liveNow, at = clamp(claimed, now - MaxRewind, now)
							local at = math.clamp(claimed, liveNow - Config.Net.MaxRewind, liveNow)
							local busy = DiveMath.busy(liveNow, at)
							expect.truthy(busy, `{label}: the dive is live at liveNow`)
							local re = TechniqueMath.defenderHold(
								server,
								reportedDive,
								nil,
								nil,
								TechniqueMath.holdFloorY(standY, hip, busy)
							)
							local apply =
								TechniqueMath.lateDiveRehold(heldY, re.Position.Y, busy, false, false)
							local finalY = if apply then re.Position.Y else heldY
							expect.near(finalY, diveY, 1e-6, `{label}: re-held at the dive root`)
							-- mutant: no re-hold -> stays 3.0 (the +0.8 A measured)
							expect.truthy(
								math.abs(heldY - diveY) > 0.7,
								`{label}: mutant (no re-hold) stays 3.0`
							)
						end
					end
				end
			end
			print(
				string.format("[R-251] grid: %d late (re-held), %d known at the freeze", lateRows, earlyRows)
			)
			expect.truthy(lateRows >= 20 and earlyRows >= 1, "both branches covered")
			-- a dive whose busy window ended before liveNow (pressed Duration + Recovery + 1 frame earlier) is not re-held
			local old = liveNow - Config.Dive.Duration - Config.Dive.Recovery - 1 / 60
			expect.truthy(not DiveMath.busy(liveNow, old), "an ended dive is not busy at liveNow")
		end
	)

	test(
		"R-251 wiring: startDive calls the hook during a freeze; the re-hold shares holdOne, lower only",
		function()
			local pss = "src/server/Services/PlayerStateService.luau"
			local sd = functionBody(pss, "local function startDive(")
			local accept = string.find(sd, "state.diveAt = at", 1, true)
			local hook = string.find(sd, "if lateDiveHook and GameClock.isFrozen() then", 1, true)
			local call = string.find(sd, "lateDiveHook(player, at)", 1, true)
			expect.truthy(
				accept and hook and call and accept < hook and hook < call,
				"accept path -> hook in a freeze"
			)
			expect.truthy(has(fs.readFile(pss), "function PlayerStateService:SetLateDiveHook("), "the setter")
			local svc = "src/server/Services/TechniqueService.luau"
			local late = functionBody(svc, "local function onLateDive(")
			expect.truthy(
				has(late, "holdOne(h, state.liveNow)"),
				"the re-hold shares holdOne at the freeze's liveNow"
			)
			expect.truthy(has(late, "TechniqueMath.lateDiveRehold("), "the pure decision")
			expect.truthy(has(late, "DiveMath.busy(state.liveNow, at)"), "busy at liveNow")
			expect.truthy(has(late, "h.wasAnchored"), "an anchored root passes wasAnchored")
			expect.truthy(has(late, "Stillpoint hold re-run for a late dive by"), "the log line")
			expect.truthy(not has(late, "freezeDefenders("), "the defender map is not rebuilt")
			local init = functionBody(svc, "function TechniqueService:Init()")
			expect.truthy(has(init, "PlayerStateService:SetLateDiveHook(onLateDive)"), "registered at Init")
			local start = functionBody(svc, "local function startFreeze(")
			expect.truthy(has(start, "liveNow = liveNow,"), "liveNow kept in the freeze state")
			local one = functionBody(svc, "local function holdOne(h: HeldRoot, liveNow: number)")
			expect.truthy(
				has(one, "vel or TechniqueMath.noRiseAfterLift(h.velocity, lifted or capped)"),
				"N10b: a lifted hold with no report velocity flattens the anchoring reading"
			)
		end
	)
	-- R-251 item 3 (A's N12, class G / K): a diver whose newest report predates his lowering is held on the dive's own
	-- path (the lunge trust point at the dive root), not at his stale standing report.
	local SETTLE = Config.Techniques.Stillpoint.DiveReportSettle
	test("R-251 item 3 diveHold: the path when the report predates diveAt + settle or is missing", function()
		expect.near(SETTLE, 0.1, 1e-9, "DiveReportSettle 0.1 (R-251 TUNE)")
		local H = TechniqueMath.diveHold
		expect.truthy(H(nil, 10, SETTLE), "no fresh report: the path")
		expect.truthy(H(NAN, 10, SETTLE), "a NaN stamp: the path")
		expect.truthy(H(9.95, 10, SETTLE), "stamped before the dive: the path")
		expect.truthy(H(10.099, 10, SETTLE), "stamped inside the settle: the path")
		expect.truthy(not H(10.1, 10, SETTLE), "stamped at diveAt + settle: the report")
		expect.truthy(not H(10.3, 10, SETTLE), "stamped later: the report")
		local turn = CFrame.lookAt(Vector3.zero, Vector3.new(1, 0, 1))
		local server = CFrame.new(1, 3, 2)
		local start, dir = Vector3.new(4, 2.2, 6), Vector3.new(0.6, 0, 0.8)
		local hold, vel = TechniqueMath.diveHoldPath(server, turn, start, dir, 0.1)
		expect.vecNear(hold.Position, DiveMath.predictedRoot(start, dir, 0.1), 1e-6, "the lunge trust point")
		expect.vecNear(hold.LookVector, turn.LookVector, 1e-6, "turned as the report")
		expect.vecNear(vel, dir * DiveMath.lungeSpeed(0.1), 1e-6, "the lunge velocity")
		local _, after = TechniqueMath.diveHoldPath(server, nil, start, dir, Config.Dive.Duration + 0.05)
		expect.vecNear(after, Vector3.zero, 1e-9, "past the lunge (recovery): no velocity")
		local hs = TechniqueMath.diveHoldPath(
			server,
			CFrame.new(NAN, 0, 0) * CFrame.Angles(NAN, 0, 0),
			start,
			dir,
			0
		)
		expect.vecNear(hs.LookVector, server.LookVector, 1e-6, "a non-finite facing: the server's turn")
		-- HistoryStamp.latest returns the newest report's own stamp (RootReportService:Latest passes it through)
		local st = HistoryStamp.new()
		table.insert(st.reports, { time = 1.0, cframe = CFrame.new(0, 3, 0) })
		table.insert(st.reports, { time = 1.05, cframe = CFrame.new(1, 3, 0) })
		local _, _, stamp = HistoryStamp.latest(st, 1.1, HistoryStamp.limits(G))
		expect.near(stamp :: number, 1.05, 1e-9, "the newest report's stamp")
		local _, _, none = HistoryStamp.latest(HistoryStamp.new(), 1, HistoryStamp.limits(G))
		expect.equal(none, nil, "no report: no stamp")
	end)

	test(
		"R-251 item 3 grid: late dive 1-3 frames before the freeze x 30 / 60 / 144 fps x uplink 0.05 / 0.1 / 0.2",
		function()
			local standY, hip = 3, 2
			local diveY = DiveMath.diveRootY(standY, hip)
			local runVel = Vector3.new(14, 0, -3) -- his pre-dive run (the stale report's carry)
			local dir = Vector3.new(0.6, 0, -0.8)
			local liveNow = 50.0
			local lim = HistoryStamp.limits(G)
			local rows, lateRows = 0, 0
			for _, fps in { 30, 60, 144 } do
				for _, up in { 0.05, 0.1, 0.2 } do
					for k = 1, 3 do
						local label = `fps {fps} up {up} k {k}`
						local at = liveNow - k / fps -- the press (the dive's start on the server)
						local function standing(t: number): Vector3
							return Vector3.new(-10, standY, 4) + runVel * (t - (at - 1))
						end
						-- reports every frame on the client clock; those sent after liveNow - up haven't arrived
						local st = HistoryStamp.new()
						local n = math.floor(up * fps + 1e-9) + 10
						for j = n, 0, -1 do
							local tj = liveNow - up - j / fps
							table.insert(st.reports, { time = tj, cframe = CFrame.new(standing(tj)) })
						end
						local pos, vel, stamp = HistoryStamp.latest(st, liveNow, lim)
						expect.near(
							stamp :: number,
							liveNow - up,
							1e-9,
							`{label}: newest stamped one uplink back`
						)
						local start = Vector3.new(standing(at).X, diveY, standing(at).Z) -- playerDive's d.start
						local server = CFrame.new(standing(liveNow - 2 * up))
						-- the hold once the dive is known (holdOne's branch; the late re-hold or at holdRoots)
						local usePath = TechniqueMath.diveHold(stamp, at, SETTLE)
						expect.truthy(usePath, `{label}: the report predates diveAt + settle -> the path`)
						local hold, hv = TechniqueMath.diveHoldPath(server, nil, start, dir, liveNow - at)
						expect.near(hold.Position.Y, diveY, 1e-6, `{label}: held at 2.2 exactly (float32)`)
						local want = DiveMath.predictedRoot(start, dir, liveNow - at)
						expect.near(hold.Position.X, want.X, 1e-6, `{label}: X on the lunge path`)
						expect.near(hold.Position.Z, want.Z, 1e-6, `{label}: Z on the lunge path`)
						expect.vecNear(
							hv,
							dir * DiveMath.lungeSpeed(liveNow - at),
							1e-6,
							`{label}: lunge velocity`
						)
						-- A's late case: holdRoots ran before the dive arrived (clamped 3.0), the re-hold lowers it
						if at + up > liveNow then
							lateRows += 1
							local first = TechniqueMath.defenderHold(server, pos, vel, nil, standY)
							expect.near(first.Position.Y, standY, 1e-6, `{label}: first hold 3.0`)
							expect.truthy(
								TechniqueMath.lateDiveRehold(
									first.Position.Y,
									hold.Position.Y,
									true,
									false,
									false
								),
								`{label}: re-held (2.2 < 3.0)`
							)
						end
						-- mutant: settle 0 / always the report -> the stale standing report holds 3.0 (N12)
						local m = TechniqueMath.defenderHold(server, pos, vel, nil, diveY)
						expect.truthy(m.Position.Y - diveY > 0.7, `{label}: mutant (the report) holds 3.0`)
						-- mutant: the path's X / Z replaced by the report's -> off the lunge by its offset
						local off = Vector2.new(m.Position.X - want.X, m.Position.Z - want.Z).Magnitude
						expect.truthy(off > 0.5, `{label}: mutant (report X / Z) off the path by {off}`)
						rows += 1
					end
				end
			end
			print(
				string.format("[R-251] item 3 grid: %d rows, %d late (re-held on the path)", rows, lateRows)
			)
			expect.truthy(rows == 27 and lateRows >= 12, "the grid and its late rows")
			-- A's lag-0.2 "0.24 s" row: the dive known at holdRoots, report still standing -> the path, 2.2
			local at = liveNow - 0.24
			local known = TechniqueMath.diveHold(liveNow - 0.2, at, SETTLE)
			expect.truthy(known, "0.24 s into the dive, report from 0.04 s in: the path")
			-- a report stamped >= diveAt + settle: today's hold, bit-identical
			local reported = Vector3.new(7, diveY, 2)
			expect.truthy(
				not TechniqueMath.diveHold(at + SETTLE, at, SETTLE),
				"a settled report: not the path"
			)
			local server = CFrame.new(1, 3, 2)
			local today = TechniqueMath.defenderHold(server, reported, Vector3.new(9, 0, 1), nil, diveY)
			local now2 = TechniqueMath.defenderHold(server, reported, Vector3.new(9, 0, 1), nil, diveY, nil)
			expect.truthy(today == now2, "bit-identical with no ceiling")
		end
	)

	-- R-251 item 4 (A's N12b): a grounded, non-diving report carried at a stale rise is never held above standing.
	test(
		"R-251 item 4 holdCeilingY / defenderHold maxY: grounded never above standing; a jump untouched",
		function()
			local standY = 3
			local C = TechniqueMath.holdCeilingY
			expect.equal(C(standY, false, false), standY, "grounded, not diving: the standing ceiling")
			expect.equal(C(standY, false, true), nil, "a real jump: no ceiling")
			expect.equal(C(standY, false, nil), nil, "no fresh flag: no ceiling")
			expect.equal(C(standY, true, false), nil, "diving: no ceiling (the dive branch)")
			local server = CFrame.new(1, 3, 2)
			-- the report at 3.0 carried 0.17 s at +2.3 rising -> A's 3.394 shape
			local carried = Vector3.new(5, 3.0 + 2.3 * 0.17, -4)
			local rise = Vector3.new(2, 2.3, 1)
			local h, v, lifted, capped =
				TechniqueMath.defenderHold(server, carried, rise, nil, standY, C(standY, false, false))
			expect.near(h.Position.Y, 3.0, 1e-9, "grounded: held at 3.0")
			expect.truthy(capped and not lifted, "capped, not lifted")
			expect.vecNear(v :: Vector3, Vector3.new(2, 0, 1), 1e-9, "velocity Y 0, X / Z kept")
			local _, vn, _, cn = TechniqueMath.defenderHold(server, carried, nil, nil, standY, standY)
			expect.truthy(
				cn and vn == nil,
				"capped with no report velocity: nil (the service flattens its reading)"
			)
			expect.vecNear(
				TechniqueMath.noRiseAfterLift(Vector3.new(1, 5, 0), false or cn),
				Vector3.new(1, 0, 0),
				1e-9,
				"the reading flattened"
			)
			local ha, va, _, ca =
				TechniqueMath.defenderHold(server, carried, rise, nil, standY, C(standY, false, true))
			expect.near(ha.Position.Y, carried.Y, 1e-9, "airborne: unchanged")
			expect.truthy(not ca, "not capped")
			expect.vecNear(va :: Vector3, rise, 1e-9, "rise kept")
			local hn = TechniqueMath.defenderHold(server, carried, rise, nil, standY, C(standY, false, nil))
			expect.near(hn.Position.Y, carried.Y, 1e-9, "nil flag: unchanged")
			local hx, _, _, cx = TechniqueMath.defenderHold(server, carried, rise, nil, standY, NAN)
			expect.truthy(hx.Position.Y == carried.Y and not cx, "a NaN ceiling: none")
			local _, _, _, ce =
				TechniqueMath.defenderHold(server, Vector3.new(5, 3.0005, -4), rise, nil, standY, standY)
			expect.truthy(not ce, "within 0.001 of the ceiling: not capped")
			-- mutant: maxY dropped -> A's 3.394 shape
			expect.truthy(carried.Y - 3.0 > 0.35, "mutant (no ceiling) holds 3.39")
			-- mutant: the ceiling applied to an airborne jump -> a jumper at 5.0 pulled down to 3.0
			local jump = TechniqueMath.defenderHold(server, Vector3.new(5, 5, -4), rise, nil, standY, standY)
			expect.near(
				jump.Position.Y,
				3.0,
				1e-9,
				"mutant (ceiling on a jump) would pull 5.0 to 3.0, so C(.., true) is nil"
			)
		end
	)

	test(
		"R-251 items 3-4 wiring: holdOne picks the path on a stale report, the ceiling on a grounded one",
		function()
			local svc = "src/server/Services/TechniqueService.luau"
			local one = functionBody(svc, "local function holdOne(h: HeldRoot, liveNow: number)")
			local latest = string.find(
				one,
				"local reported, reportedVel, stamp = RootReportService:Latest(p, liveNow)",
				1,
				true
			)
			local pd = string.find(one, "local diving, dive = playerDive(p, liveNow, standY, hip)", 1, true)
			local dh = string.find(
				one,
				"if dive and TechniqueMath.diveHold(stamp, dive.at, Config.Techniques.Stillpoint.DiveReportSettle) then",
				1,
				true
			)
			local path = string.find(
				one,
				"TechniqueMath.diveHoldPath(root.CFrame, facing, dive.start, dive.dir, liveNow - dive.at)",
				1,
				true
			)
			local hold = string.find(one, "TechniqueMath.defenderHold(", 1, true)
			expect.truthy(latest and pd and dh and path and hold, "all present")
			expect.truthy(
				latest < dh and pd < dh and dh < path and path < hold,
				"the path is chosen before the report hold"
			)
			expect.truthy(
				has(one, "local airborne = if diving then nil else RootReportService:FlagsAt(p, liveNow)"),
				"the flag at liveNow"
			)
			expect.truthy(
				has(one, "TechniqueMath.holdCeilingY(standY, diving, airborne)"),
				"the pure ceiling"
			)
			expect.truthy(has(one, "facing, minY, maxY)"), "the ceiling reaches defenderHold")
			expect.truthy(
				has(one, "noRiseAfterLift(h.velocity, lifted or capped)"),
				"a capped reading is flattened too"
			)
			local rr = functionBody(
				"src/server/Services/RootReportService.luau",
				"function RootReportService:Latest("
			)
			expect.truthy(has(rr, "(Vector3?, Vector3?, number?)"), "Latest returns the stamp")
			expect.truthy(
				has(rr, "return HistoryStamp.latest(state, t, limits())"),
				"straight from HistoryStamp"
			)
			local pd2 = functionBody(svc, "local function playerDive(")
			expect.truthy(
				has(pd2, "start = Vector3.new(s.X, DiveMath.diveRootY(standY, hip), s.Z)"),
				"d.start is already at the dive root"
			)
		end
	)
end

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
			expect.truthy(
				has(hold, "RootReportService:Latest(p, liveNow)"),
				"the newest report carried to liveNow"
			)
			expect.truthy(has(hold, "TechniqueMath.defenderHold("), "the pure hold")
			expect.truthy(has(hold, "RootReportService:RootAt(p, liveNow)"), "facing from the report")
			expect.truthy(has(hold, "root.CFrame = hold"), "the root moves there")
			expect.truthy(has(hold, "if not h.wasAnchored"), "a root someone else anchored stays put")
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
		local hold = functionBody(svc, "local function holdRoots(liveNow: number)")
		expect.truthy(has(hold, "local standY, hip = standingY(p.Character, root)"), "standing root + hip")
		expect.truthy(has(hold, "playerDive(p, liveNow, standY, hip)"), "the dive at liveNow")
		expect.truthy(has(hold, "TechniqueMath.holdFloorY(standY, hip, diving)"), "the pure clamp")
		local src = fs.readFile(svc)
		local d = string.find(src, "local function playerDive(", 1, true)
		local h = string.find(src, "local function holdRoots(", 1, true)
		expect.truthy(d and h and d < h, "playerDive is declared before holdRoots")
	end)
end

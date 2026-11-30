--!strict
-- R-038 slice 3 (A-110 §1 last bullet + R-038 fix 3): the server holds the human hitter at the root resolved at the press
-- (TechniqueMath.hitterAnchor, velocity from the history around t), and every other client blends the held bodies
-- into the server's anchor over Stillpoint.BodyBlendTime (FreezeBodies) instead of snapping.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local FreezeBodies = require("../src/shared/FreezeBodies")
local TechniqueMath = require("../src/shared/TechniqueMath")
local expect = require("./expect")

local BLEND = Config.Techniques.Stillpoint.BodyBlendTime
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
		local w = FreezeBodies.step(s, key, read, anchored, at, BLEND)
		if w then
			local_ = w
		end
		table.insert(drawn, (w or read).Position)
	end
	return drawn
end

return function(test)
	test(
		"hitterAnchor: the resolved root, velocity = motion / span; nil for non-finite or no root",
		function()
			local cf = CFrame.new(1, 2, 3) * CFrame.Angles(0, 0.4, 0)
			local a, v = TechniqueMath.hitterAnchor(cf, Vector3.new(0, 10, 0), Vector3.new(0.5, 9, 0), 1 / 30)
			expect.truthy(a == cf, "anchor = the resolved root")
			expect.vecNear(v :: Vector3, Vector3.new(15, -30, 0), 1e-4, "velocity")
			local _, v0 = TechniqueMath.hitterAnchor(cf, Vector3.zero, Vector3.one, 0)
			expect.equal(v0, nil, "zero span = no velocity")
			local _, vn = TechniqueMath.hitterAnchor(cf, nil, Vector3.one, 1 / 30)
			expect.equal(vn, nil, "missing sample = no velocity")
			local _, vi = TechniqueMath.hitterAnchor(cf, Vector3.new(INF, 0, 0), Vector3.one, 1 / 30)
			expect.equal(vi, nil, "inf sample = no velocity")
			local an, vv =
				TechniqueMath.hitterAnchor(CFrame.new(NAN, 0, 0), Vector3.zero, Vector3.one, 1 / 30)
			expect.equal(an, nil, "NaN root = no anchor")
			expect.equal(vv, nil, "no anchor = no velocity")
			local none = TechniqueMath.hitterAnchor(nil, Vector3.zero, Vector3.one, 1 / 30)
			expect.equal(none, nil, "no root")
		end
	)

	test(
		"hitter anchor: held at the press root (<= 0.05 from his own client), not d x speed later",
		function()
			for _, d in { 0.05, 0.1, 0.25 } do
				local t = 0.12 -- the press, rising
				local claimed = CFrame.new(hitterAt(t)) -- the root his client sent with the press (= where it anchored)
				local w = 1 / 30
				local anchor, vel =
					TechniqueMath.hitterAnchor(claimed, hitterAt(t - w / 2), hitterAt(t + w / 2), w)
				expect.truthy(
					((anchor :: CFrame).Position - hitterAt(t)).Magnitude <= 0.05,
					`anchor at the press, d {d}`
				)
				-- the old hold (his root at receipt) is far off his own screen's anchor
				expect.truthy((hitterAt(t + d) - hitterAt(t)).Magnitude > 0.05, `receipt root differs, d {d}`)
				-- central difference: exact for a parabola
				expect.vecNear(
					vel :: Vector3,
					Vector3.new(16, 50 - G * t, 0),
					1e-3, -- float32 Vector3
					`velocity at the press, d {d}`
				)
			end
		end
	)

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

	test(
		"FreezeBodies: no blend within Epsilon; unanchor clears; a late server move from a plain hold blends",
		function()
			local s = FreezeBodies.new()
			local key = {}
			local here = CFrame.new(1, 2, 3)
			expect.equal(FreezeBodies.step(s, key, here, false, 0, BLEND), nil, "free: nothing written")
			expect.equal(
				FreezeBodies.step(s, key, here + Vector3.new(0, 0, 1e-4), true, 0.01, BLEND),
				nil,
				"same place"
			)
			-- the server moves it later (e.g. a second packet): blend from the held place
			local moved = CFrame.new(1, 2, 6)
			local w = FreezeBodies.step(s, key, moved, true, 0.02, BLEND)
			expect.truthy(w ~= nil, "a write")
			expect.vecNear(
				(w :: CFrame).Position,
				here.Position + Vector3.new(0, 0, 1e-4),
				1e-9,
				"from the held place"
			)
			-- unfreeze: free again, nothing written, blend gone
			expect.equal(FreezeBodies.step(s, key, moved, false, 0.03, BLEND), nil, "free again")
			expect.equal(s.blends[key], nil, "blend cleared")
			-- no free frame ever seen (joined anchored): drawn as replicated
			local s2 = FreezeBodies.new()
			expect.equal(FreezeBodies.step(s2, key, moved, true, 0, BLEND), nil, "no last drawn = no blend")
			FreezeBodies.forget(s, key)
			expect.equal(s.last[key], nil, "forgotten")
		end
	)

	test("FreezeBodies: a turned body blends its rotation too", function()
		local s = FreezeBodies.new()
		local key = {}
		local a = CFrame.new(0, 5, 0)
		local b = CFrame.new(0, 5, 0) * CFrame.Angles(0, math.rad(40), 0)
		FreezeBodies.step(s, key, a, false, 0, BLEND)
		local w = FreezeBodies.step(s, key, b, true, 0.01, BLEND)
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
			expect.truthy(has(check, "TechniqueMath.hitterAnchor("), "CheckSpikeContact builds the anchor")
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
			expect.truthy(
				has(ctl, "FreezeBodies.step(bodies, root, root.CFrame, root.Anchored, at, blendTime)"),
				"blend wired"
			)
			expect.truthy(has(ctl, "p ~= player"), "own root excluded (the prediction holds it)")
		end
	)
end

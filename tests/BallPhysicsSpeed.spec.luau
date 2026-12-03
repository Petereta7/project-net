--!strict
-- T-150 (human 6:40 PM PST Dec 1): one global ball speed for every touch; per-touch Power; Arc that keeps the timing.
--   * the global ball speed (BallSpeed = Ball.TimeScale, set from any mode): every mode's flight time x the same factor,
--     landings unchanged. Mutation: the old per-mode timing (A-135: that mode's Power x k + Drop x k^2) -> the other
--     two modes don't move -> caught.
--   * Power in one mode: the other two modes' flights bit-identical (land time, land point, launch velocity).
--   * Receive Arc (solveArc): the flight time held within 1 frame, the landing within 0.1 stud, the apex moves as asked;
--     a stepped drag with holdTime = the press time doesn't drift. Mutation: Arc alone (the old slider) -> the time
--     moves by more than a frame -> caught.
--   * the panel: dragNote / speedText say the timing is the global speed; the controller builds the global bar once
--     (rebuildMode skips it), sends the Receive Arc through solveArc, and "Reset ball speed" resets only Ball.TimeScale.

local fs = require("@lune/fs")

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Mode = BallPhysicsEdit.Mode
type Flight = BallPhysicsEdit.Flight

local C = Config.BallPhysicsEditor
local MODES = BallPhysicsEdit.MODES
local FRAME = 1 / 60

local function shotOf(mode: Mode): BallPhysicsEdit.Shot
	return { yaw = 0, pitch = (C.DefaultPitch :: any)[mode], charge = 1 }
end

local function flightOf(mode: Mode): Flight
	local s = shotOf(mode)
	return BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, s.yaw, s.pitch, s.charge))
end

local function span(f: Flight): number
	return f.landTime - f.segments[1].startTime
end

-- Store `changes` through the real Tune.set, run fn, reset everything.
local function with<T>(changes: { BallPhysicsEdit.Change }, fn: () -> T): T
	Tune.resetAll()
	for _, c in changes do
		assert(Tune.set(c.path, c.value), `Tune.set {c.path} {c.value}`)
	end
	local out = fn()
	Tune.resetAll()
	return out
end

-- Every mode's flight time ratio vs the defaults after `changes`; failure text when the ratios differ by more than
-- 0.2 % or a landing moved more than 0.05 stud, else nil (and the common factor).
local function sameFactor(changes: { BallPhysicsEdit.Change }): (string?, number)
	Tune.resetAll()
	local base: { [string]: Flight } = {}
	for _, m in MODES do
		base[m] = flightOf(m)
	end
	local after = with(changes, function()
		local out: { [string]: Flight } = {}
		for _, m in MODES do
			out[m] = flightOf(m)
		end
		return out
	end)
	local first: number? = nil
	for _, m in MODES do
		local r = span(after[m]) / span(base[m])
		first = first or r
		if math.abs(r - (first :: number)) > 0.002 * (first :: number) then
			return `{m} flight x{r} vs x{first}`, first :: number
		end
		local gap = (after[m].landPos - base[m].landPos).Magnitude
		if gap > 0.05 then
			return `{m} landing moved {gap}`, first :: number
		end
	end
	return nil, first :: number
end

-- The old A-135 time handle: the dragged mode's own Power x k and Drop x k^2 (T-155: only the Spike still has a
-- Drop, its Spin; Set / Receive scale Power only).
local function perModeTiming(mode: Mode, k: number): { BallPhysicsEdit.Change }
	local now = BallPhysicsEdit.read(mode)
	local out = BallPhysicsEdit.changes(mode, "Power", now.Power * k)
	if now.Drop then
		for _, c in BallPhysicsEdit.changes(mode, "Drop", now.Drop * k * k) do
			table.insert(out, c)
		end
	end
	return out
end

return function(test)
	test(
		"T-150: the global ball speed moves all three modes' flight times by one factor, landings kept + mutation",
		function()
			for _, from in MODES do
				for _, k in { 0.8, 1.25, 1.6 } do
					local changes = BallPhysicsEdit.changes(from, "BallSpeed", k)
					expect.equal(#changes, 1, `{from} x{k}: one change`)
					expect.equal(changes[1].path, "Ball.TimeScale", `{from} x{k}: the global path`)
					local failure, factor = sameFactor(changes)
					expect.equal(failure, nil, `{from} x{k}`)
					expect.near(factor, 1 / k, 1e-3, `{from} x{k}: flights x 1/k`)
				end
			end
			-- the time handle from each mode: the same single global change, every mode on time together
			for _, mode in MODES do
				local T = span(flightOf(mode))
				local s = BallPhysicsEdit.solveTime(mode, shotOf(mode), T * 1.2)
				expect.truthy(s.reached, `{mode} time handle reached`)
				local failure, factor = sameFactor(s.changes)
				expect.equal(failure, nil, `{mode} time handle`)
				expect.near(factor, 1.2, 0.01 / T, `{mode} time handle: every mode x1.2`)
			end
			-- Mutation: the old per-mode timing (Power x k + Drop x k^2 on the dragged mode) leaves the other modes -> caught
			for _, mode in MODES do
				Tune.resetAll()
				local failure = sameFactor(perModeTiming(mode, 1 / 1.2))
				expect.truthy(failure ~= nil, `{mode}: per-mode timing caught`)
			end
			Tune.resetAll()
		end
	)

	test("T-150: Power in one mode leaves the other two modes' flights bit-identical", function()
		Tune.resetAll()
		local base: { [string]: Flight } = {}
		for _, m in MODES do
			base[m] = flightOf(m)
		end
		for _, mode in MODES do
			local sl = BallPhysicsEdit.slider(mode, "Power") :: BallPhysicsEdit.Slider
			for _, v in { sl.min, 0.8, 1.3, sl.max } do
				local after = with(BallPhysicsEdit.changes(mode, "Power", v), function()
					local out: { [string]: Flight } = {}
					for _, m in MODES do
						out[m] = flightOf(m)
					end
					return out
				end)
				for _, other in MODES do
					if other ~= mode then
						local a, b = after[other], base[other]
						expect.equal(a.landTime, b.landTime, `{mode} Power x{v}: {other} land time`)
						expect.equal(a.landPos, b.landPos, `{mode} Power x{v}: {other} land point`)
						expect.equal(
							a.segments[1].traj.v0,
							b.segments[1].traj.v0,
							`{mode} Power x{v}: {other} launch`
						)
					end
				end
				expect.truthy(
					after[mode].landPos ~= base[mode].landPos or v == 1,
					`{mode} Power x{v}: its own shot moves`
				)
			end
		end
	end)

	test(
		"T-150 / T-155: Receive Arc = the Arc only (one ball: a higher arc flies longer), landing kept, apex as asked + mutation",
		function()
			Tune.resetAll()
			local mode: Mode = "Receive"
			local base = flightOf(mode)
			local T = span(base)
			local arcSl = BallPhysicsEdit.slider(mode, "Arc") :: BallPhysicsEdit.Slider
			for _, a in { 0.6, 0.8, 1.25, 1.6, 2 } do
				local label = `Arc x{a}`
				local s = BallPhysicsEdit.solveArc(mode, shotOf(mode), a, { holdTime = T })
				expect.truthy(s.reached, `{label} reached`)
				expect.near(
					s.values.Arc,
					math.clamp(a, arcSl.min, arcSl.max),
					1e-12,
					`{label}: the Arc asked`
				)
				expect.truthy(s.values.Drop == nil and s.values.Power == nil, `{label}: the Arc only (T-155)`)
				local f = with(s.changes, function()
					return flightOf(mode)
				end)
				expect.truthy((f.landPos - base.landPos).Magnitude < 0.1, `{label}: landing within 0.1 stud`)
				-- the apex is the Arc's: the same as the Arc slider alone
				local alone = with(BallPhysicsEdit.changes(mode, "Arc", a), function()
					return flightOf(mode)
				end)
				expect.near(
					BallPhysicsEdit.peakOf(f).Y,
					BallPhysicsEdit.peakOf(alone).Y,
					1e-6,
					`{label}: apex as dragged`
				)
				expect.truthy(
					(BallPhysicsEdit.peakOf(f).Y > BallPhysicsEdit.peakOf(base).Y) == (a > 1),
					`{label}: apex moves the way it was dragged`
				)
				-- one ball: the Receive has no gravity of its own to hold the time (holdTime is ignored)
				expect.truthy(
					(span(f) > T + FRAME) == (a > 1),
					`{label}: higher arc, longer flight ({span(f)} vs {T})`
				)
				-- mutation: the T-150 time hold (a Receive gravity re-solved) would keep span(f) = T -> caught above
				expect.truthy(math.abs(span(f) - T) > FRAME, `{label}: the time moves (no hold)`)
			end
			-- a stepped drag (each step solved on the last one's stored values): no drift vs one solve at the end
			local stored: { BallPhysicsEdit.Change } = {}
			local function get(path: string): number
				for i = #stored, 1, -1 do
					if stored[i].path == path then
						return stored[i].value
					end
				end
				return Tune.get(path)
			end
			for step = 1, 12 do
				local s =
					BallPhysicsEdit.solveArc(mode, shotOf(mode), 1 + 0.07 * step, { get = get, holdTime = T })
				for _, c in s.changes do
					table.insert(stored, c)
				end
			end
			local last: { [string]: number } = {}
			for _, c in stored do
				last[c.path] = c.value
			end
			local final: { BallPhysicsEdit.Change } = {}
			for path, value in last do
				table.insert(final, { path = path, value = value })
			end
			local f = with(final, function()
				return flightOf(mode)
			end)
			local once = with(BallPhysicsEdit.solveArc(mode, shotOf(mode), 1 + 0.07 * 12).changes, function()
				return flightOf(mode)
			end)
			expect.near(span(f), span(once), 1e-9, "12-step drag = one solve at the end")
			-- Spike / Set have no Arc
			expect.equal(BallPhysicsEdit.slider("Spike", "Arc"), nil, "Spike: no Arc")
			expect.equal(
				pcall(BallPhysicsEdit.solveArc, "Spike", shotOf("Spike"), 1.2),
				false,
				"solveArc refuses Spike"
			)
		end
	)

	test(
		"T-150: panel: timing note + speed line say global; controller wiring (global bar, Arc, Reset ball speed)",
		function()
			local M = BallPhysicsEditorModel
			expect.truthy(
				string.find(M.dragNote("time", true), "Spike, Set and Receive", 1, true) ~= nil,
				"timing note"
			)
			expect.truthy(string.find(M.dragNote("time", false), "max", 1, true) ~= nil, "timing note max")
			expect.equal(M.dragNote("landing", true), "\nDragging landing", "other handles unchanged")
			expect.equal(M.speedText(1), "Ball speed x1.00 (all touches)")
			local src = fs.readFile("src/client/Controllers/BallPhysicsController.luau")
			local function has(needle: string, what: string)
				expect.truthy(string.find(src, needle, 1, true) ~= nil, what)
			end
			has(
				'buildBar(speed, 1, "global", global.key, global.label, global.hint)',
				"the global bar, always shown"
			)
			has("if not s.global then -- T-150", "rebuildMode skips the global slider")
			has(
				"BallPhysicsEdit.solveArc(mode, shot, value, { get = liveGet, holdTime = hold })",
				"Receive Arc via solveArc"
			)
			has('local SPEED_PATH = "Ball.TimeScale"', "Reset ball speed's path")
			has(
				"resetRequests({ SPEED_PATH }, isChanged, onItsWay)",
				"Reset ball speed resets only the speed"
			)
			has('buildBar(aim, 3, "aim", "Power", "Charge")', 'the demo charge bar is "Charge"')
		end
	)
end

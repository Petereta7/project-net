--!strict
-- T-146: the Ball Physics editor's look height (human 5:55 PM PST Dec 1: "add a setting where I can change the height my
-- character is looking during the physics adjustment so we can visualize after we have changed it").
--   * presets: Down / Straight / Up set the pitch exactly to Config LookPresets; Reset to default = the mode's
--     DefaultPitch; lookPitch clamps to the pitch bar's range, a non-finite value keeps the current pitch.
--   * slider <-> handle sync: the white-ball handle (aimFromDrag) gives a pitch inside the Look bar's range, and the
--     controller's Look bar, Advanced's Pitch bar and the handle all read / write the one pitchOf[mode].
--   * no Tune request from a look change: setLook and the look buttons' callbacks never reach request / setSlider /
--     flush / Tune.set (mutation: a look change that sends a TuneRequest is caught by the same check).
--   * compare-looks: each extra line = BallPhysicsEdit.flight(demoShot(mode, yaw, pitch_i, charge)) for every Config
--     CompareLooks pitch, in all 3 modes, with and without a live ball-physics change (Tune layer), IN / OUT = the
--     readout's rule (mutation: a compare line built at the main pitch is caught).
--   * the readout's look line ("Look: −12° down, straight ahead"); yaw + is the demo player's left.
--   * the look row is in the simple panel (sections.look in both).

local fs = require("@lune/fs")

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Mode = BallPhysicsEdit.Mode

local C = Config.BallPhysicsEditor
local M = BallPhysicsEditorModel
local MODES = BallPhysicsEdit.MODES
local CONTROLLER = "src/client/Controllers/BallPhysicsController.luau"

local function direct(mode: Mode, yaw: number, pitch: number, charge: number): BallPhysicsEdit.Flight
	return BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, yaw, pitch, charge))
end

-- nil when every line equals the direct flight at its listed pitch, else the first difference
local function compareMismatch(
	mode: Mode,
	shot: BallPhysicsEdit.Shot,
	lines: { BallPhysicsEditorModel.CompareLine }
): string?
	if #lines ~= #C.CompareLooks then
		return `{mode}: {#lines} lines for {#C.CompareLooks} looks`
	end
	for i, pitch in C.CompareLooks do
		local cl = lines[i]
		if cl.pitch ~= pitch then
			return `{mode} line {i}: pitch {cl.pitch} ~= {pitch}`
		end
		local f = direct(mode, shot.yaw, pitch, shot.charge)
		if cl.flight.landPos ~= f.landPos or cl.flight.landTime ~= f.landTime then
			return `{mode} line {i}: lands {cl.flight.landPos} @ {cl.flight.landTime} ~= {f.landPos} @ {f.landTime}`
		end
		local a, b = BallPhysicsEdit.path(cl.flight), BallPhysicsEdit.path(f)
		if #a ~= #b then
			return `{mode} line {i}: {#a} points ~= {#b}`
		end
		for k = 1, #a do
			if a[k].pos ~= b[k].pos then
				return `{mode} line {i} point {k}: {a[k].pos} ~= {b[k].pos}`
			end
		end
		local inCourt = M.summary(f, BallPhysicsEdit.contact(mode)).inCourt
		if cl.inCourt ~= inCourt then
			return `{mode} line {i}: inCourt {cl.inCourt} ~= {inCourt}`
		end
	end
	return nil
end

-- The body of `local function <name>` in `src` (to its closing `end` at column 0).
local function functionBody(src: string, name: string): string
	local at = string.find(src, `local function {name}(`, 1, true)
	assert(at, `{name} not found`)
	local stop = string.find(src, "\nend\n", at, true)
	assert(stop, `{name}: no end`)
	return string.sub(src, at, stop + 4)
end

-- The Tune-sending calls a look change must never reach.
local FORBIDDEN = { "request(", "setSlider(", "flush(", "Tune.set", "FireServer", "pending", "TuneRequest" }

local function sendsTune(code: string): string?
	for _, f in FORBIDDEN do
		if string.find(code, f, 1, true) then
			return f
		end
	end
	return nil
end

return function(test)
	test(
		"T-146: presets set the pitch exactly; Reset to default; lookPitch clamps, NaN / inf keep the pitch",
		function()
			expect.equal(#M.LOOK_PRESETS, 3)
			expect.equal(M.LOOK_PRESETS[1], "Down")
			expect.equal(M.LOOK_PRESETS[2], "Straight")
			expect.equal(M.LOOK_PRESETS[3], "Up")
			expect.equal(M.presetPitch("Down"), -30)
			expect.equal(M.presetPitch("Straight"), 0)
			expect.equal(M.presetPitch("Up"), 30)
			for _, name in M.LOOK_PRESETS do
				expect.equal(M.presetPitch(name), (C.LookPresets :: any)[name], `{name} = Config`)
			end
			expect.equal(M.presetPitch("Sideways"), nil, "unknown preset")
			for _, mode in MODES do
				expect.equal(M.defaultPitch(mode), (C.DefaultPitch :: any)[mode], `{mode} default`)
			end
			expect.equal(M.lookPitch(-200, 5), -C.PitchDown, "clamped down")
			expect.equal(M.lookPitch(200, 5), C.PitchUp, "clamped up")
			expect.equal(M.lookPitch(12.5, 5), 12.5, "inside: unchanged")
			expect.equal(M.lookPitch(0 / 0, 7), 7, "NaN keeps the pitch")
			expect.equal(M.lookPitch(math.huge, 7), 7, "inf keeps the pitch")
			expect.equal(M.lookPitch(-math.huge, 7), 7, "-inf keeps the pitch")
		end
	)

	test(
		"T-146: slider <-> handle sync: the ball handle's pitch is the Look bar's value (one pitchOf[mode])",
		function()
			for _, mode in MODES do
				local contact = BallPhysicsEdit.contact(mode)
				for _, dir in
					{
						Vector3.new(1, 1, 0),
						Vector3.new(1, -0.3, 0.2),
						Vector3.new(0.1, 5, 0),
						Vector3.new(1, -9, 0),
					}
				do
					local _, p =
						BallPhysicsEdit.aimFromDrag(mode, contact + dir.Unit * C.BallHandleRadius, 0, 0)
					expect.equal(M.lookPitch(p, 999), p, `{mode} {dir}: the handle's pitch fits the Look bar`)
					local frac = M.fraction(p, -C.PitchDown, C.PitchUp)
					expect.near(M.valueAt(frac, -C.PitchDown, C.PitchUp), p, 1e-9, "bar round trip")
				end
			end
			-- wiring: the Look bar is an aim bar on Pitch (barValue / barRange read pitchOf[mode] and the pitch range), the
			-- handle / undo / setLook write that same pitchOf[mode]
			local src = fs.readFile(CONTROLLER)
			expect.truthy(
				string.find(src, 'buildBar(look, 1, "aim", "Pitch", "Look height")', 1, true) ~= nil,
				"the Look bar is the Pitch aim bar"
			)
			local barValue = functionBody(src, "barValue")
			expect.truthy(
				string.find(barValue, "return pitchOf[mode]", 1, true) ~= nil,
				"bar reads pitchOf[mode]"
			)
			local setLook = functionBody(src, "setLook")
			expect.truthy(
				string.find(setLook, "pitchOf[mode] = BallPhysicsEditorModel.lookPitch(", 1, true) ~= nil,
				"setLook writes pitchOf[mode]"
			)
			expect.truthy(string.find(setLook, "dirty = true", 1, true) ~= nil, "setLook redraws")
			local setAim = functionBody(src, "setAim")
			expect.truthy(
				string.find(setAim, "setLook(value)", 1, true) ~= nil,
				"Advanced's Pitch bar = setLook"
			)
			local solveDrag = functionBody(src, "solveDrag")
			expect.truthy(
				string.find(solveDrag, "yaw, pitchOf[mode] = y, p", 1, true) ~= nil,
				"the ball handle writes pitchOf[mode]"
			)
			local sections = M.sections(false)
			expect.equal(sections.look, true, "simple panel: the look row")
			expect.equal(M.sections(true).look, true, "Advanced: the look row too")
			expect.truthy(string.find(src, "look = { look }", 1, true) ~= nil, "the look frame is a section")
		end
	)

	test(
		"T-146: no Tune request from a look change (mutation: a look change sending a TuneRequest is caught)",
		function()
			local src = fs.readFile(CONTROLLER)
			local setLook = functionBody(src, "setLook")
			expect.equal(sendsTune(setLook), nil, "setLook")
			-- the look row's button callbacks (Look bar = barAt -> setAim -> setLook, presets, Reset to default, compare)
			local from = string.find(src, "-- T-146: the look height, always shown", 1, true) :: number
			local to = string.find(src, "local aimHead = text(", from, true) :: number
			expect.truthy(from and to and to > from, "the look row's build block")
			local block = string.sub(src, from, to)
			expect.equal(sendsTune(block), nil, "look buttons")
			expect.truthy(
				string.find(block, "setLook(BallPhysicsEditorModel.presetPitch(name)", 1, true) ~= nil
			)
			-- R-183 (4): Reset to default goes through lookReset (stops a bar drag, then the mode's DefaultPitch), no request
			expect.truthy(string.find(block, "lookReset()", 1, true) ~= nil, "Reset to default -> lookReset")
			local lookReset = functionBody(src, "lookReset")
			expect.equal(sendsTune(lookReset), nil, "lookReset")
			local stop = string.find(lookReset, "dragging = nil", 1, true)
			local set = string.find(lookReset, "setLook(BallPhysicsEditorModel.defaultPitch(mode))", 1, true)
			expect.truthy(
				stop and set and stop < set,
				"lookReset: the bar drag stops before the default pitch is set"
			)
			local barAt = functionBody(src, "barAt")
			expect.truthy(
				string.find(barAt, 'if b.kind == "aim" then\n\t\tsetAim(b.key, v)', 1, true) ~= nil,
				"an aim bar drag goes to setAim only"
			)
			expect.equal(sendsTune(functionBody(src, "setAim")), nil, "setAim")
			-- the Studio bridge counts requests: request() bumps H.sent (the bridge's "look" returns the delta)
			expect.truthy(string.find(functionBody(src, "request"), "H.sent += 1", 1, true) ~= nil)
			-- mutation: a look change that also sends a request is caught by the same check
			local mutated = string.gsub(
				setLook,
				"dirty = true",
				'dirty = true\n\trequest({ path = "Spike.MaxSpeed", value = 1 })',
				1
			)
			expect.truthy(mutated ~= setLook, "mutation applied")
			expect.equal(sendsTune(mutated), "request(", "mutation caught")
			local viaSlider = string.gsub(block, "refresh%(%)", 'setSlider("Power", 1.2)\n\t\t\trefresh()', 1)
			expect.truthy(sendsTune(viaSlider) ~= nil, "a preset that moves a slider is caught")
		end
	)

	test(
		"T-146: compare lines = flight(demoShot(mode, yaw, pitch_i)) for each CompareLooks pitch, 3 modes",
		function()
			for _, mode in MODES do
				for _, shot in
					{
						{ yaw = 0, pitch = M.defaultPitch(mode), charge = 1 },
						{ yaw = 20, pitch = 10, charge = 0.6 },
						{ yaw = -35, pitch = -40, charge = 0.3 },
					} :: { BallPhysicsEdit.Shot }
				do
					local lines = M.compareFlights(mode, shot)
					expect.equal(compareMismatch(mode, shot, lines), nil)
				end
			end
			-- explicit list, clamped to the bar's range
			local lines = M.compareFlights("Spike", { yaw = 0, pitch = 0, charge = 1 }, { -500, 12 })
			expect.equal(#lines, 2)
			expect.equal(lines[1].pitch, -C.PitchDown)
			expect.equal(lines[2].pitch, 12)
			-- mutation: lines built at the main pitch (the look ignored) are caught
			local shot = { yaw = 0, pitch = M.defaultPitch("Spike"), charge = 1 }
			local wrong = M.compareFlights("Spike", shot, nil, function(mode: Mode, s: BallPhysicsEdit.Shot)
				return direct(mode, s.yaw, shot.pitch, s.charge)
			end)
			expect.truthy(compareMismatch("Spike", shot, wrong) ~= nil, "mutation caught")
		end
	)

	test(
		"T-146: after a physics change the compare lines follow it (live Tune layer), IN / OUT tint per line",
		function()
			for _, mode in MODES do
				local s = BallPhysicsEdit.sliders(mode)[1]
				local layer: { [string]: number } = {}
				for _, c in BallPhysicsEdit.changes(mode, s.key, math.min(s.max, 1.6)) do
					layer[c.path] = c.value
				end
				expect.truthy(next(layer) ~= nil, `{mode}: a change`)
				local shot = { yaw = 0, pitch = M.defaultPitch(mode), charge = 1 }
				local before = M.compareFlights(mode, shot)
				local after, mismatch = Tune.withOverrides(layer, function()
					local l = M.compareFlights(mode, shot)
					return l, compareMismatch(mode, shot, l)
				end)
				expect.equal(mismatch, nil, `{mode}: lines = the direct flights under the change`)
				local moved = false
				for i = 1, #after do
					if after[i].flight.landPos ~= before[i].flight.landPos then
						moved = true
					end
				end
				expect.truthy(moved, `{mode}: {s.key} x1.6 moves at least one compare line`)
			end
			-- both tints occur over the look range (a flat Spike lands in, a high Set from the back row flies out)
			local seen = { [true] = false, [false] = false }
			for _, mode in MODES do
				for _, cl in
					M.compareFlights(mode, { yaw = 0, pitch = 0, charge = 1 }, { -75, -30, 0, 30, 80 })
				do
					seen[cl.inCourt] = true
				end
			end
			expect.truthy(seen[true], "some look lands IN")
			expect.truthy(seen[false], "some look lands OUT")
		end
	)

	test("T-146: readout look line; yaw + is the demo player's left", function()
		expect.equal(M.lookText(0, -12), "Look: −12° down, straight ahead")
		expect.equal(M.lookText(20, 30), "Look: +30° up, 20° left")
		expect.equal(M.lookText(-15, 0), "Look: 0° level, 15° right")
		expect.equal(M.lookText(0.3, -0.4), "Look: 0° level, straight ahead", "rounded")
		expect.equal(M.lookText(0, 55.4), "Look: +55° up, straight ahead")
		-- facing +X (the demo player), the right vector is +Z; yaw + turns the aim toward -Z = left
		local right = CFrame.lookAt(Vector3.zero, Vector3.xAxis).RightVector
		expect.truthy(BallPhysicsEdit.aim(20, 0):Dot(right) < 0, "yaw + = left")
		expect.truthy(BallPhysicsEdit.aim(-20, 0):Dot(right) > 0, "yaw - = right")
		local src = fs.readFile(CONTROLLER)
		local refresh = functionBody(src, "refresh")
		expect.truthy(
			string.find(refresh, "BallPhysicsEditorModel.lookText(yaw, pitchOf[mode])", 1, true) ~= nil,
			"the readout shows the look"
		)
	end)
end

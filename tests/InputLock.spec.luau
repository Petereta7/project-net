--!strict
-- T-107: the test input lock. While locked, the human's real input (keys, mouse buttons; gameProcessed or not) produces
-- 0 actions and 0 sends through the same pipeline the controllers run (tests/InputSim: InputController's gate ->
-- ActionController / CharacterController decisions); the harness's injected input still works; unlock restores real
-- input. The mutation row runs a gate that only drops non-gameProcessed input and shows these rows catch it.
local InputGate = require("../src/shared/InputGate")
local Sim = require("./InputSim")
local expect = require("./expect")

type Input = Sim.Input

-- Effects that are an action / a send (everything the controllers do); IC lines are InputController's own notes.
local function actions(r: Sim.Result): { string }
	local out = {}
	for _, entry in r.log do
		if entry.src ~= "IC" then
			table.insert(out, string.format("%d %s %s", entry.frame, entry.src, entry.e))
		end
	end
	return out
end

local function count(r: Sim.Result, e: string): number
	local n = 0
	for _, entry in r.log do
		if entry.e == e then
			n += 1
		end
	end
	return n
end

-- The human's stray input during a test: Space, Q, F, LMB, RMB, 1 (press + release), each once plain and once
-- gameProcessed (a key the core scripts saw first, a click on a GUI button), on the ground, in the air and holding the
-- serve ball.
local STRAY_ACTIONS = { "Jump", "Dive", "SetForward", "PrimaryHit", "BumpStance", "Technique1" }
local function strayInputs(source: InputGate.Source?): { Input }
	local list: { Input } = {}
	local f = 10
	for _, gameProcessed in { false, true } do
		for _, action in STRAY_ACTIONS do
			table.insert(
				list,
				{ frame = f, action = action, down = true, source = source, gameProcessed = gameProcessed }
			)
			table.insert(list, {
				frame = f + 12,
				action = action,
				down = false,
				source = source,
				gameProcessed = gameProcessed,
			})
			f += 90 -- longer than a jump's air time, so each lands on the ground in the control
		end
	end
	return list
end

local function strayScenario(locked: boolean, gate: Sim.Gate?): Sim.Scenario
	local inputs = strayInputs(nil)
	local frames = inputs[#inputs].frame + 120
	return {
		frames = frames,
		holdingServe = { from = 0, to = 60 },
		inputLock = if locked then { from = 0, to = frames } else nil,
		gate = gate,
		inputs = inputs,
	}
end

-- Mutation: a lock that only drops input the game didn't process (gameProcessed presses still get through).
local function nonProcessedOnlyGate(
	locked: boolean,
	source: InputGate.Source,
	isPress: boolean,
	gameProcessed: boolean,
	textBoxFocused: boolean,
	_pointer: boolean?,
	_coreMenuOpen: boolean?
): boolean
	if source == "real" and locked and not gameProcessed then
		return false
	end
	return not (isPress and textBoxFocused)
end

return function(test)
	test(
		"T-107 InputGate: locked drops every real event, injected always passes, unlocked = old rule",
		function()
			for _, isPress in { true, false } do
				for _, gp in { false, true } do
					for _, focused in { false, true } do
						local label = string.format(
							"press %s gp %s focused %s",
							tostring(isPress),
							tostring(gp),
							tostring(focused)
						)
						expect.equal(
							InputGate.passes(true, "real", isPress, gp, focused),
							false,
							"locked real " .. label
						)
						expect.equal(
							InputGate.passes(true, "inject", isPress, gp, focused),
							true,
							"locked inject " .. label
						)
						expect.equal(
							InputGate.passes(false, "inject", isPress, gp, focused),
							true,
							"unlocked inject " .. label
						)
						expect.equal(
							InputGate.passes(false, "real", isPress, gp, focused),
							not (isPress and focused),
							"unlocked real " .. label
						)
					end
				end
			end
			expect.equal(
				InputGate.cameraFollowsRealInput(true),
				false,
				"camera ignores real input while locked"
			)
			expect.equal(InputGate.cameraFollowsRealInput(false), true, "camera follows real input unlocked")
		end
	)

	test("T-107 lock: the human's real presses (plain + gameProcessed) give 0 actions / 0 sends", function()
		local control = Sim.run(strayScenario(false))
		expect.truthy(#actions(control) >= 6, "control (unlocked) must act, got " .. #actions(control))
		expect.truthy(
			#control.jumps >= 1 and #control.dives >= 1,
			"control jumps and dives: " .. table.concat(actions(control), ", ")
		)
		local r = Sim.run(strayScenario(true))
		local got = actions(r)
		expect.equal(#got, 0, "locked: " .. table.concat(got, ", "))
		expect.equal(#r.jumps, 0, "no jump")
		expect.equal(#r.dives, 0, "no dive")
		expect.equal(count(r, "RealDropped"), #strayInputs(nil), "every real event dropped")
	end)

	test(
		"T-107 lock: injected input still works (Jump, Dive), stray real input around it changes nothing",
		function()
			local inputs: { Input } = {
				{ frame = 5, action = "Jump", down = true, source = "inject" },
				{ frame = 8, action = "Jump", down = false, gameProcessed = true }, -- the human lets go of Space
				{ frame = 9, action = "Dive", down = true }, -- the human taps Q mid-charge
				{ frame = 30, action = "Jump", down = false, source = "inject" },
				{ frame = 200, action = "Dive", down = true, source = "inject" },
				{ frame = 201, action = "Dive", down = false, source = "inject" },
			}
			local r = Sim.run({ frames = 320, inputLock = { from = 0, to = 320 }, inputs = inputs })
			expect.equal(#r.jumps, 1, "the injected jump launches")
			expect.equal(r.jumps[1], 30, "at the injected release")
			expect.equal(#r.dives, 1, "the injected dive")
			expect.equal(r.dives[1], 200, "at the injected press")
			expect.equal(count(r, "RealDropped"), 2, "both real events dropped")
		end
	)

	test("T-107 unlock restores real input", function()
		local inputs: { Input } = {
			{ frame = 10, action = "Jump", down = true }, -- locked: dropped
			{ frame = 20, action = "Jump", down = false },
			{ frame = 60, action = "Jump", down = true }, -- unlocked at 40
			{ frame = 80, action = "Jump", down = false },
		}
		local r = Sim.run({ frames = 200, inputLock = { from = 0, to = 40 }, inputs = inputs })
		expect.equal(#r.jumps, 1, "one jump, after the unlock")
		expect.equal(r.jumps[1], 80, "at the real release")
		expect.equal(count(r, "RealDropped"), 2, "the locked press + release")
	end)

	test(
		"T-107 lock edge: a real hold is released at the lock, nothing stays down, its later release is dropped",
		function()
			local inputs: { Input } = {
				{ frame = 5, action = "BumpStance", down = true }, -- the human holds RMB when the test starts
				{ frame = 50, action = "BumpStance", down = false },
			}
			local r = Sim.run({ frames = 80, inputLock = { from = 20, to = 80 }, inputs = inputs })
			expect.equal(r.blockHeldAt[19], true, "held before the lock")
			expect.equal(r.blockHeldAt[20] == true, false, "released at the lock")
			expect.equal(count(r, "LockRelease"), 1, "one lock release")
			expect.equal(count(r, "RealDropped"), 1, "the later real release dropped")
			-- an injected hold is kept across the lock edge
			local held = Sim.run({
				frames = 80,
				inputLock = { from = 20, to = 80 },
				inputs = { { frame = 5, action = "BumpStance", down = true, source = "inject" } },
			})
			expect.equal(held.blockHeldAt[60], true, "injected hold survives the lock")
			expect.equal(count(held, "LockRelease"), 0, "no release of an injected hold")
		end
	)

	test("T-107 mutation: a lock that only drops non-gameProcessed input fails the 0-actions row", function()
		local r = Sim.run(strayScenario(true, nonProcessedOnlyGate))
		expect.truthy(#actions(r) > 0, "the mutant gate must leak gameProcessed presses")
		expect.equal(count(r, "RealDropped"), #strayInputs(nil) // 2, "the mutant drops only the plain half")
	end)
end

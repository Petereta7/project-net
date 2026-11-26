--!strict
-- R-031: animation transitions around a touchdown (tests/AnimEdgeSim) — a jump released on / after the touchdown frame
-- gets exactly one Takeoff within one frame of its Jumping event and no Landing after it; both hook orders, both kinds
-- of previous flight, at 30 / 60 / 144 fps (T-079). Plus the pure helpers (PoseMath.localJumpEdge / landingShot).
local PoseMath = require("../src/shared/PoseMath")
local Sim = require("./AnimEdgeSim")
local expect = require("./expect")

local T = 30 -- the touchdown frame (≈ 0.5 s of air at every rate, T-079)

local function check(previous: "jump" | "fall", hook: "before" | "after", o: number)
	local r = Sim.run({
		frames = T + math.round(20 * Sim.FPS / 60),
		touchdown = T,
		release = T + o,
		previous = previous,
		hook = hook,
	})
	local where = string.format("%d fps / %s / hook %s / release %+d", Sim.FPS, previous, hook, o)
	local takeoffs = Sim.frames(r, "Takeoff", 1)
	local landings = Sim.frames(r, "Landing")
	if o < 0 then
		-- released in the air: no jump (T-072 e), one plain landing absorb on the touchdown frame
		expect.equal(#takeoffs, 0, where .. ": takeoffs")
		expect.equal(#landings, 1, where .. ": landings")
		expect.equal(landings[1], T, where .. ": landing frame")
		return
	end
	local release = T + o
	expect.equal(#takeoffs, 1, where .. ": takeoffs")
	expect.truthy(
		takeoffs[1] >= release and takeoffs[1] - release <= 1,
		where .. ": takeoff at " .. takeoffs[1]
	)
	expect.equal(
		#Sim.renderedFrames(r, "Landing", release),
		0,
		where .. ": Landing rendered after the release"
	)
	expect.equal(#Sim.frames(r, "Landing", release + 1), 0, where .. ": Landing after the release frame")
	if o >= 1 then
		-- it stood on the floor first: the landing absorb on the touchdown frame is right
		expect.equal(#landings, 1, where .. ": landings")
		expect.equal(landings[1], T, where .. ": landing frame")
	elseif hook == "before" then
		expect.equal(#landings, 0, where .. ": landings (the take-off replaces it)")
	end
end

return function(test)
	for _, previous in { "jump", "fall" } :: { "jump" | "fall" } do
		for _, hook in { "before", "after" } :: { "before" | "after" } do
			test(
				string.format(
					"R-031 Jump release x Landed (%s, hook %s) -3 … +3 @30/60/144 fps",
					previous,
					hook
				),
				function()
					for _, fps in { 30, 60, 144 } do -- T-079 class F
						Sim.setFps(fps)
						T = math.round(30 * fps / 60)
						for o = -3, 3 do
							check(previous, hook, o)
						end
					end
					Sim.setFps(60)
					T = 30
				end
			)
		end
	end

	test("R-031 localJumpEdge", function()
		-- airborne with the last jump's shot, floor grounded now: settle the landing, then take off
		local landed, takeoff = PoseMath.localJumpEdge(true, true, false)
		expect.truthy(landed and takeoff)
		landed, takeoff = PoseMath.localJumpEdge(true, false, false)
		expect.truthy(landed and takeoff, "walk-off fall")
		-- on the floor, no shot: a plain take-off
		landed, takeoff = PoseMath.localJumpEdge(false, false, false)
		expect.truthy(not landed and takeoff)
		-- a stray Jumping in the air while this jump's take-off runs: nothing
		landed, takeoff = PoseMath.localJumpEdge(true, true, true)
		expect.truthy(not landed and not takeoff)
	end)

	test("R-031 landingShot", function()
		-- take-off started after the previous step (released on this touchdown): no Landing, keep the jump
		local shot, here = PoseMath.landingShot(1.01, 1.0, 0, 1.02, 0.2, false)
		expect.equal(shot, nil)
		expect.equal(here, true)
		-- the last jump's take-off (long ago): Landing / BlockLanding
		shot, here = PoseMath.landingShot(0.1, 1.0, 0.2, 1.02, 0.2, false)
		expect.equal(shot, "Landing")
		expect.equal(here, false)
		shot = PoseMath.landingShot(nil, 1.0, 0.2, 1.02, 0.2, true)
		expect.equal(shot, "BlockLanding")
		-- an airborne-edge take-off stamped with the previous step's own time is the last jump (strict)
		shot, here = PoseMath.landingShot(1.0, 1.0, 1.0, 1.02, 0.01, false)
		expect.equal(shot, "Landing")
		expect.equal(here, false)
		-- a short hop: no absorb
		shot = PoseMath.landingShot(nil, 1.0, 0.95, 1.02, 0.2, false)
		expect.equal(shot, nil)
	end)

	test("R-031 jumpEdgeStep: a remote 1-step flight still clears jumpShot", function()
		local e = PoseMath.newJumpEdge()
		local s = PoseMath.jumpEdgeStep(e, true, 1.0, 50, 1, 0.2)
		expect.equal(s, "Takeoff")
		s = PoseMath.jumpEdgeStep(e, false, 1.1, 0, 1, 0.2)
		expect.equal(s, nil)
		expect.equal(e.jumpShot, false)
		s = PoseMath.jumpEdgeStep(e, true, 1.2, 50, 1, 0.2)
		expect.equal(s, "Takeoff", "the next remote jump gets its take-off")
	end)
end

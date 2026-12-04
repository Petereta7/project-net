--!strict
-- T-173 part 1 (Bot.AimTurn, A-165 option 2 / A-179): an attacking bot's body turns from its task facing toward its
-- committed aim (BotBrain.aimTurnFacing), through BotDriver's attack-facing writes (ground, rest, air).
--   * table rows (MaxDeg 30, Rate 300): no commit / aim along the facing / before the commit / zero or NaN aim -> the
--     facing itself; 20 deg off at dt 0 / 1/30 / 1/15 / 0.2 -> 0 / 10 / 20 / 20; 50 deg -> 30 (15 at 0.05, 30 at
--     0.1); -50 -> -30 (mirror); flag 0 -> the facing for every row. The yaw is read back as the angle between result
--     and base and the sign of base:Cross(result).Y against base:Cross(aim).Y (rotateYaw's sign not hard-coded);
--   * driver rows: a hitter stepped through commit -> contact at 30 / 60 / 144 fps, airborne and on the ground: the
--     facing at the shared instants 1/6 and 1/3 s agrees within 1e-9 (class F); after the task changes (new base
--     task in the air / on the ground, a dive) the first step gives the new task's facing (class D); the autopiloted
--     human slot (no body: Autopilot.lookAt) is the same at flag 1 as at flag 0;
--   * rest re-face (Architect nit 4:59 AM Dec 4): a turned hitter whose task ends (task nil: rally over) or that goes
--     passive faces its unturned facing on the first step, on each path (rest / full ground step / air); flag 0 never
--     remembers a facing (aimBase nil) and leaves the facing alone. Manual mutation: unturn as a no-op -> these rows fail;
--   * mutations (BotBrain._aimTurnMutantForTests): "frames" (rate x frames at 60 fps instead of x seconds) -> the
--     fps row fails; "noclamp" -> the 50 deg row fails.

local Autopilot = require("../src/shared/Autopilot")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y
local SIDE = 1
local BASE = BotBrain.netFacing(SIDE)
local ON = { ["Bot.AimTurn"] = 1, ["Bot.AimTurnMaxDeg"] = 30, ["Bot.AimTurnRate"] = 300 }
local OFF = { ["Bot.AimTurn"] = 0, ["Bot.AimTurnMaxDeg"] = 30, ["Bot.AimTurnRate"] = 300 }

-- a spike aim `deg` off the facing (pitched down: only the flat part counts)
local function aimOff(deg: number): Vector3
	local flat = TouchMath.rotateYaw(BASE, deg)
	return (flat - Vector3.yAxis * 0.4).Unit
end

local function commitOf(at: number, aim: Vector3): BotBrain.AimCommit
	return { at = at, version = 1, aim = aim, yaw = 0 }
end

-- the signed yaw (deg) from base to v: + on the side of base that aimOff(+1) lies on (rotateYaw's sign not hard-coded)
local function signedYaw(v: Vector3, _aim: Vector3): number
	local a = math.deg(math.acos(math.clamp(BASE:Dot(v), -1, 1)))
	if a < 1e-9 then
		return 0
	end
	local same = (BASE:Cross(v).Y > 0) == (BASE:Cross(aimOff(1)).Y > 0)
	return if same then a else -a
end

local function attackTask(goal: Vector3): Task
	return { kind = "attack", goal = goal, goalAt = 0, facing = BASE, pressKind = "Spike", contactAt = 1 }
end

local function newBody(pos: Vector3): Body
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BASE,
		side = SIDE,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	}
end

local function adapter(): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return 100
		end,
		stamina = function(_dt: number, _g: number, _s: boolean) end,
		jumpCharge = function(c: number, _g: number): number
			return c
		end,
		diveAllowed = function(_g: number): boolean
			return true
		end,
		takeoff = function(_g: number, _i: BotDriver.Takeoff) end,
		landed = function(_air: BotDriver.Air, _h: boolean, _g: number) end,
		grounded = function(_g: number) end,
		dove = function(_g: number, _p: boolean) end,
		toss = function(_t: Task, _g: number) end,
		pressAllowed = function(_t: Task, _k: string, _g: number): boolean
			return true
		end,
		pressed = function(_k: string, _g: number) end,
		pressExpired = function(_k: string) end,
		finish = function(_g: number) end,
	}
end

local START = Vector3.new(3, STAND, 4)

-- a hitter with commit at `at` (aim 50 deg off), stepped at `fps` from 0 to 1/3 s; airborne (a long spike arc) or
-- standing. Returns the facings at the shared instants 1/6 and 1/3 and the body.
local function run(fps: number, airborne: boolean, at: number): (Vector3, Vector3, Body)
	local b = newBody(START)
	local task = attackTask(START)
	task.aimCommit = commitOf(at, aimOff(50))
	b.task = task
	if airborne then
		b.air =
			{ t0 = 0, start = START, hvel = Vector3.zero, vy0 = 30, landAt = 3, block = false, spike = true }
	end
	local a = adapter()
	local f6, f3 = BASE, BASE
	for i = 1, fps // 3 do
		BotDriver.stepBody(b, a, (i - 1) / fps, i / fps)
		if i * 6 == fps then
			f6 = b.facing
		end
	end
	f3 = b.facing
	return f6, f3, b
end

local function near(a: Vector3, b: Vector3, tol: number): boolean
	return (a - b).Magnitude <= tol
end

return function(test)
	test(
		"T-173: Config / TuneList (flag 0 MEASURED, MaxDeg 15 after the narrowing round, Rate 300)",
		function()
			expect.equal(Config.Bot.AimTurn, 0)
			expect.equal(Config.Bot.AimTurnMaxDeg, 15)
			expect.equal(Config.Bot.AimTurnRate, 300)
			for _, k in { "Bot.AimTurn", "Bot.AimTurnMaxDeg", "Bot.AimTurnRate" } do
				expect.truthy(Tune.isListed(k), k)
			end
		end
	)

	test("T-173: aimTurnFacing table rows (and flag 0 = the facing for every row)", function()
		-- { aim deg off (nil = no commit), g - commit.at, expected yaw }
		local rows: { { any } } = {
			{ nil, 0.2, 0 },
			{ 0, 0.2, 0 },
			{ 20, 0, 0 },
			{ 20, 1 / 30, 10 },
			{ 20, 1 / 15, 20 },
			{ 20, 0.2, 20 },
			{ 50, 0.05, 15 },
			{ 50, 0.1, 30 },
			{ 50, 0.2, 30 },
			{ -50, 0.2, -30 },
			{ -50, 0.05, -15 },
			{ 50, -0.05, 0 }, -- g before the commit
		}
		for _, r in rows do
			local deg, dt, want = r[1] :: number?, r[2] :: number, r[3] :: number
			local aim = if deg then aimOff(deg) else BASE
			local commit = if deg then commitOf(5, aim) else nil
			local got = Tune.withOverrides(ON, BotBrain.aimTurnFacing, BASE, commit, 5 + dt)
			local label = `aim {deg} dt {dt}`
			expect.near(signedYaw(got, aim), want, 1e-4, label) -- Vector3 is float32
			expect.near(got.Magnitude, 1, 1e-6, label)
			expect.equal(got.Y, 0, label)
			if want ~= 0 then
				expect.truthy(
					(BASE:Cross(got).Y > 0) == (BASE:Cross(aim).Y > 0),
					label .. ": turns toward the aim"
				)
			end
			if want == 0 then
				expect.truthy(got == BASE, label .. ": the facing itself")
			end
			local off = Tune.withOverrides(OFF, BotBrain.aimTurnFacing, BASE, commit, 5 + dt)
			expect.truthy(off == BASE, label .. ": flag 0")
		end
		-- zero / NaN / vertical aim -> the facing itself
		for _, aim in { Vector3.zero, Vector3.new(0 / 0, 0, 0 / 0), Vector3.yAxis } do
			local got = Tune.withOverrides(ON, BotBrain.aimTurnFacing, BASE, commitOf(0, aim), 1)
			expect.truthy(got == BASE, `aim {aim}`)
		end
	end)

	test("T-173: driver rows, 30 / 60 / 144 fps, airborne and standing (class F)", function()
		for _, airborne in { true, false } do
			local f6s, f3s = {}, {}
			for _, fps in { 30, 60, 144 } do
				local f6, f3 = Tune.withOverrides(ON, run, fps, airborne, 0.1)
				table.insert(f6s, f6)
				table.insert(f3s, f3)
				-- 1/6 s: (1/6 - 0.1) x 300 = 20 deg; 1/3 s: the 30 deg clamp
				expect.near(signedYaw(f6, aimOff(50)), 20, 1e-4, `fps {fps} air {airborne} at 1/6`)
				expect.near(signedYaw(f3, aimOff(50)), 30, 1e-4, `fps {fps} air {airborne} at 1/3`)
				-- flag 0: the task's facing, bit for bit
				local o6, o3 = Tune.withOverrides(OFF, run, fps, airborne, 0.1)
				expect.truthy(o6 == BASE and o3 == BASE, `flag 0 fps {fps} air {airborne}`)
			end
			for i = 2, 3 do
				expect.truthy(near(f6s[i], f6s[1], 1e-9), `air {airborne}: 1/6 s fps row {i}`)
				expect.truthy(near(f3s[i], f3s[1], 1e-9), `air {airborne}: 1/3 s fps row {i}`)
			end
		end
	end)

	test("T-173: the first step after the task changes gives the new task's facing (class D)", function()
		Tune.withOverrides(ON, function()
			for _, airborne in { true, false } do
				local _, f3, b = run(60, airborne, 0.1)
				expect.truthy(signedYaw(f3, aimOff(50)) > 29, "turned first")
				local other = TouchMath.rotateYaw(BASE, -7)
				b.task = { kind = "base", goal = b.pos, goalAt = 1 / 3, facing = other }
				BotDriver.stepBody(b, adapter(), 1 / 3, 1 / 3 + 1 / 60)
				expect.truthy(near(b.facing, other, 1e-12), `new base task, air {airborne}`)
				expect.truthy(b.aimBase == nil, `air {airborne}: unmarked`)
			end
			-- a dive from a turned standing hitter faces the dive
			local _, _, b = run(60, false, 0.1)
			local dir = TouchMath.rotateYaw(BASE, 80)
			b.task = {
				kind = "base",
				goal = b.pos,
				goalAt = 1 / 3,
				facing = BASE,
				diveAt = 1 / 3 + 0.005,
				diveDir = dir,
			}
			BotDriver.stepBody(b, adapter(), 1 / 3, 1 / 3 + 1 / 60)
			expect.truthy(b.dive ~= nil, "dove")
			expect.truthy(b.facing == dir, "dive facing")
			-- a turned airborne hitter whose commit is cleared (no commit) on another attack task: that task's facing
			local _, _, c = run(60, true, 0.1)
			c.task = attackTask(START)
			BotDriver.stepBody(c, adapter(), 1 / 3, 1 / 3 + 1 / 60)
			expect.truthy(c.facing == BASE, "new attack task, no commit")
		end)
	end)

	test(
		"T-173: a turned hitter with no task (rally over / passive) faces its unturned facing again (class D)",
		function()
			-- { label, airborne, how the task ends }
			local rows: { { any } } = {
				{ "rest, task nil", false, "nil" },
				{ "rest, passive", false, "passive" },
				{ "full ground step, task nil", false, "low" },
				{ "air, task nil", true, "nil" },
				{ "air, passive", true, "passive" },
			}
			for _, r in rows do
				local label, airborne, how = r[1] :: string, r[2] :: boolean, r[3] :: string
				Tune.withOverrides(ON, function()
					local _, f3, b = run(60, airborne, 0.1)
					expect.truthy(signedYaw(f3, aimOff(50)) > 29, label .. ": turned first")
					expect.truthy(b.aimBase == BASE, label .. ": remembers the unturned facing")
					if how == "passive" then
						b.passive = true
					else
						b.task = nil
					end
					if how == "low" then
						b.pos = Vector3.new(b.pos.X, STAND - 0.5, b.pos.Z) -- off the standing height: the full ground step
						expect.truthy(not BotDriver.atRest(b), label .. ": not the rest path")
					end
					BotDriver.stepBody(b, adapter(), 1 / 3, 1 / 3 + 1 / 60)
					expect.truthy(b.facing == BASE, label .. ": the unturned facing")
					expect.truthy(b.aimBase == nil, label .. ": unmarked")
				end)
				-- flag 0: nothing remembered, the facing untouched
				Tune.withOverrides(OFF, function()
					local _, f3, b = run(60, airborne, 0.1)
					expect.truthy(
						f3 == BASE and b.aimBase == nil,
						label .. ": flag 0 never turns or remembers"
					)
					local odd = TouchMath.rotateYaw(BASE, 11)
					b.facing = odd
					if how == "passive" then
						b.passive = true
					else
						b.task = nil
					end
					if how == "low" then
						b.pos = Vector3.new(b.pos.X, STAND - 0.5, b.pos.Z)
					end
					BotDriver.stepBody(b, adapter(), 1 / 3, 1 / 3 + 1 / 60)
					expect.truthy(b.facing == odd and b.aimBase == nil, label .. ": flag 0 leaves the facing")
				end)
			end
		end
	)

	test("T-173: the autopiloted human slot (no body) looks the same at flag 1 as at flag 0", function()
		local task = attackTask(START)
		task.aimCommit = commitOf(0.1, aimOff(50))
		local wire = Autopilot.withAim(task, aimOff(50), 0.1)
		for _, now in { 0, 0.05, 0.1, 0.15, 0.3 } do
			local on = Tune.withOverrides(ON, Autopilot.lookAt, wire, now)
			local off = Tune.withOverrides(OFF, Autopilot.lookAt, wire, now)
			expect.truthy(on == off, `now {now}`)
		end
	end)

	test("T-173 mutations: rate x frames fails the fps row; no clamp fails the 50 deg row", function()
		local ok, err = pcall(function()
			BotBrain._aimTurnMutantForTests = "frames"
			local a30 = Tune.withOverrides(ON, run, 30, true, 0.1)
			local a144 = Tune.withOverrides(ON, run, 144, true, 0.1)
			BotBrain._aimTurnMutantForTests = nil
			expect.truthy(not near(a30, a144, 1e-9), "frames mutant: 30 vs 144 fps disagree")
			BotBrain._aimTurnMutantForTests = "noclamp"
			local got = Tune.withOverrides(ON, BotBrain.aimTurnFacing, BASE, commitOf(0, aimOff(50)), 0.2)
			BotBrain._aimTurnMutantForTests = nil
			expect.truthy(math.abs(signedYaw(got, aimOff(50)) - 30) > 1, "noclamp mutant: not 30")
		end)
		BotBrain._aimTurnMutantForTests = nil
		if not ok then
			error(err, 0)
		end
	end)
end

--!strict
-- T-253 part B slice 3: run a spec's named rows on the bots' jump before T-253 (the old rules the sim and the bots
-- planned with up to bfbf7249): the binary standing / running height pairs (JumpMath.chargedLaunchHeight: running
-- RunMin 9 / RunMax 14.8 on Jump.RunFloatGravityCut, standing 7 / 13), jump stamina JumpCost 8 + JumpChargeCost 4 x
-- charge with the charge cut to the affordable one (Stamina.spendForJump), no drain on a long hold (min(charge,
-- held / ChargeTime)) and no lockout. Those rows replay scenes found on the old jump (a seed's match, a block read, a
-- run-or-stand choice); on T-253's jump (press-speed bonus 1.627 at sprint, 9 + bonus stamina, drain, 1 s lockout) the
-- scene is a different rally, so the logic it checks would go unchecked. Their live twins (the same finder on
-- today's rules) come in T-253 B's report commit. The old rules are swapped in on the module tables (BotBrain.cut /
-- launchVy / jumpCost / payJump, BotDriver.heldCharge / lockoutJumpAt) for the row's duration, as tests/HitPre244
-- swaps the stance. Usage, like tests/HitPre244 (composable with it):
--   `test = require("./JumpPre253")(test, { "row name", ... })`. A listed name the spec never registers fails this
-- helper's own row.
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local OLD = {
	cut = function(running: boolean?): number
		return if running then Tune.get("Jump.RunFloatGravityCut") else Tune.get("Jump.FloatGravityCut")
	end,
	launchVy = function(charge: number, running: boolean): number
		local h = JumpMath.chargedLaunchHeight(
			charge,
			running,
			BotBrain.jumpHeights(),
			BotBrain.G,
			BotBrain.window(running),
			BotBrain.cut(running)
		)
		return math.sqrt(2 * BotBrain.G * math.max(h, 0))
	end,
	jumpCost = function(charge: number): number
		return Config.Stamina.JumpCost + Config.Stamina.JumpChargeCost * math.clamp(charge, 0, 1)
	end,
	payJump = function(s: Stamina.State, charge: number, g: number, mult: number): number
		return Stamina.spendForJump(s, charge, g, mult)
	end,
	heldCharge = function(charge: number, held: number, chargeTime: number): (number, boolean, boolean)
		return math.min(charge, held / chargeTime + 1e-9), false, false
	end,
	lockoutJumpAt = function(jumpAt: number, _lastT0: number?): number
		return jumpAt
	end,
}

local function withOldJump(fn: (...any) -> ...any, ...: any): ...any
	local bb, bd = BotBrain :: any, BotDriver :: any
	local saved = {
		cut = bb.cut,
		launchVy = bb.launchVy,
		jumpCost = bb.jumpCost,
		payJump = bb.payJump,
		heldCharge = bd.heldCharge,
		lockoutJumpAt = bd.lockoutJumpAt,
	}
	bb.cut, bb.launchVy, bb.jumpCost, bb.payJump = OLD.cut, OLD.launchVy, OLD.jumpCost, OLD.payJump
	bd.heldCharge, bd.lockoutJumpAt = OLD.heldCharge, OLD.lockoutJumpAt
	local res = table.pack(pcall(fn, ...))
	bb.cut, bb.launchVy, bb.jumpCost, bb.payJump = saved.cut, saved.launchVy, saved.jumpCost, saved.payJump
	bd.heldCharge, bd.lockoutJumpAt = saved.heldCharge, saved.lockoutJumpAt
	if not res[1] then
		error(res[2], 0)
	end
	return table.unpack(res, 2, res.n)
end

local function wrap(test: TestFn, names: { string }): TestFn
	local seen: { [string]: boolean } = {}
	for _, n in names do
		seen[n] = false
	end
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			test(name, function(...)
				return withOldJump(fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-253 B: every JumpPre253 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `JumpPre253 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end

return wrap

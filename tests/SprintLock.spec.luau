--!strict
-- R-134: CharacterController's stamina mirror.
--   1. The sprint lock is set only while Shift (Sprint) is held at the reading (Stamina.sprintLocks), so a 0 reached by
--      a dive or a jump with Shift up doesn't eat the next Shift press. Only a Sprint release clears it.
--   2. The jump cap and the sprint gate read the predicted stamina (Stamina.predict from the last payload), not the
--      payload itself.
--   3. A refused dive gives back lastSpendAt (DiveMath.spendAfterRefusal), so the regen delay isn't predicted from a
--      spend the server never made.
--   4. CharacterController:DropAll (lunge, dive, charge) runs from SpectatorController and on a practice-mode change.
-- Real Config: SprintCostPerSecond 12.3, RegenPerSecond 6.1, RegenDelay 0.3, DiveCost 15, JumpCost 8, JumpChargeCost 4.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local Stamina = require("../src/shared/Stamina")
local expect = require("./expect")

local C = Config.Stamina
local SPRINT = C.SprintCostPerSecond

-- The sprint gate of CharacterController.update (moving, no recharge, no stance).
local function sprints(locked: boolean, stamina: number, shift: boolean): boolean
	return shift and not locked and stamina > 0
end

-- A frame-by-frame model of the lock: each frame reads the predicted stamina with the Shift state (update), a payload
-- (if any) reads its stamina + sprinting flag, and a Shift release clears the lock (InputController.Changed).
type Frame = { stamina: number, shift: boolean, payload: { stamina: number, sprinting: boolean }? }
local function run(frames: { Frame }, lockFn: (boolean, number, boolean, boolean) -> boolean): { boolean }
	local locked = false
	local prevShift = false
	local out = {}
	for _, f in frames do
		if prevShift and not f.shift then
			locked = false
		end
		prevShift = f.shift
		if f.payload then
			locked = lockFn(locked, f.payload.stamina, f.payload.sprinting, f.shift)
		end
		locked = lockFn(locked, f.stamina, false, f.shift)
		table.insert(out, sprints(locked, f.stamina, f.shift))
	end
	return out
end

-- The pre-R-134 lock: any 0 payload without sprinting locks, whatever Shift does.
local function oldLock(locked: boolean, stamina: number, sprintingThere: boolean, _held: boolean): boolean
	return locked or (stamina <= 0 and not sprintingThere)
end

local function diveToZeroThenShift(): { Frame }
	return {
		{ stamina = 10, shift = false },
		{ stamina = 0, shift = false, payload = { stamina = 0, sprinting = false } }, -- the dive spent the rest
		{ stamina = 2, shift = false, payload = { stamina = 2, sprinting = false } }, -- regen
		{ stamina = 2.1, shift = true }, -- Shift down
		{ stamina = 2.0, shift = true },
	}
end

local function shiftHeldToZero(): { Frame }
	return {
		{ stamina = 1, shift = true },
		{ stamina = 0, shift = true }, -- our prediction reaches 0
		{ stamina = 0, shift = true, payload = { stamina = 0, sprinting = false } },
		{ stamina = 3, shift = true, payload = { stamina = 3, sprinting = false } }, -- regen, Shift still held
		{ stamina = 3.1, shift = false }, -- released
		{ stamina = 3.2, shift = true }, -- pressed again
	}
end

local function src(path: string): string
	return (string.gsub(fs.readFile(path), "\r", ""))
end

return function(test)
	test("Stamina.sprintLocks table", function()
		local rows: { { any } } = {
			-- name, locked, stamina, sprintingThere, held, expected
			{ "0, Shift up -> no lock", false, 0, false, false, false },
			{ "0, Shift held -> lock", false, 0, false, true, true },
			{ "0, Shift held, payload still sprinting -> no lock yet", false, 0, true, true, false },
			{ "above 0, Shift held -> no lock", false, 0.01, false, true, false },
			{ "locked stays locked (Shift up)", true, 50, false, false, true },
			{ "locked stays locked (Shift held)", true, 50, false, true, true },
		}
		for _, r in rows do
			expect.equal(Stamina.sprintLocks(r[2], r[3], r[4], r[5]), r[6], r[1])
		end
	end)

	test("dive to 0 with Shift up, regen, Shift down -> sprints", function()
		local got = run(diveToZeroThenShift(), Stamina.sprintLocks)
		expect.equal(got[4], true, "first Shift frame sprints")
		expect.equal(got[5], true, "keeps sprinting")
	end)

	test("Shift held to 0 -> locked until released and pressed again", function()
		local got = run(shiftHeldToZero(), Stamina.sprintLocks)
		expect.equal(got[1], true, "sprinting at 1")
		expect.equal(got[2], false, "0: stops")
		expect.equal(got[4], false, "regen with Shift still held: locked")
		expect.equal(got[5], false, "released")
		expect.equal(got[6], true, "pressed again: sprints")
	end)

	test("mutation: the old lock (Shift ignored) -> the dive row is red, the held row is not", function()
		local dive = run(diveToZeroThenShift(), oldLock)
		expect.equal(dive[4], false, "the old lock eats the Shift press")
		local held = run(shiftHeldToZero(), oldLock)
		expect.equal(held[4], false)
		expect.equal(held[6], true)
	end)

	test("jump cap from the predicted stamina: payload 10, sprint 0.3 s, then a jump", function()
		local since = 100
		local now = since + 0.3
		local predicted = Stamina.predict(10, "sprint", since, now, -math.huge, SPRINT)
		expect.near(predicted, 10 - SPRINT * 0.3, 1e-9)
		local fromPayload = Stamina.affordableJumpCharge(10)
		local fromPredicted = Stamina.affordableJumpCharge(predicted)
		expect.truthy(fromPredicted < fromPayload, `{fromPredicted} < {fromPayload}`)
		-- the server charges from the real value at the jump: the predicted cap never asks more than it pays for
		local s = Stamina.new(0)
		s.value = predicted
		local paid = Stamina.spendForJump(s, fromPredicted, now)
		expect.truthy(paid <= predicted + 1e-9)
	end)

	test(
		"sprint gate from the predicted stamina: payload 2 then 0.3 s of sprint -> stops before the next payload",
		function()
			local predicted = Stamina.predict(2, "sprint", 100, 100.3, -math.huge, SPRINT)
			expect.equal(predicted, 0)
			expect.equal(sprints(false, predicted, true), false, "predicted gate stops")
			expect.equal(sprints(false, 2, true), true, "the stale payload would keep sprinting (mutation)")
		end
	)

	test("DiveMath.spendAfterRefusal table", function()
		local rows: { { any } } = {
			-- name, lastSpendAt, diveAt, before, expected
			{ "refused dive -> before", 50, 50, 40, 40 },
			{ "no earlier spend -> -inf", 50, 50, -math.huge, -math.huge },
			{ "a later spend (jump after the dive) stays", 50.2, 50, 40, 50.2 },
		}
		for _, r in rows do
			expect.equal(DiveMath.spendAfterRefusal(r[2], r[3], r[4], -math.huge), r[5], r[1])
		end
	end)

	test("refused dive: the predicted regen matches the server's after the refusal", function()
		-- a spend at 40, stamina 30; dive claimed at 50 (stamina 30 -> 15 predicted), refused; the payload re-syncs 30 at 50.1
		local before = 40
		local diveAt = 50
		local regenFrom = DiveMath.spendAfterRefusal(diveAt, diveAt, before, -math.huge) + C.RegenDelay
		local client = Stamina.predict(30, "idle", 50.1, 50.4, regenFrom, SPRINT)
		local server = Stamina.predict(30, "idle", 50.1, 50.4, before + C.RegenDelay, SPRINT)
		expect.near(client, server, 1e-9)
		expect.near(client, 30 + C.RegenPerSecond * 0.3, 1e-9)
		-- mutation: lastSpendAt left at diveAt -> no regen predicted for RegenDelay
		local stale = Stamina.predict(30, "idle", 50.1, 50.4, diveAt + C.RegenDelay, SPRINT)
		expect.truthy(math.abs(stale - server) > 1, "the mutation drifts")
	end)

	test(
		"wiring: CharacterController reads the prediction, restores lastSpendAt, DropAll from Spectator + practice",
		function()
			local cc = src("src/client/Controllers/CharacterController.luau")
			-- T-253 part B: the jump's cost / bonus cap comes from Stamina.jumpSpend on the predicted stamina (was T-012's
			-- affordableJumpCharge(predictStamina() / mult) charge cap)
			expect.truthy(
				string.find(
					cc,
					"predictStamina(), -- R-134: the predicted stamina, not the stale payload",
					1,
					true
				) ~= nil,
				"jump cost from the prediction"
			)
			expect.equal(
				string.find(cc, "affordableJumpCharge(serverStamina", 1, true),
				nil,
				"no stale jump cap"
			)
			expect.truthy(string.find(cc, "and stamina > 0 -- R-134", 1, true) ~= nil, "sprint gate")
			expect.equal(string.find(cc, "and serverStamina > 0", 1, true), nil, "no stale sprint gate")
			expect.truthy(
				string.find(cc, "diveSpendBefore = lastSpendAt", 1, true) ~= nil,
				"dive keeps the old spend"
			)
			expect.truthy(
				string.find(
					cc,
					"lastSpendAt = DiveMath.spendAfterRefusal(lastSpendAt, diveAt, diveSpendBefore",
					1,
					true
				) ~= nil,
				"refusal restores it"
			)
			local n = 0
			for _ in string.gmatch(cc, "Stamina%.sprintLocks%(") do
				n += 1
			end
			expect.equal(n, 2, "lock from the frame prediction and the payload")
			expect.equal(string.find(cc, "sprintLocked = true", 1, true), nil, "no unconditional lock")
			local dropAll = string.match(cc, "function CharacterController:DropAll%(%)(.-)\nend") or ""
			for _, name in
				{
					"charging = false",
					"jumpPending = false",
					"endLunge(h)",
					"endDive(h)",
					"diveClaimedAt = nil",
				}
			do
				expect.truthy(string.find(dropAll, name, 1, true) ~= nil, name)
			end
			expect.truthy(
				string.find(
					cc,
					"GetAttributeChangedSignal(PracticeMath.MODE_ATTRIBUTE):Connect(function()\n\t\tCharacterController:DropAll()",
					1,
					true
				) ~= nil,
				"practice-mode change"
			)
			local sc = src("src/client/Controllers/SpectatorController.luau")
			local ai = string.find(sc, "ActionController:DropAll()", 1, true)
			local ci = string.find(sc, "CharacterController:DropAll()", 1, true)
			expect.truthy(ai ~= nil and ci ~= nil and ci > ai, "Spectator drops both")
		end
	)
end

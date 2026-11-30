--!strict
-- R-133: a forced Jump release (R-115: InputController made it — the menu opening, the Spectator role, a window focus
-- loss, the input lock, a rebind) never launches the charged jump: no take-off, no jumpCharge sent, no stamina predicted.
-- A real release still jumps; a real release held back by a Stillpoint freeze still jumps at the unfreeze (T-067), a
-- forced one held back the same way does not.
--
-- Harness = CharacterController's jump path as a frame loop: the Jump press at frame 0 can't charge yet (Recharge held,
-- InputLogic.jumpMayCharge false), so it goes pending; Recharge goes up at frame S and the charge starts that frame
-- (InputLogic.jumpResumes, update()); the tested release lands at frame S + k (input events run before update() in a
-- frame). On the release: jumpPending = false and InputLogic.jumpRelease(tag == "forced", charging) — "jump" sends the
-- charge (Stamina.jumpCost) and takes off, anything else drops the charge. A freeze row holds update() and the release
-- from 2 frames before the release to 2 frames after it; the release is delivered at the unfreeze with its kind.
-- Rows: 5 forced sources x {direct, freeze-delivered} x k = -3..+3 x {30, 60, 144} fps; real and real-deferred rows;
-- the helper's table; mutation (ignore the tag) -> the forced rows jump; source wiring.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local Stamina = require("../src/shared/Stamina")
local expect = require("./expect")

type Decide = (isForced: boolean, charging: boolean) -> "jump" | "cancel" | "none"
type Kind = "forced" | "real" | "deferred" | "forcedDeferred"
type Out = { takeoffs: number, sent: number, stamina: number, chargingAfter: boolean, pendingAfter: boolean }

local SOURCES = { "menu", "Spectator", "focus loss", "input lock", "SetBindings" }
local START = Config.Stamina.Max

local function run(kind: Kind, k: number, fps: number, decide: Decide?): Out
	local dt = 1 / fps
	local jumpRelease: Decide = decide or InputLogic.jumpRelease
	local S = 6 -- Recharge goes up -> the pending charge starts
	local releaseFrame = S + k
	local deferred = kind == "deferred" or kind == "forcedDeferred"
	local freezeFrom = releaseFrame - 2
	local deliverFrame = if deferred then releaseFrame + 2 else releaseFrame
	local tag = if kind == "forced" or kind == "forcedDeferred" then "forced" else nil
	local jumpDown, recharging = false, true
	local charging, jumpPending, chargeStart = false, false, 0
	local out: Out = { takeoffs = 0, sent = 0, stamina = START, chargingAfter = false, pendingAfter = false }
	for f = 0, deliverFrame + math.ceil(1 / dt) do
		local t = f * dt
		local frozen = deferred and f >= freezeFrom and f < deliverFrame
		-- input events
		if f == 0 then
			jumpDown = true
			if InputLogic.jumpMayCharge(true, false, recharging, false) then
				charging, chargeStart = true, t
			else
				jumpPending = true
			end
		end
		if f == S then
			recharging = false
		end
		if f == releaseFrame then
			jumpDown = false -- the action is up from here (InputController's held set); a freeze only delays the event
		end
		if f == deliverFrame then
			jumpPending = false
			if jumpRelease(tag == "forced", charging) == "jump" then
				charging = false
				local charge = math.clamp((t - chargeStart) / Config.Jump.ChargeTime, 0, 1)
				out.sent += 1
				out.stamina = math.max(0, out.stamina - Stamina.jumpCost(charge))
				out.takeoffs += 1
			else
				charging = false
			end
			out.chargingAfter, out.pendingAfter = charging, jumpPending
		end
		-- update(): nothing runs during a freeze
		if
			not frozen
			and InputLogic.jumpResumes(jumpPending, jumpDown, charging, true, false, recharging, false)
		then
			jumpPending = false
			charging, chargeStart = true, t
		end
	end
	return out
end

-- The charge has started (frame S, update) before the release when the release is a later frame.
local function chargedAtRelease(kind: Kind, k: number): boolean
	if kind == "deferred" or kind == "forcedDeferred" then
		-- update() is held from 2 frames before the release: the charge started only if S < release - 2
		return k > 2
	end
	return k > 0
end

local function count(hay: string, needle: string): number
	local n, from = 0, 1
	while true do
		local i = string.find(hay, needle, from, true)
		if not i then
			return n
		end
		n += 1
		from = i + #needle
	end
end

return function(test)
	test(
		"jumpRelease table: forced + charging -> cancel, real + charging -> jump, no charge -> none",
		function()
			expect.equal(InputLogic.jumpRelease(true, true), "cancel")
			expect.equal(InputLogic.jumpRelease(false, true), "jump")
			expect.equal(InputLogic.jumpRelease(true, false), "none")
			expect.equal(InputLogic.jumpRelease(false, false), "none")
		end
	)

	for _, source in SOURCES do
		test(
			`{source}: forced Jump release (direct and freeze-delivered) = no take-off, nothing sent, no stamina`,
			function()
				for _, fps in { 30, 60, 144 } do
					for k = -3, 3 do
						for _, kind: Kind in { "forced", "forcedDeferred" } :: { Kind } do
							local r = run(kind, k, fps)
							local where = `{source} {kind} k={k} fps={fps}`
							expect.equal(r.takeoffs, 0, where)
							expect.equal(r.sent, 0, where)
							expect.equal(r.stamina, START, where)
							expect.equal(r.chargingAfter, false, where)
							expect.equal(r.pendingAfter, false, where)
						end
					end
				end
			end
		)
	end

	test(
		"a real release (and a real one delivered at the unfreeze) jumps once the charge has started",
		function()
			local jumped = 0
			for _, fps in { 30, 60, 144 } do
				for k = -3, 3 do
					for _, kind: Kind in { "real", "deferred" } :: { Kind } do
						local r = run(kind, k, fps)
						local where = `{kind} k={k} fps={fps}`
						local want = if chargedAtRelease(kind, k) then 1 else 0
						expect.equal(r.takeoffs, want, where)
						expect.equal(r.sent, want, where)
						expect.equal(r.stamina < START, want == 1, where)
						expect.equal(r.chargingAfter, false, where)
						jumped += want
					end
				end
			end
			expect.truthy(jumped > 0, "some real rows jump")
		end
	)

	test("mutation: ignore the tag -> the charged forced rows jump", function()
		local mutated: Decide = function(_isForced, charging)
			return InputLogic.jumpRelease(false, charging)
		end
		local jumped = 0
		for _, fps in { 30, 60, 144 } do
			for k = -3, 3 do
				for _, kind: Kind in { "forced", "forcedDeferred" } :: { Kind } do
					local r = run(kind, k, fps, mutated)
					local want = if chargedAtRelease(kind, k) then 1 else 0
					expect.equal(r.takeoffs, want, `{kind} k={k} fps={fps}`)
					jumped += want
				end
			end
		end
		expect.truthy(jumped > 0)
	end)

	test("wiring: CharacterController reads the tag and launches only on jumpRelease == jump", function()
		local cc = fs.readFile("src/client/Controllers/CharacterController.luau")
		expect.truthy(
			string.find(cc, "InputController.Changed:Connect(function(action, isDown, tag)", 1, true) ~= nil
		)
		expect.truthy(
			string.find(cc, 'if InputLogic.jumpRelease(tag == "forced", charging) == "jump" then\n', 1, true)
				~= nil
		)
		-- releaseJump is called from that branch only (plus its definition)
		expect.equal(count(cc, "releaseJump()"), 2)
		-- every forced source tags Jump's release: SetMenuOpen (MENU_BLOCKED has Jump; exclusive owners keep no Jump),
		-- releaseAll (focus loss / lock), SetBindings
		local ic = fs.readFile("src/client/Controllers/InputController.luau")
		local blocked = string.match(ic, "local MENU_BLOCKED: { Action } = (%b{})") or ""
		expect.truthy(string.find(blocked, '"Jump"', 1, true) ~= nil, "Jump in MENU_BLOCKED")
		expect.equal(count(ic, "setHeld(action :: Action, binding, false, true) -- R-115: forced"), 4)
	end)
end

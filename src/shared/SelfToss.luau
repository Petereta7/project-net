--!strict
-- SelfToss (T-134, human 8:05 PM PST Nov 30): the B self-toss practice ball. Pure rules; ActionController / BallRenderer
-- carry them out on the owner's client.
--
--   * PracticeBall (B, bindable, chat-safe through InputController) when no rally is live puts a practice ball in the
--     hand (the serve hold pose). A second B removes it (held or in the air). Presses closer than SelfToss.PressCooldown
--     are ignored (key repeat / mashing).
--   * Refused (with a reason, logged) while: no character ("no_character"), we hold the real serve ball ("serve_held"),
--     the match ball is in flight ("rally_live": a drawn server path that hasn't landed), or we are diving ("diving").
--   * Hold LMB on the ground to charge (SelfToss.ChargeTime to full), release to toss it straight up from the hand:
--     apex = lerp(MinHeight, MaxHeight, charge) above the hand, the Toss ball feel. Then it is played like any ball
--     (receive / set / spike / dive / block): the client's own touch builders, error 0, drawn at once.
--   * The ball is the owner's own: it exists only on the owner's client, so no other player or bot can touch it and it
--     never reaches the server (never the match ball, never scores). It goes away SelfToss.LandLinger after it lands,
--     on a second B, a respawn, when we are handed the serve, or the moment the server draws a new match ball path
--     (a rally starts).

local BallSim = require("./BallSim")
local Config = require("./Config")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")

local SelfToss = {}

export type Refusal = "no_character" | "serve_held" | "rally_live" | "diving"
export type PressResult = "give" | "remove" | "ignored" | Refusal

-- What a B press reads from the world.
export type PressWorld = {
	now: number, -- os.clock
	lastPressAt: number?, -- os.clock of the last B press that wasn't ignored
	active: boolean, -- a practice ball exists (held or in the air / on the floor)
	hasRoot: boolean,
	holdingServe: boolean, -- our NetServeHold
	ballLive: boolean, -- SelfToss.ballLive of the server path
	diving: boolean,
}

export type EndReason = "rally" | "serve_given" | "respawn" | "landed"

-- What the per-frame cleanup reads.
export type EndWorld = {
	serverPath: boolean, -- a new (non-nil) match ball path arrived since the practice ball was made
	holdingServe: boolean,
	respawned: boolean, -- our character changed
	landTime: number?, -- the tossed practice ball's landing (game time), nil while held
	now: number, -- game time
}

-- The match ball is live while its server path is in flight (nil landTime = no path).
function SelfToss.ballLive(landTime: number?, now: number): boolean
	return landTime ~= nil and now < landTime
end

-- One B press -> what happens. Order: the rate limit, then a second press removes, then the refusals.
function SelfToss.press(w: PressWorld): PressResult
	local last = w.lastPressAt
	if last and w.now - last < Config.SelfToss.PressCooldown then
		return "ignored"
	end
	if w.active then
		return "remove"
	end
	if not w.hasRoot then
		return "no_character"
	end
	if w.holdingServe then
		return "serve_held"
	end
	if w.ballLive then
		return "rally_live"
	end
	if w.diving then
		return "diving"
	end
	return "give"
end

-- The charge of an LMB held `heldFor` seconds: 0 .. 1 over SelfToss.ChargeTime.
function SelfToss.charge(heldFor: number): number
	local full = Tune.get("SelfToss.ChargeTime")
	if full <= 0 then
		return 1
	end
	return math.clamp(heldFor / full, 0, 1)
end

-- The toss apex above the hand for `charge`.
function SelfToss.height(charge: number): number
	local lo, hi = Tune.get("SelfToss.MinHeight"), Tune.get("SelfToss.MaxHeight")
	return lo + (hi - lo) * math.clamp(charge, 0, 1)
end

-- The toss: straight up from `hand` at game time `t0`, apex SelfToss.height(charge) above it (Toss feel).
function SelfToss.build(hand: Vector3, charge: number, t0: number): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Toss")
	local vy = BallSim.apexLaunchSpeed(SelfToss.height(charge), g, k)
	return Trajectory.new(hand, Vector3.new(0, vy, 0), t0, nil, g, k)
end

-- Does the practice ball go this frame, and why (nil = it stays). A rally starting wins over everything.
function SelfToss.ending(w: EndWorld): EndReason?
	if w.serverPath then
		return "rally"
	end
	if w.holdingServe then
		return "serve_given"
	end
	if w.respawned then
		return "respawn"
	end
	local land = w.landTime
	if land and w.now >= land + Tune.get("SelfToss.LandLinger") then
		return "landed"
	end
	return nil
end

return SelfToss

--!strict
-- T-271 (A-283, Coder C): the game's side of FxKit's `opts` (docs/art/vfx/fxkit/README.md §2 / §5), pure so Lune rows
-- can table-test it. src/client/Fx/FxKit.luau is the reference kit byte for byte and is never edited here; the
-- engine host (src/client/Fx/FxKitHost.luau) builds its opts from these helpers.
--
--   * viewer(s, quality, lowQuality): the ViewerIn the kit reads at each play from the player's settings:
--     impact = ImpactEffects, flash = FlashEffects, reduceFlashing = ReduceFlashing, reduceMotion = ReduceMotion
--     (T-257; nil until it lands = off), lowQuality = SavedQualityLevel (SpikeFxModel.quality) <= Config.Anim.Fx
--     .LowQuality, or NaN. Only `== true` counts as on (a missing setting is off, as ClientSettings returns nil).
--   * textures(map): the Look's texture keys -> content ids (Config.Anim.Fx.Kit.Textures); a non-string value is
--     dropped, "" is kept (the kit then skips that layer and lists it in missingTextures).
--   * canonical(v): README §5's canonical text of a Look's N (the 1:1 code check: sha256(canonical(N)) = the
--     handoff's n_sha256). Same output as the skill's Python, by the README's definition.
--   * route(kind, visible, stage, pending, now, timeout) (T-271 item 2): which effect a published touch
--     (ContactFeedback.Impact) gets: "play" = kit.play(Looks/Spike) (README §5: a spike, every grade), "skip" = the
--     Look already drew this touch (the echo of our own predicted spike), "rows" = today's rows (every other kind, a
--     culled tier, or the echo of a predict that fell back: the rows then play the graded echo as before). `pending`
--     = what our last predicted spike did ({ at = its local time, look = the Look drew it }), honoured for `timeout`
--     seconds (Config.Ball.PredictionTimeout: a prediction the server never answered leaves no stale skip).
--     R-255: also returns `clearPending` (only an echo of a Spike answers the spike's predict: an own Block echo between
--     our spike's predict and its echo leaves the entry) and `trail` (whether the Look draws the ball's latest path:
--     nil = unchanged / decided by the play; false = a new path the rows draw: any "rows" touch on predict / remote,
--     of any kind, or a Spike echo that routes "rows").
--   * answerGate(gate) (R-254): wraps the gate FxKitHost hands the kit, so the host can read the kit's one flash
--     answer for a play: returns (the wrapped gate, take) where take() returns the answer recorded since the last
--     take() and clears it (nil = the kit did not ask: flash off, Reduce flashing on, impact-off or a fallback).
--   * pathAt(traj) (T-271 item 2): ctx.pathAt for kit.play: the touch's launched path (the trajectory the ball is
--     drawn from) at t seconds after its contact; nil traj = nil (the kit's straight line along the velocity).

local Trajectory = require("./Trajectory")

local FxKitOpts = {}

export type Settings = {
	impact: any,
	flash: any,
	reduceFlashing: any,
	reduceMotion: any,
}

export type ViewerIn = {
	impact: boolean,
	flash: boolean,
	reduceFlashing: boolean,
	reduceMotion: boolean,
	lowQuality: boolean,
}

function FxKitOpts.viewer(s: Settings, quality: number, lowQuality: number): ViewerIn
	return {
		impact = s.impact == true,
		flash = s.flash == true,
		reduceFlashing = s.reduceFlashing == true,
		reduceMotion = s.reduceMotion == true,
		lowQuality = quality ~= quality or quality <= lowQuality,
	}
end

function FxKitOpts.textures(map: { [string]: any }?): { [string]: string }
	local out: { [string]: string } = {}
	if map then
		for key, id in map do
			if type(key) == "string" and type(id) == "string" then
				out[key] = id
			end
		end
	end
	return out
end

export type Pending = { at: number, look: boolean, lit: boolean? }
export type Route = "play" | "skip" | "rows"

function FxKitOpts.route(
	kind: string,
	visible: boolean,
	stage: string,
	pending: Pending?,
	now: number,
	timeout: number
): (Route, boolean, boolean?)
	local echo = stage == "echo"
	local clear = echo and kind == "Spike" -- R-255: one Spike echo answers one spike predict
	if kind ~= "Spike" or not visible then
		return "rows", clear, if echo and kind ~= "Spike" then nil else false
	end
	if echo and pending ~= nil and now - pending.at <= timeout then
		if pending.look then
			return "skip", clear, nil
		end
		return "rows", clear, false
	end
	return "play", clear, nil
end

function FxKitOpts.answerGate(gate: () -> boolean): (() -> boolean, () -> boolean?)
	local last: boolean? = nil
	return function(): boolean
		local ok = gate()
		last = ok
		return ok
	end, function(): boolean?
		local answer = last
		last = nil
		return answer
	end
end

function FxKitOpts.pathAt(traj: Trajectory.Trajectory?): ((t: number) -> Vector3)?
	if traj == nil then
		return nil
	end
	local path: Trajectory.Trajectory = traj
	local t0 = path.t0
	return function(t: number): Vector3
		return Trajectory.positionAt(path, t0 + t)
	end
end

function FxKitOpts.canonical(v: any): string
	local t = type(v)
	if t == "number" then
		return string.format("%.10g", v)
	elseif t == "boolean" then
		return if v then "true" else "false"
	elseif t == "string" then
		return '"' .. v .. '"'
	end
	local parts = {}
	if #v > 0 then
		for i, x in ipairs(v) do
			parts[i] = FxKitOpts.canonical(x)
		end
		return "[" .. table.concat(parts, ",") .. "]"
	end
	local keys = {}
	for k in pairs(v) do
		table.insert(keys, k)
	end
	table.sort(keys)
	for i, k in ipairs(keys) do
		parts[i] = '"' .. k .. '":' .. FxKitOpts.canonical(v[k])
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

return FxKitOpts

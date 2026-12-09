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

export type Pending = { at: number, look: boolean }
export type Route = "play" | "skip" | "rows"

function FxKitOpts.route(
	kind: string,
	visible: boolean,
	stage: string,
	pending: Pending?,
	now: number,
	timeout: number
): Route
	if kind ~= "Spike" or not visible then
		return "rows"
	end
	if stage == "echo" and pending ~= nil and now - pending.at <= timeout then
		return if pending.look then "skip" else "rows"
	end
	return "play"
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

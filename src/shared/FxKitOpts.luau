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

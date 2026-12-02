--!strict
-- TuneAnswer (R-183): TuneService's request rule, pure (tests/TuneSync.spec), so every Net.TuneRequest gets an answer.
--
-- handle(payload, ctx) runs one request and returns (ack?, logLine?):
--   * ack = Types.TuneAckPayload { seq, result = "applied" | "clamped" | "refused", reason?, path?, value? }, sent back
--     on Net.TuneRequest to the requesting client; nil only when the payload has no valid `seq` (an old caller: the
--     Tuning menu / Hitbox editor), whose request is still applied or refused exactly the same way.
--   * refusal reasons, checked in this order: "owner" (not the owner; TuneService also logs OwnerService:Reject),
--     "disabled" (Tune.canEdit false), "rate" (past Config.TuneSync.ServerRate in the player's 1 s window),
--     "payload" (not a table), "range" (unlisted path / reset key, or a value that is not a finite number).
--   * "clamped": Tune.set stored another value than asked (the TuneList range or its pair); `value` = what is stored.
--   * logLine: the [NET] Tune line to print (applied changes and resets as before; refusals once each, and "rate" only for
--     the first refusal of a window, so a burst doesn't flood the Output).
-- allowRate(windows, key, now, limit) is the per-player fixed 1 s window (the first request opens it). No requires: the
-- caller passes Config.TuneSync.ServerRate, so the Lune specs and the server use the same module.

export type Tune = {
	isListed: (unknown) -> boolean,
	get: (string) -> number,
	set: (unknown, unknown) -> (boolean, number?),
	reset: (string) -> (),
	resetAll: () -> (),
}
export type Ctx = {
	name: string, -- the player's name (log lines)
	isOwner: boolean,
	canEdit: boolean,
	rateOk: boolean,
	firstRateRefusal: boolean?, -- the first rate refusal of this window (logged)
	limit: number, -- Config.TuneSync.ServerRate (the log line)
	tune: Tune,
}
export type Ack = { seq: number, result: string, reason: string?, path: string?, value: number? }
export type Window = { start: number, count: number, refused: number }

local TuneAnswer = {}

function TuneAnswer.allowRate(
	windows: { [any]: Window },
	key: any,
	now: number,
	limit: number
): (boolean, boolean)
	local w = windows[key]
	if not w or now - w.start >= 1 then
		windows[key] = { start = now, count = 1, refused = 0 }
		return true, false
	end
	if w.count >= limit then
		w.refused += 1
		return false, w.refused == 1
	end
	w.count += 1
	return true, false
end

local function isFiniteNumber(v: unknown): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function seqOf(payload: unknown): number?
	if type(payload) ~= "table" then
		return nil
	end
	local s = (payload :: { [any]: unknown }).seq
	if type(s) == "number" and s == s and s >= 1 and s <= 2 ^ 31 and s % 1 == 0 then
		return s
	end
	return nil
end

function TuneAnswer.handle(payload: unknown, ctx: Ctx): (Ack?, string?)
	local seq = seqOf(payload)
	local function answer(
		result: string,
		reason: string?,
		path: string?,
		value: number?,
		line: string?
	): (Ack?, string?)
		local ack: Ack? = if seq
			then { seq = seq, result = result, reason = reason, path = path, value = value }
			else nil
		return ack, line
	end
	local function refuse(reason: string, line: string?): (Ack?, string?)
		return answer("refused", reason, nil, nil, line)
	end
	if not ctx.isOwner then
		return refuse("owner", nil) -- OwnerService:Reject logs it
	end
	if not ctx.canEdit then
		return refuse("disabled", `[NET] Tune refused (disabled) for {ctx.name}`)
	end
	if not ctx.rateOk then
		local line = if ctx.firstRateRefusal
			then `[NET] Tune refused (rate: over {ctx.limit} / s) for {ctx.name}; the editor re-sends`
			else nil
		return refuse("rate", line)
	end
	if type(payload) ~= "table" then
		return refuse("payload", `[NET] Tune refused (payload) for {ctx.name}`)
	end
	local p = payload :: { [any]: unknown }
	local tune = ctx.tune
	local reset = p.reset
	if reset ~= nil then
		if reset == "all" then
			tune.resetAll()
			return answer("applied", nil, "all", nil, `[NET] Tune reset all by {ctx.name}`)
		elseif tune.isListed(reset) then
			tune.reset(reset :: string)
			return answer("applied", nil, reset :: string, nil, `[NET] Tune reset {reset} by {ctx.name}`)
		end
		return refuse("range", `[NET] Tune refused (range: reset {tostring(reset)}) for {ctx.name}`)
	end
	local path, value = p.path, p.value
	if not tune.isListed(path) or not isFiniteNumber(value) then
		return refuse(
			"range",
			`[NET] Tune refused (range: {tostring(path)} = {tostring(value)}) for {ctx.name}`
		)
	end
	local before = tune.get(path :: string)
	local ok, stored = tune.set(path, value)
	if not ok or stored == nil then
		return refuse("range", `[NET] Tune refused (range: {tostring(path)}) for {ctx.name}`)
	end
	local line =
		string.format("[NET] Tune %s = %.4g (was %.4g) by %s", path :: string, stored, before, ctx.name)
	return answer(if stored == value then "applied" else "clamped", nil, path :: string, stored, line)
end

table.freeze(TuneAnswer)

return TuneAnswer

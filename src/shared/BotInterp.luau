--!strict
-- BotInterp (T-091): client render interpolation for practice bot roots. Pure.
--
-- BotService moves each anchored bot root by CFrame every server Heartbeat. Anchored CFrames replicate without
-- interpolation, so a 60 fps client sees ~30 Hz steps. The client records each replicated root CFrame with its
-- receive time (GameClock.localNow: it stands still during a Stillpoint freeze) and draws the bot `delay` seconds
-- behind (Anim.BotRenderDelay, ~one replication interval), between the two samples around that render time:
--   - position lerp + rotation slerp (CFrame:Lerp, the shortest arc);
--   - a sample more than `maxStep` studs from the previous one (Net.MaxRootStep: a teleport / respawn) clears the
--     buffer, so the bot snaps there with no blend;
--   - a render time past the newest sample holds the newest (no extrapolation), before the oldest holds the oldest;
--   - R-076: a bot that stood still sends nothing, so its newest sample keeps an old receive time. When a sample
--     arrives more than 2 intervals after the last one, a copy of the last pose is inserted one interval before it,
--     so the first moving step spans one interval instead of being drawn almost whole on one frame.
-- R-198: the bot's airborne flag (NetBotAir) is put on the same drawn timeline (pushFlag / flagAt), so the animator's
-- take-off / landing edges meet the drawn root instead of arriving 1/30 s ahead of it.

export type Sample = { t: number, cf: CFrame }
export type Buffer = { samples: { Sample } }
export type FlagEntry = { t: number, v: boolean }
export type FlagBuffer = { entries: { FlagEntry } }

local BotInterp = {}

-- R-076: samples kept. 16 at 30 Hz is ~0.5 s, which covers the whole TuneList range of Anim.BotRenderDelay (0-0.2 s)
-- plus jitter and the rest-gap copies (4 only covered ~0.1 s: at a 0.2 delay the raw 30 Hz steps came back).
local KEEP = 16

function BotInterp.new(): Buffer
	return { samples = {} }
end

-- Record a replicated root CFrame received at time t. Returns true when it was a teleport (buffer reset).
-- `interval` is the expected spacing of moving samples (the caller passes max(Anim.BotRenderDelay, 1/30):
-- never under the 30 Hz replication interval, so a normal moving stream never looks like a rest gap); a gap
-- longer than 2 intervals since the last sample means the bot stood still (R-076).
function BotInterp.push(buf: Buffer, t: number, cf: CFrame, maxStep: number, interval: number): boolean
	local s = buf.samples
	local last = s[#s]
	if last and (cf.Position - last.cf.Position).Magnitude > maxStep then
		buf.samples = { { t = t, cf = cf } }
		return true
	end
	if last and t < last.t then
		t = last.t -- receive times never go backwards
	end
	if last and t - last.t > 2 * interval then
		table.insert(s, { t = t - interval, cf = last.cf }) -- R-076: it was standing here until one interval ago
	end
	table.insert(s, { t = t, cf = cf })
	while #s > KEEP do
		table.remove(s, 1)
	end
	return false
end

-- The CFrame to draw at render time renderT (nil when nothing was received yet).
function BotInterp.sample(buf: Buffer, renderT: number): CFrame?
	local s = buf.samples
	local n = #s
	if n == 0 then
		return nil
	end
	if renderT >= s[n].t then
		return s[n].cf
	end
	if renderT <= s[1].t then
		return s[1].cf
	end
	for i = n, 2, -1 do
		local a, b = s[i - 1], s[i]
		if renderT >= a.t then
			local span = b.t - a.t
			if span <= 1e-9 then
				return b.cf
			end
			return a.cf:Lerp(b.cf, (renderT - a.t) / span)
		end
	end
	return s[n].cf
end

-- R-198: flag changes kept. A bot jump flips NetBotAir twice in about a second, so 8 changes cover seconds, far past
-- any render delay (TuneList max 0.2 s).
local KEEP_FLAGS = 8

function BotInterp.newFlags(): FlagBuffer
	return { entries = {} }
end

-- R-198: record the airborne flag as read at receive time t (only changes are stored; the first value read covers every
-- earlier time). `buf` is the same bot's root buffer, already given this frame's sample (if one arrived).
-- When does the drawn root leave / reach the floor? sample() draws the segment between two replicated samples, so:
--   - a take-off (false -> true) that came with a root sample is stamped at the PREVIOUS root sample's time: the drawn
--     root starts rising there, on its way to the first airborne sample (R-076's rest copy is that previous sample for
--     a standing jump);
--   - a landing (true -> false) is stamped at its own receive time: the drawn root reaches the floor sample there.
-- Stamps never go backwards (clamped to the last change).
function BotInterp.pushFlag(flags: FlagBuffer, buf: Buffer, t: number, v: boolean)
	local e = flags.entries
	local last = e[#e]
	if last == nil then
		table.insert(e, { t = -math.huge, v = v })
		return
	end
	if last.v == v then
		return
	end
	local stamp = t
	local s = buf.samples
	local n = #s
	if v and n >= 2 and s[n].t >= t then
		stamp = s[n - 1].t
	end
	stamp = math.max(stamp, last.t)
	table.insert(e, { t = stamp, v = v })
	while #e > KEEP_FLAGS do
		table.remove(e, 1)
	end
end

-- R-198: the flag at render time renderT: the latest change at or before it (nil when nothing was recorded; before
-- the oldest kept change, the oldest, as sample() holds the oldest sample).
function BotInterp.flagAt(flags: FlagBuffer, renderT: number): boolean?
	local e = flags.entries
	local n = #e
	if n == 0 then
		return nil
	end
	for i = n, 1, -1 do
		if e[i].t <= renderT then
			return e[i].v
		end
	end
	return e[1].v
end

return BotInterp

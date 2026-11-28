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
--   - a render time past the newest sample holds the newest (no extrapolation), before the oldest holds the oldest.

export type Sample = { t: number, cf: CFrame }
export type Buffer = { samples: { Sample } }

local BotInterp = {}

local KEEP = 4 -- samples kept: covers a render delay of a few replication intervals plus jitter

function BotInterp.new(): Buffer
	return { samples = {} }
end

-- Record a replicated root CFrame received at time t. Returns true when it was a teleport (buffer reset).
function BotInterp.push(buf: Buffer, t: number, cf: CFrame, maxStep: number): boolean
	local s = buf.samples
	local last = s[#s]
	if last and (cf.Position - last.cf.Position).Magnitude > maxStep then
		buf.samples = { { t = t, cf = cf } }
		return true
	end
	if last and t < last.t then
		t = last.t -- receive times never go backwards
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

return BotInterp

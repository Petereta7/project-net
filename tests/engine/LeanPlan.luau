--!strict
-- T-114 part 2, scenario (b): the server-resolved leaned block at injected lag (R-087), live on Roblox's servers.
-- The pure half: the tries (rows), the geometry and timing of one try, and the verdict. tests/engine/LeanBlock runs
-- them through the server's debug bridges (no player: both sides are bots). It lives in tests/engine so the task can
-- require it (script.Parent); it requires nothing, so tests/LeanPlan.spec loads it in Lune too.
--
-- The R-087 Studio rows (STATUS "R-087 + R-080 owed Studio rows"), rebuilt with a bot blocker:
--   * Bots1 spectate (one bot a side), both passive, autoserve off, Stillpoint never.
--   * The hitter (side +X) stands at (16, z); a Serve-feel ball goes straight up from (14.5, 3.5, z) at vy 47.9, so its
--     apex is the contact; the hitter takes off at contact - 0.5 (charge 1) and spikes at the contact toward
--     (-30, 0.75, z) (BotDebug touch, a fully charged debug spike).
--   * The blocker (side -X) stands at (-1.6, 0) square to the net (+X) and takes off at contact - 0.30 holding the block
--     (charge 0). On a leaned row it glides + leans to `side` right at take-off (BotDebug glide = BotDriver.steerAir, the
--     brain's own glide); lean +1 rolls the box toward the blocker's right, which for a +X facing is +Z.
--   * The lag is the hitter's one-way latency (Tune Bot.VirtualLatency): its spike reaches the server `lag` s after the
--     contact, so the first `lag` s of the path are already past and BlockResolve judges them on the blocker's history,
--     lean included (R-087). |z| 4.4 is outside the upright box and inside the leaned one (T-109 part 2's band).
-- Expected: blocked (server-resolved) exactly on the rows where the lean points at the ball; the controls (upright,
-- wrong side) are not blocked and land on side -X. The sanity row (lag 0, z 0, upright) is blocked.

local LeanPlan = {}

LeanPlan.HITTER_X = 16
LeanPlan.BLOCKER = { x = -1.6, z = 0 }
LeanPlan.BALL_FROM = { x = 14.5, y = 3.5 }
LeanPlan.BALL_VY = 47.9
LeanPlan.AIM_AT = { x = -30, y = 0.75 }
LeanPlan.HITTER_LEAD = 0.5 -- s before the contact
LeanPlan.BLOCKER_LEAD = 0.30
LeanPlan.SETTLE = 2.5 -- s after the contact before the try is read (the ball has landed)
LeanPlan.BAND_Z = 4.4

export type Try = {
	name: string,
	lag: number,
	z: number, -- the ball's line
	side: number, -- the blocker's glide / lean side (0 = upright)
	expect: boolean, -- blocked (server-resolved)
}

-- The rows, `tries` each (in this order, so a failing row reads like the Studio table).
function LeanPlan.tries(n: number): { Try }
	assert(n >= 1 and n == math.floor(n), "LeanPlan.tries: n >= 1")
	local Z = LeanPlan.BAND_Z
	local rows: { Try } = {
		{ name = "sanity lag 0 z 0 upright", lag = 0, z = 0, side = 0, expect = true },
		{ name = "lag 0.1 lean +1 z +4.4", lag = 0.1, z = Z, side = 1, expect = true },
		{ name = "lag 0.1 lean -1 z -4.4", lag = 0.1, z = -Z, side = -1, expect = true },
		{ name = "lag 0.1 upright z +4.4 (control)", lag = 0.1, z = Z, side = 0, expect = false },
		{ name = "lag 0.1 upright z -4.4 (control)", lag = 0.1, z = -Z, side = 0, expect = false },
		{ name = "lag 0.1 lean -1 z +4.4 (wrong side)", lag = 0.1, z = Z, side = -1, expect = false },
		{ name = "lag 0.1 lean +1 z -4.4 (wrong side)", lag = 0.1, z = -Z, side = 1, expect = false },
		{ name = "lag 0.2 lean +1 z +4.4", lag = 0.2, z = Z, side = 1, expect = true },
		{ name = "lag 0.2 upright z +4.4 (control)", lag = 0.2, z = Z, side = 0, expect = false },
	}
	local out: { Try } = {}
	for _, r in rows do
		for _ = 1, n do
			table.insert(out, r)
		end
	end
	return out
end

export type Setup = {
	hitterAt: Vector3,
	blockerAt: Vector3,
	blockerFacing: Vector3,
	ballFrom: Vector3,
	ballV: Vector3,
	aimAt: Vector3,
	contactAfter: number, -- s from the launch to the contact (the apex)
	hitterJumpAfter: number, -- s from the launch (scheduled right after it; < 0 would mean "at once")
	blockerJumpAfter: number,
}

-- One try's geometry. `apexDuration(vy)` = the Serve feel's rise time (BallSim.apexDuration with BallSim.feelFor
-- ("Serve"), injected so this stays pure of Tune).
function LeanPlan.setup(t: Try, standY: number, apexDuration: (vy: number) -> number): Setup
	local tc = apexDuration(LeanPlan.BALL_VY)
	assert(tc > 0, "LeanPlan.setup: apex duration")
	return {
		hitterAt = Vector3.new(LeanPlan.HITTER_X, standY, t.z),
		blockerAt = Vector3.new(LeanPlan.BLOCKER.x, standY, LeanPlan.BLOCKER.z),
		blockerFacing = Vector3.xAxis,
		ballFrom = Vector3.new(LeanPlan.BALL_FROM.x, LeanPlan.BALL_FROM.y, t.z),
		ballV = Vector3.new(0, LeanPlan.BALL_VY, 0),
		aimAt = Vector3.new(LeanPlan.AIM_AT.x, LeanPlan.AIM_AT.y, t.z),
		contactAfter = tc,
		hitterJumpAfter = tc - LeanPlan.HITTER_LEAD,
		blockerJumpAfter = tc - LeanPlan.BLOCKER_LEAD,
	}
end

export type Outcome = {
	blocked: boolean, -- an accepted Block by the blocker after this try's spike
	serverResolved: boolean, -- ... flagged server-resolved (T-089)
	spiked: boolean, -- the hitter's Spike was accepted
	landSide: number?, -- sign of the landing X (nil = no landing seen)
	rejected: { string }, -- "<kind>:<reason>" of every rejected touch in the try
	leanAtContact: number?, -- the blocker's lean read right after the contact (report only)
	blockerZ: number?, -- the blocker's Z at the contact (report only: how far the glide moved it)
}

-- A try's outcome from its decoded MatchLog events (the ones logged during the try). `blocker` / `hitter` = UserIds.
function LeanPlan.outcome(events: { any }, hitter: number, blocker: number): Outcome
	local o: Outcome = { blocked = false, serverResolved = false, spiked = false, rejected = {} }
	for _, e in events do
		if e.ev == "touch" then
			if e.accepted == false then
				table.insert(o.rejected, `{tostring(e.kind)}:{tostring(e.reason)}`)
			elseif e.kind == "Spike" and e.who == hitter then
				o.spiked = true
			elseif e.kind == "Block" and e.who == blocker and o.spiked then
				o.blocked = true
				o.serverResolved = o.serverResolved or e.serverResolved == true
			end
		elseif e.ev == "land" and o.landSide == nil then
			-- MatchLog.decode gives a vector as an { x, y, z } array (a Vector3 is accepted too)
			local p = e.pos
			local x = if typeof(p) == "Vector3" then p.X elseif type(p) == "table" then p[1] else nil
			if type(x) == "number" then
				o.landSide = if x > 0 then 1 elseif x < 0 then -1 else 0
			end
		end
	end
	return o
end

-- Does a try pass? A blocked row: the spike went, an accepted server-resolved Block. A control: the spike went, no
-- Block, and the ball landed on the blocker's side (-X). A rejection other than already_blocked (R-080's label for the
-- blocker's own late request after the server resolved its block) fails any try.
function LeanPlan.tryOk(t: Try, o: Outcome): (boolean, string)
	for _, r in o.rejected do
		if not string.find(r, ":already_blocked", 1, true) then
			return false, `rejected {r}`
		end
	end
	if not o.spiked then
		return false, "the hitter's spike was not accepted"
	end
	if t.expect then
		if not o.blocked then
			return false, "not blocked"
		end
		if not o.serverResolved then
			return false, "blocked, but not server-resolved"
		end
		return true, "blocked (server-resolved)"
	end
	if o.blocked then
		return false, "blocked on a control row"
	end
	if o.landSide ~= -1 then
		return false, `landed on side {tostring(o.landSide)}, not the blocker's`
	end
	return true, "not blocked, landed side -X"
end

export type RowResult = { name: string, passed: number, total: number, notes: { string } }

-- Rows in try order with pass counts; ok = every try passed.
function LeanPlan.verdict(tries: { Try }, outcomes: { Outcome }): (boolean, { RowResult }, string)
	assert(#tries == #outcomes, "LeanPlan.verdict: one outcome per try")
	local rows: { RowResult } = {}
	local byName: { [string]: RowResult } = {}
	local all = true
	for i, t in tries do
		local row = byName[t.name]
		if not row then
			row = { name = t.name, passed = 0, total = 0, notes = {} }
			byName[t.name] = row
			table.insert(rows, row)
		end
		local ok, why = LeanPlan.tryOk(t, outcomes[i])
		row.total += 1
		if ok then
			row.passed += 1
		else
			all = false
			table.insert(row.notes, why)
		end
	end
	local parts: { string } = {}
	for _, r in rows do
		table.insert(parts, `{r.name} {r.passed}/{r.total}`)
	end
	return all, rows, table.concat(parts, "; ")
end

return LeanPlan

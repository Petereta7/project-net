--!strict
-- T-102 part 3 step 2 (Q-043 item 2): where the serve goes and what happens after it, from MatchLog events.
-- One record per rally with an accepted serve touch:
--   * style: "floater" (a Serve touch) or "jump" (the jump serve's Spike touch);
--   * the projected landing (the serve's own trajectory to the floor, Serve ball feel for a floater, Spike for a jump
--     serve), its flight time and zone (BotServe.zone), the pitch of the launch, the ball's height over the net;
--   * the aim's pitch from the server's last "serve" decision (the floater grid's pitch);
--   * the nearest receiver's distance to the landing at the last snap at or before the serve contact, and the naive
--     slack = flight - distance / Movement.SprintSpeed (no reaction delay: a ranking, not a reach model);
--   * the first receiving touch (kind, time after the serve, height) and the outcome: side-out, ace (serving team
--     wins with no receiving touch), serve error (receiving team wins with no receiving touch).
-- Read-only diagnosis: nothing here feeds the sim.
local BallSim = require("../src/shared/BallSim")
local BotServe = require("../src/shared/BotServe")
local BotTeam = require("../src/shared/BotTeam")
local Court = require("../src/shared/Court")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local ServeSplit = {}

export type Rec = {
	serving: string,
	style: "floater" | "jump",
	contact: Vector3,
	v0: Vector3,
	t: number,
	pitch: number, -- launch pitch, degrees
	aimPitch: number?, -- the serve decision's aim pitch, degrees
	land: Vector3,
	flight: number,
	netY: number?, -- ball height where it crosses X = 0
	zone: string,
	nearest: number?,
	seamGap: number?, -- second-nearest minus nearest receiver distance (small = a seam)
	slack: number?,
	receiver: number?, -- id of the first receiving touch
	receiverRole: string?,
	moved: number?, -- studs from the receiver's snap root to its contact (XZ)
	passQ: number?, -- BotServe.passQuality of the receiving team's next touch (nil = no next touch by them)
	firstKind: string?,
	firstDt: number?,
	firstY: number?,
	passDone: boolean?,
	attackerRole: string?, -- the receiving team's first Spike / Feint, before the serving team plays the ball
	attackResult: string?, -- "kill" / "error" (no touch after it), "block" (a serving-team Block next), "dug" (any other serving-team touch); nil = no first attack
	served: boolean?, -- the serving team has played the ball since the serve
	attackLand: Vector3?, -- the first-ball attack's landing (its "digreach" event's landPos; nil = no dig read: blocked, out, a freeze)
	server: number,
	sideOut: boolean,
	ace: boolean,
	err: boolean,
}

local function vec(a: { number }): Vector3
	return Vector3.new(a[1], a[2], a[3])
end

local function pitchOf(v: Vector3): number
	return math.deg(math.atan2(v.Y, math.sqrt(v.X * v.X + v.Z * v.Z)))
end

-- Each root index in a snap: the header's team A bodies first, then team B (MatchSim's bot order).
type Body = { team: string, id: number, role: string }
local function rootBodies(header: any): { Body }
	local out: { Body } = {}
	for _, team in { "A", "B" } do
		for _, b in (header and header.teams and header.teams[team]) or {} do
			table.insert(out, { team = team, id = b.id, role = b.role })
		end
	end
	return out
end

function ServeSplit.records(events: { any }): { Rec }
	local out: { Rec } = {}
	local bodies: { Body } = {}
	local snapAtServe: any = nil
	local lastSnap: any = nil
	local lastServeAim: { [number]: Vector3 } = {}
	local cur: Rec? = nil
	local open = false
	for _, e in events do
		if e.ev == "header" then
			bodies = rootBodies(e)
		elseif e.ev == "snap" then
			lastSnap = e
		elseif e.ev == "rally" then
			cur, open = nil, true
		elseif
			e.ev == "digreach"
			and cur
			and cur.attackerRole ~= nil
			and cur.attackLand == nil
			and e.landPos
		then
			cur.attackLand = vec(e.landPos)
		elseif e.ev == "decision" and e.action == "serve" and e.params and e.params.aim then
			lastServeAim[e.bot] = vec(e.params.aim)
		elseif e.ev == "touch" and e.accepted and open then
			local reception = false
			if e.serve and cur == nil and e.contact and e.v0 then
				local contact, v0 = vec(e.contact), vec(e.v0)
				local style: "floater" | "jump" = if e.kind == "Serve" then "floater" else "jump"
				local g, k = BallSim.feelFor(if style == "floater" then "Serve" else "Spike")
				local traj = Trajectory.new(contact, v0, e.t, nil, g, k)
				local landT, land = Trajectory.landing(traj, BallSim.floorContactY())
				local crossT = Trajectory.planeCrossTime(traj, "X", 0)
				local side = if land.X < 0 then -1 else 1
				local aim = lastServeAim[e.who]
				local nearest: number?, second: number? = nil, nil
				snapAtServe = lastSnap
				if lastSnap and lastSnap.roots then
					for i, r in lastSnap.roots do
						if bodies[i] ~= nil and bodies[i].team ~= e.team then
							local dx, dz = r[1] - land.X, r[3] - land.Z
							local d = math.sqrt(dx * dx + dz * dz)
							if nearest == nil or d < nearest then
								nearest, second = d, nearest
							elseif second == nil or d < second then
								second = d
							end
						end
					end
				end
				local flight = landT - e.t
				cur = {
					serving = e.team,
					server = e.who,
					style = style,
					contact = contact,
					v0 = v0,
					t = e.t,
					pitch = pitchOf(v0),
					aimPitch = if style == "floater" and aim then pitchOf(aim) else nil,
					land = land,
					flight = flight,
					netY = if crossT then Trajectory.positionAt(traj, crossT).Y else nil,
					zone = BotServe.zone(land, side),
					nearest = nearest,
					seamGap = if nearest and second then second - nearest else nil,
					slack = if nearest then flight - nearest / Tune.get("Movement.SprintSpeed") else nil,
					sideOut = false,
					ace = false,
					err = false,
				}
			elseif cur and not e.serve and cur.firstKind == nil and e.team ~= cur.serving then
				reception = true
				cur.firstKind = e.kind
				cur.firstDt = e.t - cur.t
				cur.firstY = if e.contact then e.contact[2] else nil
				cur.receiver = e.who
				for i, b in bodies do
					if b.id == e.who then
						cur.receiverRole = b.role
						local r = snapAtServe and snapAtServe.roots and snapAtServe.roots[i]
						if r and e.contact then
							local dx, dz = e.contact[1] - r[1], e.contact[3] - r[3]
							cur.moved = math.sqrt(dx * dx + dz * dz)
						end
					end
				end
			end
			if cur and not e.serve and not reception and cur.firstKind ~= nil then
				if cur.attackerRole ~= nil and cur.attackResult == nil then
					if e.team == cur.serving then
						cur.attackResult = if e.kind == "Block" then "block" else "dug"
					else
						cur.attackResult = "dug" -- the attackers played it again (a block touch came back): not a first-ball end
					end
				elseif cur.attackerRole == nil and not cur.served then
					if e.team == cur.serving then
						cur.served = true
					elseif e.kind == "Spike" or e.kind == "Feint" then
						for _, b in bodies do
							if b.id == e.who then
								cur.attackerRole = b.role
							end
						end
					end
				end
			end
			if
				cur
				and not e.serve
				and cur.firstKind ~= nil
				and cur.passQ == nil
				and not cur.passDone
				and not reception
			then
				-- BotServe.onTouch's rule: the receiving team's next touch is where the pass was played; anything else first = 0.
				if e.team ~= cur.serving and e.contact then
					local side = if cur.contact.X < 0 then -1 else 1
					cur.passQ = BotServe.passQuality(vec(e.contact), BotTeam.setterTarget(-side))
				else
					cur.passQ = 0
				end
				cur.passDone = true
			end
		elseif e.ev == "point" and open then
			open = false
			if cur then
				cur.sideOut = e.team ~= cur.serving
				cur.ace = e.team == cur.serving and cur.firstKind == nil
				cur.err = e.team ~= cur.serving and cur.firstKind == nil
				if cur.firstKind ~= nil and cur.passQ == nil then
					cur.passQ = 0
				end
				if cur.attackerRole ~= nil and cur.attackResult == nil then
					cur.attackResult = if cur.sideOut then "kill" else "error"
				end
				table.insert(out, cur)
			end
			cur = nil
		end
	end
	return out
end

-- Bins for the split tables. Each returns the row label for a record (nil = not in this table).
function ServeSplit.depthLateral(r: Rec): string
	return r.zone
end

function ServeSplit.depth(r: Rec): string
	local d = math.abs(r.land.X) / Court.halfLength()
	return if d < 1 / 3 then "short" elseif d < 2 / 3 then "mid" else "deep"
end

local function bin(x: number?, width: number, fmt: string): string
	if x == nil then
		return "-"
	end
	local lo = math.floor(x / width) * width
	return string.format(fmt, lo, lo + width)
end

function ServeSplit.aimPitchBin(r: Rec): string
	return bin(r.aimPitch, 10, "aim %3d..%3d deg")
end

function ServeSplit.flightBin(r: Rec): string
	return bin(r.flight, 0.25, "flight %.2f..%.2f s")
end

function ServeSplit.nearestBin(r: Rec): string
	return bin(r.nearest, 5, "nearest %2d..%2d studs")
end

function ServeSplit.slackBin(r: Rec): string
	return bin(r.slack, 0.25, "slack %+.2f..%+.2f s")
end

function ServeSplit.netBin(r: Rec): string
	if r.netY == nil then
		return "-"
	end
	return bin(r.netY - Court.netTopY(), 4, "over net %2d..%2d studs")
end

function ServeSplit.seamBin(r: Rec): string
	return bin(r.seamGap, 3, "seam gap %2d..%2d studs")
end

function ServeSplit.movedBin(r: Rec): string
	return bin(r.moved, 5, "moved %2d..%2d studs")
end

function ServeSplit.roleBin(r: Rec): string
	return r.receiverRole or "(none)"
end

function ServeSplit.passBin(r: Rec): string
	return bin(r.passQ, 0.25, "pass q %.2f..%.2f")
end

function ServeSplit.attackBin(r: Rec): string
	if r.firstKind == nil then
		return "(no reception)"
	end
	return if r.attackerRole then `{r.attackerRole} -> {r.attackResult}` else "(no first attack)"
end

function ServeSplit.attackResultBin(r: Rec): string
	return r.attackResult or "(no first attack)"
end

-- Where the first-ball attack landed: "short pin corner" (|X| < 12 and |Z| >= 18), "short" (other |X| < 12), "mid-deep".
function ServeSplit.attackLandBin(r: Rec): string?
	local p = r.attackLand
	if p == nil then
		return nil
	end
	if math.abs(p.X) < 12 then
		return if math.abs(p.Z) >= 18 then "short pin corner" else "short"
	end
	return "mid-deep"
end

-- How repeatable the exchange after a serve is: records grouped by the serve (server id + the launch velocity's X and Y
-- rounded to 1 stud/s: the same depth and pitch, any spot along the baseline / yaw), the number of groups, and the share of first-ball attack landings in
-- their group's most common 6-stud cell. Near 1 = the serve fixes the first attack.
function ServeSplit.repeats(recs: { Rec }, filter: ((Rec) -> boolean)?): (number, number, number)
	local groups: { [string]: { [string]: number } } = {}
	local n, nGroups = 0, 0
	for _, r in recs do
		if (filter and not filter(r)) or r.attackLand == nil then
			continue
		end
		local key = string.format("%d|%d|%d", r.server, math.round(r.v0.X), math.round(r.v0.Y))
		local g = groups[key]
		if not g then
			g = {}
			groups[key] = g
			nGroups += 1
		end
		local a = r.attackLand :: Vector3
		local cell = `{math.round(a.X / 6)}|{math.round(a.Z / 6)}`
		g[cell] = (g[cell] or 0) + 1
		n += 1
	end
	local modal = 0
	for _, g in groups do
		local best = 0
		for _, c in g do
			best = math.max(best, c)
		end
		modal += best
	end
	return n, nGroups, if n > 0 then modal / n else 0
end

function ServeSplit.firstKindBin(r: Rec): string
	return r.firstKind or "(none)"
end

export type Row = {
	label: string,
	n: number,
	sideOut: number,
	ace: number,
	err: number,
	firstDt: number?,
	flight: number,
	passQ: number?,
}

-- The rows of one split: count, side-out / ace / error shares, mean first-touch time and flight time, sorted by label.
function ServeSplit.split(recs: { Rec }, key: (Rec) -> string?, filter: ((Rec) -> boolean)?): { Row }
	local acc: {
		[string]: {
			n: number,
			so: number,
			ace: number,
			err: number,
			dt: number,
			dtN: number,
			fl: number,
			pq: number,
			pqN: number,
		},
	} =
		{}
	for _, r in recs do
		if filter and not filter(r) then
			continue
		end
		local label = key(r)
		if label == nil then
			continue
		end
		local a = acc[label]
		if not a then
			a = { n = 0, so = 0, ace = 0, err = 0, dt = 0, dtN = 0, fl = 0, pq = 0, pqN = 0 }
			acc[label] = a
		end
		a.n += 1
		a.so += if r.sideOut then 1 else 0
		a.ace += if r.ace then 1 else 0
		a.err += if r.err then 1 else 0
		a.fl += r.flight
		if r.passQ then
			a.pq += r.passQ
			a.pqN += 1
		end
		if r.firstDt then
			a.dt += r.firstDt
			a.dtN += 1
		end
	end
	local rows: { Row } = {}
	for label, a in acc do
		table.insert(rows, {
			label = label,
			n = a.n,
			sideOut = a.so / a.n,
			ace = a.ace / a.n,
			err = a.err / a.n,
			firstDt = if a.dtN > 0 then a.dt / a.dtN else nil,
			flight = a.fl / a.n,
			passQ = if a.pqN > 0 then a.pq / a.pqN else nil,
		})
	end
	table.sort(rows, function(x, y)
		return x.label < y.label
	end)
	return rows
end

function ServeSplit.lines(title: string, rows: { Row }): { string }
	local out = {
		title,
		"  | bin | n | side-out | ace | err | flight s | 1st touch s | pass q |",
		"  |---|---|---|---|---|---|---|---|",
	}
	for _, r in rows do
		table.insert(
			out,
			string.format(
				"  | %s | %d | %.1f %% | %.1f %% | %.1f %% | %.2f | %s | %s |",
				r.label,
				r.n,
				r.sideOut * 100,
				r.ace * 100,
				r.err * 100,
				r.flight,
				if r.firstDt then string.format("%.2f", r.firstDt) else "-",
				if r.passQ then string.format("%.3f", r.passQ) else "-"
			)
		)
	end
	return out
end

return ServeSplit

--!strict
-- R-063 addendum (8:55 AM Nov 28): pass distance from the setter target. From MatchLog events (read-only metric).
-- A possession = a team's accepted touches in a row (a Block touch doesn't count: the touch after it is touch 1 again,
-- the volleyball rule). The pass = a possession's touch 1 (not a serve); where it went = the same team's touch 2
-- contact (the new ball's p0 in the touch event). Distance = flat |touch 2 contact - BotTeam.setterTarget(side)|,
-- side = BotBrain.sideSign(team). A pass with no touch 2 (the ball died, went over, or the other team touched next)
-- counts in `noSecond`. Split by what was passed: "serve" (touch 1 right after the serve) or "dig" (anything else).
-- Per split: n, median distance, share <= IN_SYSTEM studs, and the no-touch-2 count.
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")

local PassDist = {}

PassDist.IN_SYSTEM = 8 -- studs (R-063 addendum: "most passes in system (<= 8 studs)")

export type Split = { dists: { number }, noSecond: number }

local function vec(a: any): Vector3?
	if type(a) ~= "table" or type(a[1]) ~= "number" or type(a[2]) ~= "number" or type(a[3]) ~= "number" then
		return nil
	end
	return Vector3.new(a[1], a[2], a[3])
end

function PassDist.distance(team: string, contact: Vector3): number
	local tgt = BotTeam.setterTarget(BotBrain.sideSign(team))
	return Vector3.new(contact.X - tgt.X, 0, contact.Z - tgt.Z).Magnitude
end

-- Splits { serve = Split, dig = Split } from decoded events (MatchRecord.decodeAll), in log order.
-- `only` (A-187, tests/TeamSplit): count only that team's passes (its letter in these events); nil = both teams.
function PassDist.collect(events: { any }, only: string?): { [string]: Split }
	local out: { [string]: Split } =
		{ serve = { dists = {}, noSecond = 0 }, dig = { dists = {}, noSecond = 0 } }
	local team: string? = nil -- the possession's team
	local count = 0 -- its touches so far (blocks excluded)
	local pending: string? = nil -- the split of a touch-1 pass waiting for its touch 2
	local afterServe = false
	local function close()
		if pending then
			if only == nil or team == only then
				out[pending].noSecond += 1
			end
			pending = nil
		end
	end
	for _, e in events do
		if e.ev == "rally" then
			close()
			team, count, afterServe = nil, 0, false
		elseif e.ev == "touch" and e.accepted and type(e.team) == "string" then
			if e.serve then
				close()
				team, count, afterServe = e.team, 0, true
			else
				if e.team ~= team then
					close()
					afterServe = afterServe and team ~= nil and count == 0
					team, count = e.team, 0
				end
				if e.kind == "Block" then
					count = 0 -- the touch after a block is touch 1 again
					afterServe = false
				else
					count += 1
					if count == 1 then
						pending = if afterServe then "serve" else "dig"
						afterServe = false
					elseif count == 2 and pending then
						local c = vec(e.contact)
						if c and (only == nil or e.team == only) then
							table.insert(out[pending].dists, PassDist.distance(e.team, c))
						end
						pending = nil
					end
				end
			end
		end
	end
	close()
	return out
end

function PassDist.merge(into: { [string]: Split }, more: { [string]: Split })
	for key, s in more do
		local t = into[key]
		for _, d in s.dists do
			table.insert(t.dists, d)
		end
		t.noSecond += s.noSecond
	end
end

function PassDist.median(xs: { number }): number?
	if #xs == 0 then
		return nil
	end
	local s = table.clone(xs)
	table.sort(s)
	local m = (#s + 1) / 2
	local lo, hi = s[math.floor(m)], s[math.ceil(m)]
	return (lo + hi) / 2
end

function PassDist.report(splits: { [string]: Split }): { string }
	local lines = {}
	for _, key in { "serve", "dig" } do
		local s = splits[key]
		local n = #s.dists
		local within = 0
		for _, d in s.dists do
			if d <= PassDist.IN_SYSTEM then
				within += 1
			end
		end
		local med = PassDist.median(s.dists)
		table.insert(
			lines,
			string.format(
				"%-5s passes %5d  median %s studs  <= %d studs %5.1f %%  no touch 2 %d",
				key,
				n,
				if med then string.format("%5.2f", med) else "  -  ",
				PassDist.IN_SYSTEM,
				if n > 0 then 100 * within / n else 0,
				s.noSecond
			)
		)
	end
	return lines
end

return PassDist

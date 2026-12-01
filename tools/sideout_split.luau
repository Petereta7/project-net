--!strict
-- T-104 part 2 (A-072.4): where the side-out goes. Reads MatchLog files (a directory reads every *.jsonl under it,
-- one level of worker folders too) and splits each rally the receiving team wins:
--   * first-ball side-out: won before the serving team played the ball again (a Block doesn't count as playing it);
--   * transition side-out: won after the serving team dug / played it at least once.
-- Also: the attacking team's errors (a rally lost by the team of its last Spike / Feint, the ball landing Out or a
-- fault), the stamina-empty share, and the glide events (T-104 part 2's `glide`; 0 with Bot.BlockGlide off).
-- T-097 part 2 gate (A-114): the same rallies by serving team (A / B), and every side-out by how it ended, from the last
-- accepted touch: the receivers' ball landing In on the servers' side (a kill, first-ball or transition), the servers'
-- serve Out, the servers' other touch Out (an attack / free ball / dig error), or the servers' own touch landing In on
-- their own side (a shanked dig / pass).
-- Usage: lune run tools/sideout_split <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

local paths: { string } = {}
local function add(path: string)
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				add(full)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(paths, full)
			end
		end
	else
		table.insert(paths, path)
	end
end
for _, arg in process.args do
	add(arg)
end
if #paths == 0 then
	print("usage: lune run tools/sideout_split <dir-or-log> [more...]")
	process.exit(2)
end

local c = {
	rallies = 0,
	sideOuts = 0,
	firstBall = 0,
	transition = 0,
	firstBallChances = 0, -- rallies with a receiving-team first attack
	attackErrors = 0,
	attacks = 0,
	fbAttacks = 0, -- the receivers' first attack of a rally (first-ball)
	fbKills = 0, -- ... that won the point before the serving team played it again
	fbBlocked = 0, -- ... whose next touch was a serving-team Block
	fbNoAttack = 0, -- rallies the receivers never attacked before the serving team played it
	trAttacks = 0, -- every other attack
	trKills = 0,
	glides = 0,
	glideSides = { [-1] = 0, [0] = 0, [1] = 0 },
}
-- A-114: per serving team, the side-outs by how they ended
local END_KEYS = { "killFirst", "killTransition", "serveOut", "serversOut", "serversOwnIn", "other" }
local byTeam: { [string]: { [string]: number } } = {}
local function teamRow(team: string): { [string]: number }
	local row = byTeam[team]
	if not row then
		row = { rallies = 0, sideOuts = 0 }
		for _, k in END_KEYS do
			row[k] = 0
		end
		byTeam[team] = row
	end
	return row
end

for _, path in paths do
	local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
	local serving: string? = nil
	local touches: { any } = {}
	for _, e in events do
		local ev = e.ev
		if ev == "rally" then
			serving = e.serving
			touches = {}
		elseif ev == "touch" and e.accepted then
			table.insert(touches, e)
		elseif ev == "glide" then
			c.glides += 1
			local s = tonumber(e.side) or 0
			c.glideSides[s] = (c.glideSides[s] or 0) + 1
		elseif ev == "point" and serving then
			c.rallies += 1
			local played = false -- the serving team touched it again (not a block) before the end
			local firstAttack = false
			for i = 2, #touches do
				local t = touches[i]
				if t.team == serving and t.kind ~= "Block" then
					played = true
					break
				end
				if t.team ~= serving and (t.kind == "Spike" or t.kind == "Feint") then
					firstAttack = true
				end
			end
			if firstAttack then
				c.firstBallChances += 1
			else
				c.fbNoAttack += 1
			end
			-- per attack: first-ball (the receivers' first, before the serving team played it) or not; a kill = the
			-- attacking team won and nobody but a blocker touched it after
			local seenFirst = false
			for i, t in touches do
				if (t.kind == "Spike" or t.kind == "Feint") and not t.serve then
					local kill = e.team == t.team
					local blocked = false
					for j = i + 1, #touches do
						if touches[j].kind ~= "Block" then
							kill = false
							break
						end
						blocked = true
					end
					local fb = not seenFirst and t.team ~= serving
					local before = true
					for j = 2, i - 1 do
						if touches[j].team == serving and touches[j].kind ~= "Block" then
							before = false
						end
					end
					fb = fb and before
					if t.team ~= serving then
						seenFirst = true
					end
					if fb then
						c.fbAttacks += 1
						if kill and not blocked then
							c.fbKills += 1
						end
						local nx = touches[i + 1]
						if nx and nx.kind == "Block" then
							c.fbBlocked += 1
						end
					else
						c.trAttacks += 1
						if kill and not blocked then
							c.trKills += 1
						end
					end
				end
			end
			local row = teamRow(serving)
			row.rallies += 1
			if e.team ~= serving then
				c.sideOuts += 1
				if played then
					c.transition += 1
				else
					c.firstBall += 1
				end
				row.sideOuts += 1
				local lastTouch = touches[#touches]
				local key = "other"
				if lastTouch and lastTouch.team ~= serving and e.reason == "In" then
					key = if played then "killTransition" else "killFirst"
				elseif lastTouch and lastTouch.team == serving and e.reason ~= "In" then
					key = if #touches == 1 then "serveOut" else "serversOut"
				elseif lastTouch and lastTouch.team == serving then
					key = "serversOwnIn"
				end
				row[key] += 1
			end
			local last: any = nil
			for _, t in touches do
				if (t.kind == "Spike" or t.kind == "Feint") and not t.serve then
					c.attacks += 1
					last = t
				end
			end
			if last and e.team ~= last.team and e.reason ~= "In" then
				c.attackErrors += 1
			end
			serving = nil
		end
	end
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f %%", 100 * a / b) else "-"
end

print(`logs {#paths}  rallies {c.rallies}`)
print(
	`side-out {pct(c.sideOuts, c.rallies)} = first-ball {pct(c.firstBall, c.rallies)} + transition {pct(
		c.transition,
		c.rallies
	)}  (first-ball when the receivers attacked first: {pct(c.firstBall, c.firstBallChances)})`
)
print(
	`attacking-team errors {c.attackErrors} ({pct(c.attackErrors, c.rallies)} of rallies)  attacks {c.attacks}`
)
print(
	`first-ball attacks {c.fbAttacks}: clean kill {pct(c.fbKills, c.fbAttacks)}, block touch next {pct(
		c.fbBlocked,
		c.fbAttacks
	)}; rallies with no first-ball attack {pct(c.fbNoAttack, c.rallies)}  |  other attacks {c.trAttacks}: clean kill {pct(
		c.trKills,
		c.trAttacks
	)}`
)
print(`glides {c.glides}  (side -1 {c.glideSides[-1]}, square {c.glideSides[0]}, +1 {c.glideSides[1]})`)

local teams: { string } = {}
for team in byTeam do
	table.insert(teams, team)
end
table.sort(teams)
print("by serving team (A-114): side-out % of that team's serves, then each end's share of its rallies")
print(
	"  team  rallies  side-out  receivers' kill first-ball / transition  servers' serve Out / other Out / own-side In  other"
)
for _, team in teams do
	local r = byTeam[team]
	print(
		string.format(
			"  %-4s  %7d  %8s  %18s / %-10s  %16s / %-9s / %-11s  %s",
			team,
			r.rallies,
			pct(r.sideOuts, r.rallies),
			pct(r.killFirst, r.rallies),
			pct(r.killTransition, r.rallies),
			pct(r.serveOut, r.rallies),
			pct(r.serversOut, r.rallies),
			pct(r.serversOwnIn, r.rallies),
			pct(r.other, r.rallies)
		)
	)
end

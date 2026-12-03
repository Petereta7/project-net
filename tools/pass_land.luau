--!strict
-- A-148 (Q-103): where MatchSim's Receive passes land, binned as Coder A binned the live ones (STATUS-A, T-147 step 1
-- Studio row: 95 live receives, 4-6 studs off the net for 66, 6-8 for 9, under 4 for 2). For every accepted Receive
-- it takes the new ball's own plan (BallSim.plan: where the centre reaches the floor) and prints the flat distance of
-- that landing from the net (|X|), split by what was received (the serve / an attack / a free ball), plus the passes
-- that land over the net or into it. Also the apex height and the toucher's distance from the net.
-- Usage: lune run tools/pass_land [seeds=8] [first=8500] [rallies=40] [key=value tune overrides...]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchSim = require("../tests/MatchSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local seeds = tonumber(process.args[1]) or 8
local first = tonumber(process.args[2]) or 8500
local rallies = tonumber(process.args[3]) or 40
local overrides: { [string]: number } = {}
-- `crn=1` = MatchSim's crn streams (as tests/Ape.spec), `practice=0` = a scored match, `oldwindow=1` = the T-147 step 1
-- ape window (BotBrain._apeOldWindowForTests)
local crn, practice = false, true
for i = 4, #process.args do
	local k, v = string.match(process.args[i], "^([^=]+)=(.+)$")
	if k == "crn" then
		crn = v == "1"
	elseif k == "oldwindow" then
		BotBrain._apeOldWindowForTests = v == "1"
	elseif k == "practice" then
		practice = v ~= "0"
	elseif k and tonumber(v) then
		overrides[k :: string] = tonumber(v) :: number
	end
end

local BINS = { 4, 6, 8, 10, 14 }
local function binOf(d: number): number
	for i, edge in BINS do
		if d < edge then
			return i
		end
	end
	return #BINS + 1
end
local function binName(i: number): string
	if i == 1 then
		return `<{BINS[1]}`
	elseif i > #BINS then
		return `>={BINS[#BINS]}`
	end
	return `{BINS[i - 1]}-{BINS[i]}`
end

type Group =
	{ n: number, bins: { number }, over: number, net: number, sum: number, apex: number, from: number }
local groups: { [string]: Group } = {}
local order = { "serve", "attack", "free", "all" }
for _, name in order do
	groups[name] =
		{ n = 0, bins = table.create(#BINS + 1, 0), over = 0, net = 0, sum = 0, apex = 0, from = 0 }
end
local samples: { number } = {}
-- the ape window (BotBrain.apeWindow from the pass contact + reaction + 0.2, as apeChoice's first contact): the ball's
-- height when it opens, binned; and the apes (the same team's next accepted touch is a Spike / Feint) per bin
local WIN_BINS = { 3, 6, 9, 12 }
local winCount = table.create(#WIN_BINS + 2, 0) -- last = never opens
local winApes = table.create(#WIN_BINS + 2, 0)
local apeRows: { string } = {}
local function winBin(y: number?): number
	if y == nil then
		return #WIN_BINS + 2
	end
	for i, edge in WIN_BINS do
		if y < edge then
			return i
		end
	end
	return #WIN_BINS + 1
end

local function add(name: string, d: number?, over: boolean, net: boolean, apexY: number, fromNet: number)
	local g = groups[name]
	g.n += 1
	g.apex += apexY
	g.from += fromNet
	if net then
		g.net += 1
	elseif over then
		g.over += 1
	elseif d then
		g.bins[binOf(d)] += 1
		g.sum += d
	end
end

local t0 = os.clock()
Tune.withOverrides(overrides, function()
	for s = first, first + seeds - 1 do
		local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = s, practice = practice, crn = crn }) :: any
		local seen = 0
		local prevKind: string? = nil
		local pending: { team: string, bin: number, land: number, winY: number?, from: number }? = nil
		local function teamOf(id: number?): string?
			for _, b in sim.bots do
				if b.id == id then
					return b.team
				end
			end
			return nil
		end
		sim.onStep = function(sm: any)
			local ball = sm.ball
			if ball == nil or ball.version == seen then
				return
			end
			seen = ball.version
			local before = prevKind
			prevKind = ball.kind
			local p = pending
			if p and ball.kind ~= "Toss" then
				pending = nil
				if (ball.kind == "Spike" or ball.kind == "Feint") and teamOf(ball.toucher) == p.team then
					winApes[p.bin] += 1
					table.insert(
						apeRows,
						string.format(
							"  ape: pass from %.1f off the net lands %.1f off, window opens at Y %s; contact %.1f off at Y %.1f",
							p.from,
							p.land,
							if p.winY then string.format("%.1f", p.winY) else "never",
							math.abs(ball.traj.p0.X),
							ball.traj.p0.Y
						)
					)
				end
			end
			if ball.kind ~= "Receive" then
				return
			end
			local traj = ball.traj
			local plan = ball.plan
			local side = if traj.p0.X >= 0 then 1 else -1
			local landX = plan.landPos.X
			local over = landX * side < 0
			local net = plan.netTime ~= nil
			local apexT = math.max(Trajectory.apexTime(traj), traj.t0)
			local apexY = Trajectory.positionAt(traj, apexT).Y
			local what = if before == "Serve" or before == "Toss"
				then "serve"
				elseif before == "Spike" or before == "Feint" or before == "Block" then "attack"
				else "free"
			local d = math.abs(landX)
			add(what, d, over, net, apexY, math.abs(traj.p0.X))
			add("all", d, over, net, apexY, math.abs(traj.p0.X))
			if not over and not net then
				table.insert(samples, d)
			end
			local win = BotBrain.apeWindow(traj, traj.t0 + BotLimits.reaction() + 0.2, plan.landTime, side)
			local winY = if win then Trajectory.positionAt(traj, win).Y else nil
			local bin = winBin(winY)
			winCount[bin] += 1
			pending = {
				team = teamOf(ball.toucher) or "?",
				bin = bin,
				land = d,
				winY = winY,
				from = math.abs(traj.p0.X),
			}
		end
		for _ = 1, rallies do
			MatchSim.rally(sim)
		end
	end
end)

local parts = {}
for k, v in overrides do
	table.insert(parts, `{k}={v}`)
end
table.sort(parts)
print(
	string.format(
		"[pass_land] seeds %d..%d x %d rallies, 6v6, crn %s, practice %s, overrides: %s",
		first,
		first + seeds - 1,
		rallies,
		tostring(crn),
		tostring(practice),
		if #parts > 0 then table.concat(parts, " ") else "none"
	)
)
local header = { "received", "n" }
for i = 1, #BINS + 1 do
	table.insert(header, binName(i))
end
table.insert(header, "over")
table.insert(header, "net")
table.insert(header, "mean land")
table.insert(header, "mean apex Y")
table.insert(header, "mean from net")
print("| " .. table.concat(header, " | ") .. " |")
for _, name in order do
	local g = groups[name]
	local row = { name, tostring(g.n) }
	for i = 1, #BINS + 1 do
		table.insert(row, tostring(g.bins[i]))
	end
	local landed = g.n - g.over - g.net
	table.insert(row, tostring(g.over))
	table.insert(row, tostring(g.net))
	table.insert(row, if landed > 0 then string.format("%.2f", g.sum / landed) else "-")
	table.insert(row, if g.n > 0 then string.format("%.2f", g.apex / g.n) else "-")
	table.insert(row, if g.n > 0 then string.format("%.2f", g.from / g.n) else "-")
	print("| " .. table.concat(row, " | ") .. " |")
end
table.sort(samples)
if #samples > 0 then
	local function q(p: number): number
		return samples[math.clamp(math.floor(p * #samples + 0.5), 1, #samples)]
	end
	print(
		string.format(
			"landing |X| quantiles (own side): p10 %.2f  p25 %.2f  p50 %.2f  p75 %.2f  p90 %.2f",
			q(0.1),
			q(0.25),
			q(0.5),
			q(0.75),
			q(0.9)
		)
	)
end
print(
	string.format(
		"ape window: Bot.ApeNetDist %s, lowest spike contact Y %.2f%s",
		tostring(overrides["Bot.ApeNetDist"] or Tune.get("Bot.ApeNetDist")),
		BotBrain.lowestSpikeContactY(),
		if BotBrain._apeOldWindowForTests then " (old window)" else ""
	)
)
local winHead = { "ape window opens at ball Y" }
local winRow = { "passes" }
local apeRow = { "apes after" }
for i = 1, #WIN_BINS + 2 do
	table.insert(
		winHead,
		if i == 1
			then `<{WIN_BINS[1]}`
			elseif i == #WIN_BINS + 1 then `>={WIN_BINS[#WIN_BINS]}`
			elseif i == #WIN_BINS + 2 then "never"
			else `{WIN_BINS[i - 1]}-{WIN_BINS[i]}`
	)
	table.insert(winRow, tostring(winCount[i]))
	table.insert(apeRow, tostring(winApes[i]))
end
print("| " .. table.concat(winHead, " | ") .. " |")
print("| " .. table.concat(winRow, " | ") .. " |")
print("| " .. table.concat(apeRow, " | ") .. " |")
for _, line in apeRows do
	print(line)
end
print(string.format("(%.1f s)", os.clock() - t0))

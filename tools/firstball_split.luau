--!strict
-- A-085 step 1: where the first-ball kill goes. Reads MatchLog files (a directory reads every *.jsonl under it, one
-- level of worker folders too) and takes each rally's FIRST-BALL attack: the receiving team's first Spike / Feint
-- before the serving team played the ball again (a Block doesn't count as playing it; tools/sideout_split's rule).
-- For each one it joins:
--   * the set: the receivers' last Set touch before the attack, and the last `setplan` (A-085 audit) of that team
--     before that Set: the chosen option, the pass error (-1 = out of system), every option's HitterReady slack;
--   * the pass: receive -> set time (the ball's trip to the setter) and the set -> attack time;
--   * the hitter at the set contact (`setcontact`): flat distance to its task's goal, the goal's due time - now;
--   * the attack (`attack` + its touch): running / standing, contact height, spike speed, the opponents at contact
--     (`defMotion`: moving > 1 stud/s on the ground, airborne; the probe's jumpers);
--   * the outcome: kill (no touch after, attackers win) / error (no touch after, attackers lose) / stuff (a block,
--     then nothing, attackers lose) / tool (a block, then nothing, attackers win) / block touch -> played (a block,
--     then more touches) / dug (the next touch is an opponent's non-block).
-- Options: the setplan's choice when the attacker is that hitter; "off-plan" = someone else hit; "no set" = the
-- receivers' attack had no Set touch before it (a 2nd-touch attack); "no plan" = a Set with no setplan (logs from
-- before A-085, or a set planned outside chooseSet).
-- Usage: lune run tools/firstball_split <dir-or-log> [more...]
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")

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
	elseif fs.isFile(path) then
		table.insert(paths, path)
	else
		print(`not found: {path}`)
		process.exit(2)
	end
end
if #process.args == 0 then
	print("usage: lune run tools/firstball_split <dir-or-log> [more...]")
	process.exit(2)
end
for _, a in process.args do
	add(a)
end

local OUTCOMES = { "kill", "tool", "stuff", "blockPlayed", "dug", "error" }

type Row = {
	team: string, -- the attacking (receiving) team
	option: string,
	outcome: string,
	passTime: number?,
	setToHit: number?,
	passError: number?,
	slack: number?,
	goalDist: number?,
	goalLeft: number?,
	running: boolean,
	contactY: number,
	power: number,
	moving: number,
	airborne: number,
	jumpers: number,
	topOpen: boolean?, -- the commit's most open cell (by margin) passed its block check (A-085 `top`; nil = no data)
	tookTop: boolean?, -- the commit picked that cell
	stillpoint: boolean, -- the attack touch came out of a Stillpoint pick (touch.pickBlue set)
	flight: number?,
	contactX: number, -- |X| of the contact (distance from the net plane)
	contactZ: number,
	passer: boolean, -- the hitter also took the first touch
	tti: number?, -- digreach: the best defender's time-to-intercept margin (actual)
	ttiIdeal: number?,
	serveToPass: number?, -- the serve's contact -> the first touch
	serveToHit: number, -- the serve's contact -> the attack
	nearLand: number?, -- the nearest defender's flat distance (at contact) to the spike's landing spot
	defTasks: { [string]: number }, -- the defenders' task kinds at contact
}
local rows: { Row } = {}

-- MatchLog writes a Vector3 as [x, y, z]
local function flat(v: any): Vector3
	return if type(v) == "table" then Vector3.new(v[1], 0, v[3]) else Vector3.new(v.X, 0, v.Z)
end
local function height(v: any): number
	return if type(v) == "table" then v[2] else v.Y
end

for _, path in paths do
	local serving: string? = nil
	local seq: { any } = {} -- this rally's events in order (accepted touches, setplan, setcontact, attack)
	for line in string.gmatch(fs.readFile(path), "[^\n]+") do
		local e = MatchLog.decode(line) :: any
		local ev = e.ev
		if ev == "rally" then
			serving = e.serving
			seq = {}
		elseif
			(ev == "touch" and e.accepted)
			or ev == "setplan"
			or ev == "setcontact"
			or ev == "attack"
			or ev == "digreach"
			or (ev == "decision" and e.action == "aim_commit")
		then
			table.insert(seq, e)
		elseif ev == "point" and serving then
			-- the touches, and the first-ball attack index
			local touches: { any } = {}
			for _, x in seq do
				if x.ev == "touch" then
					table.insert(touches, x)
				end
			end
			local fb: number? = nil
			for i = 2, #touches do
				local t = touches[i]
				if t.team == serving and t.kind ~= "Block" then
					break
				end
				if t.team ~= serving and (t.kind == "Spike" or t.kind == "Feint") and not t.serve then
					fb = i
					break
				end
			end
			if fb then
				local atk = touches[fb]
				local team = atk.team
				-- outcome
				local outcome: string
				local nx = touches[fb + 1]
				local won = e.team == team
				if not nx then
					outcome = if won then "kill" else "error"
				elseif nx.kind == "Block" then
					local more = false
					for j = fb + 2, #touches do
						if touches[j].kind ~= "Block" then
							more = true
						end
					end
					outcome = if more then "blockPlayed" elseif won then "tool" else "stuff"
				else
					outcome = "dug"
				end
				-- the receive and the set before it
				local recv, set = nil, nil
				for i = 2, fb - 1 do
					local t = touches[i]
					if t.team == team then
						if recv == nil then
							recv = t
						end
						if t.kind == "Set" then
							set = t
						end
					end
				end
				local option = "no set"
				local plan, contact, probe = nil, nil, nil
				if set then
					for _, x in seq do
						if x == set then
							break
						end
						if x.ev == "setplan" and x.team == team then
							plan = x
						elseif x.ev == "setcontact" and x.team == team and x.setter == set.who then
							contact = x
						end
					end
					option = if plan == nil or plan.option == nil
						then "no plan"
						elseif plan.hitter ~= atk.who then "off-plan"
						else plan.option
				end
				local found = false
				for _, x in seq do
					if x == atk then
						found = true
					elseif found and x.ev == "attack" and x.hitter == atk.who then
						probe = x
						break
					elseif x.ev == "attack" and x.hitter == atk.who and x.frame == atk.frame then
						probe = x -- emitted before its touch on the same frame
					end
				end
				local reach = nil
				for _, x in seq do
					if x.ev == "digreach" and x.who == atk.who and x.frame == atk.frame then
						reach = x
					end
				end
				local aimc = nil
				for _, x in seq do
					if x == atk then
						break
					end
					if x.ev == "decision" and x.bot == atk.who then
						aimc = x.params
					end
				end
				local topOpen, tookTop = nil, nil
				if aimc and aimc.top and aimc.top[1] and aimc.top[1].covered ~= nil then
					local top = aimc.top[1]
					topOpen = not top.covered
					local c = aimc.cell
					tookTop = c ~= nil and (flat(c) - flat(top.cell)).Magnitude < 1e-3
				end
				local slack: number? = nil
				if plan and plan.options then
					for _, o in plan.options do
						if o.hitter == atk.who then
							slack = o.slack
						end
					end
				end
				local goalDist, goalLeft = nil, nil
				if contact and contact.mates then
					for _, m in contact.mates do
						if m.id == atk.who and m.goal then
							goalDist = (flat(m.pos) - flat(m.goal)).Magnitude
							goalLeft = if m.goalAt then m.goalAt - set.t else nil
						end
					end
				end
				local nearLand: number? = nil
				if reach and reach.landPos and probe and probe.defenders then
					for _, d in probe.defenders do
						local dd = (flat(d.pos) - flat(reach.landPos)).Magnitude
						if nearLand == nil or dd < nearLand then
							nearLand = dd
						end
					end
				end
				local defTasks: { [string]: number } = {}
				local moving, airborne = 0, 0
				if probe and probe.defMotion then
					for _, d in probe.defMotion do
						local tk = d.task or "none"
						defTasks[tk] = (defTasks[tk] or 0) + 1
						if d.air then
							airborne += 1
						elseif d.speed > 1 then
							moving += 1
						end
					end
				end
				table.insert(rows, {
					team = team,
					option = option,
					outcome = outcome,
					passTime = if recv and set then set.t - recv.t else nil,
					setToHit = if set then atk.t - set.t else nil,
					passError = if plan then plan.passError else nil,
					slack = slack,
					goalDist = goalDist,
					goalLeft = goalLeft,
					running = probe ~= nil and probe.running == true,
					contactY = height(atk.contact),
					power = atk.power,
					moving = moving,
					airborne = airborne,
					jumpers = if probe then probe.jumpers or 0 else 0,
					topOpen = topOpen,
					tookTop = tookTop,
					stillpoint = atk.pickBlue ~= nil,
					flight = if reach then reach.flight else nil,
					contactX = math.abs(
						if type(atk.contact) == "table" then atk.contact[1] else atk.contact.X
					),
					nearLand = nearLand,
					serveToPass = if recv then recv.t - touches[1].t else nil,
					serveToHit = atk.t - touches[1].t,
					defTasks = defTasks,
					passer = recv ~= nil and recv.who == atk.who,
					tti = if reach then reach.tti else nil,
					ttiIdeal = if reach then reach.ttiIdeal else nil,
					contactZ = if type(atk.contact) == "table" then atk.contact[3] else atk.contact.Z,
				})
			end
			serving = nil
		end
	end
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f", 100 * a / b) else "-"
end
local function median(xs: { number }): string
	if #xs == 0 then
		return "-"
	end
	table.sort(xs)
	local n = #xs
	local m = if n % 2 == 1 then xs[(n + 1) // 2] else (xs[n // 2] + xs[n // 2 + 1]) / 2
	return string.format("%.2f", m)
end
local function mean(xs: { number }): string
	if #xs == 0 then
		return "-"
	end
	local s = 0
	for _, x in xs do
		s += x
	end
	return string.format("%.2f", s / #xs)
end

-- group by option
local order = { "outside", "opposite", "middle", "pipe", "off-plan", "no set", "no plan" }
local groups: { [string]: { Row } } = {}
for _, r in rows do
	groups[r.option] = groups[r.option] or {}
	table.insert(groups[r.option], r)
	groups.all = groups.all or {}
	table.insert(groups.all, r)
end
table.insert(order, "all")

print(`logs {#paths}  first-ball attacks {#rows}`)
print("")
print("| option | n | share % | kill | tool | stuff | block→played | dug | error | (kill + tool) % |")
print("|---|---|---|---|---|---|---|---|---|---|")
for _, name in order do
	local g = groups[name]
	if g then
		local c: { [string]: number } = {}
		for _, r in g do
			c[r.outcome] = (c[r.outcome] or 0) + 1
		end
		local cells = {}
		for _, o in OUTCOMES do
			table.insert(cells, pct(c[o] or 0, #g))
		end
		print(
			`| {name} | {#g} | {pct(#g, #rows)} | {table.concat(cells, " | ")} | {pct(
				(c.kill or 0) + (c.tool or 0),
				#g
			)} |`
		)
	end
end
print("")
print(
	"| option | pass s (p50) | set→hit s | pass error p50 (oos %) | slack p50 (< 0 %) | goal dist p50 (> 1 %) | goal left p50 | running % | contact Y | speed | defenders moving | airborne | jumpers |"
)
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for _, name in order do
	local g = groups[name]
	if g then
		local pt, sh, pe, sl, gd, gl, cy, pw, mv, ab, jp = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
		local oos, neg, far, run = 0, 0, 0, 0
		for _, r in g do
			if r.passTime then
				table.insert(pt, r.passTime)
			end
			if r.setToHit then
				table.insert(sh, r.setToHit)
			end
			if r.passError then
				if r.passError < 0 then
					oos += 1
				else
					table.insert(pe, r.passError)
				end
			end
			if r.slack then
				table.insert(sl, r.slack)
				if r.slack < 0 then
					neg += 1
				end
			end
			if r.goalDist then
				table.insert(gd, r.goalDist)
				if r.goalDist > 1 then
					far += 1
				end
			end
			if r.goalLeft then
				table.insert(gl, r.goalLeft)
			end
			if r.running then
				run += 1
			end
			table.insert(cy, r.contactY)
			table.insert(pw, r.power)
			table.insert(mv, r.moving)
			table.insert(ab, r.airborne)
			table.insert(jp, r.jumpers)
		end
		print(
			`| {name} | {median(pt)} | {median(sh)} | {median(pe)} ({pct(oos, #g)}) | {median(sl)} ({pct(
				neg,
				#sl
			)}) | {median(gd)} ({pct(far, #gd)}) | {median(gl)} | {pct(run, #g)} | {mean(cy)} | {mean(pw)} | {mean(
				mv
			)} | {mean(ab)} | {mean(jp)} |`
		)
	end
end
print("")
-- By attacking team (a crossed run, teamparams=, gives each team its own params: its attacks face the other's defence)
print(
	"| attacking team | n | (kill + tool) % | dug % | outside share % | outside (kill + tool) % | opposite (kill + tool) % |"
)
print("|---|---|---|---|---|---|---|")
for _, team in { "A", "B" } do
	local n, kt, dug, out, outKt, opp, oppKt = 0, 0, 0, 0, 0, 0, 0
	for _, r in rows do
		if r.team == team then
			n += 1
			local k = r.outcome == "kill" or r.outcome == "tool"
			if k then
				kt += 1
			end
			if r.outcome == "dug" then
				dug += 1
			end
			if r.option == "outside" then
				out += 1
				if k then
					outKt += 1
				end
			elseif r.option == "opposite" then
				opp += 1
				if k then
					oppKt += 1
				end
			end
		end
	end
	print(
		`| {team} | {n} | {pct(kt, n)} | {pct(dug, n)} | {pct(out, n)} | {pct(outKt, out)} | {pct(oppKt, opp)} |`
	)
end
print("")
print(
	"| option | n | Stillpoint % | (kill + tool) % w/ Stillpoint | w/o | flight s p50 | contact abs X p50 | contact Z p50 |"
)
print("|---|---|---|---|---|---|---|---|")
for _, name in order do
	local g = groups[name]
	if g then
		local sp, spK, ns, nsK = 0, 0, 0, 0
		local fl, cx, cz = {}, {}, {}
		for _, r in g do
			local k = r.outcome == "kill" or r.outcome == "tool"
			if r.stillpoint then
				sp += 1
				spK += if k then 1 else 0
			else
				ns += 1
				nsK += if k then 1 else 0
			end
			if r.flight then
				table.insert(fl, r.flight)
			end
			table.insert(cx, r.contactX)
			table.insert(cz, r.contactZ)
		end
		print(
			`| {name} | {#g} | {pct(sp, #g)} | {pct(spK, sp)} | {pct(nsK, ns)} | {median(fl)} | {median(cx)} | {median(
				cz
			)} |`
		)
	end
end
print("")
-- Contact Z bins (6 studs) for the pin options, by attacking team: share and (kill + tool) %
for _, name in { "outside", "opposite" } do
	local g = groups[name]
	if g then
		for _, team in { "A", "B" } do
			local bins: { [number]: { n: number, k: number } } = {}
			local keys = {}
			for _, r in g do
				if r.team == team then
					local key = math.floor(r.contactZ / 6) * 6
					if not bins[key] then
						bins[key] = { n = 0, k = 0 }
						table.insert(keys, key)
					end
					bins[key].n += 1
					if r.outcome == "kill" or r.outcome == "tool" then
						bins[key].k += 1
					end
				end
			end
			table.sort(keys)
			local cells = {}
			for _, key in keys do
				table.insert(cells, `[{key},{key + 6}) {bins[key].n} @ {pct(bins[key].k, bins[key].n)}`)
			end
			print(`{name} {team}: {table.concat(cells, "  ")}`)
		end
	end
end
print("")
print(
	"| option | hitter passed % | (kill + tool) % when it passed | when not | tti p50 (kills / dug) | tti ideal p50 |"
)
print("|---|---|---|---|---|---|")
for _, name in { "outside", "opposite", "all" } do
	local g = groups[name]
	if g then
		local ps, psK, np, npK = 0, 0, 0, 0
		local tk, td, ti = {}, {}, {}
		for _, r in g do
			local k = r.outcome == "kill" or r.outcome == "tool"
			if r.passer then
				ps += 1
				psK += if k then 1 else 0
			else
				np += 1
				npK += if k then 1 else 0
			end
			if r.tti then
				table.insert(if k then tk else td, r.tti)
			end
			if r.ttiIdeal then
				table.insert(ti, r.ttiIdeal)
			end
		end
		print(
			`| {name} | {pct(ps, #g)} | {pct(psK, ps)} | {pct(npK, np)} | {median(tk)} / {median(td)} | {median(
				ti
			)} |`
		)
	end
end
print("")
print(
	"| option | nearest defender to the landing p50 (kills / dug) | defenders' tasks at contact (mean per attack) |"
)
print("|---|---|---|")
for _, name in { "outside", "opposite", "all" } do
	local g = groups[name]
	if g then
		local nk, nd = {}, {}
		local tasks: { [string]: number } = {}
		for _, r in g do
			local k = r.outcome == "kill" or r.outcome == "tool"
			if r.nearLand then
				table.insert(if k then nk else nd, r.nearLand)
			end
			for tk, n in r.defTasks do
				tasks[tk] = (tasks[tk] or 0) + n
			end
		end
		local names = {}
		for tk in tasks do
			table.insert(names, tk)
		end
		table.sort(names)
		local cells = {}
		for _, tk in names do
			table.insert(cells, string.format("%s %.2f", tk, tasks[tk] / #g))
		end
		print(`| {name} | {median(nk)} / {median(nd)} | {table.concat(cells, ", ")} |`)
	end
end
print("")
print("| option | serve→pass s p50 | serve→hit s p50 |")
print("|---|---|---|")
for _, name in { "outside", "opposite", "all" } do
	local g = groups[name]
	if g then
		local sp, sh = {}, {}
		for _, r in g do
			if r.serveToPass then
				table.insert(sp, r.serveToPass)
			end
			table.insert(sh, r.serveToHit)
		end
		print(`| {name} | {median(sp)} | {median(sh)} |`)
	end
end
print("")
print(
	"| option | commits with data | most open cell passes the block check % | picked it % | (kill + tool) % picked / not |"
)
print("|---|---|---|---|---|")
for _, name in order do
	local g = groups[name]
	if g then
		local n, open, took, tk, tkK, nt, ntK = 0, 0, 0, 0, 0, 0, 0
		for _, r in g do
			if r.topOpen ~= nil then
				n += 1
				local k = r.outcome == "kill" or r.outcome == "tool"
				open += if r.topOpen then 1 else 0
				if r.tookTop then
					took += 1
					tk += 1
					tkK += if k then 1 else 0
				else
					nt += 1
					ntK += if k then 1 else 0
				end
			end
		end
		print(`| {name} | {n} | {pct(open, n)} | {pct(took, n)} | {pct(tkK, tk)} / {pct(ntK, nt)} |`)
	end
end

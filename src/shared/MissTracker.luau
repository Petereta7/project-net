--!strict
-- T-094 spec 2: the missed-ball audit's bookkeeping, shared by MatchSim and BotService (sim = game). Pure.
-- From the touch that sent the ball until it comes down, it holds the defending team's view: each defender's root
-- at the contact (BotBrain.defenders), every task it was handed and every Receive / Dive press it made with the
-- server's answer. `finish` runs BotTeam.missAudit on that and returns the `miss` event's fields.
--   start      at an accepted touch (kind "Stillpoint" = a pick flight: never audited, the defenders are held)
--   noteTask   per frame / per applied task: a new task table is copied (the runner clears diveAt / pressAt)
--   notePress  a press (result nil = "missed" until an answer), or the answer to the last press of that kind
--   finish     at an In landing on `side`: (fields, nil) or (nil, skip stat) — "missAuditSkipped" (the ball changed
--              path since the touch: a net bounce, or a tape not handed to `retape`) or "missAuditPick"
--   retape     R-104: at a tape deflection of the audited path: the audit follows the post-tape path (its new version),
--              with the defenders from where they stand at the tape (their reaction counted from the tape time)
-- `version` is anything the caller can compare by identity (MatchSim: the ball version; game: the live trajectory).

local BotBrain = require("./BotBrain")
local BotTeam = require("./BotTeam")
local Trajectory = require("./Trajectory")

local MissTracker = {}

export type Audit = {
	version: any,
	team: string, -- the defending team (the toucher's opponents)
	hitter: number,
	kind: string, -- the touch that sent the ball (Spike / Serve / Block / Set / Receive ...; "Stillpoint" = a pick)
	defenders: { BotTeam.AuditDefender },
	tasks: { [number]: { BotTeam.AuditTask } },
	presses: { [number]: { BotTeam.AuditPress } },
	seen: { [number]: any }, -- defender id -> the task table last copied (a new table = a new task)
}

export type Fields = {
	team: string,
	hitter: number,
	kind: string,
	bot: number?,
	reachable: boolean,
	reason: string,
	slack: number,
	studs: number,
	by: number?,
	detail: string?,
	landPos: Vector3,
}

local function copyTask(task: { [string]: any }, at: number): BotTeam.AuditTask
	return {
		kind = task.kind,
		at = at,
		goal = task.goal,
		pressKind = task.pressKind,
		diveAt = task.diveAt,
		defence = task.defence,
	}
end

-- The defending team's audit defenders from the brain's views. `audited(id)` picks who is audited (the game leaves a
-- human out: it has no tasks to blame); nil = every member.
function MissTracker.defenders(
	views: { BotBrain.BotView },
	team: string,
	reaction: number,
	audited: ((id: number) -> boolean)?
): { BotTeam.AuditDefender }
	local ids = {}
	for _, v in views do
		if v.team == team then
			table.insert(ids, v.id)
		end
	end
	local out: { BotTeam.AuditDefender } = {}
	for i, d in BotBrain.defenders(views, team, reaction) do
		local id = ids[i]
		if audited == nil or audited(id) then
			table.insert(out, { id = id, pos = d.pos, speed = d.speed, delay = d.delay })
		end
	end
	return out
end

-- `current`: each audited defender's task now (copied as handed out at `at`).
function MissTracker.start(
	version: any,
	team: string,
	hitter: number,
	kind: string,
	defenders: { BotTeam.AuditDefender },
	current: { [number]: any },
	at: number
): Audit
	local a: Audit = {
		version = version,
		team = team,
		hitter = hitter,
		kind = kind,
		defenders = defenders,
		tasks = {},
		presses = {},
		seen = {},
	}
	for _, d in defenders do
		a.tasks[d.id] = {}
		a.presses[d.id] = {}
		local task = current[d.id]
		if task then
			a.seen[d.id] = task
			table.insert(a.tasks[d.id], copyTask(task, at))
		end
	end
	return a
end

-- R-104: the audited ball grazed the tape and goes on as a new path (`version`). The audit follows it: `defenders` =
-- the defending team at the tape time (MissTracker.defenders from the views then; delay = their reaction from the
-- tape), so `finish` judges the post-tape path from its own t0 (the caller passes seenLate 0: the tape is seen as it
-- happens). Tasks and presses already noted are kept (a task handed out before the tape is early, not late).
-- A pick flight ("Stillpoint") is left as it is (never audited).
function MissTracker.retape(a: Audit, version: any, defenders: { BotTeam.AuditDefender })
	if a.kind == "Stillpoint" then
		return
	end
	a.version = version
	a.defenders = defenders
	for _, d in defenders do
		a.tasks[d.id] = a.tasks[d.id] or {}
		a.presses[d.id] = a.presses[d.id] or {}
	end
end

-- A defender's task at game time `at`: recorded when it is a new table.
function MissTracker.noteTask(a: Audit, id: number, task: { [string]: any }?, at: number)
	local list = a.tasks[id]
	if list and task and a.seen[id] ~= task then
		a.seen[id] = task
		table.insert(list, copyTask(task, at))
	end
end

-- A Receive / Dive press by a defender ("missed" until a request answers it), or a request's answer (`result`).
function MissTracker.notePress(a: Audit, id: number, kind: string, t: number, result: string?)
	local list = a.presses[id]
	if not list or (kind ~= "Receive" and kind ~= "Dive") then
		return
	end
	local last = list[#list]
	if result and last and last.kind == kind and last.result == "missed" then
		last.result = result
	else
		local press: BotTeam.AuditPress = { kind = kind :: string, t = t, result = result or "missed" }
		table.insert(list, press)
	end
end

-- At an In landing at `pos` on the audit's side. `version` = the ball's now; `seenLate` = how long after the
-- contact the defenders could first see the path (T-089 latency; 0 = at the contact); `frame` = one frame (s).
function MissTracker.finish(
	a: Audit,
	version: any,
	traj: Trajectory.Trajectory,
	landTime: number,
	pos: Vector3,
	seenLate: number,
	frame: number
): (Fields?, string?)
	if version ~= a.version then
		return nil, "missAuditSkipped"
	end
	if a.kind == "Stillpoint" then
		return nil, "missAuditPick"
	end
	local late = math.max(seenLate, 0)
	local defenders = {}
	for _, d in a.defenders do
		table.insert(defenders, { id = d.id, pos = d.pos, speed = d.speed, delay = d.delay + late })
	end
	local m = BotTeam.missAudit(traj, { t = landTime, pos = pos }, defenders, a.tasks, a.presses, frame)
	return {
		team = a.team,
		hitter = a.hitter,
		kind = a.kind,
		bot = m.bot,
		reachable = m.reachable,
		reason = m.reason,
		slack = m.slack,
		studs = m.studs,
		by = m.by,
		detail = m.detail,
		landPos = pos,
	},
		nil
end

-- The Studio line for a reachable miss (T-094 spec 2).
function MissTracker.line(name: string, f: Fields): string
	local reason = if f.detail then `{f.reason}:{f.detail}` else f.reason
	return string.format("[NET] Missed reachable ball: %s %s slack %.3f", name, reason, f.slack)
end

return MissTracker

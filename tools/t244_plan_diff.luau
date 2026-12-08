--!strict
-- T-244 / T-246 / T-249 / T-247 part B, the batch's report (report only): how many bot plans the batch changed.
-- Plays headless 6v6 sets on today's Config (the human's receive box, the 0.33 s jump charge, the 0.85 s buffers, the
-- bump stance at walk / sprint). On every BotBrain.assign call it re-plans the same world on the values before the
-- batch (tests/HitPre244's table + the pre-T-247 walk x 0.6 stance) and compares the two plans bot by bot:
--   * receive tasks (either plan's kind "receive"): the goal moved (> 0.25 stud: reach) / the times moved
--     (goalAt / pressAt / stanceFrom > half a 60 fps frame: timing) / the kind or the owner changed;
--   * jump tasks (jumpAt set): the full-charge share (jumpCharge >= 0.999) in each plan, the jumpAt / charge changed, and
--     "charge late" = the charge start (chargeAt, else jumpAt - jumpCharge x Jump.ChargeTime) already past at plan time;
--   * every task: any field above changed.
-- And on the live play, the buffered touches: an accepted Receive / Set / Spike whose press was armed more than 0.5 s
-- before the touch (the old buffer), i.e. a touch only the 0.85 s buffer allows.
-- The re-plan runs on a copy of the world (its own rng state, intent memo and audit tables), so the live match is the
-- uninstrumented one: `check=1` records seed0 with and without the hook and asserts every event line is the same.
-- Usage: lune run tools/t244_plan_diff [seed0=8500] [sets=20] [check=0]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BotBrain = require("../src/shared/BotBrain")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local Tune = require("../src/shared/Tune")

local seed0 = tonumber(process.args[1]) or 8500
local sets = tonumber(process.args[2]) or 20
local check = process.args[3] == "1" or process.args[3] == "check=1"

-- tests/HitPre244's values (the world before the batch)
local PRE = {
	["Receive.BoxForward"] = 0,
	["Receive.BoxUp"] = 0,
	["Receive.BoxSize.Thickness"] = 1.6,
	["Jump.ChargeTime"] = 0.5,
	["Receive.BufferTime"] = 0.5,
	["Set.BufferTime"] = 0.5,
	["Spike.BufferTime"] = 0.5,
	["Receive.ArcHeight"] = 39.057315,
	["Receive.ArcHeightSteep"] = 42.167484,
}
local STANCE_PRE247 = 0.6
local OLD_BUFFER = 0.5
local HALF_FRAME = 1 / 120

local function oldPlan(fn: () -> any): any
	local motion = BotBrain.motion
	local speed, stanceSpeed = motion.speed, motion.stanceSpeed
	motion.stanceSpeed = function(_s: number?): number
		return Tune.get("Movement.WalkSpeed") * STANCE_PRE247
	end
	motion.speed = function(need: number, stamina: number, stance: boolean): number
		if stance then
			return Tune.get("Movement.WalkSpeed") * STANCE_PRE247
		end
		return speed(need, stamina, false)
	end
	local got: any = nil
	local ok, err = pcall(function()
		Tune.withOverrides(PRE :: any, function()
			got = fn()
		end)
	end)
	motion.speed, motion.stanceSpeed = speed, stanceSpeed
	assert(ok, err)
	return got
end

local function copyAudit(t: any): any
	return if t == nil then nil else {}
end

-- The world the re-plan sees: the same frame, its own mutable state.
local function worldCopy(w: any): any
	local c = table.clone(w)
	c.rng = { state = w.rng.state }
	if w.intent then
		local intent = {}
		for team, m in w.intent do
			intent[team] = { key = m.key, base = if m.base then table.clone(m.base) else nil }
		end
		c.intent = intent
	end
	c.blockAudit = copyAudit(w.blockAudit)
	c.setAudit = copyAudit(w.setAudit)
	c.intentAudit = copyAudit(w.intentAudit)
	return c
end

local function flat(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function timeMoved(a: number?, b: number?): boolean
	if a == nil or b == nil then
		return a ~= b
	end
	return math.abs(a - b) > HALF_FRAME
end

local n = {
	calls = 0,
	recv = 0,
	recvChanged = 0,
	recvReach = 0,
	recvTiming = 0,
	recvKind = 0,
	jumpNew = 0,
	jumpOld = 0,
	fullNew = 0,
	fullOld = 0,
	jumpChanged = 0,
	lateNew = 0,
	lateOld = 0,
	tasks = 0,
	tasksChanged = 0,
	touches = 0,
	buffered = 0,
	bufferedKind = { Receive = 0, Set = 0, Spike = 0 } :: { [string]: number },
	pressAgeMax = 0,
}

local function chargeLate(t: any, now: number, ct: number): boolean
	if t.jumpAt == nil or t.jumpCharge == nil then
		return false
	end
	local from = t.chargeAt or (t.jumpAt - t.jumpCharge * ct)
	return from < now - 1e-6
end

local function compare(now: number, new: { [number]: any }, old: { [number]: any })
	n.calls += 1
	local ids: { [number]: boolean } = {}
	for id in new do
		ids[id] = true
	end
	for id in old do
		ids[id] = true
	end
	for id in ids do
		local a, b = new[id], old[id]
		n.tasks += 1
		local kindChanged = (a == nil) ~= (b == nil) or (a ~= nil and b ~= nil and a.kind ~= b.kind)
		local reach = a ~= nil and b ~= nil and flat(a.goal, b.goal) > 0.25
		local timing = a ~= nil
			and b ~= nil
			and (
				timeMoved(a.goalAt, b.goalAt)
				or timeMoved(a.pressAt, b.pressAt)
				or timeMoved(a.stanceFrom, b.stanceFrom)
			)
		local jumpMoved = a ~= nil
			and b ~= nil
			and (
				timeMoved(a.jumpAt, b.jumpAt)
				or math.abs((a.jumpCharge or 0) - (b.jumpCharge or 0)) > 1e-3
				or timeMoved(a.chargeAt, b.chargeAt)
			)
		local any = kindChanged or reach or timing or jumpMoved
		if any then
			n.tasksChanged += 1
		end
		if (a and a.kind == "receive") or (b and b.kind == "receive") then
			n.recv += 1
			if any then
				n.recvChanged += 1
			end
			if kindChanged then
				n.recvKind += 1
			elseif reach then
				n.recvReach += 1
			elseif timing then
				n.recvTiming += 1
			end
		end
		if a and a.jumpAt then
			n.jumpNew += 1
			if (a.jumpCharge or 0) >= 0.999 then
				n.fullNew += 1
			end
			if chargeLate(a, now, 0.33) then
				n.lateNew += 1
			end
		end
		if b and b.jumpAt then
			n.jumpOld += 1
			if (b.jumpCharge or 0) >= 0.999 then
				n.fullOld += 1
			end
			if chargeLate(b, now, PRE["Jump.ChargeTime"]) then
				n.lateOld += 1
			end
		end
		if (a and a.jumpAt or b and b.jumpAt) and (kindChanged or jumpMoved) then
			n.jumpChanged += 1
		end
	end
end

local orig = BotBrain.assign
local busy = false
local function hooked(w: any, team: string, ready: (number) -> boolean): any
	if busy then
		return orig(w, team, ready)
	end
	busy = true
	local c = worldCopy(w)
	local new = orig(w, team, ready)
	local old = oldPlan(function()
		return orig(c, team, ready)
	end)
	compare(w.now, new, old)
	busy = false
	return new
end

local function record(seed: number, instrument: boolean): { string }
	local last: { [number]: { kind: string, from: number } } = {}
	local byId: { [number]: any } = {}
	local function mutate(sim: any)
		for _, b in sim.bots do
			byId[b.id] = b
		end
		if instrument then
			sim.onStep = function(s: any)
				for _, b in s.bots do
					local p = b.press
					last[b.id] = if p then { kind = p.kind, from = p.from } else nil :: any
				end
			end
		end
	end
	local function onEvent(line: string)
		if not instrument or not string.find(line, '"ev":"touch"', 1, true) then
			return
		end
		local e = MatchLog.decode(line)
		if not e.accepted or (e.kind ~= "Receive" and e.kind ~= "Set" and e.kind ~= "Spike") then
			return
		end
		n.touches += 1
		local p = last[e.who]
		if p and p.kind == e.kind then
			local age = e.t - p.from
			n.pressAgeMax = math.max(n.pressAgeMax, age)
			if age > OLD_BUFFER + 1e-6 then
				n.buffered += 1
				n.bufferedKind[e.kind] += 1
			end
		end
	end
	BotBrain.assign = if instrument then hooked else orig
	local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = seed }, "set", "t244", mutate, onEvent)
	BotBrain.assign = orig
	assert(rec.err == nil, rec.err)
	return rec.lines
end

local t0 = os.clock()
if check then
	local plain = record(seed0, false)
	local inst = record(seed0, true)
	assert(#plain == #inst, `check: {#plain} vs {#inst} lines`)
	for i = 2, #plain do
		assert(plain[i] == inst[i], `check: line {i} differs`)
	end
	print(`check: seed {seed0}: the instrumented set = the plain one ({#plain} lines)`)
else
	for s = seed0, seed0 + sets - 1 do
		record(s, true)
	end
end
local function pct(a: number, b: number): string
	return string.format("%.1f %%", 100 * a / math.max(b, 1))
end
print(
	string.format(
		"seeds %d-%d (%d sets, 6v6, 60 fps), %.0f s",
		seed0,
		seed0 + sets - 1,
		sets,
		os.clock() - t0
	)
)
print(
	`assign calls {n.calls}; bot tasks compared {n.tasks}, changed {n.tasksChanged} ({pct(
		n.tasksChanged,
		n.tasks
	)})`
)
print(
	`receive tasks {n.recv}: changed {n.recvChanged} ({pct(n.recvChanged, n.recv)}): kind / owner {n.recvKind}, reach (goal > 0.25 stud) {n.recvReach}, timing only {n.recvTiming}`
)
print(
	`jump tasks: new {n.jumpNew} (full charge {n.fullNew}, {pct(n.fullNew, n.jumpNew)}; charge late {n.lateNew}), old {n.jumpOld} (full {n.fullOld}, {pct(
		n.fullOld,
		n.jumpOld
	)}; charge late {n.lateOld}); jump tasks changed {n.jumpChanged}`
)
print(
	`accepted receive / set / spike touches {n.touches}: pressed > {OLD_BUFFER} s before the touch {n.buffered} (Receive {n.bufferedKind.Receive}, Set {n.bufferedKind.Set}, Spike {n.bufferedKind.Spike}); oldest press {string.format(
		"%.3f",
		n.pressAgeMax
	)} s`
)

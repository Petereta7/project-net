--!strict
-- T-148 step 1: the defence's block / dig timing against an early or unplanned attacker (offline trace, no game change).
-- Scenes (6v6, team A attacks, team B defends, MatchSim.drill from constructed lead touches; Stillpoint off):
--   midF     a low set from A's setter target to the far pin (tempo Quick / Medium), hit by A's front-row MIDDLE at the
--            first contact its planner finds at or after F of the set's flight (F = 0.3 / 0.5 / 0.7): a scripted
--            attacker (its task is planAttack's plan at that contact; nobody else on A attacks: the other hitters and
--            the setter stand)
--   pin      the same set hit by the pin hitter at its own planned contact (the control: the set's destination)
--   quick    a Quick set to the middle's point at the net, hit by the middle at the first contact it can make
--   ape      a tight pass (Receive) to above the net band, attacked on touch 2 by A's front-row middle (the setter stands)
-- Per scene the trace records (game time, s after the lead touch):
--   * the defence's plan read (BotBrain.assign's block read: `blockplan` readTc / readHitter) and each re-read
--     (BotBrain.blockReread, wrapped: the read's crossing time and spot)
--   * when the defence first saw an attacker in the air (BotBrain.attackTakeoff, wrapped) and its take-off commit
--     (BotBrain.commitDefence, wrapped)
--   * each B blocker: the first frame it holds a `block` task, its planned jump, its real take-off, its height and
--     vertical speed at the spike contact (rising / apex / falling), the box top then vs the ball
--   * the hitter's real take-off and contact, and what happened next (block touch, dig touch by B, landing)
--   * the digger nearest the unblocked landing at the contact and its distance; whether its task was a dig read.
-- The scenes live in tests/ThreatScenes (T-148 step 2; tests/ThreatRead.spec runs them as rows).
-- Usage: lune run tools/block_trace [fps] [seed] [threat] [quick]
--   threat = 0 / 1: Bot.ThreatRead for the run (T-148 step 2; default: the Config value)
--   quick = 0 / 1: Bot.QuickCommit for the run (A-151; default: the Config value)
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local ThreatScenes = require("../tests/ThreatScenes")
local Tune = require("../src/shared/Tune")

local FPS = tonumber(process.args[1]) or 60
local SEED = tonumber(process.args[2]) or 14800
if process.args[3] then
	assert(Tune.set("Bot.ThreatRead", tonumber(process.args[3])), "Bot.ThreatRead")
end
if process.args[4] then
	assert(Tune.set("Bot.QuickCommit", tonumber(process.args[4])), "Bot.QuickCommit")
end

local hooks: { [string]: any } = {}
local origReread = BotBrain.blockReread
local origTakeoff = BotBrain.attackTakeoff
local origCommit = BotBrain.commitDefence
local origAssign = BotBrain.assign
BotBrain.assign = function(w: any, team: string, ready: any): any
	if hooks.assign then
		hooks.assign(w, team)
	end
	return origAssign(w, team, ready)
end
BotBrain.blockReread = function(w: any, team: string, takeoffAt: any): any
	local bp = origReread(w, team, takeoffAt)
	if hooks.reread then
		hooks.reread(w, team, bp)
	end
	return bp
end
BotBrain.attackTakeoff = function(w: any, team: string): any
	local h = origTakeoff(w, team)
	if hooks.takeoff then
		hooks.takeoff(w, team, h)
	end
	return h
end
BotBrain.commitDefence = function(w: any, team: string, hitter: any, blocking: any): any
	if hooks.commit then
		hooks.commit(w, team, hitter)
	end
	return origCommit(w, team, hitter, blocking)
end

local function fmt(x: number?): string
	return if x == nil then "-" else string.format("%.3f", x)
end

print(
	`block_trace fps {FPS} seed {SEED} (TimeScale {Tune.get("Ball.TimeScale")}, ReadCharge {Config.Bot.ReadCharge}, ThreatRead {Tune.get(
		"Bot.ThreatRead"
	)}, QuickCommit {Tune.get("Bot.QuickCommit")})`
)
for _, sc in ThreatScenes.list do
	local r = ThreatScenes.run(sc.build, FPS, SEED, hooks)
	if not r then
		continue
	end
	print(
		`\n== {r.name}: flight {fmt(r.flight)} planned contact {fmt(r.plannedContact)} ({r.planned})`
			.. ` hitter takeoff {fmt(r.hitterTakeoff)} contact {fmt(r.contact)} y {fmt(r.contactY)}`
			.. (if r.noPlan then " NO PLAN" else "")
	)
	for _, rd in r.reads do
		print(
			`  plan read @{fmt(rd.t)}: readTc {fmt(rd.tc)} hitter {rd.hitter} {rd.kind or ""} {rd.note or ""}`
		)
	end
	local rr = r.rereads
	if #rr > 0 then
		print(
			`  rereads: {#rr}, first @{fmt(rr[1].t)} cross {fmt(rr[1].cross)}, last @{fmt(rr[#rr].t)} cross {fmt(
				rr[#rr].cross
			)} jump {fmt(rr[#rr].jump)}`
		)
	end
	print(
		`  seen in air @{fmt(r.seenAir)} (id {r.seenAirId}); take-off commit @{fmt(r.commitAt)} (hitter {r.commitHitter})`
	)
	for _, b in r.blockers do
		print(
			`  blocker {b.id}: task @{fmt(b.taskAt)} planned jump {fmt(b.plannedJump)} -> {fmt(
				b.lastPlannedJump
			)}, took off {fmt(b.tookOff)}, apex in {fmt(b.apexIn)} at contact, box gap {fmt(b.crossGap)} at the crossing, {fmt(
				b.readGap
			)} at the read crossing, top {fmt(b.crossTop)} vs ball {fmt(r.crossY)}{if b.quick
				then " QUICK"
				else ""}`
		)
	end
	if #r.blockers == 0 then
		print("  no blocker")
	end
	print(
		`  nearest digger {r.digger} {fmt(r.diggerD)} studs ({r.diggerTask}); next: {r.after}; winner {r.winner}`
	)
end

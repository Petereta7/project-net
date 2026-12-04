--!strict
-- T-173 part 2: does the bot hitter's body show its spike direction? From MatchLog events (read-only diagnosis).
-- One record per `attack` event (a bot's accepted non-serve spike; MatchSim / BotService emitAttack):
--   * facing yaw = the event's `facingYaw` (the hitter's body facing at contact, AttackProbe.facingYaw, degrees from
--     its net normal);
--   * spike yaw  = AttackProbe.netYaw of the spike's flat direction: the hitter's Spike touch at the same contact (its
--     v0), else the event's landing - contact; a Feint (or no direction) is skipped;
--   * cue lead   = the contact time - the hitter's last `aim_commit` decision since the rally start / its last attack
--     (nil = no commit: the body had no committed aim to show).
-- Per difficulty (the header's; nil = Config's Bot.Difficulty): sign agreement over spikes with |spike yaw| > SIGN_MIN
-- (a 0 facing has no sign, so it never agrees: flag 0 reads 0 % with every spike in "no sign"), the mean
-- |facing - spike| yaw (wrapped to 0..180), and the median cue lead.
local AttackProbe = require("../src/shared/AttackProbe")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")

local AimCue = {}

AimCue.SIGN_MIN = 5 -- degrees: spikes closer to the net normal than this have no direction to agree with
AimCue.NO_SIGN = 0.05 -- degrees: a facing yaw this small counts as "no sign" (facingYaw is rounded to 0.1)
AimCue.SAME_T = 1e-3 -- seconds: the touch and the attack event of one contact

export type Rec = {
	difficulty: number,
	hitter: number,
	t: number,
	facingYaw: number?, -- nil = the log has no facingYaw (a log from before T-173 part 2)
	spikeYaw: number,
	lead: number?,
}

export type Row = {
	n: number, -- spikes with a spike yaw
	withFacing: number,
	signed: number, -- |spike yaw| > SIGN_MIN and a facing yaw
	agree: number,
	noSign: number, -- of `signed`: |facing yaw| < NO_SIGN
	absDiffSum: number,
	leads: { number },
}

local function vec(a: any): Vector3?
	if type(a) ~= "table" or type(a[1]) ~= "number" or type(a[2]) ~= "number" or type(a[3]) ~= "number" then
		return nil
	end
	return Vector3.new(a[1], a[2], a[3])
end

-- Wrapped |a - b| in degrees (0..180).
function AimCue.yawDiff(a: number, b: number): number
	local d = math.abs(a - b) % 360
	return if d > 180 then 360 - d else d
end

function AimCue.records(events: { any }): { Rec }
	local out: { Rec } = {}
	local difficulty: number = Config.Bot.Difficulty
	local commits: { [number]: number } = {} -- hitter -> its pending aim_commit time
	local lastTouch: { [number]: any } = {} -- who -> its last accepted non-serve touch
	for _, e in events do
		if e.ev == "header" then
			difficulty = if type(e.difficulty) == "number" then e.difficulty else Config.Bot.Difficulty
			commits, lastTouch = {}, {}
		elseif e.ev == "rally" then
			commits, lastTouch = {}, {}
		elseif e.ev == "decision" and e.action == "aim_commit" and type(e.bot) == "number" then
			commits[e.bot] = e.t
		elseif e.ev == "touch" and e.accepted and not e.serve and type(e.who) == "number" then
			lastTouch[e.who] = e
		elseif e.ev == "attack" and type(e.hitter) == "number" and type(e.t) == "number" then
			local side = BotBrain.sideSign(e.team)
			local touch = lastTouch[e.hitter]
			local dir: Vector3? = nil
			local feint = false
			if touch and type(touch.t) == "number" and math.abs(touch.t - e.t) <= AimCue.SAME_T then
				feint = touch.kind ~= "Spike"
				dir = vec(touch.v0)
			end
			if dir == nil then
				local contact, landing = vec(e.contact), vec(e.landing)
				dir = if contact and landing then landing - contact else nil
			end
			local spikeYaw = if dir and not feint then AttackProbe.netYaw(dir, side) else nil
			local commitT = commits[e.hitter]
			commits[e.hitter] = nil
			if spikeYaw then
				table.insert(out, {
					difficulty = difficulty,
					hitter = e.hitter,
					t = e.t,
					facingYaw = if type(e.facingYaw) == "number" then e.facingYaw else nil,
					spikeYaw = spikeYaw,
					lead = if commitT and commitT <= e.t then e.t - commitT else nil,
				})
			end
		end
	end
	return out
end

local function newRow(): Row
	return { n = 0, withFacing = 0, signed = 0, agree = 0, noSign = 0, absDiffSum = 0, leads = {} }
end

local function add(r: Row, rec: Rec)
	r.n += 1
	local f = rec.facingYaw
	if f then
		r.withFacing += 1
		r.absDiffSum += AimCue.yawDiff(f, rec.spikeYaw)
		if math.abs(rec.spikeYaw) > AimCue.SIGN_MIN then
			r.signed += 1
			if math.abs(f) < AimCue.NO_SIGN then
				r.noSign += 1
			elseif (f > 0) == (rec.spikeYaw > 0) then
				r.agree += 1
			end
		end
	end
	if rec.lead then
		table.insert(r.leads, rec.lead)
	end
end

-- Rows keyed by the difficulty ("%.2f"), plus "all".
function AimCue.summarise(recs: { Rec }): { [string]: Row }
	local rows: { [string]: Row } = { all = newRow() }
	for _, rec in recs do
		local key = string.format("%.2f", rec.difficulty)
		local r = rows[key]
		if r == nil then
			r = newRow()
			rows[key] = r
		end
		add(r, rec)
		add(rows.all, rec)
	end
	return rows
end

function AimCue.median(xs: { number }): number?
	if #xs == 0 then
		return nil
	end
	local s = table.clone(xs)
	table.sort(s)
	local m = #s // 2
	return if #s % 2 == 1 then s[m + 1] else (s[m] + s[m + 1]) / 2
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f%%", 100 * a / b) else "-"
end

function AimCue.report(rows: { [string]: Row }): { string }
	local keys = {}
	for k in rows do
		if k ~= "all" then
			table.insert(keys, k)
		end
	end
	table.sort(keys)
	table.insert(keys, "all")
	local lines = {
		string.format(
			"%-10s %7s %7s %7s %8s %8s %10s %9s",
			"difficulty",
			"spikes",
			"facing",
			"signed",
			"agree",
			"no sign",
			"mean |d|",
			"lead med"
		),
	}
	for _, k in keys do
		local r = rows[k]
		local lead = AimCue.median(r.leads)
		table.insert(
			lines,
			string.format(
				"%-10s %7d %7d %7d %8s %8s %10s %9s",
				k,
				r.n,
				r.withFacing,
				r.signed,
				pct(r.agree, r.signed),
				pct(r.noSign, r.signed),
				if r.withFacing > 0 then string.format("%.1f", r.absDiffSum / r.withFacing) else "-",
				if lead then string.format("%.3f", lead) else "-"
			)
		)
	end
	return lines
end

return AimCue

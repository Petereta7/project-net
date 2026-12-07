--!strict
-- T-239 (Coder C, 2026-12-07): the pose a bot sends around its own Receive touches, headless. One 6v6 MatchSim match
-- per seed (MatchRecord.record, recording on so every touch is an event). Every frame, every bot's body goes through
-- BotPose.of twice:
--   * "before" = the pre-T-239 rule (BotService's old poseOf: `b.stance`, else SetReady on a Set task, else None),
--     taken by handing BotPose.of the body with its task hidden unless it is a Set press and no receive hold (the
--     only fields the old rule read);
--   * "after"  = BotPose.of as built (a live receive task inside its stance window, and the hold after the bot's own
--     Receive touch, are drawn "Stance").
-- At every accepted Receive touch by a bot it reads that bot's poses
--   * at the touch frame and at +0.05 / +0.10 / +0.15 / +0.20 / +0.25 s after it: a client draws a remote touch up to
--     Ball.RemoteDrawDelayMax (0.25 s) behind real time, so the drawn contact sees the pose of up to then (Bot.
--     VirtualLatency is 0, T-116: the pose and the touch reach the server the frame they are made);
--   * over the stance window before it (touch - BotBrain.STANCE_LEAD .. touch, from the previous accepted touch at the
--     earliest: before it the incoming ball did not exist): the share of frames drawn "None" (the receive layer plans
--     ~0.6 s ahead from the receive hold), and the task behind each "after" None frame.
-- Usage: lune run tools/receive_pose [matches=20] [rallies=20] [firstSeed=1] [fps=60] [team=6]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BotBrain = require("../src/shared/BotBrain")
local BotPose = require("../src/shared/BotPose")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local MatchSim = require("../tests/MatchSim")

local matches = tonumber(process.args[1]) or 20
local rallies = tonumber(process.args[2]) or 20
local firstSeed = tonumber(process.args[3]) or 1
local fps = tonumber(process.args[4]) or 60
local teamSize = tonumber(process.args[5]) or 6

local OFFSETS = { 0, 0.05, 0.10, 0.15, 0.20, 0.25 }

local function oldView(b: any): BotPose.View
	local task = b.task
	return {
		dive = b.dive,
		air = b.air,
		chargeFrom = b.chargeFrom,
		spikeFrom = b.spikeFrom,
		stance = b.stance,
		task = if task and task.pressKind == "Set" then task else nil,
	}
end

local function newView(b: any, receiveAt: number?): BotPose.View
	return {
		dive = b.dive,
		air = b.air,
		chargeFrom = b.chargeFrom,
		spikeFrom = b.spikeFrom,
		stance = b.stance,
		task = b.task,
		receiveAt = receiveAt,
	}
end

type Sample = { g: number, before: string, after: string, cause: string }

local total = 0
local noneAt: { [string]: { number } } =
	{ before = table.create(#OFFSETS, 0), after = table.create(#OFFSETS, 0) }
local window: { [string]: number } = { before = 0, after = 0 }
local windowFrames = 0
local touchesWithNoneBefore = { before = 0, after = 0 }
local causes: { [string]: number } = {}
local poseAtTouch: { [string]: { [string]: number } } = { before = {}, after = {} }
local t0 = os.clock()

for m = 0, matches - 1 do
	local seed = firstSeed + m
	local history: { [number]: { Sample } } = {}
	local receiveAt: { [number]: number } = {}
	local touches: { { id: number, t: number, prev: number } } = {}
	local lastTouch = -math.huge
	MatchRecord.record(
		{ fps = fps, teamSize = teamSize, seed = seed, practice = true },
		rallies,
		nil,
		function(s)
			s.onFrame = function(sim: MatchSim.Sim)
				local g = sim.game
				for _, b in sim.bots do
					if b.human then
						continue
					end
					local h = history[b.id]
					if h == nil then
						h = {}
						history[b.id] = h
					end
					table.insert(h, {
						g = g,
						before = (BotPose.of(oldView(b), g)),
						after = (BotPose.of(newView(b, receiveAt[b.id]), g)),
						cause = if b.task
							then `{b.task.kind}/{b.task.pressKind or "-"}/{if b.task.stanceFrom
								then string.format("%.2f", g - b.task.stanceFrom)
								else "nil"}`
							else "no task",
					})
				end
			end
		end,
		function(line: string)
			if not string.find(line, '"ev":"touch"', 1, true) then
				return
			end
			local ev = MatchLog.decode(line) :: any
			if ev.accepted ~= true then
				return
			end
			local prev = lastTouch
			lastTouch = ev.t
			if ev.kind ~= "Receive" then
				return
			end
			receiveAt[ev.who] = ev.t
			table.insert(touches, { id = ev.who, t = ev.t, prev = prev })
		end
	)
	-- the touch event is emitted inside the frame; that frame's onFrame sample is the first at g >= t
	for _, tc in touches do
		local h = history[tc.id]
		if h == nil then
			continue
		end
		total += 1
		local function at(g: number): Sample?
			for _, smp in h do
				if smp.g >= g - 1e-9 then
					return smp
				end
			end
			return nil
		end
		for i, off in OFFSETS do
			local smp = at(tc.t + off)
			if smp then
				for _, tag in { "before", "after" } do
					local pose = (smp :: any)[tag]
					if i == 1 then
						poseAtTouch[tag][pose] = (poseAtTouch[tag][pose] or 0) + 1
					end
					if pose == "None" then
						noneAt[tag][i] += 1
					end
				end
			end
		end
		local anyNone = { before = false, after = false }
		for _, smp in h do
			-- from the stance lead, but never before the incoming ball existed (the touch before this one)
			if smp.g >= math.max(tc.t - BotBrain.STANCE_LEAD, tc.prev) and smp.g < tc.t then
				windowFrames += 1
				for _, tag in { "before", "after" } do
					if (smp :: any)[tag] == "None" then
						window[tag] += 1
						anyNone[tag] = true
						if tag == "after" then
							local c = string.gsub(smp.cause, "/%-?[%d%.]+$", "/<g-stanceFrom>")
							causes[c] = (causes[c] or 0) + 1
						end
					end
				end
			end
		end
		for _, tag in { "before", "after" } do
			if anyNone[tag] then
				touchesWithNoneBefore[tag] += 1
			end
		end
	end
end

print(
	`T-239 receive pose: {matches} matches x {rallies} rallies, seeds {firstSeed}-{firstSeed + matches - 1}, {teamSize}v{teamSize}, {fps} fps; {total} bot Receive touches`
)
for _, tag in { "before", "after" } do
	local parts = {}
	for i, off in OFFSETS do
		table.insert(parts, string.format("+%.2f %d", off, noneAt[tag][i]))
	end
	local poses = {}
	for k, n in poseAtTouch[tag] do
		table.insert(poses, `{k} {n}`)
	end
	table.sort(poses)
	print(
		string.format(
			"%-6s None after the touch (of %d): %s | at the touch: %s | stance window (touch - %.2f .. touch, after the previous touch): None %d of %d frames, %d touches with any",
			tag,
			total,
			table.concat(parts, ", "),
			table.concat(poses, ", "),
			BotBrain.STANCE_LEAD,
			window[tag],
			windowFrames,
			touchesWithNoneBefore[tag]
		)
	)
end
local cs = {}
for k, n in causes do
	table.insert(cs, `{k} {n}`)
end
table.sort(cs)
print(
	"after: the None frames in the stance window by task (kind/press/stanceFrom): " .. table.concat(cs, ", ")
)
print(string.format("(%.1f s)", os.clock() - t0))

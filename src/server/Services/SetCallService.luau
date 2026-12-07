--!strict
-- SetCallService (T-136 part 1): the server's set-call state. Rules in shared/SetCallRules (pure, tested).
--
--   C -> S  Net.SetCall { tempo }: untrusted. In order: SetCallRules.parse ("malformed", logged), the per-player rate
--           limit (Config.SetCall.MinInterval, "rate"), then SetCallRules.window on the server's own state
--           (BotService:CallContext: team, court side, row, rally; the ball's side from BallService). A refusal goes
--           back to the caller alone as { refused = reason } (the client shows SetCallRules.REASON_TEXT).
--   An accepted call replaces the team's call (one per team, the latest wins) and goes to the bots through
--           BotService:SetCall(team, { caller, tempo }) (part 2: a bot setter sets it), and to the caller's team only
--           as { active = { caller, name, tempo, side } } (teammates draw the marker at SetCall.target, tracking the
--           caller sideways until the call clears).
--   T-237: the window accepts a call at any moment of a match (only no_team / back_row refuse); the call waits for our
--           team's next set. The bots re-plan the live ball on it only when SetCallRules.replanNow says it can change
--           that plan (BotService:SetCall's `replanLive`); otherwise they read it at their next plan.
--   Clears: after every touch (deferred, so BotService's rally has applied it) SetCallRules.afterTouch (the touch that
--           brings our count to 2: the set); a practice mode change clears every call; a caller who leaves the game
--           or loses his team clears his. Each clear tells the bots (SetCall(team, nil)) and the team
--           ({ cleared = reason }). A dead ball (BallService.Landed) clears nothing (SetCallRules.deadBall: the call
--           applies to the next rally). A set-break side swap relabels the human team: followSwap moves the call
--           to the new label (SetCallRules.moveTeam), with the new court side, re-sent to the bots and the team.
--   BotService.CallSet: the bot setter's result; a fall-back note ("Called Quick → Medium") is re-sent to the team as
--           the active call with `note`.
--   T-230: the active call carries `point`, the setter's planned contact point (SetCall.Info.point; the teammates draw
--           the disc under it, SetCall.marker). A note change sends at once; a re-aim (BotService fires CallSet after
--           BotBrain.trackCall) sends when SetCallRules.pointDue says so, and a Heartbeat check sends the last re-aim
--           the throttle held back.
--   A-232 (Q-180): the active call also carries `human` (BotService:SetterIsHuman: the team's setter for that ball is
--           a human) and `open` (SetCallRules.replanNow on the caller's context, the ball's side included); a waiting
--           call with a human setter shows the disc at SetCall.target while open (SetCall.marker). The Heartbeat check
--           re-sends the call when either flag changes (SetCallRules.flagsDue).
-- Team-private: every S -> C message goes only to players whose BotService:TeamOfPlayer is that team.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BallService = require(script.Parent.BallService)
local BotService = require(script.Parent.BotService)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local PracticeService = require(script.Parent.PracticeService)
local SetCallRules = require(ReplicatedStorage.Shared.SetCallRules)
local Types = require(ReplicatedStorage.Shared.Types)

type Payload = Types.SetCallPayload

local SetCallService = {}

local state: SetCallRules.State = SetCallRules.newState()
local sides: { [string]: number } = {} -- the court side each team's call was made on (the marker's SetCall.target)
local notes: { [string]: string } = {} -- the bot setter's fall-back note for the team's current call
local lastRequest: { [Player]: number } = {}
-- T-230: the setter's latest planned point per team, the last one sent and when (real time)
local points: { [string]: Vector3? } = {}
local sentPoints: { [string]: Vector3? } = {}
local sentAt: { [string]: number } = {}
-- A-232: the `human` / `open` flags last sent per team
local sentFlags: { [string]: SetCallRules.Flags } = {}

local function forgetPoint(team: string)
	points[team] = nil
	sentPoints[team] = nil
	sentAt[team] = nil
	sentFlags[team] = nil
end

local function toTeam(team: string, payload: Payload)
	local remote = Net.SetCall()
	for _, p in Players:GetPlayers() do
		if BotService:TeamOfPlayer(p) == team then
			remote:FireClient(p, payload)
		end
	end
end

local function nameOf(userId: number): string
	local p = Players:GetPlayerByUserId(userId)
	return if p then p.Name else tostring(userId)
end

-- A-232: the call's flags now: the team's setter is a human, and the call can change the live ball's plan (the
-- caller's context with the ball's side; a caller with no context -> closed).
local function contextOf(player: Player): SetCallRules.Context?
	local ctx = BotService:CallContext(player)
	if ctx then
		local ball = BallService:GetPosition()
		ctx.ballSide = if ball then (if ball.X < 0 then -1 else 1) else nil
	end
	return ctx
end

local function flagsOf(team: string, caller: number): SetCallRules.Flags
	local p = Players:GetPlayerByUserId(caller)
	local ctx = if p then contextOf(p) else nil
	return {
		human = BotService:SetterIsHuman(team),
		open = ctx ~= nil and ctx.team == team and SetCallRules.replanNow(ctx),
	}
end

local function sendActive(team: string)
	local call = state[team]
	if not call then
		return
	end
	local flags = flagsOf(team, call.caller)
	toTeam(team, {
		active = {
			caller = call.caller,
			name = nameOf(call.caller),
			tempo = call.tempo,
			side = sides[team] or -1,
			note = notes[team],
			point = points[team],
			human = flags.human,
			open = flags.open,
		},
	})
	sentFlags[team] = flags
	sentPoints[team] = points[team]
	sentAt[team] = GameClock.realNow()
end

local function applyCleared(list: { SetCallRules.Cleared })
	for _, c in list do
		sides[c.team] = nil
		notes[c.team] = nil
		forgetPoint(c.team)
		BotService:SetCall(c.team, nil)
		toTeam(c.team, { cleared = c.reason })
	end
end

local function refuse(player: Player, reason: string)
	Net.SetCall():FireClient(player, { refused = reason } :: Payload)
end

local function onRequest(player: Player, payload: unknown)
	local tempo = SetCallRules.parse(payload)
	local real = GameClock.realNow()
	if SetCallRules.rateLimited(lastRequest[player], real) then
		refuse(player, "rate")
		return
	end
	lastRequest[player] = real
	if not tempo then
		warn(`[NET] SetCall: malformed request from {player.Name} dropped`)
		refuse(player, "malformed")
		return
	end
	local ctx = contextOf(player)
	local ok, reason = SetCallRules.window(ctx)
	if not ok or not ctx then
		refuse(player, reason or "no_team")
		return
	end
	SetCallRules.place(state, ctx.team, player.UserId, tempo, GameClock.now(), ctx.possession, ctx.touches)
	sides[ctx.team] = ctx.side
	notes[ctx.team] = nil
	forgetPoint(ctx.team)
	BotService:SetCall(ctx.team, { caller = player.UserId, tempo = tempo }, SetCallRules.replanNow(ctx))
	print(`[NET] SetCall: {player.Name} calls {tempo} (team {ctx.team})`)
	sendActive(ctx.team)
end

local function onTouch()
	-- deferred: BotService's own Changed handler applies the touch to the rally first
	task.defer(function()
		local possession, touches = BotService:Possession()
		applyCleared(SetCallRules.afterTouch(state, possession, touches))
		for team, call in table.clone(state) do
			local p = Players:GetPlayerByUserId(call.caller)
			if not p or BotService:TeamOfPlayer(p) ~= team then
				applyCleared(SetCallRules.clearCaller(state, call.caller, "left"))
			end
		end
	end)
end

local function onCallSet(team: string, info: any)
	local call = state[team]
	if not call or type(info) ~= "table" or info.caller ~= call.caller then
		return
	end
	local note = info.note
	local point = SetCallRules.parsePoint(info.point)
	points[team] = point
	if notes[team] ~= note then
		notes[team] = note
		sendActive(team)
	elseif SetCallRules.pointDue(point, sentPoints[team], sentAt[team], GameClock.realNow()) then
		sendActive(team)
	end
end

-- T-237: a call outlives its rally, so it can meet a set-break side swap (BotService relabels the human team and drops
-- the bots' calls): the call moves to the caller's new team label with the new court side and goes to the bots and the
-- team again. A caller with no team now is left to onTouch's "left" check (and ModeChanged's clear).
local function followSwap()
	for team, call in table.clone(state) do
		local p = Players:GetPlayerByUserId(call.caller)
		local now = if p then BotService:TeamOfPlayer(p) else nil
		local ctx = if p and now and now ~= team then BotService:CallContext(p) else nil
		if ctx and SetCallRules.moveTeam(state, team, ctx.team) then
			sides[team], notes[team] = nil, nil
			forgetPoint(team)
			notes[ctx.team] = nil
			forgetPoint(ctx.team)
			sides[ctx.team] = ctx.side
			BotService:SetCall(ctx.team, { caller = call.caller, tempo = call.tempo }, false)
			sendActive(ctx.team)
		end
	end
end

-- T-230: the re-aim the throttle held back goes out once its interval has passed.
local function flushPoints()
	if next(state) == nil then
		return
	end
	followSwap()
	local real = GameClock.realNow()
	for team, call in state do
		-- A-232: also when the setter / window flags changed since the last send
		if
			SetCallRules.pointDue(points[team], sentPoints[team], sentAt[team], real)
			or SetCallRules.flagsDue(flagsOf(team, call.caller), sentFlags[team])
		then
			sendActive(team)
		end
	end
end

-- Studio / test view of the state (SetCall Studio rows).
function SetCallService:Snapshot(): {
	[string]: { caller: number, tempo: string, note: string?, point: Vector3?, flags: SetCallRules.Flags? },
}
	local out = {}
	for team, call in state do
		out[team] = {
			caller = call.caller,
			tempo = call.tempo,
			note = notes[team],
			point = points[team],
			flags = sentFlags[team],
		}
	end
	return out
end

function SetCallService:Init() end

function SetCallService:Start()
	Net.SetCall().OnServerEvent:Connect(onRequest)
	BallService.Changed:Connect(function(_kind: Types.TouchKind, _toucher: number?, _serve: boolean)
		onTouch()
	end)
	BallService.Landed.Event:Connect(function()
		applyCleared(SetCallRules.deadBall(state)) -- T-237: nothing clears; the calls wait for the next rally
	end)
	PracticeService.ModeChanged:Connect(function(_m: string)
		applyCleared(SetCallRules.clearAll(state, "mode"))
	end)
	BotService.CallSet:Connect(onCallSet)
	RunService.Heartbeat:Connect(PerfProbe.wrap("SetCallService.flushPoints", flushPoints))
	Players.PlayerRemoving:Connect(function(player: Player)
		lastRequest[player] = nil
		applyCleared(SetCallRules.clearCaller(state, player.UserId, "left"))
	end)
end

return SetCallService

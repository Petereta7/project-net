--!strict
-- R-115: a release InputController makes itself ("forced": a menu / the Spectator role opened, the window lost focus,
-- the input lock, a rebind) never becomes a touch. InputLogic.onEvent cancels every charge and returns "DropArmed"
-- (ActionController clears its armed buffers); a real release and a real release held back by a freeze and delivered
-- at the unfreeze (T-067) keep today's effects.
--
-- Harness = ActionController's touch path as a frame loop: InputController.Changed -> InputLogic.onEvent -> the
-- effects ("*Release": in the box -> request now, else arm for the kind's BufferTime; "DropArmed": clear the armed
-- buffers), then the armed buffers (InputLogic.bufferStep; the ball is in every box from frame `enter` on).
-- Rows: {spike charging in air, receive charging in stance, set charging, receive armed, set armed}
--   x {forced, real, deferred-at-unfreeze (real), forced during a freeze (delivered forced)}
--   x release 3 frames before … 3 frames after the ball enters the box x {30, 60, 144} fps.
-- Mutation row: onEvent without the "forced" check -> the forced rows send requests.
-- Source rows: the wiring (InputController tags its synthetic releases, ActionController routes the tag, DropAll on
-- entering Spectator).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local expect = require("./expect")

type Route = (
	s: InputLogic.State,
	action: string,
	isDown: boolean,
	tag: string?,
	env: InputLogic.Env
) -> { string }

-- What a row does: the setup presses (frame 0 / 1), the release (action + kind) at frame `enter + k`.
type Kind = "forced" | "real" | "deferred" | "forcedDeferred"
type Case = {
	name: string,
	airborne: boolean,
	presses: { { frame: number, action: string } }, -- downs (setup)
	-- the armed rows release their touch key for real one frame before the earlier of (the ball enters, the tested
	-- release), so the buffer is live; the tested release is another held action (Sprint), so only the tag decides
	armRelease: string?,
	release: string, -- the action whose release is tested
}

local CASES: { Case } = {
	{
		name = "spike charging in air",
		airborne = true,
		presses = { { frame = 0, action = "PrimaryHit" } },
		release = "PrimaryHit",
	},
	{
		name = "receive charging in stance",
		airborne = false,
		presses = { { frame = 0, action = "BumpStance" }, { frame = 1, action = "PrimaryHit" } },
		release = "PrimaryHit",
	},
	{
		name = "set charging",
		airborne = false,
		presses = { { frame = 0, action = "SetForward" } },
		release = "SetForward",
	},
	{
		name = "receive armed",
		airborne = false,
		presses = {
			{ frame = 0, action = "BumpStance" },
			{ frame = 0, action = "Sprint" },
			{ frame = 1, action = "PrimaryHit" },
		},
		armRelease = "PrimaryHit",
		release = "Sprint",
	},
	{
		name = "set armed",
		airborne = false,
		presses = { { frame = 0, action = "Sprint" }, { frame = 1, action = "SetForward" } },
		armRelease = "SetForward",
		release = "Sprint",
	},
}

local BUFFER = {
	Spike = Config.Spike.BufferTime,
	Receive = Config.Receive.BufferTime,
	Set = Config.Set.BufferTime,
}

type Armed = { releasedAt: number, expires: number }
type Out = { requests: number, armedAfterForced: boolean, chargingAfterForced: boolean }

-- One row. `enter` = the frame the ball enters the boxes; the tested release lands at `enter + k`.
local function run(case: Case, kind: Kind, k: number, fps: number, route: Route?): Out
	local dt = 1 / fps
	local onEvent: Route = route or InputLogic.onEvent
	local st = InputLogic.new()
	local down: { [string]: boolean } = {}
	local armed: { [string]: Armed? } = {}
	local requests = 0
	local out: Out = { requests = 0, armedAfterForced = false, chargingAfterForced = false }
	local enter = 10
	local releaseFrame = enter + k
	local armFrame = math.min(enter, releaseFrame) - 1
	-- the deferred kinds: a freeze from 2 frames before the release, unfreezing `2` frames after it; the release is
	-- held back to the unfreeze frame (presses during it are not used by any row)
	local deliverFrame = if kind == "deferred" or kind == "forcedDeferred"
		then releaseFrame + 2
		else releaseFrame
	local tag = if kind == "forced" or kind == "forcedDeferred" then "forced" else nil
	local last = math.max(deliverFrame, enter) + math.ceil(1 / dt) -- 1 s after: every buffer has expired

	for f = 0, last do
		local t = f * dt
		local inBox = f >= enter
		local function env(): InputLogic.Env
			return {
				now = t,
				airborne = case.airborne,
				holdingServe = false,
				ownTossLive = false,
				diving = false,
				primaryDown = down.PrimaryHit == true,
				bumpDown = down.BumpStance == true,
				grace = 0.15,
				tossLandBuffer = 0.12,
			}
		end
		local function apply(fx: { string })
			for _, e in fx do
				local kindOf = if e == "SpikeRelease"
					then "Spike"
					elseif e == "ReceiveRelease" then "Receive"
					elseif e == "SetRelease" then "Set"
					else nil
				if kindOf then
					if inBox then
						requests += 1
					elseif kindOf == "Set" then
						InputLogic.armSet(st, t, 0, false, BUFFER.Set)
					else
						armed[kindOf] = { releasedAt = t, expires = t + BUFFER[kindOf] }
					end
				elseif e == "DropArmed" then
					armed.Spike = nil
					armed.Receive = nil
				end
			end
		end
		local function deliver(action: string, isDown: boolean, tagged: string?)
			down[action] = isDown or nil
			apply(onEvent(st, action, isDown, tagged, env()))
		end
		for _, p in case.presses do
			if p.frame == f then
				deliver(p.action, true, nil)
			end
		end
		local ar = case.armRelease
		if ar and f == armFrame then
			deliver(ar, false, nil)
		end
		if f == deliverFrame then
			deliver(case.release, false, tag)
			if tag then
				out.armedAfterForced = armed.Spike ~= nil or armed.Receive ~= nil or st.armedSet ~= nil
				out.chargingAfterForced = st.spikeCharging or st.receiveCharging or st.setCharging
			end
		end
		apply(InputLogic.step(st, env()))
		-- the armed buffers (ActionController.stepBuffers)
		local fraction = if inBox then 0 else nil
		for kindName, a in armed do
			local what = InputLogic.bufferStep(a.releasedAt, a.expires, t, t - dt, fraction)
			if what == "fire" then
				requests += 1
				armed[kindName] = nil
			elseif what == "expire" then
				armed[kindName] = nil
			end
		end
		local s = st.armedSet
		if s then
			local what = InputLogic.bufferStep(s.releasedAt, s.expires, t, t - dt, fraction)
			if what == "fire" then
				requests += 1
				st.armedSet = nil
			elseif what == "expire" then
				st.armedSet = nil
			end
		end
	end
	out.requests = requests
	return out
end

local KINDS: { Kind } = { "forced", "real", "deferred", "forcedDeferred" }

local function src(path: string): string
	return fs.readFile(path)
end

local function count(hay: string, needle: string): number
	local n, from = 0, 1
	while true do
		local i = string.find(hay, needle, from, true)
		if not i then
			return n
		end
		n += 1
		from = i + #needle
	end
end

return function(test)
	for _, case in CASES do
		-- An armed buffer the ball entered before the forced release (k > 0) has already touched: that 1 request
		-- is the player's real release, not the forced one. The freeze-deferred kinds are about held keys (charging rows).
		local forcedKinds: { Kind } = if case.armRelease then { "forced" } else { "forced", "forcedDeferred" }
		local realKinds: { Kind } = if case.armRelease then { "real" } else { "real", "deferred" }
		test(`{case.name}: forced release = no request, nothing armed, no charge`, function()
			for _, fps in { 30, 60, 144 } do
				for k = -3, 3 do
					for _, kind in forcedKinds do
						local r = run(case, kind, k, fps)
						local where = `{kind} k={k} fps={fps}`
						local already = if case.armRelease and k > 0 then 1 else 0
						expect.equal(r.requests, already, where)
						expect.equal(r.armedAfterForced, false, where)
						expect.equal(r.chargingAfterForced, false, where)
					end
				end
			end
		end)

		test(
			`{case.name}: real release (and the T-067 deferred one) keeps today's effect: exactly 1 request`,
			function()
				for _, fps in { 30, 60, 144 } do
					for k = -3, 3 do
						for _, kind in realKinds do
							expect.equal(run(case, kind, k, fps).requests, 1, `{kind} k={k} fps={fps}`)
						end
					end
				end
			end
		)
	end

	test("mutation: onEvent without the forced check -> every forced row sends a request", function()
		local mutated: Route = function(s, action, isDown, _tag, env)
			return InputLogic.onInput(s, action, isDown, env)
		end
		for _, case in CASES do
			for _, fps in { 30, 60, 144 } do
				for k = -3, 3 do
					expect.equal(
						run(case, "forced", k, fps, mutated).requests,
						1,
						`{case.name} k={k} fps={fps}`
					)
				end
			end
		end
		expect.equal(#KINDS, 4)
	end)

	test(
		"a forced RMB release drops the block / toss intent like a real one; a forced press is just a press",
		function()
			local env: InputLogic.Env = {
				now = 0,
				airborne = false,
				holdingServe = false,
				ownTossLive = false,
				diving = false,
				primaryDown = false,
				bumpDown = true,
				grace = 0.15,
				tossLandBuffer = 0.12,
			}
			local st = InputLogic.new()
			InputLogic.onEvent(st, "BumpStance", true, nil, env)
			expect.equal(st.blockHeld, true)
			local fx = InputLogic.onEvent(st, "BumpStance", false, "forced", env)
			expect.equal(st.blockHeld, false)
			expect.equal(st.tossRmbHeld, false)
			expect.equal(#fx, 1)
			expect.equal(fx[1], "DropArmed")
			-- a down with the tag (never sent, but harmless) goes through onInput
			local fx2 = InputLogic.onEvent(st, "PrimaryHit", true, "forced", env)
			expect.equal(fx2[1], "ReceiveStart")
		end
	)

	test("wiring: InputController tags every synthetic release, real key-ups stay untagged", function()
		local ic = src("src/client/Controllers/InputController.luau")
		-- releaseAll, SetMenuOpen (exclusive owners + MENU_BLOCKED), SetBindings
		expect.equal(count(ic, "setHeld(action :: Action, binding, false, true) -- R-115: forced"), 4)
		-- the real InputEnded release and the injected release carry no tag
		expect.equal(count(ic, "setHeld(action, binding, false)\n"), 1)
		expect.truthy(string.find(ic, "setHeld(action :: Action, DEBUG_BINDING, isDown)\n", 1, true) ~= nil)
		expect.truthy(
			string.find(
				ic,
				'Changed:Fire(action, isDown, if forced and not isDown then "forced" else nil)',
				1,
				true
			) ~= nil
		)
		-- a held-back release keeps its kind at the unfreeze
		expect.truthy(string.find(ic, "deferredForced[action] = true", 1, true) ~= nil)
		expect.truthy(
			string.find(ic, 'Changed:Fire(action, false, if forced[action] then "forced" else nil)', 1, true)
				~= nil
		)
		-- no untagged release fire is left
		expect.equal(count(ic, "Changed:Fire(action, false)"), 0)
	end)

	test(
		"wiring: ActionController routes the tag through onEvent, DropArmed clears the buffers, DropAll on Spectator",
		function()
			local ac = src("src/client/Controllers/ActionController.luau")
			expect.truthy(
				string.find(ac, "InputController.Changed:Connect(function(action, isDown, tag)", 1, true)
					~= nil
			)
			expect.truthy(
				string.find(ac, "applyEffects(InputLogic.onEvent(st, action, isDown, tag, env()))", 1, true)
					~= nil
			)
			expect.equal(count(ac, "InputLogic.onInput("), 0)
			local drop = string.match(ac, 'e == "DropArmed" then(.-)elseif') or ""
			for _, name in { "armedReceive = nil", "armedSpike = nil", "armedServe = nil", "disarmed = nil" } do
				expect.truthy(string.find(drop, name, 1, true) ~= nil, name)
			end
			local dropAll = string.match(ac, "function ActionController:DropAll%(%)(.-)\nend") or ""
			for _, name in
				{
					"InputLogic.reset(st)",
					"armedReceive = nil",
					"armedSpike = nil",
					"armedServe = nil",
					"disarmed = nil",
					"blockLatched = false",
				}
			do
				expect.truthy(string.find(dropAll, name, 1, true) ~= nil, name)
			end
			expect.truthy(
				string.find(
					ac,
					"player.CharacterAdded:Connect(function()\n\t\tActionController:DropAll()",
					1,
					true
				) ~= nil
			)
			local sc = src("src/client/Controllers/SpectatorController.luau")
			local apply = string.match(sc, "local function apply%(%)(.-)\nend") or ""
			local open = string.find(apply, "InputController:SetMenuOpen(now, OWNER)", 1, true)
			local dropAt = string.find(apply, "ActionController:DropAll()", 1, true)
			expect.truthy(
				open ~= nil and dropAt ~= nil and dropAt > open,
				"DropAll after the menu's forced releases"
			)
			expect.truthy(string.find(apply, "if now then\n\t\tActionController:DropAll()", 1, true) ~= nil)
		end
	)
end

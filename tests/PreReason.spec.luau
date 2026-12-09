--!strict
-- R-121: the refusals every touch-like request gets before the ball checks (replay menu open, frozen now or a request
-- time read inside a freeze) live in one pure TouchMath.preReason, and both TouchService's TouchRequest handler and the
-- Stillpoint activation check (CheckSpikeContact) call it, so they can't drift apart again. The T-118 spectator
-- refusal stays at each handler's top (Roles.spec's source row); TechniqueService refuses spectators before it asks.

local fs = require("@lune/fs")
local FreezeClock = require("../src/shared/FreezeClock")
local TechniqueMath = require("../src/shared/TechniqueMath")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local FRAME = 1 / 60
local TOUCH_SERVICE = "src/server/Services/TouchService.luau"

local function stripComments(src: string): string
	src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

-- The text of `local function name(` / `function TouchService:name(` up to the first `end` at column 0.
local function body(src: string, header: string): string?
	local s = string.find(src, header, 1, true)
	if not s then
		return nil
	end
	local e = string.find(src, "\nend\n", s, true)
	return string.sub(src, s, e or #src)
end

local function find(text: string, needle: string): number?
	return (string.find(text, needle, 1, true))
end

return function(test)
	test(
		"preReason: the refusal order over every combination (not_on_roster, in_replay, then frozen)",
		function()
			for mask = 0, 15 do
				local f: TouchMath.PreFacts = {
					inReplay = bit32.btest(mask, 1),
					frozen = bit32.btest(mask, 2),
					insideFreeze = bit32.btest(mask, 4),
					offRoster = bit32.btest(mask, 8), -- T-268 K5
				}
				local want: string? = if f.offRoster
					then "not_on_roster"
					elseif f.inReplay then "in_replay"
					elseif f.frozen or f.insideFreeze then "frozen"
					else nil
				expect.equal(TouchMath.preReason(f), want, `mask {mask}`)
			end
		end
	)

	-- The R-121 case: the freeze has ended (isFrozen false) and a press arrives whose clientTime was read on a client
	-- at -3 .. +3 frames around the freeze instant. Only the frozen reading itself (the instant) is refused; a press from
	-- before the freeze or after it is judged at its own time. Two freezes: both instants count.
	test(
		"a press read -3 .. +3 frames around a finished freeze's instant: frozen only at the instant",
		function()
			local c = FreezeClock.new()
			expect.truthy(FreezeClock.begin(c, 10, 12), "freeze 1")
			FreezeClock.finish(c, 11)
			expect.truthy(FreezeClock.begin(c, 20, 22), "freeze 2")
			FreezeClock.finish(c, 22)
			local instants = FreezeClock.instants(c)
			expect.equal(#instants, 2, "two instants")
			for n, instant in instants do
				for k = -3, 3 do
					local reason = TouchMath.preReason({
						inReplay = false,
						frozen = false,
						insideFreeze = FreezeClock.insideFreeze(c, instant + k * FRAME),
					})
					expect.equal(reason, if k == 0 then "frozen" else nil, `freeze {n} frame {k}`)
				end
				-- Within Epsilon of the instant is still the frozen reading (float noise on the wire).
				expect.equal(
					FreezeClock.insideFreeze(c, instant + FreezeClock.Epsilon * 0.5),
					true,
					`freeze {n} half eps`
				)
			end
		end
	)

	test("the Stillpoint verdict passes the new pre-check reasons through, with a readout", function()
		local f: TechniqueMath.StillpointFacts = {
			enabled = true,
			slot = 1,
			cooldownLeft = 0,
			frozen = false,
			contactReason = "in_replay",
		}
		expect.equal(TechniqueMath.stillpointReason(f), "in_replay", "replay open")
		f.contactReason = "frozen"
		expect.equal(TechniqueMath.stillpointReason(f), "frozen", "read inside a freeze")
		expect.equal(
			TechniqueMath.readout("in_replay", 0),
			"[NET] Stillpoint rejected in_replay (cooldown left 0.0 s)",
			"readout"
		)
	end)

	-- Source row: both entry points call the shared preReason before rewinding, and neither keeps its own copy of a
	-- pre-check (the drift R-121 found: CheckSpikeContact had only isFrozen).
	test("TouchService: onTouchRequest and CheckSpikeContact share preReason (source order)", function()
		local src = stripComments(fs.readFile(TOUCH_SERVICE))
		local pre = body(src, "local function preReason(")
		expect.truthy(pre ~= nil, "preReason exists")
		local p = pre :: string
		expect.truthy(find(p, "TouchMath.preReason(") ~= nil, "preReason asks TouchMath")
		expect.truthy(
			find(p, "GameClock.insideFreeze(clientTime)") ~= nil,
			"insideFreeze on the request time"
		)
		expect.truthy(find(p, "GameClock.isFrozen()") ~= nil, "isFrozen")
		expect.truthy(find(p, "ReplayStore.ATTRIBUTE") ~= nil, "replay attribute")
		local preAt = find(src, "local function preReason(") :: number
		for _, header in { "local function onTouchRequest(", "function TouchService:CheckSpikeContact(" } do
			local b = body(src, header)
			expect.truthy(b ~= nil, header .. " found")
			local text = b :: string
			local callAt = find(text, "preReason(player, request.clientTime)")
			local rewindAt = find(text, "TouchMath.rewindTime(")
			expect.truthy(callAt ~= nil, header .. " calls preReason")
			expect.truthy(
				rewindAt ~= nil and callAt ~= nil and callAt < rewindAt,
				header .. " pre-check before the rewind"
			)
			expect.truthy((find(src, header) :: number) > preAt, header .. " after preReason's definition")
			for _, own in { "GameClock.isFrozen()", "GameClock.insideFreeze(", "ReplayStore.ATTRIBUTE" } do
				expect.equal(find(text, own), nil, `{header} has no own copy of {own}`)
			end
		end
	end)
end

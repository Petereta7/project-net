--!strict
-- R-140: a Block (or a stance Receive) pressed on the frame its box fires used to send the TouchRequest from RenderStep
-- (ActionController.stepBuffers) before that frame's ActionState (CharacterController.update on Heartbeat). Both remotes
-- are reliable and kept in order, so the server read the old flag and refused `not_blocking` / `not_in_stance`.
-- Fix: CharacterController.flushFlags (registered through ActionController:SetFlagFlush) sends the ActionState first
-- whenever InputLogic.flagsStale says a flag differs from the one sent.
-- Rows: helper tables; a single ordered queue model of the two remotes, press at frame offsets -1 / 0 / +1 from the frame
-- the ball enters the box at 30 / 60 / 144 fps, for the Block (blocking) and an armed Receive (bump stance): the flag is
-- set when the request arrives in all cells. Mutation (no flush): the press-frame cells are refused -> red. Wiring rows:
-- every requestRemote:FireServer in ActionController has the flush right before it; CharacterController registers it.

local fs = require("@lune/fs")

local InputLogic = require("../src/shared/InputLogic")
local expect = require("./expect")

local FPS = { 30, 60, 144 }
local OFFSETS = { -1, 0, 1 }
local ENTRY_TIME = 0.5 -- s: the ball enters the box
local BOX_FRAMES = 3 -- frames the box stays live (a spike crosses in < 1; a free ball longer)

type Msg = { kind: "ActionState", flag: boolean } | { kind: "Request" }

-- One press, frame by frame. RenderStep: the box fires the request once (held + box live), after the flush when
-- `flush` is on. Heartbeat: update() sends the ActionState when the flag differs. The server pops the queue in order
-- and reads its flag when the request arrives. Returns the server's answer (nil = accepted, or no request sent).
local function run(fps: number, offset: number, flush: boolean, kind: "Block" | "Receive"): (string?, boolean)
	local entry = math.ceil(ENTRY_TIME * fps)
	local press = entry + offset
	local queue: { Msg } = {}
	local sent = false
	local fired = false
	local function flag(frame: number): boolean
		local down = frame >= press
		if kind == "Block" then
			return down
		end
		return InputLogic.stanceNow(down, true, false, false)
	end
	local function stale(frame: number): boolean
		local now = flag(frame)
		if kind == "Block" then
			return InputLogic.flagsStale(now, sent, false, false)
		end
		return InputLogic.flagsStale(false, false, now, sent)
	end
	for frame = entry - 3, entry + BOX_FRAMES + 2 do
		-- RenderStep
		local live = frame >= entry and frame < entry + BOX_FRAMES
		if not fired and live and flag(frame) then
			if flush and stale(frame) then
				sent = flag(frame)
				table.insert(queue, { kind = "ActionState", flag = sent } :: Msg)
			end
			table.insert(queue, { kind = "Request" } :: Msg)
			fired = true
		end
		-- Heartbeat
		if stale(frame) then
			sent = flag(frame)
			table.insert(queue, { kind = "ActionState", flag = sent } :: Msg)
		end
	end
	-- server: in order
	local serverFlag = false
	local answer: string? = nil
	for _, m in queue do
		if m.kind == "ActionState" then
			serverFlag = (m :: any).flag
		elseif not serverFlag then
			answer = if kind == "Block" then "not_blocking" else "not_in_stance"
		end
	end
	return answer, fired
end

return function(test)
	test("R-140 helper: stanceNow", function()
		expect.equal(InputLogic.stanceNow(true, true, false, false), true)
		expect.equal(InputLogic.stanceNow(false, true, false, false), false)
		expect.equal(InputLogic.stanceNow(true, false, false, false), false) -- air
		expect.equal(InputLogic.stanceNow(true, true, true, false), false) -- T-049 toss RMB
		expect.equal(InputLogic.stanceNow(true, true, false, true), false) -- diving: the dive path sends false
	end)

	test("R-140 helper: flagsStale", function()
		expect.equal(InputLogic.flagsStale(false, false, false, false), false)
		expect.equal(InputLogic.flagsStale(true, true, true, true), false)
		expect.equal(InputLogic.flagsStale(true, false, false, false), true)
		expect.equal(InputLogic.flagsStale(false, true, false, false), true) -- released
		expect.equal(InputLogic.flagsStale(false, false, true, false), true)
		expect.equal(InputLogic.flagsStale(false, false, false, true), true)
	end)

	for _, kind in { "Block", "Receive" } :: { "Block" | "Receive" } do
		test(
			`R-140 ordered queue: {kind} pressed at -1 / 0 / +1 frames of the box entry, 30/60/144 fps -> flag set at arrival`,
			function()
				for _, fps in FPS do
					for _, off in OFFSETS do
						local answer, fired = run(fps, off, true, kind)
						expect.equal(fired, true, `{kind} {fps} fps offset {off}: request sent`)
						expect.equal(answer, nil, `{kind} {fps} fps offset {off}`)
					end
				end
			end
		)

		test(`R-140 mutation (no flush): {kind} pressed on the firing frame is refused -> red`, function()
			local want = if kind == "Block" then "not_blocking" else "not_in_stance"
			for _, fps in FPS do
				-- a frame early: Heartbeat already sent the flag
				expect.equal((run(fps, -1, false, kind)), nil, `{kind} {fps} -1`)
				-- on the entry frame (and a frame late, which fires on the press frame too): refused
				expect.equal((run(fps, 0, false, kind)), want, `{kind} {fps} 0`)
				expect.equal((run(fps, 1, false, kind)), want, `{kind} {fps} +1`)
			end
		end)
	end

	test("R-140 no extra traffic: a flag already sent -> the flush sends nothing", function()
		-- pressed long before the entry: Heartbeat sent it; the flush at the request finds nothing stale
		expect.equal(InputLogic.flagsStale(true, true, false, false), false)
		expect.equal(InputLogic.flagsStale(false, false, true, true), false)
	end)

	test(
		"R-140 wiring: every requestRemote:FireServer in ActionController has the flush right before it (T-134: one, in sendTouch)",
		function()
			local src = fs.readFile("src/client/Controllers/ActionController.luau")
			local lines = string.split(src, "\n")
			local sites = 0
			for i, line in lines do
				if string.find(line, "requestRemote:FireServer", 1, true) then
					sites += 1
					expect.truthy(
						string.find(lines[i - 1], "flagFlush()", 1, true) ~= nil,
						`line {i}: no flagFlush() right before the TouchRequest`
					)
				end
			end
			-- T-134: the six touch sends share sendTouch (which skips the send on the client-only practice ball), so
			-- the flush sits once, right before its FireServer, and every touch goes through it.
			expect.equal(sites, 1, "one TouchRequest site (sendTouch)")
			local _, sends = string.gsub(src, "\n\tsendTouch%(payload%)", "")
			expect.truthy(sends >= 6, `expected >= 6 sendTouch sites, found {sends}`)
			expect.truthy(
				string.find(src, "function ActionController:SetFlagFlush", 1, true) ~= nil,
				"SetFlagFlush"
			)
		end
	)

	test(
		"R-140 wiring: CharacterController registers flushFlags and shares stanceNow with update()",
		function()
			local src = fs.readFile("src/client/Controllers/CharacterController.luau")
			expect.truthy(
				string.find(src, "ActionController:SetFlagFlush(flushFlags)", 1, true) ~= nil,
				"registered"
			)
			expect.truthy(string.find(src, "InputLogic.flagsStale(", 1, true) ~= nil, "flush uses flagsStale")
			expect.truthy(
				string.find(src, "local stance = stanceNow(h)", 1, true) ~= nil,
				"update uses stanceNow"
			)
		end
	)
end

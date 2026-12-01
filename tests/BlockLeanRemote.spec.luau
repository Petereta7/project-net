--!strict
-- T-109 part 3 (GDD 3.7 "Block glide + lean"): other players' and bots' block lean, drawn for everyone. The server
-- writes the character attribute NetBlockLean (TouchMath.netBlockLean) from a human's accepted RootReport and from a
-- bot's bot.blockLean; every client's remote path (BodyAnimator's whole-body roll, the visualizer's box) reads it back
-- through TouchMath.historyLean, and a replay supplies it through AnimSource. Pure rows + a replay row + wiring rows.

local fs = require("@lune/fs")

local AnimSource = require("../src/shared/AnimSource")
local HistoryStamp = require("../src/shared/HistoryStamp")
local ReplayTrack = require("../src/shared/ReplayTrack")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local function read(path: string): string
	return fs.readFile(path)
end

-- Source text without comments (so a row can't pass on a comment that names the code).
local function code(src: string): string
	local out = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	out = string.gsub(out, "%-%-[^\n]*", "")
	return out
end

return function(test)
	test(
		"netBlockLean: -1 / 1 kept, upright = nil (no attribute), junk = nil, landed / released = nil",
		function()
			expect.equal(TouchMath.LEAN_ATTRIBUTE, "NetBlockLean")
			expect.equal(TouchMath.netBlockLean(-1), -1)
			expect.equal(TouchMath.netBlockLean(1), 1)
			expect.equal(TouchMath.netBlockLean(1, true, true), 1)
			expect.equal(TouchMath.netBlockLean(-1, nil, nil), -1, "flags absent = the side as reported")
			for _, junk in { 0, nil, 0 / 0, 2, -2, 0.5, math.huge, "x", true, {} } do
				expect.equal(TouchMath.netBlockLean(junk :: any), nil, `junk {tostring(junk)}`)
			end
			expect.equal(TouchMath.netBlockLean(1, false, true), nil, "block released -> upright")
			expect.equal(TouchMath.netBlockLean(-1, true, false), nil, "grounded -> upright")
		end
	)

	test("write -> read round trip: every side a client draws is the side the server wrote", function()
		for _, side in { -1, 0, 1 } do
			expect.equal(TouchMath.historyLean(TouchMath.netBlockLean(side)), side)
		end
		-- an attribute nobody should have written (an old place / a bad value) draws upright
		for _, bad in { 3, 0.25, "1", 0 / 0 } do
			expect.equal(TouchMath.historyLean(bad), 0)
		end
		-- the remote roll is the local roll for the same side (one function, one angle)
		local c0 = CFrame.new(0, -1, 0)
		for _, side in { -1, 1 } do
			local remote = TouchMath.blockLeanRootPre(c0, TouchMath.historyLean(TouchMath.netBlockLean(side)))
			local localPre = TouchMath.blockLeanRootPre(c0, side)
			expect.truthy(remote ~= nil and localPre ~= nil and remote == localPre)
		end
		expect.equal(
			TouchMath.blockLeanRootPre(c0, TouchMath.historyLean(nil)),
			nil,
			"no attribute = no roll"
		)
	end)

	test("replay: a recorded NetBlockLean drives the replayed rig's lean frame by frame", function()
		expect.truthy(table.find(AnimSource.ATTRIBUTES, "NetBlockLean") ~= nil)
		local w = ReplayTrack.writer({
			roundId = 1,
			mode = "Bots",
			scoreBefore = { A = 0, B = 0 },
			actors = {
				{ key = "p5", name = "Human", team = "A", isBot = false, rigTemplate = "p5" },
				{ key = "bot2", name = "Bot 2", team = "B", isBot = true, rigTemplate = "bot2" },
			},
		})
		local events: { ReplayTrack.Event } = {
			{ k = 10, kind = "attr", actor = 1, name = "NetBlockLean", value = 1, data = "character" },
			{ k = 20, kind = "attr", actor = 1, name = "NetBlockLean", value = -1, data = "character" },
			{ k = 25, kind = "attr", actor = 1, name = "NetBlockLean", value = nil, data = "character" },
			{ k = 12, kind = "attr", actor = 2, name = "NetBlockLean", value = -1, data = "character" },
		}
		for k = 1, 40 do
			w:frame(
				k / 60,
				k / 60,
				{ [1] = { cf = CFrame.new(0, 3, 0), airborne = true }, [2] = { cf = CFrame.new(4, 3, 0) } },
				nil
			)
			for _, e in events do
				if e.k == k then
					w:event(e)
				end
			end
		end
		local index = AnimSource.index(ReplayTrack.read(w:finish()))
		local human = AnimSource.replay(index, 1, 2)
		for _, row in
			{ { 1, 0 }, { 9, 0 }, { 10, 1 }, { 19, 1 }, { 20, -1 }, { 24, -1 }, { 25, 0 }, { 40, 0 } }
		do
			human:seek(row[1])
			expect.equal(
				TouchMath.historyLean(human:getAttribute("NetBlockLean")),
				row[2],
				`human @ {row[1]}`
			)
		end
		local bot = AnimSource.replay(index, 2, 2)
		bot:seek(11)
		expect.equal(TouchMath.historyLean(bot:getAttribute("NetBlockLean")), 0)
		bot:seek(12)
		expect.equal(TouchMath.historyLean(bot:getAttribute("NetBlockLean")), -1)
	end)

	test(
		"wiring: server writes NetBlockLean (humans from accepted reports, bots from bot.blockLean); clients draw it",
		function()
			local rr = code(read("src/server/Services/RootReportService.luau"))
			expect.truthy(
				string.find(rr, "character:SetAttribute(TouchMath.LEAN_ATTRIBUTE, shown)", 1, true) ~= nil
			)
			expect.truthy(
				string.find(rr, "TouchMath.leanAfterReport(", 1, true) ~= nil,
				"humans: the side comes from the report outcome (netBlockLean inside leanAfterReport)"
			)

			-- bots: every write of bot.blockLean goes through setBlockLean, which also sets the rig attribute
			local bots = code(read("src/server/Services/BotService.luau"))
			local direct = 0
			for _ in string.gmatch(bots, "%.blockLean%s*=") do
				direct += 1
			end
			expect.equal(direct, 1, "only setBlockLean assigns bot.blockLean")
			expect.truthy(string.find(bots, "b.bot.blockLean = shown", 1, true) ~= nil)
			expect.truthy(
				string.find(bots, "b.rig:SetAttribute(TouchMath.LEAN_ATTRIBUTE, shown)", 1, true) ~= nil
			)
			expect.truthy(
				string.find(bots, "setBlockLean(b, lean)", 1, true) ~= nil,
				"the glide's side (syncLean)"
			)

			-- the remote path reads it through the AnimSource (live and replay alike), sanitized
			local anim = code(read("src/client/Controllers/BodyAnimator.luau"))
			expect.truthy(string.find(anim, "else TouchMath.remoteLean(", 1, true) ~= nil)
			local vis = code(read("src/client/Controllers/HitboxVisualizer.luau"))
			expect.truthy(string.find(vis, "else TouchMath.remoteLean(", 1, true) ~= nil)
		end
	)
	-- R-088 -------------------------------------------------------------------------------------------------------
	test(
		"R-088 remoteLean: a side is drawn only in a Block pose in the air (attr x NetPose x airborne)",
		function()
			local attrs: { any } = { -1, 0, 1, "1", 0 / 0, 2 }
			local poses: { any } = { "Block", "Landing", "None", "SpikeCharge", "Stance", 7 }
			for _, attr in attrs do
				local want = TouchMath.historyLean(attr)
				for _, pose in poses do
					for _, air in { true, false } do
						local got = TouchMath.remoteLean(attr, pose, air)
						local expected = if pose == "Block" and air then want else 0
						expect.equal(
							got,
							expected,
							`attr {tostring(attr)} pose {tostring(pose)} air {tostring(air)}`
						)
					end
				end
				expect.equal(
					TouchMath.remoteLean(attr, nil, true),
					0,
					`attr {tostring(attr)} without a NetPose`
				)
			end
			-- the cross-channel cases from the review: the side outlives the block (landing), or arrives before it
			expect.equal(TouchMath.remoteLean(1, "Landing", false), 0, "landing pose, side still set")
			expect.equal(TouchMath.remoteLean(1, "Landing", true), 0, "NetPose left Block first")
			expect.equal(TouchMath.remoteLean(-1, "None", true), 0, "side before NetPose reached Block")
			expect.equal(TouchMath.remoteLean(-1, "Block", true), -1)
			expect.equal(
				TouchMath.remoteLean(1, "Block", false),
				0,
				"Block pose on the ground (touchdown frame)"
			)
		end
	)

	test(
		"R-088 leanAfterReport: accepted = the report's side, no lean field = unchanged, dropped = upright",
		function()
			expect.equal(
				TouchMath.leanAfterReport(nil, true, { lean = 1, blockHeld = true, airborne = true }),
				1
			)
			expect.equal(
				TouchMath.leanAfterReport(1, true, { lean = -1, blockHeld = true, airborne = true }),
				-1
			)
			expect.equal(
				TouchMath.leanAfterReport(1, true, { lean = 0, blockHeld = true, airborne = true }),
				nil
			)
			expect.equal(
				TouchMath.leanAfterReport(1, true, { lean = 1, blockHeld = false, airborne = true }),
				nil
			)
			expect.equal(
				TouchMath.leanAfterReport(1, true, { lean = 1, blockHeld = true, airborne = false }),
				nil
			)
			expect.equal(
				TouchMath.leanAfterReport(1, true, { blockHeld = true, airborne = true }),
				1,
				"old client"
			)
			expect.equal(TouchMath.leanAfterReport(-1, true, nil), -1, "no flags at all")
			for _, cur in { -1, 1 } do
				expect.equal(TouchMath.leanAfterReport(cur, false, nil), nil, `dropped after side {cur}`)
				expect.equal(
					TouchMath.leanAfterReport(cur, false, { lean = cur, blockHeld = true, airborne = true }),
					nil,
					"a dropped report's own side is not shown"
				)
			end
		end
	)

	test(
		"R-088 exit: a dropped report after a leaned one clears the side; stale = leanAt nil (the server's rule)",
		function()
			local L = HistoryStamp.limits(196.2) -- default.project.json Workspace.Gravity
			local s = HistoryStamp.new()
			local shown: number? = nil
			local function offer(t: number, x: number): ()
				local root = CFrame.new(x, 3, 0)
				local flags = { lean = 1, blockHeld = true, airborne = true }
				local reason = HistoryStamp.offer(s, t, root, t, { root.Position }, L, flags)
				if reason == nil or TouchMath.leanDropClears(reason) then
					shown = TouchMath.leanAfterReport(shown, reason == nil, flags)
				end
			end
			offer(1.0, 0)
			expect.equal(shown, 1, "accepted leaned report")
			offer(1.0 + 1 / 60, 0.1)
			expect.equal(shown, 1)
			offer(1.0 + 2 / 60, 500) -- untrusted (far from the server's own root) -> dropped
			expect.equal(shown, nil, "dropped report clears the side")
			offer(1.0 + 3 / 60, 0.2)
			expect.equal(shown, 1, "the next accepted report brings it back")
			offer(1.0 + 3 / 60, 0.2) -- out_of_order (same time): a reordered unreliable packet
			expect.equal(shown, 1, "out-of-order drop keeps it (the server's newest report is unchanged)")
			expect.equal(HistoryStamp.leanAt(s, 1.0 + 3 / 60, L), 1, "... and the server still judges leaned")
			-- stale: the newest accepted report is past limits.fresh -> leanAt nil -> RootReportService clears the side
			local newest = 1.0 + 3 / 60
			expect.equal(HistoryStamp.leanAt(s, newest + L.fresh * 0.5, L), 1, "fresh: still judged leaned")
			expect.equal(HistoryStamp.leanAt(s, newest + L.fresh + 1 / 60, L), nil, "stale: judged upright")
			-- the fall-back (maxFails bad reports in a row) resets the history -> leanAt nil
			for i = 1, L.maxFails do
				HistoryStamp.offer(
					s,
					newest + i / 60,
					CFrame.new(900, 3, 0),
					newest + i / 60,
					{ Vector3.zero },
					L,
					nil
				)
			end
			expect.equal(HistoryStamp.leanAt(s, newest + L.maxFails / 60, L), nil, "fallen back: upright")
		end
	)

	test("R-088 leanDropClears: reordered packets keep the side, every trust drop clears it", function()
		for _, r in { "future", "too_old", "out_of_order" } do
			expect.equal(TouchMath.leanDropClears(r), false, r)
		end
		for _, r in { "untrusted", "implausible", "rate", "anything_new" } do
			expect.equal(TouchMath.leanDropClears(r), true, r)
		end
	end)

	test(
		"R-088 wiring: every RootReport drop, the stale check and CharacterRemoving clear NetBlockLean",
		function()
			local rr = code(read("src/server/Services/RootReportService.luau"))
			local _, drops = string.gsub(rr, "state%.dropped %+= 1%s+showLean%(player, false, nil%)", "")
			expect.equal(drops, 2, "rate drop + malformed drop")
			expect.truthy(
				string.find(
					rr,
					"if reason == nil or TouchMath%.leanDropClears%(reason%) then%s+showLean%(player, reason == nil, flags%)"
				) ~= nil,
				"offer outcome"
			)
			expect.truthy(
				string.find(rr, "HistoryStamp.leanAt(state, now, l) == nil", 1, true) ~= nil,
				"stale rule"
			)
			expect.truthy(
				string.find(
					rr,
					'RunService.Heartbeat:Connect(PerfProbe.wrap("RootReportService.clearStaleLeans", clearStaleLeans))',
					1,
					true
				) ~= nil
			)
			expect.truthy(
				string.find(rr, "CharacterRemoving:Connect", 1, true) ~= nil
					and string.find(rr, "character:SetAttribute(TouchMath.LEAN_ATTRIBUTE, nil)", 1, true)
						~= nil
			)
			-- no direct write of a report's side that bypasses leanAfterReport
			local _, direct = string.gsub(rr, "TouchMath%.netBlockLean%(", "")
			expect.equal(direct, 0)
		end
	)
end

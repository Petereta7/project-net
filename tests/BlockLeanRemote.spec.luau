--!strict
-- T-109 part 3 (GDD 3.7 "Block glide + lean"): other players' and bots' block lean, drawn for everyone. The server
-- writes the character attribute NetBlockLean (TouchMath.netBlockLean) from a human's accepted RootReport and from a
-- bot's bot.blockLean; every client's remote path (BodyAnimator's whole-body roll, the visualizer's box) reads it back
-- through TouchMath.historyLean, and a replay supplies it through AnimSource. Pure rows + a replay row + wiring rows.

local fs = require("@lune/fs")

local AnimSource = require("../src/shared/AnimSource")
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
			local acceptedAt = string.find(rr, "if reason == nil then", 1, true)
			local writeAt =
				string.find(rr, "character:SetAttribute(TouchMath.LEAN_ATTRIBUTE, shown)", 1, true)
			expect.truthy(
				acceptedAt ~= nil and writeAt ~= nil and writeAt > acceptedAt,
				"written only for an accepted report"
			)
			expect.truthy(
				string.find(
					rr,
					"TouchMath.netBlockLean(flags.lean, flags.blockHeld, flags.airborne)",
					1,
					true
				) ~= nil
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
			expect.truthy(
				string.find(
					anim,
					'else TouchMath.historyLean(st.source:getAttribute("NetBlockLean"))',
					1,
					true
				) ~= nil
			)
			local vis = code(read("src/client/Controllers/HitboxVisualizer.luau"))
			expect.truthy(string.find(vis, "GetAttribute(TouchMath.LEAN_ATTRIBUTE))", 1, true) ~= nil)
		end
	)
end

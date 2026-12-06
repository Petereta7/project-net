--!strict
-- A-141: the block-touch audit for the block-out cause table (MatchSim blockAudit / emitBlockAudit, tools/match_record
-- blockaudit=1, tools/block_out).
--   * recording only: a match with blockAudit on is line for line the blockAudit-off match once the `blockaudit` lines
--     (and the header's blockAudit) are taken out, and there is one audit line right after every accepted Block;
--   * each audit line is the touch the server made: wipe = the contact's upright height is in the top
--     Spike.WipeBandHeight (TouchMath.blockInWipeBand) for an incoming Spike, and the Block line's launch agrees (a wipe
--     leaves upward, a reflect Block.DownAngle down); the contact is inside the box grown by the hit test's inflation
--     (ball radius + Net.HitTolerance) on every axis; the jump fields describe a real arc (0 <= tau, apex > 0, root at or
--     below the arc's apex height).

local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local RALLIES = 12
-- R-184 (T-155 one ball, off tests/OldBall): 8510 audits 2 blocks (2 wipes, 0 reflects) on the 177f502c default;
-- 8519 audits 11 (6 wipes, 5 reflects), the most of 8510-8525 at 12 rallies.
local SEED = 8519

local function record(audit: boolean): { string }
	local rec = MatchRecord.record({
		fps = 60,
		teamSize = 6,
		seed = SEED,
		blockAudit = audit,
		-- A-194: the board-0 commit as before the Bot.CommitMatch 2 flip (at 2 this seed audits 1 block in 12, no reflect)
		tune = { ["Bot.CommitMatch"] = 0 },
	}, RALLIES, "spec")
	expect.equal(rec.err, nil, "no invariant")
	return rec.lines
end

local cache: { on: { string }, off: { string } }? = nil
local function runs(): { on: { string }, off: { string } }
	local c = cache
	if not c then
		c = { on = record(true), off = record(false) }
		cache = c
	end
	return c :: any
end

local function isAudit(line: string): boolean
	return string.find(line, '"ev":"blockaudit"', 1, true) ~= nil
end

local function vec(v: any): Vector3
	return Vector3.new(v[1], v[2], v[3])
end

return function(test)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"recording only (blockAudit on = off once the audit lines are out; one after every Block)",
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc)",
	})
	test(
		"recording only (blockAudit on = off once the audit lines are out; one after every Block)",
		function()
			local r = runs()
			local kept = {}
			local audits, blocks = 0, 0
			for i, line in r.on do
				if isAudit(line) then
					audits += 1
					local prev = MatchLog.decode(r.on[i - 1])
					expect.equal(prev.ev, "touch", "an audit line follows its touch")
					expect.equal(prev.kind, "Block", "... a Block")
					expect.equal(prev.who, MatchLog.decode(line).who, "... by the same blocker")
				else
					if
						string.find(line, '"kind":"Block"', 1, true)
						and string.find(line, '"accepted":true', 1, true)
					then
						blocks += 1
					end
					table.insert(kept, (string.gsub(line, '"blockAudit":true,', "")))
				end
			end
			expect.equal(#kept, #r.off, "same number of lines")
			for i = 1, #r.off do
				if kept[i] ~= r.off[i] then
					error(`line {i} differs:\n{string.sub(kept[i], 1, 300)}\n{string.sub(r.off[i], 1, 300)}`)
				end
			end
			expect.truthy(audits >= 3, `audited blocks {audits}`)
			expect.equal(audits, blocks, "one audit line per accepted Block")
			for _, line in r.off do
				expect.truthy(not isAudit(line), "no audit lines without blockAudit")
			end
			expect.truthy(string.find(r.on[1], '"blockAudit":true', 1, true) ~= nil, "header says so")
		end
	)

	test(
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc)",
		function()
			local r = runs()
			local band = Config.Spike.WipeBandHeight
			local inflate = Config.Ball.Diameter / 2 + Config.Net.HitTolerance
			local wipes, reflects = 0, 0
			for i, line in r.on do
				if isAudit(line) then
					local e = MatchLog.decode(line)
					local touch = MatchLog.decode(r.on[i - 1])
					local inBand = e.upY >= e.upHalfY - band
					expect.equal(
						e.wipe,
						e.incoming == "Spike" and inBand,
						"wipe = an incoming Spike in the top band"
					)
					expect.equal(vec(touch.v0).Y > 0, e.wipe, "a wipe leaves upward, a reflect downward")
					expect.near(e.r, Config.Ball.Diameter / 2, 1e-9, "ball radius")
					local p, half = vec(e.box), vec(e.half)
					expect.truthy(
						math.abs(p.X) <= half.X + inflate + 1e-3,
						`sideways {p.X} in {half.X} + {inflate}`
					)
					expect.truthy(
						math.abs(p.Y) <= half.Y + inflate + 1e-3,
						`height {p.Y} in {half.Y} + {inflate}`
					)
					expect.truthy(
						math.abs(p.Z) <= half.Z + inflate + 1e-3,
						`depth {p.Z} in {half.Z} + {inflate}`
					)
					local air = e.air
					expect.truthy(air ~= nil, "a blocker is airborne")
					expect.truthy(air.tau >= 0 and air.apex > 0, "tau >= 0, apex > 0")
					expect.truthy(
						vec(e.root).Y <= air.peakY + 1e-3,
						`root {vec(e.root).Y} <= apex {air.peakY}`
					)
					if e.wipe then
						wipes += 1
					else
						reflects += 1
					end
				end
			end
			expect.truthy(
				wipes >= 1 and reflects >= 1,
				`both kinds seen (wipes {wipes}, reflects {reflects})`
			)
		end
	)
end

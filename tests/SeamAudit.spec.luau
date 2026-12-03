--!strict
-- A-124 (a): the take-off read audit for the seam cause table (BotBrain.auditReadCells, MatchSim seamAudit,
-- tools/match_record seamaudit=1, tools/line_defence's cause table).
--   * recording only: a board 1 and a board 0 match with seamAudit on are line for line the seamAudit-off match once the
--     read events' `cells` / `members` (and the header's seamAudit) are taken out;
--   * the cells are the read (boards 0, 1, and 1 with Bot.ReadShadowKeep 1): a shadowed cell has mass 0, except with
--     ReadShadowKeep 1 where it keeps (1 - Bot.BlockStopShare) of its weight (A-124 b: some shadowed cell carries mass), the masses sum to 1, the read's top cell is the heaviest cell,
--     every claim names a cell, the masks only name members;
--   * the cells re-derive the read's own coverage (BotBrain.defenceCoverage: a member's spot within BotTeam.reach() of a
--     cell's receive point and its reach gate bit set, or a human) to 1e-3 on every audited read; a cell whose rounded
--     (0.01) receive point is within 0.02 stud of the reach edge may count either way (the recount brackets it).

local BotTeam = require("../src/shared/BotTeam")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local RALLIES = 6

local function record(board: number, audit: boolean): { string }
	local rec = MatchRecord.record({
		fps = 60,
		teamSize = 6,
		seed = 8503,
		tune = {
			["Bot.IntentBoard"] = math.min(board, 1),
			["Bot.ReadShadowKeep"] = if board == 2 then 1 else 0,
		},
		seamAudit = audit,
	}, RALLIES, "spec")
	expect.equal(rec.err, nil, "no invariant")
	return rec.lines
end

local function strip(line: string): string
	local s = string.gsub(line, ',?"cells":%b[]', "")
	s = string.gsub(s, ',?"cells":{}', "") -- A-146: a read with no lanes (ThreatRead's take-off read) encodes its empty list as {}
	s = string.gsub(s, ',?"members":%b[]', "")
	s = string.gsub(s, ',?"seamAudit":true', "")
	return s
end

local function audited(lines: { string }): { any }
	local out = {}
	for _, line in lines do
		if string.find(line, '"cells":', 1, true) then
			table.insert(out, MatchLog.decode(line))
		end
	end
	return out
end

local cache: { [number]: { on: { string }, off: { string } } } = {}
local function runs(board: number): { on: { string }, off: { string } }
	local c = cache[board]
	if not c then
		c = { on = record(board, true), off = record(board, false) }
		cache[board] = c
	end
	return c
end

return function(test)
	-- board 2 = board 1 with Bot.ReadShadowKeep 1 (A-124 b)
	for _, board in { 1, 0, 2 } do
		test(`board {board}: recording only (seamAudit on = off once the audit fields are out)`, function()
			local r = runs(board)
			expect.equal(#r.on, #r.off, "same number of lines")
			for i = 1, #r.off do
				if strip(r.on[i]) ~= r.off[i] then
					error(`line {i} differs:\n{string.sub(r.on[i], 1, 300)}\n{string.sub(r.off[i], 1, 300)}`)
				end
			end
			local n = #audited(r.on)
			expect.truthy(n >= 4, `audited reads {n}`)
			expect.equal(#audited(r.off), 0, "no audit fields without seamAudit")
			expect.truthy(string.find(r.on[1], '"seamAudit":true', 1, true) ~= nil, "header says so")
		end)

		test(`board {board}: the cells are the read (shadow mass, sum 1, top cell, claims, masks)`, function()
			local shadowMass = 0
			for _, e in audited(runs(board).on) do
				local sum, top, nShadow = 0, nil :: any, 0
				for _, c in e.cells do
					expect.equal(#c, 7, "7 numbers per cell")
					expect.truthy(c[3] >= 0, "mass >= 0")
					if c[4] == 1 then
						nShadow += 1
						shadowMass += c[3]
						if board ~= 2 then
							expect.equal(c[3], 0, "a shadowed cell has no mass (ReadShadowKeep 0)")
						end
					end
					sum += c[3]
					if top == nil or c[3] > top[3] then
						top = c
					end
					expect.truthy(
						c[7] >= 0 and c[7] < 2 ^ #e.members and c[7] % 1 == 0,
						"mask names members only"
					)
				end
				if nShadow < #e.cells then
					expect.near(sum, 1, 2e-3, "the read's masses sum to 1")
					expect.near(top[1], e.cell[1], 0.01, "top cell X")
					expect.near(top[2], e.cell[3], 0.01, "top cell Z")
				end
				for _, m in e.members do
					expect.truthy(m[6] >= 0 and m[6] <= #e.cells, "claim index")
				end
			end
			if board == 2 then
				expect.truthy(shadowMass > 0, "ReadShadowKeep 1 keeps mass on shadowed cells (A-124 b)")
			end
		end)

		test(`board {board}: the cells re-derive the read's coverage (defenceCoverage's rule)`, function()
			local radius = BotTeam.reach()
			local n = 0
			for _, e in audited(runs(board).on) do
				if type(e.coverage) == "number" then
					local total, lo, hi = 0, 0, 0
					for _, c in e.cells do
						if c[3] > 0 then
							local sure, maybe = false, false
							for k, m in e.members do
								local gate = math.floor(c[7] / 2 ^ (k - 1)) % 2 == 1
								local dx, dz = m[4] - c[5], m[5] - c[6]
								local d = math.sqrt(dx * dx + dz * dz)
								if gate or m[7] == 1 then
									sure = sure or d <= radius - 0.02
									maybe = maybe or d <= radius + 0.02
								end
							end
							total += c[3]
							lo += if sure then c[3] else 0
							hi += if maybe then c[3] else 0
						end
					end
					local loS = if total > 0 then lo / total else 0
					local hiS = if total > 0 then hi / total else 0
					expect.truthy(
						e.coverage >= loS - 1e-3 and e.coverage <= hiS + 1e-3,
						`coverage at frame {e.frame}: {e.coverage} outside [{loS}, {hiS}]`
					)
					n += 1
				end
			end
			expect.truthy(n >= 4, `reads with coverage {n}`)
		end)
	end
end

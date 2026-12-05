--!strict
-- T-189 part C: the global flash limiter (<= 3 flash starts in any 1 s, >= 0.34 s apart; Reduce flashing stricter).
-- Mutation notes: dropping the gap check lets a burst start 3 flashes in 0.1 s (the burst and gap rows); recording refused starts starves the next allowed one (the
-- 'refused is not recorded' row); `reduced` ignored -> the Reduce row. The 3-per-second count is a backstop: with
-- MinGap >= 0.34 (TuneList's floor) three gaps already take > 1 s, so its mutants are equivalent today.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local FlashLimit = require("../src/shared/FlashLimit")
local expect = require("./expect")

local function startsIn(times: { number }, from: number, to: number): number
	local n = 0
	for _, t in times do
		if t >= from and t < to then
			n += 1
		end
	end
	return n
end

return function(test)
	test("T-189 C: limits are the WCAG / XAG ones", function()
		local lim = Config.FlashLimit
		expect.truthy(lim.MaxPerSecond <= 3, "<= 3 / s")
		expect.truthy(lim.MinGap >= 0.34, ">= 0.34 s apart")
		expect.truthy(
			lim.ReducedMaxPerSecond <= lim.MaxPerSecond and lim.ReducedMinGap >= lim.MinGap,
			"reduced is stricter"
		)
	end)

	test(
		"T-189 C: a burst at 30 / 60 / 144 fps never passes 3 starts in any second or 0.34 s apart",
		function()
			for _, fps in { 30, 60, 144 } do
				local state = FlashLimit.new()
				local allowed: { number } = {}
				for i = 0, 3 * fps do
					local t = 100 + i / fps
					if FlashLimit.allow(state, t) then
						table.insert(allowed, t)
					end
				end
				for i = 2, #allowed do
					expect.truthy(allowed[i] - allowed[i - 1] >= 0.34 - 1e-9, `{fps} fps gap {i}`)
				end
				for i = 0, 3 * fps do
					local from = 100 + i / fps
					expect.truthy(startsIn(allowed, from, from + 1) <= 3, `{fps} fps window at {from}`)
				end
				expect.truthy(
					#allowed >= 8,
					`{fps} fps: it still flashes (~ every 0.34 s: {#allowed} in 3 s)`
				)
			end
		end
	)

	test("T-189 C: the gap edges; a refused start is not recorded", function()
		local s = FlashLimit.new()
		expect.equal(FlashLimit.allow(s, 10), true, "first")
		expect.equal(FlashLimit.allow(s, 10.2), false, "0.2 s later: gap")
		expect.equal(FlashLimit.allow(s, 10.35), true, "0.35 s later")
		expect.equal(FlashLimit.allow(s, 10.7), true, "third")
		expect.equal(FlashLimit.allow(s, 10.99), false, "0.29 s after the third")
		expect.equal(FlashLimit.allow(s, 11.05), true, "0.35 s after it")
		local r = FlashLimit.new()
		FlashLimit.allow(r, 0)
		expect.equal(FlashLimit.allow(r, 0.3), false, "refused")
		expect.equal(
			FlashLimit.allow(r, 0.35),
			true,
			"0.35 after the last ALLOWED start (the refused one didn't count)"
		)
	end)

	test("T-189 C: Reduce flashing: one start per second", function()
		local s = FlashLimit.new()
		expect.equal(FlashLimit.allow(s, 5, true), true)
		expect.equal(FlashLimit.allow(s, 5.5, true), false, "0.5 s")
		expect.equal(FlashLimit.allow(s, 5.99, true), false, "0.99 s")
		expect.equal(FlashLimit.allow(s, 6, true), true, "1 s")
		expect.equal(FlashLimit.allow(s, 6.4, false), true, "normal limit again (0.4 s >= 0.34)")
	end)

	test("T-189 C: NaN refused; the clock going back starts over", function()
		local s = FlashLimit.new()
		expect.equal(FlashLimit.allow(s, 0 / 0), false, "NaN")
		expect.equal(FlashLimit.allow(s, 50), true)
		expect.equal(FlashLimit.allow(s, 3), true, "a clock reset does not refuse forever")
		expect.equal(#s.starts, 1, "the old starts are gone")
	end)

	-- A-193 item 2. Mutation notes: intensity(false) returning ReducedIntensity -> 'off: 1'; the reduced branch returning 1
	-- -> 'on: half'.
	test("A-193: Reduce flashing halves each flash's peak; off = 1; Tune-listed", function()
		expect.equal(Config.FlashLimit.ReducedIntensity, 0.5, "the A-193 value")
		expect.equal(FlashLimit.intensity(false), 1, "off: 1")
		expect.equal(FlashLimit.intensity(nil), 1, "nil: 1")
		expect.equal(FlashLimit.intensity(true), 0.5, "on: half")
		local list = fs.readFile("src/shared/TuneList.luau")
		expect.truthy(string.find(list, '"FlashLimit.ReducedIntensity"', 1, true) ~= nil, "TuneList has it")
	end)
end

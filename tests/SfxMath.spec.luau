--!strict
-- T-189 part C: the layered contact audio, the no-repeat take pick, the crowd duck and the SoundGroup volumes (SfxMath).
-- Mutation notes (each fails a row here): pick ignoring `last` -> "never twice in a row"; pick skipping one take ->
-- "every other take is reached"; sweetener below HeavyPower or sub for a remote viewer -> the spike rows; stuff without
-- the roar -> the block row; duck on a light spike -> the ducks row; duck Release dropped -> the envelope row;
-- groupVolume taking master on Effects -> the group row.

local Config = require("../src/shared/Config")
local SfxMath = require("../src/shared/SfxMath")
local expect = require("./expect")

local function banks(layers: { SfxMath.Layer }): string
	local names = {}
	for _, l in layers do
		table.insert(names, l.bank .. (if l.main then "*" else ""))
	end
	return table.concat(names, ",")
end

return function(test)
	test("T-189 C: pick never plays the same take twice in a row, and reaches every other take", function()
		local seed = 1189
		local function draw(): number -- MINSTD (Lune has no Random)
			seed = (seed * 48271) % 2147483647
			return seed / 2147483647
		end
		for _, n in { 2, 3, 4 } do
			local last: number? = nil
			local seen: { [number]: number } = {}
			for _ = 1, 2000 do
				local i = SfxMath.pick(n, last, draw()) :: number
				expect.truthy(i >= 1 and i <= n, `in range (n {n})`)
				expect.truthy(i ~= last, `never twice in a row (n {n})`)
				seen[i] = (seen[i] or 0) + 1
				last = i
			end
			for i = 1, n do
				-- uniform over the n - 1 others: each take about 2000 / n
				expect.truthy((seen[i] or 0) > 2000 / n * 0.8, `take {i} of {n} is reached ({seen[i]})`)
			end
		end
		-- edges: the draw's ends, one take, none, an out-of-range `last`
		expect.equal(SfxMath.pick(4, 4, 0.999999), 3, "r -> 1 with last 4: the top of the others")
		expect.equal(SfxMath.pick(4, 1, 0), 2, "r 0 skips last 1")
		expect.equal(SfxMath.pick(4, nil, 0.999999), 4, "no last: all four")
		expect.equal(SfxMath.pick(4, 9, 0), 1, "out-of-range last = none")
		expect.equal(SfxMath.pick(1, 1, 0.5), 1, "one take repeats (nothing else to play)")
		expect.equal(SfxMath.pick(0, nil, 0.5), nil, "nothing uploaded")
		expect.equal(SfxMath.pick(3, 2, 0 / 0), 1, "NaN draw -> 0")
		expect.equal(#SfxMath.uploaded({ "", "rbxassetid://1", "", "rbxassetid://2" }), 2, "uploaded takes")
		expect.equal(SfxMath.uploaded({ "", "rbxassetid://1", "", "rbxassetid://2" })[2], 4, "their indices")
	end)

	test("T-189 C: contact layers per kind (docs/art/sfx README 'What plays when')", function()
		local heavy = Config.Feedback.Tiers.HeavyPower
		local inc = Config.Feedback.Tiers.Incoming
		local cases: { { any } } = {
			{ "Receive", nil, 30, false, true, "ReceiveSoft*" },
			{ "Receive", nil, inc.SoftSpeed, false, false, "ReceiveFirm*" },
			{ "Receive", nil, inc.HardSpeed - 0.01, false, false, "ReceiveFirm*" },
			{ "Receive", nil, inc.HardSpeed, false, false, "ReceiveHard*" },
			{ "Receive", nil, nil, false, false, "ReceiveSoft*" },
			{ "Receive", nil, 0 / 0, false, false, "ReceiveSoft*" },
			{ "Dive", nil, 120, false, true, "Dig*" },
			{ "Set", 0, nil, false, true, "Set*" },
			{ "Feint", 0, nil, false, true, "Set*" },
			{ "Serve", 0, nil, false, true, "ServeFloat*" },
			{ "Spike", heavy - 0.01, nil, false, true, "SpikeLight*" },
			{ "Spike", heavy, nil, false, false, "SpikeHeavy*,SpikeSweetener" },
			{ "Spike", 1, nil, false, true, "SpikeHeavy*,SpikeSweetener,SpikeSub" },
			{ "Spike", nil, nil, false, true, "SpikeLight*" },
			{ "Block", 0, nil, false, true, "BlockTouch*" },
			{ "Block", 0, nil, true, false, "BlockStuff*,NetRattle,CrowdRoar" },
			{ "Toss", 0, nil, false, true, "" },
		}
		for _, c in cases do
			local got = banks(SfxMath.contactLayers(c[1], c[2], c[3], c[4], c[5]))
			expect.equal(got, c[6], `{c[1]} p {c[2]} in {c[3]} stuffed {c[4]} own {c[5]}`)
		end
		-- every bank a layer names exists in Config.Audio.Banks, in a real group
		for _, kind in { "Receive", "Dive", "Set", "Feint", "Serve", "Spike", "Block" } do
			for _, l in SfxMath.contactLayers(kind, 1, 100, true, true) do
				local bank = (Config.Audio.Banks :: any)[l.bank]
				expect.truthy(bank ~= nil, `bank {l.bank}`)
				expect.truthy((Config.Audio.Groups :: any)[bank.Group] ~= nil, `group of {l.bank}`)
			end
		end
		expect.equal(Config.Audio.Banks.CrowdRoar.Group, "Crowd", "the roar is in the crowd (ducked with it)")
	end)

	test(
		"T-189 C: the sweetener rises 0.35 -> 0.65 over HeavyPower -> 1, the sub is own-only and flat",
		function()
			local heavy = Config.Feedback.Tiers.HeavyPower
			local low = Config.Audio.Banks.SpikeSweetener.Volume
			local function vol(p: number, bank: string, own: boolean): number?
				for _, l in SfxMath.contactLayers("Spike", p, nil, false, own) do
					if l.bank == bank then
						return l.volume
					end
				end
				return nil
			end
			expect.near(vol(heavy, "SpikeSweetener", false) :: number, low, 1e-9, "at HeavyPower")
			expect.near(vol(1, "SpikeSweetener", false) :: number, Config.Audio.SweetenerHigh, 1e-9, "at 1")
			expect.near(
				vol((heavy + 1) / 2, "SpikeSweetener", true) :: number,
				(low + 0.65) / 2,
				1e-9,
				"linear"
			)
			expect.equal(vol(1, "SpikeSub", false), nil, "no sub on a remote screen")
			expect.near(
				vol(0.8, "SpikeSub", true) :: number,
				Config.Audio.Banks.SpikeSub.Volume,
				1e-9,
				"own sub"
			)
			expect.equal(Config.Audio.Banks.SpikeSub.Positional, false, "the sub is 2D (the hitter's own)")
		end
	)

	test("T-189 C: the crowd ducks under a heavy spike or a stuff only, -4..-6 dB for 150-250 ms", function()
		local heavy = Config.Feedback.Tiers.HeavyPower
		expect.equal(SfxMath.ducks("Spike", heavy, false), true, "heavy spike")
		expect.equal(SfxMath.ducks("Spike", heavy - 0.01, false), false, "light spike")
		expect.equal(SfxMath.ducks("Spike", nil, false), false, "replay spike (no power)")
		expect.equal(SfxMath.ducks("Block", 0, true), true, "stuff")
		expect.equal(SfxMath.ducks("Block", 1, false), false, "block touch")
		expect.equal(SfxMath.ducks("Receive", 1, true), false, "a receive never ducks")
		local d = Config.Audio.Duck
		expect.truthy(d.Db <= -4 and d.Db >= -6, "-4..-6 dB")
		expect.truthy(d.Hold + d.Release >= 0.15 and d.Hold + d.Release <= 0.25, "150-250 ms")
		expect.equal(SfxMath.duckDb(nil), 0, "no duck")
		expect.equal(SfxMath.duckDb(-0.01), 0, "before it")
		expect.equal(SfxMath.duckDb(0), d.Db, "full at once")
		expect.equal(SfxMath.duckDb(d.Hold - 1e-6), d.Db, "held")
		expect.near(SfxMath.duckDb(d.Hold + d.Release / 2), d.Db / 2, 1e-9, "half way back")
		expect.equal(SfxMath.duckDb(d.Hold + d.Release), 0, "over")
		expect.equal(SfxMath.duckDb(0 / 0), 0, "NaN")
		-- the same envelope at any frame rate (a function of the age only): sampled at 30 / 60 / 144 fps, every sample
		-- is on the closed form and never louder than 0 dB or deeper than Db
		for _, fps in { 30, 60, 144 } do
			for i = 0, math.ceil(0.3 * fps) do
				local db = SfxMath.duckDb(i / fps)
				expect.truthy(db <= 0 and db >= d.Db, `{fps} fps frame {i}`)
			end
		end
	end)

	test("T-189 C: SoundGroup volumes = base x slider (x master for Crowd / UI) x the duck", function()
		local g = Config.Audio.Groups
		expect.near(
			SfxMath.groupVolume("Effects", 1, 0.2, 0),
			g.Effects,
			1e-9,
			"Effects ignores the master (per sound)"
		)
		expect.near(SfxMath.groupVolume("Effects", 0.5, 1, 0), g.Effects * 0.5, 1e-9, "Effects slider")
		expect.near(SfxMath.groupVolume("Crowd", 1, 0.5, 0), g.Crowd * 0.5, 1e-9, "Crowd x master")
		expect.near(SfxMath.groupVolume("Crowd", 1, 1, -6), g.Crowd * 10 ^ (-6 / 20), 1e-9, "Crowd ducked")
		expect.near(SfxMath.groupVolume("UI", 0.4, 0.5, 0), g.UI * 0.2, 1e-9, "UI")
		expect.near(SfxMath.groupVolume("Crowd", 1, 1, 6), g.Crowd, 1e-9, "a positive duck never boosts")
		expect.equal(SfxMath.groupVolume("Music", 1, 1, 0), 0, "unknown group")
		expect.equal(SfxMath.groupVolume("UI", 0 / 0, 1, 0), 0, "NaN slider")
		expect.near(SfxMath.groupVolume("UI", 5, 5, 0), g.UI, 1e-9, "clamped to 1")
		expect.equal(SfxMath.groupVolume("Effects", -1, 1, 0), 0, "clamped to 0")
	end)

	test(
		"T-189 C: every bank is a placeholder until part A uploads (no stray ids), each with a real group",
		function()
			for name, bank in Config.Audio.Banks :: { [string]: any } do
				expect.truthy(#bank.Ids >= 1, `{name} has takes`)
				for _, id in bank.Ids do
					expect.truthy(
						id == "" or string.match(id, "^rbxassetid://%d+$") ~= nil,
						`{name}: id {id}`
					)
				end
				expect.truthy(bank.Volume > 0 and bank.Volume <= 1, `{name} volume`)
				expect.truthy((Config.Audio.Groups :: any)[bank.Group] ~= nil, `{name} group`)
			end
		end
	)
end

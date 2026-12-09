--!strict
-- T-139 part 1: src/shared/PerfProbe (pure per-frame handler tally + the handler wrapper) and its wiring.

local fs = require("@lune/fs")
local PerfProbe = require("../src/shared/PerfProbe")
local expect = require("./expect")

local function strip(src: string): string
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

-- Per-frame connections in a source that don't go through PerfProbe.wrap (one-shot :Once and the probe's own
-- frame boundary are not handlers).
local PER_FRAME = {
	"RenderStepped:Connect%(",
	"Heartbeat:Connect%(",
	"PreSimulation:Connect%(",
	"PostSimulation:Connect%(",
	"PreRender:Connect%(",
	"PreAnimation:Connect%(",
	"Stepped:Connect%(",
	"BindToRenderStep%(",
}
-- Whitespace is collapsed first (stylua splits long calls over lines); the wrap must be the call's handler argument,
-- within the next 160 characters of the connect and before its first ")".
local function unwrapped(src: string): { string }
	local bad = {}
	local flat = string.gsub(strip(src), "%s+", " ")
	for _, pat in PER_FRAME do
		local from = 1
		while true do
			local s, e = string.find(flat, pat, from)
			if not s then
				break
			end
			local after = string.sub(flat, e + 1, e + 160)
			-- "Stepped:Connect(" also matches inside "PreSimulation"? no, but it does inside "RenderStepped:Connect(": skip those
			local inRender = pat == "Stepped:Connect%(" and string.sub(flat, s - 6, s - 1) == "Render"
			if not inRender and not string.find(after, "^[^)]*PerfProbe%)?%.wrap%(") then
				table.insert(bad, string.sub(flat, s, e + 40))
			end
			from = e + 1
		end
	end
	return bad
end

-- One frame where "A" ran 2 ms + 1 ms, "B" 5 ms, "C" 0.5 ms, "D" 0.25 ms; dt and heap given.
local function busyFrame(t: PerfProbe.Tally, dtMs: number, heapKb: number?)
	PerfProbe.record(t, "A", 2)
	PerfProbe.record(t, "B", 5)
	PerfProbe.record(t, "A", 1)
	PerfProbe.record(t, "C", 0.5)
	PerfProbe.record(t, "D", 0.25)
	PerfProbe.endFrame(t, dtMs, heapKb)
end

-- The spike row's check: the spike's handlers and ms are only the spike frame's own.
local function spikeIsOwnFrame(sp: PerfProbe.Spike): boolean
	return #sp.top == 3
		and sp.top[1].name == "B"
		and sp.top[1].ms == 5
		and sp.top[2].name == "A"
		and sp.top[2].ms == 3
		and sp.top[3].name == "C"
		and math.abs(sp.ourMs - 8.75) < 1e-9
end

return function(test)
	test("bucket edges: <= 16.7 / <= 33 / <= 50 / > 50 ms", function()
		for _, row in
			{
				{ 0, 1 },
				{ 16.7, 1 },
				{ 16.71, 2 },
				{ 33, 2 },
				{ 33.01, 3 },
				{ 50, 3 },
				{ 50.01, 4 },
				{ 900, 4 },
			}
		do
			expect.equal(PerfProbe.bucket(row[1]), row[2], `dt {row[1]}`)
		end
	end)

	test("percentile: nearest rank; empty = 0", function()
		local xs = {}
		for i = 100, 1, -1 do
			table.insert(xs, i)
		end
		expect.equal(PerfProbe.percentile(xs, 0.5), 50)
		expect.equal(PerfProbe.percentile(xs, 0.99), 99)
		expect.equal(PerfProbe.percentile(xs, 1), 100)
		expect.equal(PerfProbe.percentile(xs, 0), 1)
		expect.equal(PerfProbe.percentile({}, 0.99), 0)
		expect.equal(xs[1], 100, "the input is not sorted in place")
	end)

	test(
		"summary: per handler n / mean / p50 / p99 / max, sorted by max; histogram; our step per frame",
		function()
			local t = PerfProbe.newTally()
			for i = 1, 100 do
				PerfProbe.record(t, "step", i / 10) -- 0.1 .. 10 ms
				PerfProbe.record(t, "render", 0.2)
				PerfProbe.endFrame(t, if i == 50 then 60 elseif i <= 10 then 20 else 16, nil)
			end
			local s = PerfProbe.summary(t)
			expect.equal(s.frames, 100)
			expect.equal(s.hist[1], 89)
			expect.equal(s.hist[2], 10)
			expect.equal(s.hist[3], 0)
			expect.equal(s.hist[4], 1)
			expect.equal(s.worstDtMs, 60)
			expect.near(s.meanDtMs, (89 * 16 + 10 * 20 + 60) / 100, 1e-9)
			expect.equal(s.spikeCount, 1)
			expect.equal(s.handlers[1].name, "step")
			expect.equal(s.handlers[1].n, 100)
			expect.near(s.handlers[1].mean, 5.05, 1e-9)
			expect.near(s.handlers[1].p50, 5.0, 1e-9)
			expect.near(s.handlers[1].p99, 9.9, 1e-9)
			expect.near(s.handlers[1].max, 10, 1e-9)
			expect.equal(s.handlers[2].name, "render")
			expect.near(s.handlers[2].p99, 0.2, 1e-9)
			expect.near(s.our.max, 10.2, 1e-9)
			expect.near(s.our.p50, 5.2, 1e-9)
			local text = PerfProbe.format(s)
			expect.truthy(string.find(text, "frames 100", 1, true), text)
			expect.truthy(string.find(text, "step", 1, true), text)
			expect.truthy(string.find(text, "spike f50 dt 60.0 ms", 1, true), text)
		end
	)

	test(
		"spike frames: top 3 handlers of that frame only, our ms, marks; quiet frames aren't kept",
		function()
			local t = PerfProbe.newTally()
			PerfProbe.record(t, "Z", 9) -- a quiet frame before (16 ms): not a spike, its handlers don't leak
			PerfProbe.mark(t, "old")
			PerfProbe.endFrame(t, 16, nil)
			PerfProbe.mark(t, "rally start")
			busyFrame(t, 45, nil)
			PerfProbe.endFrame(t, 33, nil) -- exactly 33: not a spike (> SPIKE_MS)
			expect.equal(#t.spikes, 1)
			local sp = t.spikes[1]
			expect.equal(sp.frame, 2)
			expect.equal(sp.dtMs, 45)
			expect.truthy(spikeIsOwnFrame(sp), "top 3 = B 5, A 3, C 0.5; ours 8.75")
			expect.equal(#sp.marks, 1)
			expect.equal(sp.marks[1], "rally start")
			expect.equal(next(t.current), nil, "the frame's handlers are cleared")
			expect.equal(#t.currentMarks, 0)
		end
	)

	test(
		"mutation: a frame end that doesn't clear the open frame leaks the earlier frame into the spike (red)",
		function()
			local t = PerfProbe.newTally()
			PerfProbe.record(t, "Z", 9)
			local leaked = t.current
			PerfProbe.endFrame(t, 16, nil)
			t.current = leaked -- the mutation: the quiet frame's handlers are still open
			busyFrame(t, 45, nil)
			expect.equal(
				spikeIsOwnFrame(t.spikes[1]),
				false,
				"the check catches the leak (Z 9 tops the list)"
			)
		end
	)

	test(
		"GC: a heap drop > 5 MB across a spike frame is flagged; a smaller drop or a growth is not",
		function()
			local t = PerfProbe.newTally()
			PerfProbe.endFrame(t, 16, 100000) -- sets the heap
			busyFrame(t, 70, 100000 - 6000) -- dropped 6000 KB
			busyFrame(t, 70, 100000 - 6000 - 4000) -- dropped 4000 KB
			busyFrame(t, 70, 120000) -- grew
			busyFrame(t, 70, nil) -- not measured
			expect.equal(t.spikes[1].gc, true)
			expect.equal(t.spikes[1].heapDropKb, 6000)
			expect.equal(t.spikes[2].gc, false)
			expect.equal(t.spikes[3].gc, false)
			expect.truthy(t.spikes[3].heapDropKb < 0)
			expect.equal(t.spikes[4].gc, false)
			expect.equal(PerfProbe.summary(t).gcFrames, 1)
		end
	)

	test("caps: samples and spikes stop growing; n / max still count", function()
		local t = PerfProbe.newTally()
		local cap = PerfProbe.MAX_SPIKES
		for _ = 1, cap + 5 do
			PerfProbe.record(t, "A", 1)
			PerfProbe.endFrame(t, 40, nil)
		end
		expect.equal(#t.spikes, cap)
		expect.equal(t.spikeCount, cap + 5)
		expect.equal(t.handlers.A.n, cap + 5)
	end)

	test(
		"wrap: not available -> the same function (zero cost); available -> labels balanced, timed only while active",
		function()
			local plain = function(_: number) end
			PerfProbe.setAvailable(false)
			expect.equal(PerfProbe.wrap("X", plain), plain)

			local now = 0
			local stack: { string } = {}
			local begins, ends = 0, 0
			PerfProbe._setHooksForTests(function()
				return now
			end, function(name: string)
				begins += 1
				table.insert(stack, name)
			end, function()
				ends += 1
				table.remove(stack)
			end)
			PerfProbe.setAvailable(true)
			local got: { number } = {}
			local w = PerfProbe.wrap("Ctl.step", function(dt: number)
				table.insert(got, dt)
				now += 0.004 -- the handler takes 4 ms
			end)
			expect.truthy(w ~= plain)

			w(0.016) -- inactive: called, labelled, not timed
			expect.equal(got[1], 0.016, "the argument passes through")
			expect.equal(begins, 1)
			expect.equal(ends, 1)
			expect.equal(#stack, 0)

			local t = PerfProbe.newTally()
			PerfProbe.setActive(t)
			w(0.02)
			w(0.03)
			PerfProbe.setActive(nil)
			w(0.04)
			expect.equal(#got, 4)
			expect.equal(t.handlers["Ctl.step"].n, 2)
			expect.near(t.handlers["Ctl.step"].max, 4, 1e-9)
			expect.near(t.current["Ctl.step"], 8, 1e-9)
			expect.equal(begins, 4)
			expect.equal(ends, 4)

			PerfProbe.setAvailable(false)
			PerfProbe._setHooksForTests(nil, nil, nil)
		end
	)

	test(
		"wiring: FxKitHost steps the reference kit through PerfProbe.wrap, never kit.connect (T-271 A-283)",
		function()
			local host = (fs.readFile("src/client/Fx/FxKitHost.luau"):gsub("\r", ""))
			expect.truthy(
				string.find(
					host,
					'RunService.PreRender:Connect(PerfProbe.wrap("FxKit.step", k.step))',
					1,
					true
				) ~= nil,
				"wrapped PreRender"
			)
			expect.equal(string.find(host, ".connect()", 1, true), nil, "kit.connect is not called")
		end
	)

	test("wiring: every per-frame handler in src/client + src/server goes through PerfProbe.wrap", function()
		local checked = 0
		local function walk(path: string)
			for _, name in fs.readDir(path) do
				local p = `{path}/{name}`
				if fs.isDir(p) then
					walk(p)
				elseif
					string.sub(name, -5) == ".luau"
					and name ~= "PerfProbeController.luau"
					and name ~= "PerfProbeService.luau"
					-- T-271 A-283: the reference kit byte for byte (docs/art/vfx/fxkit); its kit.connect is never
					-- called in the game: FxKitHost steps it through a PerfProbe.wrap'd PreRender (pinned below)
					and p ~= "src/client/Fx/FxKit.luau"
				then
					local src = fs.readFile(p)
					local bad = unwrapped(src)
					expect.equal(#bad, 0, `{p}: {table.concat(bad, " | ")}`)
					if string.find(src, "PerfProbe", 1, true) then
						checked += 1
					end
				end
			end
		end
		walk("src/client")
		walk("src/server")
		expect.truthy(checked >= 28, `{checked} files wire PerfProbe`)
		-- the two bootstraps set availability before any Start
		for _, p in { "src/client/init.client.luau", "src/server/init.server.luau" } do
			local src = strip(fs.readFile(p))
			local avail = string.find(src, "PerfProbe.setAvailable(", 1, true)
			local start = string.find(src, ":Start()", 1, true)
			expect.truthy(avail and start and avail < start, `{p}: setAvailable before Start`)
		end
		-- the bridges are Studio / DebugGate only
		expect.truthy(
			string.find(
				strip(fs.readFile("src/client/Controllers/PerfProbeController.luau")),
				"RunService:IsStudio()",
				1,
				true
			)
		)
		expect.truthy(
			string.find(
				strip(fs.readFile("src/server/Services/PerfProbeService.luau")),
				"DebugGate.on()",
				1,
				true
			)
		)
	end)

	test("wiring mutation: an unwrapped Heartbeat / BindToRenderStep is caught (red)", function()
		local bad = unwrapped([[
	RunService.Heartbeat:Connect(step)
	RunService:BindToRenderStep("X", 1, render)
	RunService.Heartbeat:Connect(PerfProbe.wrap("ok", step))
	RunService.Heartbeat:Connect(require(ReplicatedStorage.Shared.PerfProbe).wrap("ok", function()
	RunService.Heartbeat:Once(function() end)
	-- RunService.Heartbeat:Connect(commented)
]])
		expect.equal(#bad, 2)
	end)
end

--!strict
-- T-271 item 2 (A-283, Coder C): the game's Looks/Spike is docs/art/vfx/fxkit/looks/Spike.luau byte for byte, its
-- numbers are Config.Anim.Fx.Looks.Spike (the Look's N block verbatim), and SpikeFx plays it once per spike touch on
-- the game's kit (README §5). These rows run the real Look on the real kit under Lune (tests/FxKitLune).
--  0. 1:1 code: sha256(src/client/Fx/Looks/Spike.luau) = README's looks/Spike.luau sha256 = the reference, byte for byte
--  1. 1:1 numbers: sha256(FxKitOpts.canonical(Config.Anim.Fx.Looks.Spike)) = README's N sha256, and Config's N is the
--     Look file's own N (same canonical text)
--  2. textures: every `Tex` key of N is in Config.Anim.Fx.Kit.Textures; star / ink are the uploaded SpikeStar13 /
--     InkFlecks ids, beamstrip2 / stroke the T-270 / T-267 uploads; the 6 library-derived keys "" until lane A uploads
--  3. the Look on the kit at 30 / 60 / 144 fps with Config's N and the game's textures: prewarm(Config Kit.Prewarm)
--     then that many overlapping plays create nothing; the snapshot names "Spike", lists exactly the 6 missing keys,
--     has instances; the play ends on the first frame past N.Done, nothing is made while it runs and after stop()
--     every record is back in the pool (the latest play's are kept for snapshot() until then); Reduce
--     Motion / low quality hand the play to the "SpikeRows" fallback and build nothing
--  4. FxKitOpts.route: non-spike kinds and culled tiers -> rows; predict / remote / an echo with nothing pending ->
--     play; the echo of a Look-drawn predict -> skip, of a fallen-back predict -> rows; the pending entry honoured
--     for exactly PredictionTimeout (-3 .. +3 frames around it at 30 / 60 / 144 fps)
--  5. FxKitOpts.pathAt: Trajectory.positionAt(traj, traj.t0 + t) (curves, drag), pathAt(0) = the contact; nil -> nil
--  6. pins: SpikeFx (Spike.N = Config at Init, the SpikeRows fallback, prewarm, kit.play with the drawn path, the
--     plain trail off while the Look draws, ClearAll stops the kit); ContactFeedback.Impact carries `path`;
--     BallRenderer's Predict / PracticeTouch / StageRemoteTouch pass their traj
--
-- Mutants (run by hand, STATUS-C T-271 item 2, .cache/t271i2-mut.py): (m1) route without the timeout -> row 4;
-- (m2) route's fallen-back echo -> skip -> row 4; (m3) one N value in Config changed -> row 1; (m4) Kit.Textures.star
-- "" -> row 2; (m5) BallFrame without `not lookTrail` -> row 6; (m6) pathAt from 0 instead of t0 -> row 5.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local Config = require("../src/shared/Config")
local FxKitOpts = require("../src/shared/FxKitOpts")
local Trajectory = require("../src/shared/Trajectory")
local FxKitLune = require("./FxKitLune")
local expect = require("./expect")

local FX = (Config.Anim :: any).Fx
local LOOK = "src/client/Fx/Looks/Spike.luau"
local REFERENCE = "docs/art/vfx/fxkit/looks/Spike.luau"
local LIBRARY = { "backstar", "dots", "floor", "rings", "sparks", "streaks" } -- sorted, as missingTextures is

local function text(path: string): string
	return (fs.readFile(path):gsub("\r", ""))
end

-- The Look file as a module, on the kit's Lune environment (no require in it; Roblox datatypes from @lune/roblox).
local function loadLook(L: any): any
	local env: { [string]: any } = { game = L.game, workspace = L.workspace }
	for k, v in L.roblox do
		env[k] = v
	end
	return luau.load(fs.readFile(LOOK), { debugName = LOOK, environment = env })()
end

local function texKeys(v: any, out: { [string]: boolean })
	if type(v) == "table" then
		for k, x in v do
			if k == "Tex" and type(x) == "string" then
				out[x] = true
			else
				texKeys(x, out)
			end
		end
	end
	return out
end

-- A spike path like the game's: p0 at the contact, a hard v0 down across the net, the spike's gravity and drag.
local function spikePath(): any
	return Trajectory.new(Vector3.new(-4, 11, 2), Vector3.new(70, -30, 8), 500, nil, Config.Ball.Gravity, 0.1)
end

return function(test: any)
	test("0. 1:1 code: Looks/Spike.luau is the reference byte for byte (README sha256)", function()
		local readme = text("docs/art/vfx/fxkit/README.md")
		local want = string.match(readme, "`looks/Spike%.luau` sha256 `(%x+)`")
		expect.truthy(want ~= nil and #want == 64, "README names the Look's sha256")
		expect.equal(serde.hash("sha256", fs.readFile(LOOK)), want, "src/client/Fx/Looks/Spike.luau sha256")
		expect.equal(fs.readFile(LOOK), fs.readFile(REFERENCE), "byte for byte")
	end)

	test("1. 1:1 numbers: Config.Anim.Fx.Looks.Spike = the Look's N (README canonical sha256)", function()
		local readme = text("docs/art/vfx/fxkit/README.md")
		local want = string.match(readme, "N canonical\n?%s*sha256 `(%x+)`")
		expect.truthy(want ~= nil and #want == 64, "README names the N sha256")
		local canon = FxKitOpts.canonical(FX.Looks.Spike)
		expect.equal(serde.hash("sha256", canon), want, "sha256(canonical(Config.Anim.Fx.Looks.Spike))")
		local L = FxKitLune.load()
		local Look = loadLook(L)
		expect.equal(canon, FxKitOpts.canonical(Look.N), "Config's N = the Look file's own N")
		expect.equal(Look.name, "Spike")
		expect.equal(Look.fallback.name, "SpikeRows")
	end)

	test("2. textures: every Tex key mapped; the 4 uploads set, the 6 library sheets owed", function()
		local T = FX.Kit.Textures
		for key in texKeys(FX.Looks.Spike, {}) do
			expect.truthy(type(T[key]) == "string", `Kit.Textures.{key} present`)
		end
		expect.equal(T.star, FX.Textures.SpikeStar13, "star = the aimed star 13")
		expect.equal(T.ink, FX.Textures.InkFlecks, "ink = the ink sheet")
		expect.equal(T.beamstrip2, "rbxassetid://83157539761817", "the Ribbon v2 body (A's T-270 upload)")
		expect.equal(T.stroke, "rbxassetid://81568498982668", "the sweep stroke (A's T-267 upload)")
		for _, key in LIBRARY do
			expect.equal(T[key], "", `{key}: library sheet, upload owed (lane A)`)
		end
		local n = 0
		for _ in T do
			n += 1
		end
		expect.equal(n, 10, "exactly the Look's keys")
	end)

	test(
		"3. the Look on the kit at 30 / 60 / 144 fps: prewarmed, missing keys, ends past Done; fallback",
		function()
			local N = FX.Looks.Spike
			local path = spikePath()
			for _, fps in { 30, 60, 144 } do
				local L = FxKitLune.load()
				local Look = loadLook(L)
				Look.N = N
				local t = { now = 100 }
				local kit = L.FxKit.new({
					textures = FxKitOpts.textures(FX.Kit.Textures),
					now = function(): number
						return t.now
					end,
					camera = function(): CFrame
						return CFrame.new(-20, 8, 2) * CFrame.Angles(0, -math.pi / 2, 0)
					end,
					emit = function(_em: any, _n: number) end,
				})
				kit.prewarm(Look, FX.Kit.Prewarm)
				local warm = kit.stats().created
				local warmPooled = kit.stats().pooled
				expect.truthy(warm > 0 and warmPooled > 0, "prewarm built the Look")
				local args = {
					contact = path.p0,
					velocity = path.v0,
					pathAt = FxKitOpts.pathAt(path),
					own = true,
					kind = "Spike",
					grade = "perfect",
				}
				for _ = 1, FX.Kit.Prewarm do
					local id, why = kit.play(Look, args)
					expect.truthy(id ~= nil and why == "played", `{fps} fps: played ({why})`)
				end
				expect.equal(kit.stats().created, warm, `{fps} fps: prewarmed plays create nothing`)
				local snap = serde.decode("json", kit.snapshot())
				expect.equal(snap.look, "Spike")
				expect.equal(serde.encode("json", snap.missingTextures), serde.encode("json", LIBRARY))
				expect.truthy(#snap.instances > 0, "the snapshot records the Look's instances")
				local dt = 1 / fps
				local frames = 0
				while kit.stats().live > 0 do
					frames += 1
					t.now += dt
					kit.step()
					expect.truthy(frames <= math.ceil(N.Done * fps) + 2, `{fps} fps: ended by Done`)
				end
				expect.truthy(frames * dt > N.Done - 1e-9, `{fps} fps: not before Done ({frames} frames)`)
				expect.truthy((frames - 1) * dt <= N.Done + 1e-9, `{fps} fps: on the first frame past Done`)
				kit.stop() -- the latest play's records stay readable for snapshot() until the next play / stop
				expect.equal(kit.stats().pooled, warmPooled, `{fps} fps: every record back in the pool`)
				expect.equal(kit.stats().created, warm, `{fps} fps: nothing made while it ran`)
			end

			for _, v in { { reduceMotion = true }, { lowQuality = true } } do
				local L = FxKitLune.load()
				local Look = loadLook(L)
				Look.N = N
				local got: any = nil
				local kit = L.FxKit.new({
					viewer = function(_own: boolean): any
						return {
							impact = true,
							flash = true,
							reduceFlashing = false,
							reduceMotion = v.reduceMotion == true,
							lowQuality = v.lowQuality == true,
						}
					end,
					onFallback = function(look: any, _args: any, reason: string)
						got = { look.fallback.name, reason }
					end,
					camera = function(): CFrame
						return CFrame.new(0, 5, 20)
					end,
				})
				local id, why = kit.play(Look, { contact = path.p0, velocity = path.v0, own = false })
				expect.truthy(id == nil and why == "fallback", why)
				expect.truthy(got ~= nil and got[1] == "SpikeRows", "the SpikeRows fallback")
				expect.equal(kit.stats().created, 0, "nothing of the Look built")
			end
		end
	)

	test(
		"4. FxKitOpts.route: one play per spike touch; the echo's pending entry for PredictionTimeout",
		function()
			local TO = Config.Ball.PredictionTimeout
			local R = FxKitOpts.route
			expect.equal(R("Set", true, "predict", nil, 0, TO), "rows")
			expect.equal(R("JumpServe", true, "remote", nil, 0, TO), "rows")
			expect.equal(
				R("Spike", false, "remote", nil, 0, TO),
				"rows",
				"a culled tier keeps the rows' cull"
			)
			expect.equal(R("Spike", true, "predict", nil, 0, TO), "play")
			expect.equal(R("Spike", true, "remote", nil, 0, TO), "play")
			expect.equal(
				R("Spike", true, "echo", nil, 0, TO),
				"play",
				"an own touch with no prediction plays whole"
			)
			expect.equal(
				R("Spike", true, "remote", { at = 0, look = true }, 0, TO),
				"play",
				"remote ignores pending"
			)
			expect.equal(R("Spike", true, "echo", { at = 0, look = true }, 0, TO), "skip")
			expect.equal(
				R("Spike", true, "echo", { at = 0, look = false }, 0, TO),
				"rows",
				"fallen back: graded rows"
			)
			expect.equal(R("Set", true, "echo", { at = 0, look = true }, 0, TO), "rows")
			for _, fps in { 30, 60, 144 } do
				for k = -3, 3 do
					local now = 10 + TO + k / fps
					local want = if k <= 0 then "skip" else "play"
					expect.equal(
						R("Spike", true, "echo", { at = 10, look = true }, now, TO),
						want,
						`{fps} fps, {k} frames`
					)
					local wantRows = if k <= 0 then "rows" else "play"
					expect.equal(
						R("Spike", true, "echo", { at = 10, look = false }, now, TO),
						wantRows,
						`{fps} fps, {k} frames (fallen back)`
					)
				end
			end
		end
	)

	test("5. FxKitOpts.pathAt: the launched path t seconds after the contact", function()
		expect.equal(FxKitOpts.pathAt(nil), nil)
		local curved = Trajectory.new(
			Vector3.new(1, 12, -3),
			Vector3.new(-50, -20, 10),
			1234.5,
			{ { amplitude = Vector3.new(0, 0, 2), frequency = 3, phase = 0 } } :: any,
			Config.Ball.Gravity * 1.2,
			0.2
		)
		for _, traj in { spikePath(), curved } do
			local at = FxKitOpts.pathAt(traj) :: (number) -> Vector3
			expect.truthy((at(0) - traj.p0).Magnitude < 1e-4, "pathAt(0) = the contact")
			for _, s in { 0.05, 0.2, 0.45, 0.95 } do
				local want = Trajectory.positionAt(traj, traj.t0 + s)
				expect.truthy((at(s) - want).Magnitude < 1e-6, `pathAt({s})`)
			end
		end
	end)

	test("6. pins: SpikeFx registers and plays the Look; the Impact carries the drawn path", function()
		local fx = text("src/client/Controllers/SpikeFx.luau")
		for _, pin in
			{
				"local SpikeLook = require(script.Parent.Parent.Fx.Looks.Spike)",
				"SpikeLook.N = FX.Looks.Spike",
				'FxKitHost.setFallback("SpikeRows", function()',
				"FxKitHost.get().prewarm(SpikeLook :: any, FX.Kit.Prewarm)",
				"FxKitHost.get().play(SpikeLook :: any, {",
				"pathAt = FxKitOpts.pathAt(imp.path),",
				"local rows = spikeLook(imp, own)",
				"local view = if rows",
				"and not lookTrail",
				"FxKitHost.get().stop()",
			}
		do
			expect.truthy(string.find(fx, pin, 1, true) ~= nil, `SpikeFx: {pin}`)
		end
		local cf = text("src/client/Controllers/ContactFeedback.luau")
		expect.truthy(string.find(cf, "\tpath: Trajectory.Trajectory?,\n}", 1, true) ~= nil, "Impact.path")
		expect.truthy(string.find(cf, "\t\tpath = path,\n\t})", 1, true) ~= nil, "publish fills path")
		local _, payloads = string.gsub(cf, "\t+payload %-%- T%-271 item 2", "")
		expect.equal(payloads, 2, "both onTrajectory publishes pass the payload path")
		local br = text("src/client/Controllers/BallRenderer.luau")
		for _, pin in
			{
				"ContactFeedback:Predicted(kind, traj.p0, clientTime, traj.v0, incoming, traj)",
				"ContactFeedback:StageRemote(kind, traj.p0, traj.v0, s, viewer, incoming, traj)",
				"\t\timpact,\n\t\ttraj -- T-271 item 2",
			}
		do
			expect.truthy(string.find(br, pin, 1, true) ~= nil, `BallRenderer: {pin}`)
		end
	end)
end

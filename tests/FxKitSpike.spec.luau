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
--     BallRenderer's Predict / PracticeTouch / StageRemoteTouch pass their traj; R-254 / R-255: SpikeFx routes through
--     SpikeFxModel.lookTouch, returns before the rows' ask when the Look drew it; FxKitHost wraps the gate
--  7. R-255: only a Spike echo clears the pending entry (an own Block echo 1-3 frames before the Spike echo at 30 / 60
--     / 144 fps: the Spike echo still skips); the trail flag follows the latest new path (Spike -> JumpServe: the
--     JumpServe's trail is on; a fallen-back spike's echo -> rows, trail off); FxKitOpts.answerGate records / clears
--  8. R-254 on the real kit + Look (FxKitLune) with a counting gate over FlashLimit: (a) practice own perfect spike
--     (predict + echo in one call): exactly one ask, body flash requested, the last request has rimFrames 1;
--     (b) match own spike, echo 0.1 / 0.2 / 0.5 s later: one ask (the kit's), body flash at the play with no rim,
--     zero asks and no body flash at the echo; (c) Reduce flashing: the kit does not ask, lookFlash asks once, the
--     reduced body flash; (d) FlashEffects off: zero asks, no body flash; (e) the gate refuses the kit: no body
--     flash, no second ask; (f) the fallback (Reduce Motion / low quality): the rows draw it, lookTouch asks nothing
--     and the rows' R-224 single ask (core + body together) is unchanged; (g) 30 / 60 / 144 fps: (a)'s rim upgrade
--     only in the predict's frame while the flash is still pending
--
-- Mutants (run by hand, STATUS-C T-271 item 2, .cache/t271i2-mut.py): (m1) route without the timeout -> row 4;
-- (m2) route's fallen-back echo -> skip -> row 4; (m3) one N value in Config changed -> row 1; (m4) Kit.Textures.star
-- "" -> row 2; (m5) BallFrame without `not lookTrail` -> row 6; (m6) pathAt from 0 instead of t0 -> row 5.
-- R-254 / R-255 mutants (STATUS-C, .cache/r254-mut.py): (m7) lookFlash asks the gate itself after the kit -> row 8
-- (a) reads 2 asks; (m8) the skipped echo draws the body flash whenever it has one -> row 8 (b); (m9) no take() before
-- play (a stale true) -> row 8 (e); (m10) every echo clears pending -> row 7; (m11) a rows predict of another kind
-- leaves the trail flag -> row 7.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local Config = require("../src/shared/Config")
local FxKitOpts = require("../src/shared/FxKitOpts")
local Trajectory = require("../src/shared/Trajectory")
local FeedbackMath = require("../src/shared/FeedbackMath")
local FlashLimit = require("../src/shared/FlashLimit")
local SpikeFxModel = require("../src/shared/SpikeFxModel")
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
				"\tif not rows then\n\t\treturn -- the Look drew it",
				"local out = SpikeFxModel.lookTouch(lookState, {",
				"take = FxKitHost.takeFlashAnswer,",
				"flashPending = flashPending,",
				"and not lookState.trail",
				"lookState.pending, lookState.trail = nil, false",
				"FxKitHost.get().stop()",
			}
		do
			expect.truthy(string.find(fx, pin, 1, true) ~= nil, `SpikeFx: {pin}`)
		end
		local host = text("src/client/Fx/FxKitHost.luau")
		for _, pin in
			{
				"local flashGate, takeFlashAnswer = FxKitOpts.answerGate(function(): boolean",
				"\t\tflashGate = flashGate,\n",
				"function FxKitHost.takeFlashAnswer(): boolean?\n\treturn takeFlashAnswer()",
			}
		do
			expect.truthy(string.find(host, pin, 1, true) ~= nil, `FxKitHost: {pin}`)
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
	test(
		"7. R-255: only a Spike echo answers the spike predict; the trail flag follows the latest new path",
		function()
			local TO = Config.Ball.PredictionTimeout
			local R = FxKitOpts.route
			local function trio(...): { any }
				return table.pack(...)
			end
			local p = { at = 0, look = true }
			local r = trio(R("Block", true, "echo", p, 0, TO))
			expect.truthy(
				r[1] == "rows" and r[2] == false and r[3] == nil,
				"a Block echo leaves pending and the trail"
			)
			r = trio(R("Spike", true, "echo", p, 0, TO))
			expect.truthy(r[1] == "skip" and r[2] == true and r[3] == nil, "the Spike echo clears, skips")
			r = trio(R("Spike", true, "echo", { at = 0, look = false }, 0, TO))
			expect.truthy(
				r[1] == "rows" and r[2] == true and r[3] == false,
				"a fallen-back spike's echo: rows, trail off"
			)
			for _, stage in { "predict", "remote" } do
				for _, kind in { "JumpServe", "Block", "Set", "Receive" } do
					r = trio(R(kind, true, stage, nil, 0, TO))
					expect.truthy(
						r[1] == "rows" and r[2] == false and r[3] == false,
						`{kind} {stage}: rows, trail off`
					)
				end
				r = trio(R("Spike", true, stage, nil, 0, TO))
				expect.truthy(r[1] == "play" and r[2] == false and r[3] == nil, `Spike {stage}: play`)
			end

			-- the sequence on lookTouch: own Block predict -> own Spike predict (Look) -> Block echo k frames before the
			-- Spike echo -> Spike echo: skip (one Look burst for one touch)
			local spikeTier = FeedbackMath.impactTier("Spike", 150, nil, true, 0) :: any
			local blockTier = FeedbackMath.impactTier("Block", 40, "soft", true, 0) :: any
			for _, fps in { 30, 60, 144 } do
				for k = 1, 3 do
					local st: any = { pending = nil, trail = false }
					local plays = 0
					local function io(now: number): any
						return {
							now = now,
							timeout = TO,
							play = function(): boolean
								plays += 1
								return true
							end,
							take = function(): boolean?
								return nil
							end,
							ask = function(): boolean
								return false
							end,
						}
					end
					local function imp(kind: string, stage: string, tier: any): any
						return {
							kind = kind,
							stage = stage,
							tier = tier,
							layers = FeedbackMath.confirmLayers(stage :: any, 0),
							aimed = true,
							body = false,
							flashOn = true,
							reduced = false,
							flashPending = false,
						}
					end
					local dt = 1 / fps
					SpikeFxModel.lookTouch(st, imp("Block", "predict", blockTier), io(0))
					local o = SpikeFxModel.lookTouch(st, imp("Spike", "predict", spikeTier), io(2 * dt))
					expect.truthy(
						not o.rows and plays == 1 and st.trail,
						`{fps}/{k}: the spike predict plays the Look`
					)
					local echoAt = 2 * dt + 0.15
					o = SpikeFxModel.lookTouch(st, imp("Block", "echo", blockTier), io(echoAt - k * dt))
					expect.truthy(
						o.rows and st.pending ~= nil,
						`{fps}/{k}: the Block echo keeps the spike's entry`
					)
					o = SpikeFxModel.lookTouch(st, imp("Spike", "echo", spikeTier), io(echoAt))
					expect.truthy(
						not o.rows and plays == 1,
						`{fps}/{k}: the Spike echo skips (plays {plays})`
					)
					expect.equal(st.pending, nil, `{fps}/{k}: answered`)
					expect.truthy(st.trail, `{fps}/{k}: the Look still draws the spike's path`)
				end
			end

			-- Spike (Look) -> JumpServe practice pair: the JumpServe's plain trail is on again
			local st: any = { pending = nil, trail = false }
			local function stage(kind: string, stg: string, now: number, looked: boolean)
				return SpikeFxModel.lookTouch(st, {
					kind = kind,
					stage = stg,
					tier = (if kind == "Spike"
						then spikeTier
						else FeedbackMath.impactTier(kind, 150, nil, true, 0)) :: any,
					layers = FeedbackMath.confirmLayers(stg :: any, 0),
					aimed = true,
					body = false,
					flashOn = true,
					reduced = false,
					flashPending = false,
				}, {
					now = now,
					timeout = TO,
					play = function(): boolean
						return looked
					end,
					take = function(): boolean?
						return nil
					end,
					ask = function(): boolean
						return false
					end,
				})
			end
			stage("Spike", "predict", 1, true)
			stage("Spike", "echo", 1, true)
			expect.truthy(st.trail, "the Look draws the spike")
			stage("JumpServe", "predict", 3, true)
			expect.truthy(not st.trail, "the JumpServe's plain trail is on")
			-- a fallen-back spike: its predict and echo are rows, trail off
			stage("Spike", "predict", 5, false)
			expect.truthy(not st.trail and st.pending ~= nil and st.pending.look == false, "fell back")
			local o = stage("Spike", "echo", 5.1, true)
			expect.truthy(
				o.rows and not st.trail and st.pending == nil,
				"the fallen-back echo: rows, trail off"
			)

			-- answerGate: records the gate's answer, take() returns it once
			local answer = true
			local gate, take = FxKitOpts.answerGate(function(): boolean
				return answer
			end)
			expect.equal(take(), nil, "nothing asked yet")
			expect.equal(gate(), true)
			expect.equal(take(), true)
			expect.equal(take(), nil, "cleared")
			answer = false
			gate()
			expect.equal(take(), false)
		end
	)

	test(
		"8. R-254: one FlashGate answer per Look-drawn own spike; the body flash in the play frame",
		function()
			local TO = Config.Ball.PredictionTimeout
			local N = FX.Looks.Spike
			local path = spikePath()
			local predictTier = FeedbackMath.impactTier("Spike", 150, nil, true, 0) :: any
			local perfectTier = FeedbackMath.impactTier("Spike", 150, "perfect", true, 0) :: any
			expect.truthy(
				predictTier.flashFrames > 0 and perfectTier.flashFrames > 0,
				"both spike rows flash"
			)

			-- one sim: the real kit + Look, settings, a counting gate over a FlashLimit state on the sim clock
			local function sim(set: { [string]: any }): any
				local L = FxKitLune.load()
				local Look = loadLook(L)
				Look.N = N
				local S = {
					now = 100,
					asks = 0,
					bodies = {} :: { any },
					flashPending = false,
					st = { pending = nil, trail = false } :: any,
					limit = FlashLimit.new(),
				}
				local reduced = set.reduceFlashing == true
				local fellBack = false
				local gate, take = FxKitOpts.answerGate(function(): boolean
					S.asks += 1
					if set.flash == false then
						return false
					end
					return FlashLimit.allow(S.limit, S.now, reduced)
				end)
				local kit = L.FxKit.new({
					textures = FxKitOpts.textures(FX.Kit.Textures),
					viewer = function(_own: boolean): any
						return FxKitOpts.viewer({
							impact = true,
							flash = set.flash ~= false,
							reduceFlashing = reduced,
							reduceMotion = set.reduceMotion == true,
						}, if set.lowQuality then 1 else 10, FX.LowQuality)
					end,
					flashGate = gate,
					onFallback = function()
						fellBack = true
					end,
					now = function(): number
						return S.now
					end,
					camera = function(): CFrame
						return CFrame.new(-20, 8, 2) * CFrame.Angles(0, -math.pi / 2, 0)
					end,
					emit = function(_em: any, _n: number) end,
				})
				S.gate = gate
				function S.touch(stage: string, tier: any, layers: any): any
					local out = SpikeFxModel.lookTouch(S.st, {
						kind = "Spike",
						stage = stage,
						tier = tier,
						layers = layers,
						aimed = true,
						body = true,
						flashOn = set.flash ~= false,
						reduced = reduced,
						flashPending = S.flashPending,
					}, {
						now = S.now,
						timeout = TO,
						play = function(): boolean
							fellBack = false
							kit.play(Look, {
								contact = path.p0,
								velocity = path.v0,
								own = true,
								kind = "Spike",
								grade = tier.tier,
							})
							return not fellBack
						end,
						take = take,
						ask = function(): boolean
							return gate()
						end,
					})
					if out.body then
						S.flashPending = true -- SpikeFx's ownFlash
						table.insert(S.bodies, { at = S.now, f = out.body })
					end
					if out.rows then -- SpikeFx:Touch's rows path, unchanged (R-224: one ask for core + body together)
						local f = SpikeFxModel.ownFlash(stage, tier, layers, reduced)
						local lit = SpikeFxModel.wantsFlash(nil, f) and gate()
						if f and lit then
							S.flashPending = true
							table.insert(S.bodies, { at = S.now, f = f, rows = true })
						end
					end
					return out
				end
				function S.frame(dt: number)
					S.now += dt
					S.flashPending = false -- the next RenderStepped stamps it (SpikeFxModel.flashStart)
					kit.step()
				end
				function S.practice()
					local stages = FeedbackMath.practiceStages("Spike", "perfect")
					S.touch("predict", predictTier, stages[1].layers)
					S.touch("echo", perfectTier, stages[2].layers)
				end
				return S
			end

			-- (a) practice own perfect spike: one ask, the body flash with its rim
			local a = sim({})
			a.practice()
			expect.equal(a.asks, 1, "(a) exactly one ask")
			expect.truthy(#a.bodies >= 1, "(a) the body flash is requested")
			expect.equal(a.bodies[#a.bodies].f.rimFrames, 1, "(a) the perfect rim (the echo's upgrade)")
			expect.equal(a.bodies[#a.bodies].at, a.bodies[1].at, "(a) all in the contact frame")

			-- (b) match own spike: the kit's one ask; body flash at the play, no rim; nothing at the echo
			for _, d in { 0.1, 0.2, 0.5 } do
				local b = sim({})
				b.touch("predict", predictTier, FeedbackMath.confirmLayers("predict"))
				expect.equal(b.asks, 1, `(b {d}) one ask at the play`)
				expect.truthy(
					#b.bodies == 1 and b.bodies[1].f.rimFrames == 0,
					`(b {d}) body flash at the play, no rim`
				)
				local frames = math.floor(d * 60 + 0.5)
				for _ = 1, frames do
					b.frame(1 / 60)
				end
				local o = b.touch("echo", perfectTier, FeedbackMath.confirmLayers("echo", d))
				expect.truthy(not o.rows, `(b {d}) the echo is skipped`)
				expect.equal(b.asks, 1, `(b {d}) zero asks at the echo`)
				expect.equal(#b.bodies, 1, `(b {d}) no body flash at the echo`)
			end

			-- (c) Reduce flashing: the kit does not ask; lookFlash asks once; the reduced body flash
			local c = sim({ reduceFlashing = true })
			c.practice()
			expect.equal(c.asks, 1, "(c) one ask (ours)")
			local want = SpikeFxModel.ownFlash("echo", perfectTier, FeedbackMath.wholeLayers(), true) :: any
			expect.truthy(#c.bodies >= 1, "(c) the reduced body flash")
			local got = c.bodies[#c.bodies].f
			expect.truthy(got.fill == want.fill and got.rimFrames == 0, "(c) reduced: no rim, reduced fill")

			-- (d) FlashEffects off: zero asks, no body flash
			local dd = sim({ flash = false })
			dd.practice()
			expect.equal(dd.asks, 0, "(d) zero asks")
			expect.equal(#dd.bodies, 0, "(d) no body flash")

			-- (e) the gate refuses the kit: no body flash, no second ask
			local e = sim({})
			FlashLimit.allow(e.limit, e.now, false) -- a flash just started elsewhere
			e.practice()
			expect.equal(e.asks, 1, "(e) one ask (the kit's, refused)")
			expect.equal(#e.bodies, 0, "(e) no body flash")
			-- a stale granted answer nobody took must not light a play the kit didn't ask for (Reduce flashing), when our
			-- own one ask is refused
			local e2 = sim({ reduceFlashing = true })
			expect.equal(e2.gate(), true, "(e) an unrelated granted ask, answer left unread")
			e2.practice()
			expect.equal(e2.asks, 2, "(e) the stale ask + our one refused ask")
			expect.equal(#e2.bodies, 0, "(e) a stale true never lights the body flash")

			-- (f) the fallback (Reduce Motion / low quality): rows draw it; lookTouch asks nothing; R-224's one ask unchanged
			for _, set in { { reduceMotion = true }, { lowQuality = true } } do
				local f = sim(set)
				local o1 = f.touch("predict", predictTier, FeedbackMath.confirmLayers("predict"))
				expect.truthy(o1.rows and o1.body == nil, "(f) predict: rows, no Look body flash")
				expect.equal(f.asks, 0, "(f) the predict asks nothing (no body flash on a predict)")
				local o2 = f.touch("echo", perfectTier, FeedbackMath.confirmLayers("echo", 0))
				expect.truthy(o2.rows and o2.body == nil, "(f) echo: rows")
				expect.equal(f.asks, 1, "(f) the rows' one ask (core + body together)")
				expect.truthy(
					#f.bodies == 1 and f.bodies[1].rows and f.bodies[1].f.rimFrames == 1,
					"(f) R-224 body flash"
				)
			end

			-- (g) 30 / 60 / 144 fps: the rim upgrade only in the predict's frame while still pending
			for _, fps in { 30, 60, 144 } do
				local g = sim({})
				g.touch("predict", predictTier, FeedbackMath.confirmLayers("predict"))
				g.frame(1 / fps) -- a frame in between: stamped, later
				g.touch("echo", perfectTier, FeedbackMath.confirmLayers("echo", 1 / fps))
				expect.equal(#g.bodies, 1, `{fps} fps: an echo one frame later never upgrades`)
				expect.equal(g.asks, 1, `{fps} fps: one ask`)
				local h = sim({})
				h.touch("predict", predictTier, FeedbackMath.confirmLayers("predict"))
				h.flashPending = false -- this frame's RenderStepped stamped it before the echo's handler ran
				h.touch("echo", perfectTier, FeedbackMath.confirmLayers("echo", 0))
				expect.equal(#h.bodies, 1, `{fps} fps: stamped already: no upgrade`)
				local k = sim({})
				k.practice()
				expect.truthy(
					#k.bodies == 2 and k.bodies[2].f.rimFrames == 1,
					`{fps} fps: same frame, pending: upgrade`
				)
			end
		end
	)
end

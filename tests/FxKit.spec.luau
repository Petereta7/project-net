--!strict
-- T-271 item 1 (A-283, Coder C): the game's FxKit is docs/art/vfx/fxkit/FxKit.luau byte for byte; these rows run the
-- real file under Lune's roblox library (tests/FxKitLune: real Instances, a fresh DataModel per kit, a seeded Random
-- stand-in, `now` / `camera` / `emit` injected as README §2 allows) against README §2's guarantees, and pin the game's
-- opts (src/client/Fx/FxKitHost + shared/FxKitOpts).
--  0. 1:1: sha256(src/client/Fx/FxKit.luau) = README's FxKit sha256 = sha256 of the reference copy (byte for byte)
--  1. property bag: a pooled emitter that drew Rate 0 / LightInfluence 0 / Enabled false / a Texture, re-acquired with
--     only { Rate = 5 }, reads every other listed property at the engine default (a fresh instance's) and Rate 5,
--     and no instance is made for it; a property name outside FxKit.CLASSES is an error naming it
--  2. one clock at 30 / 60 / 144 fps: the contact frame runs at exactly e = 0, update(e) = seconds since the play, each
--     beat fires once on the first frame with e >= t (never early, < 1 frame late), same-frame beats in declared order;
--     the play ends past N.Done and its instances go back to the pool
--  3. setClock: setClock(e) pins every play at e (a play started while pinned starts at e, a pinned play never ends,
--     beats <= e fire once); setClock(nil) runs on from e with no jump
--  4. deterministic switch: opts.deterministic -> rand / randInt / range / spread midpoints, emitter Lifetime / Speed
--     collapsed, SpreadAngle zero, FlipbookStartRandom false, Size envelopes 0, Workspace NetFxDeterministicAck true;
--     Workspace NetFxDeterministic honoured only with watchWorkspace; off -> the seeded stream (same seed, same draws)
--  5. pooling: two overlapping plays make two emitters; a later play reuses them (created stays); prewarm(look, 2) then
--     two plays create nothing; two layers with one name in a Look is an error
--  6. opt-outs: impact false -> (nil, "impact-off"), build not run; reduce motion / low quality -> (nil, "fallback"),
--     onFallback(look, args, "reduce-motion" | "low-quality"); flash off / reduce flashing / a refused gate -> the
--     { flash = true } layer is muted (not under the holder, kit.emit emits nothing) and the gate is asked once per play
--  7. recorder: the snapshot's format / look / e / frame / props / texture KEY / missingTextures / emitted / emits;
--     two snapshots of the same state are the same text
--  8. FxKitOpts: viewer (only `== true` is on; lowQuality = quality <= LowQuality or NaN), textures (strings kept, ""
--     kept, others dropped), canonical (README §5's text: sorted keys, %.10g, arrays)
--  9. pins: FxKitHost passes textures / viewer / flashGate / onFallback / deterministic / watchWorkspace = record =
--     IsStudio and steps on a PerfProbe.wrap'd PreRender; Config.Anim.Fx.Deterministic false, Kit.Textures a table; FxKitCore retired
--
-- Mutants (run by hand, T-271 A-283 STATUS-C, .cache/t271a283-mut.py): (m1) FxKitOpts.viewer lowQuality without the
-- NaN test -> row 8; (m2) viewer impact `~= false` -> row 8; (m3) FxKitHost record = true -> row 9; (m4) one byte of
-- src FxKit.luau changed -> row 0; (m5) canonical with %.6g -> row 8.

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Config = require("../src/shared/Config")
local FxKitOpts = require("../src/shared/FxKitOpts")
local FxKitLune = require("./FxKitLune")
local expect = require("./expect")

local FX = (Config.Anim :: any).Fx

local function text(path: string): string
	return (fs.readFile(path):gsub("\r", ""))
end

-- A kit on a fresh DataModel with an injected clock: returns the kit, the loaded env and a clock setter.
local function newKit(opts: { [string]: any }?): (any, any, (number) -> (), { any })
	local L = FxKitLune.load()
	local t = { now = 100 }
	local emitted: { any } = {}
	local o: { [string]: any } = {
		now = function(): number
			return t.now
		end,
		camera = function(): CFrame
			return CFrame.new(0, 5, 20)
		end,
		emit = function(em: any, n: number)
			table.insert(emitted, { em.Name, n })
		end,
	}
	for k, v in opts or {} do
		o[k] = v
	end
	local kit = L.FxKit.new(o)
	return kit, L, function(v: number)
		t.now = v
	end, emitted
end

local function look(name: string, N: { [string]: any }, build: (ctx: any, kit: any) -> (number) -> ()): any
	return { name = name, N = N, build = build, fallback = { name = name .. "Rows" } }
end

local ARGS = { contact = Vector3.new(0, 10, 0), velocity = Vector3.new(0, -30, -60), own = true }

return function(test: any)
	test("0. 1:1: the game's FxKit.luau is the reference byte for byte (README sha256)", function()
		local readme = text("docs/art/vfx/fxkit/README.md")
		local want = string.match(readme, "`FxKit%.luau` sha256 `(%x+)`")
		expect.truthy(want ~= nil and #want == 64, "README names the FxKit sha256")
		local got = serde.hash("sha256", fs.readFile(FxKitLune.PATH))
		expect.equal(got, want, "src/client/Fx/FxKit.luau sha256")
		expect.equal(fs.readFile(FxKitLune.PATH), fs.readFile(FxKitLune.REFERENCE), "byte for byte")
	end)

	test("1. property bag: every listed property reset to the engine default on re-acquire", function()
		local kit, L, setNow = newKit({ textures = { dots = "rbxassetid://1" } })
		local fresh = L.roblox.Instance.new("ParticleEmitter")
		kit.play(
			look("A", { Done = 0.1 }, function(_ctx, k)
				k.emitter("E", { Rate = 0, LightInfluence = 0, Enabled = false, Texture = k.tex("dots") })
				return function(_e) end
			end),
			ARGS
		)
		setNow(101)
		kit.step() -- A ends (kept for snapshot until the next play)
		local made = kit.stats().created
		local em: any = nil
		kit.play(
			look("B", { Done = 0.1 }, function(_ctx, k)
				em = k.emitter("E", { Rate = 5 })
				return function(_e) end
			end),
			ARGS
		)
		expect.equal(kit.stats().created, made, "reused from the pool, nothing made")
		expect.equal(em.Rate, 5)
		for _, prop in L.FxKit.CLASSES.ParticleEmitter do
			if prop ~= "Rate" then
				local ok, def = pcall(function()
					return (fresh :: any)[prop]
				end)
				if ok then
					expect.truthy(em[prop] == def, `{prop} back at the engine default`)
				end
			end
		end
		local ok, err = pcall(function()
			kit.play(
				look("C", {}, function(_ctx, k)
					k.emitter("X", { Ratee = 1 })
					return function(_e) end
				end),
				ARGS
			)
		end)
		expect.truthy(
			not ok and string.find(tostring(err), "ParticleEmitter.Ratee", 1, true) ~= nil,
			tostring(err)
		)
	end)

	test("2. one clock at 30 / 60 / 144 fps: e = 0 at contact, beats once, ends past Done", function()
		for _, fps in { 30, 60, 144 } do
			local kit, _L, setNow = newKit()
			local fired: { { number } } = {}
			local seen: { number } = {}
			local BEATS = { 0, 0.05, 0.1, 0.1, 0.25 }
			local t0 = 100
			kit.play(
				look("Clock", { Done = 0.3 }, function(_ctx, k)
					k.emitter("E", { Rate = 0 })
					for i, b in BEATS do
						k.onBeat(b, function()
							table.insert(fired, { i, #seen })
						end)
					end
					return function(e)
						table.insert(seen, e)
					end
				end),
				ARGS
			)
			expect.equal(seen[1], 0, `{fps}: the contact frame at exactly e = 0`)
			expect.equal(#fired, 1, `{fps}: the beat at 0 fired on the contact frame`)
			local f = 0
			while kit.stats().live > 0 and f < 200 do
				f += 1
				setNow(t0 + f / fps)
				kit.step()
			end
			expect.truthy(f < 200, `{fps}: the play ended`)
			expect.truthy(
				(f - 1) / fps <= 0.3 + 1e-9 and f / fps > 0.3,
				`{fps}: ended on the first frame past Done`
			)
			expect.equal(#fired, #BEATS, `{fps}: every beat once`)
			for n, entry in fired do
				expect.equal(entry[1], n, `{fps}: declared order`)
				local b = BEATS[entry[1]]
				local e = seen[entry[2] + 1] -- the update that ran on the beat's frame
				expect.truthy(e >= b - 1e-6 and e < b + 1 / fps, `{fps}: beat {b} on frame e {e}`)
			end
			for i = 2, #seen do
				expect.near(seen[i], (i - 1) / fps, 1e-9, `{fps}: update e = seconds since the contact`)
			end
			expect.equal(kit.stats().pooled, 0, `{fps}: the latest play is kept for snapshot()`)
			kit.play(
				look("Next", {}, function(_ctx, _k)
					return function(_e) end
				end),
				ARGS
			)
			expect.equal(kit.stats().pooled, 1, `{fps}: the ended play's emitter record back in the pool`)
		end
	end)

	test("3. setClock pins every play at e; a play started pinned starts there; nil runs on", function()
		for _, fps in { 30, 60, 144 } do
			local kit, _L, setNow = newKit()
			local seen: { number } = {}
			local fired = 0
			kit.setClock(0.1)
			kit.play(
				look("Pin", { Done = 0.2 }, function(_ctx, k)
					k.onBeat(0.05, function()
						fired += 1
					end)
					k.onBeat(0.5, function()
						fired += 100
					end)
					return function(e)
						table.insert(seen, e)
					end
				end),
				ARGS
			)
			expect.equal(seen[1], 0.1, `{fps}: started pinned at e`)
			for f = 1, 60 do
				setNow(100 + f / fps)
				kit.step()
			end
			expect.equal(seen[#seen], 0.1, `{fps}: still pinned after a second of real time`)
			expect.equal(kit.stats().live, 1, `{fps}: a pinned play never ends`)
			expect.equal(fired, 1, `{fps}: the beat <= e once, none after`)
			kit.setClock(0.5) -- past Done, pinned: still alive, the 0.5 beat fires
			kit.step()
			expect.equal(fired, 101)
			expect.equal(kit.stats().live, 1)
			kit.setClock(0.15)
			kit.step()
			kit.setClock(nil)
			setNow(100 + 61 / fps)
			kit.step()
			expect.near(seen[#seen], 0.15 + 1 / fps, 1e-9, `{fps}: runs on from e, no jump`)
		end
	end)

	test("4. the deterministic switch (README §3) and the ack", function()
		local kit, L = newKit({ deterministic = true })
		local NumberSequence, NumberSequenceKeypoint =
			L.roblox.NumberSequence, L.roblox.NumberSequenceKeypoint
		expect.equal(kit.deterministic(), true)
		expect.equal(L.workspace:GetAttribute("NetFxDeterministicAck"), true, "ack set")
		local got: { [string]: any } = {}
		kit.play(
			look("Det", {}, function(_ctx, k)
				got.rand = k.rand(2, 4)
				got.randInt = k.randInt(1, 4)
				got.range = k.range(1, 3)
				got.spread = k.spread(30, 10)
				got.em = k.emitter("E", {
					Lifetime = NumberRange.new(0.2, 0.4),
					Speed = NumberRange.new(10, 30),
					SpreadAngle = Vector2.new(20, 20),
					FlipbookStartRandom = true,
					Size = NumberSequence.new({
						NumberSequenceKeypoint.new(0, 1, 0.5),
						NumberSequenceKeypoint.new(1, 2, 0.5),
					}),
				})
				return function(_e) end
			end),
			ARGS
		)
		expect.equal(got.rand, 3)
		expect.equal(got.randInt, 2)
		expect.equal(got.range, NumberRange.new(2))
		expect.equal(got.spread, Vector2.zero)
		expect.equal(got.em.Lifetime, NumberRange.new(0.3))
		expect.equal(got.em.Speed, NumberRange.new(20))
		expect.equal(got.em.SpreadAngle, Vector2.zero)
		expect.equal(got.em.FlipbookStartRandom, false)
		expect.equal(got.em.Size.Keypoints[1].Envelope, 0, "envelopes 0")
		expect.equal(got.em.Size.Keypoints[2].Value, 2, "values kept")

		-- the Workspace attribute: honoured with watchWorkspace, ignored without
		local k2, L2 = newKit({ watchWorkspace = true })
		expect.equal(k2.deterministic(), false)
		L2.workspace:SetAttribute("NetFxDeterministic", true)
		expect.equal(k2.deterministic(), true, "re-read at the call")
		expect.equal(L2.workspace:GetAttribute("NetFxDeterministicAck"), true)
		L2.workspace:SetAttribute("NetFxDeterministic", nil)
		expect.equal(k2.deterministic(), false)
		expect.equal(L2.workspace:GetAttribute("NetFxDeterministicAck"), nil, "ack cleared")
		local k3, L3 = newKit({ watchWorkspace = false })
		L3.workspace:SetAttribute("NetFxDeterministic", true)
		expect.equal(k3.deterministic(), false, "a live game ignores the attribute")

		-- off: the seeded stream (N.Seed), the same draws for the same seed
		local draws: { { number } } = {}
		for run = 1, 2 do
			local k4 = newKit()
			draws[run] = {}
			k4.play(
				look("Rand", { Seed = 11 }, function(_ctx, k)
					for i = 1, 4 do
						draws[run][i] = k.rand(0, 10)
					end
					return function(_e) end
				end),
				ARGS
			)
		end
		expect.equal(serde.encode("json", draws[1]), serde.encode("json", draws[2]), "same seed, same take")
		expect.truthy(draws[1][1] ~= draws[1][2], "draws move along the stream")
	end)

	test("5. pooling: overlap makes, later plays reuse, prewarm makes ahead, one name per layer", function()
		local kit, _L, setNow = newKit()
		local L1 = look("P", { Done = 0.2 }, function(_ctx, k)
			k.emitter("E", { Rate = 0 })
			return function(_e) end
		end)
		kit.play(L1, ARGS)
		setNow(100.1)
		kit.play(L1, ARGS)
		local made = kit.stats().created
		expect.equal(made, 4, "two emitters + their attachments")
		setNow(101)
		kit.step()
		kit.play(L1, ARGS)
		setNow(102)
		kit.step()
		kit.play(L1, ARGS)
		expect.equal(kit.stats().created, made, "reused")

		local k2 = newKit()
		k2.prewarm(L1, 2)
		local warm = k2.stats().created
		expect.equal(warm, 4)
		k2.play(L1, ARGS)
		k2.play(L1, ARGS)
		expect.equal(k2.stats().created, warm, "prewarmed: two plays create nothing")

		local ok, err = pcall(function()
			k2.play(
				look("Dup", {}, function(_ctx, k)
					k.emitter("E", {})
					k.emitter("E", {})
					return function(_e) end
				end),
				ARGS
			)
		end)
		expect.truthy(
			not ok and string.find(tostring(err), 'two ParticleEmitter named "E"', 1, true) ~= nil,
			tostring(err)
		)
	end)

	test("6. opt-outs: impact off, fallback reasons, muted flash layers, the gate once per play", function()
		local built = 0
		local L1 = look("O", {}, function(_ctx, k)
			built += 1
			local core = k.emitter("Core", { Rate = 0 }, nil, { flash = true })
			local body = k.emitter("Body", { Rate = 0 })
			k.emit(core, 3)
			k.emit(body, 2)
			return function(_e) end
		end)
		local vin: { [string]: any } = {}
		local fallbacks: { { any } } = {}
		local asked = 0
		local gate = true
		local kit, L, _setNow, emitted = newKit({
			viewer = function(_own)
				return vin
			end,
			onFallback = function(lk, args, reason)
				table.insert(fallbacks, { lk, args, reason })
			end,
			flashGate = function()
				asked += 1
				return gate
			end,
		})
		vin = { impact = false }
		local id, why = kit.play(L1, ARGS)
		expect.equal(id, nil)
		expect.equal(why, "impact-off")
		expect.equal(built, 0, "nothing built")
		for _, case in
			{ { { reduceMotion = true }, "reduce-motion" }, { { lowQuality = true }, "low-quality" } }
		do
			vin = case[1]
			local id2, why2 = kit.play(L1, ARGS)
			expect.equal(id2, nil)
			expect.equal(why2, "fallback")
			local last = fallbacks[#fallbacks]
			expect.equal(last[1], L1, "the Look handed over")
			expect.equal(last[2], ARGS)
			expect.equal(last[3], case[2])
		end
		expect.equal(built, 0)
		expect.equal(asked, 0, "the gate is not asked for a play that does not run")

		local holder = L.workspace:FindFirstChild("FxKit")
		for _, case in
			{
				{ vin = {}, gate = true, muted = false, asks = 1 },
				{ vin = { flash = false }, gate = true, muted = true, asks = 0 },
				{ vin = { reduceFlashing = true }, gate = true, muted = true, asks = 0 },
				{ vin = {}, gate = false, muted = true, asks = 1 },
			}
		do
			vin, gate = case.vin, case.gate
			table.clear(emitted)
			local before = asked
			local id3, why3 = kit.play(L1, ARGS)
			expect.truthy(id3 ~= nil and why3 == "played")
			expect.equal(asked - before, case.asks, "the gate asked once, only when flash is wanted")
			local snap = serde.decode("json", kit.snapshot())
			local core = snap.instances[1]
			expect.equal(core.name, "Core")
			expect.equal(core.muted, case.muted)
			expect.equal(core.emitted, if case.muted then 0 else 3)
			expect.equal(snap.instances[2].name, "Body")
			expect.equal(snap.instances[2].emitted, 2, "the body always emits")
			local coreAt = holder:FindFirstChild("CoreAt")
			expect.equal(coreAt ~= nil, not case.muted, "a muted layer is not under the holder")
			expect.equal(#emitted, if case.muted then 1 else 2)
			kit.stop()
		end
	end)

	test("7. recorder: the snapshot fields and the same text for the same state", function()
		local kit, _L, setNow =
			newKit({ textures = { dots = "rbxassetid://42", gone = "" }, deterministic = true })
		local L1 = look("Rec", { Done = 1, Seed = 3 }, function(_ctx, k)
			local em = k.emitter("Dots", { Rate = 0, Texture = k.tex("dots"), LightInfluence = 0 })
			k.tex("gone")
			k.onBeat(0.1, function()
				k.emit(em, 4)
			end)
			return function(_e) end
		end)
		kit.play(L1, {
			contact = ARGS.contact,
			velocity = ARGS.velocity,
			own = true,
			kind = "Spike",
			grade = "perfect",
		})
		setNow(100.1)
		kit.step()
		kit.setClock(0.1)
		local a = kit.snapshot()
		local b = kit.snapshot()
		expect.equal(a, b, "same state, same text")
		local s = serde.decode("json", a)
		expect.equal(s.format, "net-fxkit-props/1")
		expect.equal(s.look, "Rec")
		expect.equal(s.e, 0.1)
		expect.equal(s.frame, 6)
		expect.equal(s.seed, 3)
		expect.equal(s.deterministic, true)
		expect.equal(s.frozen, true)
		expect.equal(s.ctx.kind, "Spike")
		expect.equal(s.ctx.grade, "perfect")
		expect.equal(serde.encode("json", s.missingTextures), '["gone"]')
		local em = s.instances[1]
		expect.equal(em.kind, "emitter")
		expect.equal(em.class, "ParticleEmitter")
		expect.equal(em.texture, "dots", "the key, not the id")
		expect.equal(em.props.LightInfluence, 0)
		expect.equal(em.props.Rate, 0)
		expect.equal(em.emitted, 4)
		expect.equal(serde.encode("json", em.emits), "[[0.1,4]]")
		expect.equal(#s.instances, 1, "the emitter's attachment rides its record (world.at)")
		expect.equal(#em.world.at, 12)
	end)

	test("8. FxKitOpts: viewer, textures, canonical", function()
		local on = { impact = true, flash = true, reduceFlashing = true, reduceMotion = true }
		local v = FxKitOpts.viewer(on, 5, FX.LowQuality)
		expect.equal(v.impact and v.flash and v.reduceFlashing and v.reduceMotion, true)
		local off =
			FxKitOpts.viewer({ impact = "true", flash = 1, reduceFlashing = nil, reduceMotion = false }, 5, 2)
		expect.equal(
			off.impact or off.flash or off.reduceFlashing or off.reduceMotion,
			false,
			"only == true is on"
		)
		for _, case in
			{ { 1, 2, true }, { 2, 2, true }, { 3, 2, false }, { 10, 2, false }, { 0 / 0, 2, true } }
		do
			expect.equal(
				FxKitOpts.viewer({}, case[1], case[2]).lowQuality,
				case[3],
				`quality {case[1]} vs {case[2]}`
			)
		end
		local t = FxKitOpts.textures({ star = "rbxassetid://9", floor = "", bad = 5 } :: any)
		expect.equal(t.star, "rbxassetid://9")
		expect.equal(t.floor, "")
		expect.equal(t.bad, nil)
		expect.equal(next(FxKitOpts.textures(nil)), nil)
		expect.equal(
			FxKitOpts.canonical({ b = { 1, 2.5, 1 / 3 }, a = { z = true, y = "s" }, c = 1e-7 }),
			'{"a":{"y":"s","z":true},"b":[1,2.5,0.3333333333],"c":1e-07}'
		)
	end)

	test("9. pins: the host's opts, Config, FxKitCore retired", function()
		local host = text("src/client/Fx/FxKitHost.luau")
		for _, line in
			{
				"textures = FxKitOpts.textures(FX.Kit.Textures),",
				"viewer = viewer,",
				"flashGate = flashGate,", -- R-254: FlashGate.tryStart through FxKitOpts.answerGate
				"\treturn FlashGate.tryStart()\nend)",
				"onFallback = onFallback,",
				"deterministic = FX.Deterministic == true,",
				"local studio = RunService:IsStudio()",
				"watchWorkspace = studio,",
				"record = studio,",
				'RunService.PreRender:Connect(PerfProbe.wrap("FxKit.step", k.step))',
				'impact = ClientSettings.get("ImpactEffects"),',
				'flash = ClientSettings.get("FlashEffects"),',
				'reduceFlashing = ClientSettings.get("ReduceFlashing"),',
				'reduceMotion = ClientSettings.get("ReduceMotion"),',
				"}, quality(), FX.LowQuality)",
			}
		do
			expect.truthy(string.find(host, line, 1, true) ~= nil, `FxKitHost: {line}`)
		end
		expect.equal(FX.Deterministic, false, "never true in a build")
		expect.equal(type(FX.Kit.Textures), "table")
		expect.equal(fs.isFile("src/shared/FxKitCore.luau"), false, "the 04c995ce skeleton is retired")
	end)
end

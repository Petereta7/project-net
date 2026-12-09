--!strict
-- T-271 item 1 (Coder C): FxKit, the game-owned VFX runtime every Look runs on (docs/art/vfx/SKILL_V23_PLAN.md). The
-- pure half is shared/FxKitCore; these rows drive it with fake instances (a table per instance, engine defaults per
-- class) and pin the client binding (src/client/Fx/FxKit.luau).
--  1. property bag: a pooled emitter that drew LightInfluence 0 / Rate 0 / Enabled false / a Parent, re-acquired with
--     only { Rate = 5 }, reads the engine defaults for everything else (LightInfluence 1, Enabled true, Parent = home)
--     and Rate 5; the bag (snapshot) holds only Rate; a new Part is parked (tracked) and acquired with no bag reads
--     the engine defaults (Anchored false, Transparency 0, CanCollide true); Parent is written last
--  2. the effect clock + beats at 30 / 60 / 144 fps: ctx.clock = seconds since play; every beat fires exactly once,
--     never early, < 1 frame late, ties in insertion order; a beat added inside a beat at an earlier e fires on the
--     same step; the update sees the same clock; update -> false or clock > MaxLife stops the effect and frees its
--     instances
--  3. freeze: freeze(e) pins every live effect at e (beats <= e fire, none after), freeze(nil) resumes from e (no
--     jump); an effect started while frozen starts at e
--  4. the deterministic switch: on -> kit.rand / kit.range give the midpoint, the bag's Lifetime / Speed / Rotation /
--     RotSpeed collapse to their midpoint, SpreadAngle -> zero, FlipbookStartRandom false (first write and kit.set);
--     off -> host.random is used and the values are written as given; read once per effect
--  5. pooling: two overlapping effects make two emitters; after both end a third effect reuses one (made stays 2);
--     kit.release frees one early; stopAll empties every pool's live count; kit.set / kit.emit on an instance another
--     effect owns is ignored
--  6. opt-outs: mode = none (ImpactEffects off) / fallback (Reduce Motion, quality <= LowQuality, NaN) / look;
--     kit.flash asks the host once per effect (R-224) and keeps the answer; a refused flash stays refused
--  7. recorder: snapshot lists every live instance (effect id, clock, class, name, effective bag, emit count,
--     describe), the missing texture keys (kit.tex of an unknown key -> "" + listed) and per-class pool counts
--  8. Config + wiring pins: Config.Anim.Fx.Deterministic false, Kit.MaxLife 3, Looks a table; FxKit.luau reads
--     NetFxDeterministic and sets NetFxDeterministicAck, asks FlashGate.tryStart, gates on ImpactEffects / ReduceMotion /
--     LowQuality, steps on RenderStepped only while an effect is live, uses GameClock (not os.clock)
--
-- Mutants (run by hand, T-271 STATUS-C): (m1) acquire without the reset loop -> row 1 fails; (m2) collapse returning
-- the value unchanged -> row 4 fails; (m3) beats fired on `e <= clock` without the 1 us slack -> row 2 fails (a
-- beat on a real-time frame boundary is a frame late); (m4) kit.flash not caching -> row 6 fails; (m5) freeze(nil) without the t0 shift -> row 3.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local FxKitCore = require("../src/shared/FxKitCore")
local expect = require("./expect")

local FX = (Config.Anim :: any).Fx

local DEFAULTS: { [string]: { [string]: any } } = {
	ParticleEmitter = {
		Enabled = true,
		Rate = 20,
		LightInfluence = 1,
		LightEmission = 0,
		Texture = "",
		ZOffset = 0,
	},
	Beam = { Enabled = true, Width0 = 1, Width1 = 1, LightInfluence = 0 },
	Part = {
		Anchored = false,
		Transparency = 0,
		CanCollide = true,
		CanQuery = true,
		CanTouch = true,
		Size = "4,1,2",
	},
	Attachment = { Visible = false },
}

local function range(a: number, b: number): any
	return { Min = a, Max = b, kind = "range" }
end

type FakeHost = FxKitCore.Host & {
	log: { string },
	rolls: number,
	flashAsks: number,
	flashAnswer: boolean,
	det: boolean,
	detReads: number,
}

local function newHost(): FakeHost
	local homeObj = { Name = "home" }
	local terrain = { Name = "Terrain" }
	local host: any = {
		log = {},
		rolls = 0,
		flashAsks = 0,
		flashAnswer = true,
		det = false,
		detReads = 0,
	}
	local function inst(className: string): any
		local store: any = {}
		for k, v in DEFAULTS[className] or {} do
			store[k] = v
		end
		return setmetatable({ store = store }, {
			__index = store,
			__newindex = function(_t, k, v)
				table.insert(host.log, className .. "." .. tostring(k))
				store[k] = v
			end,
		})
	end
	host.create = function(className: string): any
		local o = inst(className)
		o.store.Parent = if className == "Attachment" then terrain else homeObj
		return o
	end
	host.pristine = function(className: string): any
		return inst(className)
	end
	host.home = function(className: string): any
		return if className == "Attachment" then terrain else homeObj
	end
	host.emit = function(o: any, n: number)
		rawset(o, "emitted", (rawget(o, "emitted") or 0) + n)
	end
	host.clear = function(o: any, _className: string)
		rawset(o, "cleared", true)
	end
	host.range = range
	host.zero2 = function(): any
		return "zero2"
	end
	host.random = function(): number
		host.rolls += 1
		return 0.25
	end
	host.tex = function(key: string): string?
		return if key == "Known" then "rbxassetid://1" else nil
	end
	host.flashOk = function(): boolean
		host.flashAsks += 1
		return host.flashAnswer
	end
	host.deterministic = function(): boolean
		host.detReads += 1
		return host.det
	end
	host.describe = function(o: any, className: string): any
		return { class = className, name = o.Name }
	end
	host.homeObj = homeObj
	return host :: FakeHost
end

-- A Look from a build function (update optional).
local function look(build: (ctx: any, kit: any) -> any): any
	return { build = build }
end

return function(test)
	test("1. property bag: engine defaults + the bag, whatever the instance drew before", function()
		local host = newHost()
		local rt = FxKitCore.new(host, 3)
		local parentAtt
		local first = FxKitCore.play(
			rt,
			look(function(_ctx, kit)
				parentAtt = kit.attachment("A", {})
				kit.emitter("Ink", { LightInfluence = 0, Rate = 0, Enabled = false, Parent = parentAtt })
				return nil
			end),
			{},
			0
		)
		local em = first.owned[2]
		expect.equal(em.LightInfluence, 0)
		expect.equal(em.Parent, parentAtt)
		FxKitCore.stop(rt, first)
		expect.equal(em.Enabled, false, "parked")
		expect.equal(rawget(em, "cleared"), true, "parking clears drawn particles")

		local second = FxKitCore.play(
			rt,
			look(function(_ctx, kit)
				kit.emitter("Spark", { Rate = 5 })
				return nil
			end),
			{},
			1
		)
		local em2 = second.owned[1]
		expect.equal(em2, em, "pooled: the same instance")
		expect.equal(em2.LightInfluence, 1, "reset to the engine default")
		expect.equal(em2.Enabled, true, "park undone")
		expect.equal(em2.Parent, (host :: any).homeObj, "Parent back home")
		expect.equal(em2.Rate, 5)
		expect.equal(em2.Name, "Spark")
		local snap = FxKitCore.snapshot(rt)
		local props = snap.instances[1].props
		local keys = {}
		for k in props do
			table.insert(keys, k)
		end
		expect.equal(#keys, 1, "the bag is only what the Look wrote")
		expect.equal(props.Rate, 5)

		-- a new Part: parked through the tracking, so a bag-less acquire reads the defaults
		local third = FxKitCore.play(
			rt,
			look(function(_ctx, kit)
				kit.part("P", nil)
				return nil
			end),
			{},
			2
		)
		local part = third.owned[1]
		expect.equal(part.Anchored, false)
		expect.equal(part.Transparency, 0)
		expect.equal(part.CanCollide, true)

		-- Parent written last
		table.clear(host.log)
		FxKitCore.play(
			rt,
			look(function(_ctx, kit)
				local a = kit.attachment("A2", {})
				kit.beam("B", { Parent = a, Width0 = 2, Width1 = 3, LightInfluence = 0 })
				return nil
			end),
			{},
			3
		)
		local beamWrites = {}
		for _, line in host.log do
			if string.sub(line, 1, 5) == "Beam." then
				table.insert(beamWrites, line)
			end
		end
		expect.equal(beamWrites[#beamWrites], "Beam.Parent")
	end)

	test("2. effect clock + beats at 30 / 60 / 144 fps", function()
		for _, fps in { 30, 60, 144 } do
			local dt = 1 / fps
			local host = newHost()
			local rt = FxKitCore.new(host, 3)
			local fired: { [string]: { number } } = {}
			local order = {}
			local updates = {}
			local BEATS = { a = 0, b = 0.05, c = 0.1, d = 0.1, e = 0.4 }
			local effect = FxKitCore.play(
				rt,
				look(function(ctx, kit)
					for _, name in { "a", "b", "c", "d", "e" } do
						kit.onBeat(BEATS[name], function(clock)
							fired[name] = fired[name] or {}
							table.insert(fired[name], clock)
							table.insert(order, name)
							if name == "b" then
								kit.onBeat(0.01, function(c2) -- added late, earlier e: fires on this step
									fired.late = { c2 }
									table.insert(order, "late")
								end)
							end
						end)
					end
					return function(clock)
						expect.equal(clock, ctx.clock, "update sees ctx.clock")
						table.insert(updates, clock)
						return clock < 0.5
					end
				end),
				{},
				10
			)
			local frame = 0
			local alive = true
			while alive do
				alive = FxKitCore.step(rt, effect, 10 + frame * dt)
				frame += 1
				expect.truthy(frame < 1000, "ends")
			end
			for name, e in BEATS do
				local f = fired[name]
				expect.truthy(f and #f == 1, `{fps} fps: beat {name} fired once`)
				expect.truthy(f[1] >= e - 1e-6, `{fps} fps: {name} never early (1 us float slack)`)
				expect.truthy(f[1] < e + dt, `{fps} fps: {name} < 1 frame late`)
			end
			expect.truthy(fired.late ~= nil, "late beat fired")
			expect.equal(order[1], "a")
			local ci, di = table.find(order, "c"), table.find(order, "d")
			expect.truthy(ci and di and ci < di, "ties in insertion order")
			expect.equal(order[table.find(order, "b") :: number + 1], "late", "same step, right after b")
			expect.equal(#rt.live, 0, "stopped")
			expect.equal(#effect.owned, 0)
			expect.truthy(updates[#updates] >= 0.5, "update -> false ends it")
		end
		-- MaxLife
		local rt = FxKitCore.new(newHost(), 0.2)
		local effect = FxKitCore.play(
			rt,
			look(function(_ctx, kit)
				kit.emitter("E", {})
				return function()
					return true
				end
			end),
			{},
			0
		)
		expect.equal(FxKitCore.step(rt, effect, 0.1), true)
		expect.equal(FxKitCore.step(rt, effect, 0.21), false, "past MaxLife")
		expect.equal(rt.pools.ParticleEmitter.live, 0)
	end)

	test("3. freeze pins the clock; unfreeze resumes from e", function()
		local rt = FxKitCore.new(newHost(), 3)
		local seen = {}
		local fired = {}
		local L = look(function(_ctx, kit)
			kit.onBeat(0.1, function()
				table.insert(fired, 0.1)
			end)
			kit.onBeat(0.2, function()
				table.insert(fired, 0.2)
			end)
			return function(clock)
				table.insert(seen, clock)
				return true
			end
		end)
		local effect = FxKitCore.play(rt, L, {}, 0)
		FxKitCore.freeze(rt, 0.15, 1)
		FxKitCore.stepAll(rt, 5)
		FxKitCore.stepAll(rt, 9)
		expect.equal(seen[#seen], 0.15)
		expect.equal(seen[#seen - 1], 0.15)
		expect.equal(#fired, 1, "beats <= e only")
		FxKitCore.freeze(rt, nil, 9)
		FxKitCore.stepAll(rt, 9)
		expect.near(seen[#seen], 0.15, 1e-9, "no jump at the resume")
		FxKitCore.stepAll(rt, 9.1)
		expect.near(seen[#seen], 0.25, 1e-9)
		expect.equal(#fired, 2)
		expect.equal(effect.alive, true)
		-- started while frozen
		FxKitCore.freeze(rt, 0.3, 20)
		local ctx = {}
		FxKitCore.play(rt, L, ctx, 20)
		expect.equal(ctx.clock, 0.3)
	end)

	test("4. the deterministic switch", function()
		for _, det in { true, false } do
			local host = newHost()
			host.det = det
			local rt = FxKitCore.new(host, 3)
			local r, rg, em
			local effect = FxKitCore.play(
				rt,
				look(function(_ctx, kit)
					r = kit.rand(2, 6)
					rg = kit.range(1, 3)
					em = kit.emitter("E", {
						Lifetime = range(0.2, 0.4),
						Speed = range(10, 30),
						Rotation = range(-90, 90),
						RotSpeed = range(-60, 0),
						SpreadAngle = "spread",
						FlipbookStartRandom = true,
						Rate = 0,
					})
					kit.set(em, { Speed = range(4, 8) })
					return nil
				end),
				{},
				0
			)
			expect.equal(host.detReads, 1, "read once per effect")
			expect.equal(effect.det, det)
			if det then
				expect.equal(r, 4)
				expect.equal(rg.Min, 2)
				expect.equal(rg.Max, 2)
				expect.near(em.Lifetime.Min, 0.3, 1e-12)
				expect.equal(em.Lifetime.Max, em.Lifetime.Min)
				expect.equal(em.Speed.Min, 6, "kit.set collapses too")
				expect.equal(em.Speed.Max, 6)
				expect.equal(em.Rotation.Min, 0)
				expect.equal(em.RotSpeed.Max, -30)
				expect.equal(em.SpreadAngle, "zero2")
				expect.equal(em.FlipbookStartRandom, false)
				expect.equal(host.rolls, 0)
			else
				expect.equal(r, 3, "host.random 0.25")
				expect.equal(rg.Min, 1)
				expect.equal(rg.Max, 3)
				expect.equal(em.Lifetime.Min, 0.2)
				expect.equal(em.Speed.Max, 8)
				expect.equal(em.SpreadAngle, "spread")
				expect.equal(em.FlipbookStartRandom, true)
				expect.equal(host.rolls, 1)
			end
			expect.equal(em.Rate, 0, "other props as given")
		end
	end)

	test("5. pooling", function()
		local rt = FxKitCore.new(newHost(), 3)
		local L = look(function(_ctx, kit)
			kit.emitter("E", { Rate = 0 })
			return nil
		end)
		local e1 = FxKitCore.play(rt, L, {}, 0)
		local e2 = FxKitCore.play(rt, L, {}, 0)
		expect.equal(rt.pools.ParticleEmitter.made, 2)
		expect.equal(rt.pools.ParticleEmitter.live, 2)
		local foreign = e1.owned[1]
		FxKitCore.stop(rt, e1)
		FxKitCore.stop(rt, e2)
		local e3 = FxKitCore.play(rt, L, {}, 1)
		expect.equal(rt.pools.ParticleEmitter.made, 2, "reused")
		expect.equal(rt.pools.ParticleEmitter.live, 1)
		-- kit.release early + foreign writes ignored
		local kept
		local e4 = FxKitCore.play(
			rt,
			look(function(_ctx, kit)
				local a = kit.emitter("A", {})
				kept = kit.emitter("B", {})
				kit.release(a)
				local owner = e3.owned[1]
				kit.set(owner, { Rate = 99 })
				kit.emit(owner, 5)
				return nil
			end),
			{},
			1
		)
		expect.equal(#e4.owned, 1)
		expect.equal(e4.owned[1], kept)
		expect.equal(e3.owned[1].Rate, 0, "another effect's instance is not ours to set")
		expect.equal(rawget(e3.owned[1], "emitted"), nil)
		expect.truthy(foreign ~= nil)
		FxKitCore.stopAll(rt)
		expect.equal(#rt.live, 0)
		for _, pool in rt.pools do
			expect.equal(pool.live, 0)
		end
	end)

	test("6. opt-outs: mode + one flash ask per effect", function()
		expect.equal(FxKitCore.mode(false, 10, false, 3), "none")
		expect.equal(FxKitCore.mode(true, 10, true, 3), "fallback")
		expect.equal(FxKitCore.mode(true, 3, false, 3), "fallback")
		expect.equal(FxKitCore.mode(true, 0 / 0, false, 3), "fallback")
		expect.equal(FxKitCore.mode(true, 4, false, 3), "look")
		for _, answer in { true, false } do
			local host = newHost()
			host.flashAnswer = answer
			local rt = FxKitCore.new(host, 3)
			local got = {}
			FxKitCore.play(
				rt,
				look(function(_ctx, kit)
					table.insert(got, kit.flash())
					host.flashAnswer = not answer
					table.insert(got, kit.flash())
					table.insert(got, kit.flash())
					return nil
				end),
				{},
				0
			)
			expect.equal(host.flashAsks, 1, "asked once")
			for _, g in got do
				expect.equal(g, answer)
			end
		end
	end)

	test("7. recorder", function()
		local rt = FxKitCore.new(newHost(), 3)
		local effect = FxKitCore.play(
			rt,
			look(function(_ctx, kit)
				local a = kit.attachment("Anchor", {})
				local em = kit.emitter("Star", { Texture = kit.tex("Known"), Parent = a })
				kit.emitter("Ghost", { Texture = kit.tex("NotUploaded") })
				kit.emit(em, 13)
				kit.emit(em, 2)
				return nil
			end),
			{},
			0
		)
		FxKitCore.step(rt, effect, 0.05)
		local snap = FxKitCore.snapshot(rt)
		expect.equal(#snap.instances, 3)
		local star = snap.instances[2]
		expect.equal(star.effect, effect.id)
		expect.equal(star.clock, 0.05)
		expect.equal(star.class, "ParticleEmitter")
		expect.equal(star.name, "Star")
		expect.equal(star.props.Texture, "rbxassetid://1")
		expect.equal(star.props.Parent, "Anchor")
		expect.equal(star.count, 15)
		expect.equal(star.describe.name, "Star")
		expect.equal(snap.instances[3].props.Texture, "")
		expect.equal(#snap.missingTextures, 1)
		expect.equal(snap.missingTextures[1], "NotUploaded")
		expect.equal(snap.pools.ParticleEmitter.made, 2)
		expect.equal(snap.pools.ParticleEmitter.live, 2)
		expect.equal(snap.pools.Attachment.made, 1)
	end)

	test("8. Config + wiring pins (client FxKit)", function()
		expect.equal(FX.Deterministic, false)
		expect.equal(FX.Kit.MaxLife, 3)
		expect.equal(type(FX.Looks), "table")
		local src = string.gsub(fs.readFile("src/client/Fx/FxKit.luau"), "\r", "")
		local function has(needle: string, why: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, why)
		end
		has('GetAttribute("NetFxDeterministic")', "reads the Workspace switch")
		has('SetAttribute("NetFxDeterministicAck"', "acks it")
		has("FX.Deterministic == true", "Config switch")
		has("FlashGate.tryStart()", "flash via FlashGate")
		has('ClientSettings.get("ImpactEffects") == true', "ImpactEffects gate")
		has('ClientSettings.get("ReduceMotion") == true', "Reduce Motion gate")
		has("FX.LowQuality", "quality gate")
		has("RunService.RenderStepped:Connect", "frame loop")
		has("stepConn:Disconnect()", "disconnected when idle")
		has("FxKitCore.new(host, FX.Kit.MaxLife)", "MaxLife from Config")
		expect.truthy(string.find(src, "os.clock", 1, true) == nil, "GameClock, not os.clock")
		local core = string.gsub(fs.readFile("src/shared/FxKitCore.luau"), "\r", "")
		expect.truthy(
			string.find(core, "os.clock", 1, true) == nil and string.find(core, "math.random", 1, true) == nil
		)
	end)
end

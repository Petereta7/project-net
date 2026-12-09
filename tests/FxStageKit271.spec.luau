--!strict
-- T-271 item 3: FxStage's FxKit ops (`step { e }`, `snapshot`) and the lab park (Workspace NetFxLab). Pure rows on
-- FxStageMath + FxKitCore driven the way the stage drives it; source pins on the controller and the two services.
-- Rows: (1) labOn: Studio or the engine attribute, AND the lab attribute exactly true; (2) parkAllows: not parked =
-- every mode; parked = only Off (both kinds) and Dummies (opponents); every bots mode and every machine mode but Off
-- refused; (3) stepArg: nil = resume, [0, MaxLife] passes through, below / above / NaN / inf / non-number refused;
-- (4) frame-exact capture at 30 / 60 / 144 fps: the stage pins e (step), a touch's Look starts pinned at e, each
-- step reads ctx.clock == e exactly whatever the real time, beats fire once when e reaches them, the snapshot's clock
-- is e and it encodes as JSON; resume runs on from e with no jump; (5) pins: OPS has step / snapshot, step goes through
-- stepArg -> FxKit.freeze, reset unpins before stopAll, snapshot JSON-encodes, both services check parkAllows before
-- the mode changes and turn a running mode Off on the attribute signal, labParked reads labOn through DebugGate.on().
-- Mutations (each seen failing, then reverted; hand-run 2026-12-09, .cache/t271i3-mut.py):
--   (m1) labOn ignores the debug gate (labAttribute == true only) -> row 1 fails.
--   (m2) parkAllows lets every opponents mode through while parked -> row 2 fails.
--   (m3) stepArg without the MaxLife bound -> row 3 fails.
--   (m4) reset without FxKit.freeze(nil) -> row 5 fails.
--   (m5) BotService setMode's park check after `mode = newMode` -> row 5 fails.

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Config = require("../src/shared/Config")
local FxKitCore = require("../src/shared/FxKitCore")
local FxStageMath = require("../src/shared/FxStageMath")
local PracticeMath = require("../src/shared/PracticeMath")
local expect = require("./expect")

local MAX_LIFE = (Config.Anim :: any).Fx.Kit.MaxLife :: number

local function read(path: string): string
	return (fs.readFile(path):gsub("\r", ""))
end

-- A minimal host: plain tables for instances, numbers for ranges.
local function newHost(): FxKitCore.Host
	local home = { Name = "home" }
	local host: any = {}
	host.create = function(_className: string): any
		return { Parent = home }
	end
	host.pristine = function(_className: string): any
		return { Enabled = true, Size = 1 }
	end
	host.home = function(_className: string): any
		return home
	end
	host.emit = function(_o: any, _n: number) end
	host.clear = function(_o: any, _className: string) end
	host.range = function(a: number, b: number): any
		return { a, b }
	end
	host.zero2 = function(): any
		return { 0, 0 }
	end
	host.random = function(): number
		return 0.5
	end
	host.tex = function(_key: string): string?
		return nil
	end
	host.flashOk = function(): boolean
		return true
	end
	host.deterministic = function(): boolean
		return true
	end
	return host :: FxKitCore.Host
end

return function(test: any)
	test("1. labOn: the debug gate AND NetFxLab exactly true", function()
		expect.equal(FxStageMath.LAB_ATTRIBUTE, "NetFxLab")
		expect.equal(FxStageMath.labOn(true, nil, true), true, "Studio + lab")
		expect.equal(FxStageMath.labOn(false, true, true), true, "engine test + lab")
		expect.equal(FxStageMath.labOn(false, nil, true), false, "a live server never parks")
		expect.equal(FxStageMath.labOn(false, "true", true), false, "engine attribute not exactly true")
		expect.equal(FxStageMath.labOn(true, nil, nil), false, "no lab attribute")
		expect.equal(FxStageMath.labOn(true, nil, false), false, "lab false")
		expect.equal(FxStageMath.labOn(true, nil, "true"), false, "lab attribute a string")
		expect.equal(FxStageMath.labOn(true, nil, 1), false, "lab attribute a number")
	end)

	test("2. parkAllows: parked = only Off and the dummies", function()
		for _, m in PracticeMath.Opponents do
			expect.equal(FxStageMath.parkAllows(false, "opponents", m), true, `not parked: opponents {m}`)
			local want = m == "Off" or m == "Dummies"
			expect.equal(FxStageMath.parkAllows(true, "opponents", m), want, `parked: opponents {m}`)
			-- the refused ones are exactly the modes with bots (a match ball)
			expect.equal(want, PracticeMath.botCount(m :: any) == 0, `{m}: refused iff bots`)
		end
		for _, m in PracticeMath.Modes do
			expect.equal(FxStageMath.parkAllows(false, "machine", m), true, `not parked: machine {m}`)
			expect.equal(FxStageMath.parkAllows(true, "machine", m), m == "Off", `parked: machine {m}`)
		end
	end)

	test("3. stepArg: nil resumes, [0, MaxLife] passes, the rest refused", function()
		local e, err = FxStageMath.stepArg(nil, MAX_LIFE)
		expect.equal(e, nil)
		expect.equal(err, nil)
		for _, v in { 0, 1 / 60, 0.1, 0.4, MAX_LIFE } do
			local got, why = FxStageMath.stepArg(v, MAX_LIFE)
			expect.equal(got, v, `e {v}`)
			expect.equal(why, nil)
		end
		for _, v in { -1e-6, -1, MAX_LIFE + 1e-6, math.huge, -math.huge, 0 / 0, "0.1", true, {} } :: { any } do
			local got, why = FxStageMath.stepArg(v, MAX_LIFE)
			expect.equal(got, nil, `refused {tostring(v)}`)
			expect.truthy(type(why) == "string" and string.find(why :: string, "step: e", 1, true) == 1, why)
		end
	end)

	test("4. frame-exact capture: pinned e at 30 / 60 / 144 fps, beats once, snapshot, resume", function()
		for _, fps in { 30, 60, 144 } do
			local rt = FxKitCore.new(newHost(), MAX_LIFE)
			local fired: { number } = {}
			local seen: { number } = {}
			local look = {
				build = function(_ctx: any, kit: any)
					local em = kit.emitter("Core", { Size = 0 })
					for _, b in { 0, 0.1, 0.2, 0.4 } do
						kit.onBeat(b, function(_clock: number)
							table.insert(fired, b)
						end)
					end
					return function(clock: number)
						table.insert(seen, clock)
						kit.set(em, { Size = clock * 10 })
						return true
					end
				end,
			}
			local now = 1000
			local function freeze(v: any)
				local e = FxStageMath.stepArg(v, MAX_LIFE)
				FxKitCore.freeze(rt, e, now)
				FxKitCore.stepAll(rt, now)
			end
			freeze(0) -- the stage pins e = 0 before the touch
			local ctx: any = {}
			local effect = FxKitCore.play(rt, look, ctx, now)
			expect.equal(ctx.clock, 0, `{fps}: starts pinned`)
			-- the capture loop: real time runs on at fps, e walks f0 / f6 / f12 / f24 at 60 Hz, two steps per e
			for _, f in { 0, 6, 12, 24 } do
				local e = f / 60
				for _ = 1, 2 do
					now += 1 / fps
					freeze(e)
					expect.equal(effect.clock, e, `{fps} fps: clock pinned at f{f}`)
					expect.equal(ctx.clock, e, `{fps} fps: ctx.clock at f{f}`)
				end
				local want = 0
				for _, b in { 0, 0.1, 0.2, 0.4 } do
					if b <= e + 1e-6 then
						want += 1
					end
				end
				expect.equal(#fired, want, `{fps} fps: beats fired by f{f}, once each`)
				local snap = FxKitCore.snapshot(rt)
				expect.equal(snap.frozen, e, `{fps} fps: snapshot frozen f{f}`)
				expect.equal(#snap.instances, 1)
				expect.equal(snap.instances[1].clock, e, `{fps} fps: snapshot clock f{f}`)
				expect.equal(snap.instances[1].props.Size, e * 10, `{fps} fps: the Look's write at f{f}`)
				local ok, json = pcall(serde.encode, "json", snap)
				expect.truthy(ok and type(json) == "string", `{fps} fps: snapshot JSON-encodes`)
			end
			-- resume: runs on from the pinned e with no jump
			local pinned = 24 / 60
			FxKitCore.freeze(rt, nil, now)
			now += 1 / fps
			FxKitCore.stepAll(rt, now)
			expect.near(effect.clock, pinned + 1 / fps, 1e-9, `{fps} fps: resume from e, one frame on`)
			expect.equal(#fired, 4, `{fps} fps: no beat fired twice`)
		end
	end)

	test("5. pins: controller ops, reset unpins, both services park before the mode changes", function()
		local ctl = read("src/client/Controllers/FxStageController.luau")
		expect.truthy(string.find(ctl, "\tstep = step,", 1, true) ~= nil, "OPS.step")
		expect.truthy(string.find(ctl, "\tsnapshot = function(_args: Args)", 1, true) ~= nil, "OPS.snapshot")
		expect.truthy(
			string.find(
				ctl,
				"local e, err = FxStageMath.stepArg(args.e, (Config.Anim.Fx :: any).Kit.MaxLife)",
				1,
				true
			) ~= nil,
			"step validates through stepArg with MaxLife"
		)
		local stepBody = string.match(ctl, "local function step%(args: Args%).-\nend\n") :: string
		expect.truthy(
			stepBody ~= nil and string.find(stepBody, "FxKit.freeze(e)", 1, true) ~= nil,
			"step freezes"
		)
		local snapBody = string.match(ctl, "local function snapshot%(%).-\nend\n") :: string
		expect.truthy(
			snapBody ~= nil
				and string.find(snapBody, "FxKit.snapshot()", 1, true) ~= nil
				and string.find(snapBody, "HttpService.JSONEncode", 1, true) ~= nil,
			"snapshot dumps the recorder as JSON"
		)
		local resetBody = string.match(ctl, "local function reset%(%).-\nend\n") :: string
		local unpin = string.find(resetBody, "\n\tFxKit.freeze(nil)", 1, true)
		local stop = string.find(resetBody, "\n\tFxKit.stopAll()", 1, true)
		expect.truthy(
			unpin ~= nil and stop ~= nil and unpin < stop,
			"reset unpins, then stops every FxKit effect"
		)

		for _, svc in
			{
				{
					path = "src/server/Services/BotService.luau",
					kind = "opponents",
					sig = "setMode(player: Player?",
				},
				{
					path = "src/server/Services/PracticeService.luau",
					kind = "machine",
					sig = "setMode(player: Player,",
				},
			}
		do
			local src = read(svc.path)
			local body =
				string.match(src, "local function " .. (svc.sig:gsub("%p", "%%%0")) .. ".-\nend\n") :: string
			expect.truthy(body ~= nil, `{svc.path}: setMode found`)
			local park =
				string.find(body, `FxStageMath.parkAllows(labParked(), "{svc.kind}", newMode`, 1, true)
			local change = string.find(body, "mode = newMode", 1, true)
			expect.truthy(
				park ~= nil and change ~= nil and park < change,
				`{svc.path}: parked before the mode moves`
			)
			expect.truthy(
				string.find(
					src,
					"Workspace:GetAttributeChangedSignal(FxStageMath.LAB_ATTRIBUTE):Connect",
					1,
					true
				) ~= nil,
				`{svc.path}: the attribute signal turns a running mode Off`
			)
			local lab = string.match(src, "local function labParked%(%): boolean.-\nend\n") :: string
			expect.truthy(
				lab ~= nil
					and string.find(lab, "FxStageMath.labOn(", 1, true) ~= nil
					and string.find(lab, "DebugGate.on()", 1, true) ~= nil
					and string.find(lab, "Workspace:GetAttribute(FxStageMath.LAB_ATTRIBUTE)", 1, true)
						~= nil,
				`{svc.path}: labParked = labOn(DebugGate.on(), nil, NetFxLab)`
			)
		end
	end)
end

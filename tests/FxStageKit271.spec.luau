--!strict
-- T-271 item 3 (re-mapped by A-283 onto the reference kit): FxStage's FxKit ops (`step { e }` = kit.setClock(e) +
-- kit.step(), `snapshot { frames? }` = README §4's props.json loop) and the lab park (Workspace NetFxLab). Pure rows on
-- FxStageMath + the real src/client/Fx/FxKit.luau under Lune (tests/FxKitLune) driven the way the stage drives it;
-- source pins on the controller and the two services.
-- Rows: (1) labOn: Studio or the engine attribute, AND the lab attribute exactly true; (2) parkAllows: not parked =
-- every mode; parked = only Off (both kinds) and Dummies (opponents); every bots mode and every machine mode but Off
-- refused; (3) stepArg: nil = resume, [0, MaxLife] passes through, below / above / NaN / inf / non-number refused;
-- (4) frame-exact capture at 30 / 60 / 144 fps: the stage pins e (step), a touch's Look starts pinned at e, each
-- step reads ctx.clock == e exactly whatever the real time, beats fire once when e reaches them, the snapshot's clock
-- is e (frame = round(60 e)); resume runs on from e with no jump; the snapshot op's frames (default 0 / 6 / 12 / 24,
-- whole, in range) give one snapshot per frame and the clock goes back to the pinned e; (5) pins: OPS has step /
-- snapshot, step goes through stepArg -> kit.setClock(e) + kit.step(), snapshot through snapshotFrames and restores
-- `pinned`, reset unpins before kit.stop(), both services check parkAllows before
-- the mode changes and turn a running mode Off on the attribute signal, labParked reads labOn through DebugGate.on().
-- Mutations (each seen failing, then reverted; hand-run 2026-12-09, .cache/t271i3-mut.py):
--   (m1) labOn ignores the debug gate (labAttribute == true only) -> row 1 fails.
--   (m2) parkAllows lets every opponents mode through while parked -> row 2 fails.
--   (m3) stepArg without the MaxLife bound -> row 3 fails.
--   (m4) reset without kit.setClock(nil) -> row 5 fails.
--   (m6, A-283) snapshotFrames without the whole-frame test -> row 4 fails.
--   (m7, A-283) the snapshot op without kit.setClock(pinned) -> row 5 fails.
--   (m5) BotService setMode's park check after `mode = newMode` -> row 5 fails.

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Config = require("../src/shared/Config")
local FxKitLune = require("./FxKitLune")
local FxStageMath = require("../src/shared/FxStageMath")
local PracticeMath = require("../src/shared/PracticeMath")
local expect = require("./expect")

local MAX_LIFE = (Config.Anim :: any).Fx.Kit.MaxLife :: number

local function read(path: string): string
	return (fs.readFile(path):gsub("\r", ""))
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

	test(
		"4. frame-exact capture: pinned e at 30 / 60 / 144 fps, beats once, snapshot frames, resume",
		function()
			for _, fps in { 30, 60, 144 } do
				local L = FxKitLune.load()
				local t = { now = 1000 }
				local kit = L.FxKit.new({
					now = function(): number
						return t.now
					end,
					camera = function(): CFrame
						return CFrame.new()
					end,
					emit = function() end,
				})
				local fired: { number } = {}
				local seen: { number } = {}
				local em: any = nil
				local look = {
					name = "Stage",
					N = { Done = 0.5 },
					build = function(_ctx: any, k: any)
						em = k.emitter("Core", { Rate = 0 })
						for _, b in { 0, 0.1, 0.2, 0.4 } do
							k.onBeat(b, function()
								table.insert(fired, b)
							end)
						end
						return function(e: number)
							table.insert(seen, e)
							em.Brightness = e * 10
						end
					end,
				}
				-- the stage's `step`: stepArg -> setClock -> step
				local function step(v: any)
					local e = FxStageMath.stepArg(v, MAX_LIFE)
					kit.setClock(e)
					kit.step()
				end
				step(0) -- pinned before the touch
				kit.play(look, { contact = Vector3.zero, velocity = Vector3.new(0, 0, -50), own = true })
				expect.equal(seen[1], 0, `{fps}: starts pinned`)
				for _, f in { 0, 6, 12, 24 } do
					local e = f / 60
					for _ = 1, 2 do
						t.now += 1 / fps
						step(e)
						expect.equal(seen[#seen], e, `{fps} fps: e pinned at f{f}`)
					end
					local want = 0
					for _, b in { 0, 0.1, 0.2, 0.4 } do
						if b <= e + 1e-6 then
							want += 1
						end
					end
					expect.equal(#fired, want, `{fps} fps: beats fired by f{f}, once each`)
					local snap = serde.decode("json", kit.snapshot())
					expect.equal(snap.frozen, true)
					expect.near(snap.e, e, 1e-5, `{fps} fps: snapshot e f{f}`)
					expect.equal(snap.frame, f, `{fps} fps: snapshot frame f{f}`)
					expect.near(
						snap.instances[1].props.Brightness,
						e * 10,
						1e-5,
						`{fps} fps: the Look's write at f{f}`
					)
				end
				-- the stage's `snapshot { frames }` from a pinned e: one snapshot per frame, then back to the pin
				local pinned = 24 / 60
				local frames = FxStageMath.snapshotFrames({ 0, 3, 18 }, MAX_LIFE) :: { number }
				local got: { number } = {}
				for _, f in frames do
					kit.setClock(f / 60)
					kit.step()
					table.insert(got, serde.decode("json", kit.snapshot()).frame)
				end
				kit.setClock(pinned)
				kit.step()
				expect.equal(serde.encode("json", got), "[0,3,18]", `{fps} fps: one snapshot per frame`)
				expect.equal(seen[#seen], pinned, `{fps} fps: back at the pinned e`)
				-- resume: runs on from the pinned e with no jump
				kit.setClock(nil)
				t.now += 1 / fps
				kit.step()
				expect.near(seen[#seen], pinned + 1 / fps, 1e-9, `{fps} fps: resume from e, one frame on`)
				expect.equal(#fired, 4, `{fps} fps: no beat fired twice`)
			end
			-- snapshotFrames: nil = README's default; a bad list refused
			expect.equal(serde.encode("json", FxStageMath.snapshotFrames(nil, MAX_LIFE)), "[0,6,12,24]")
			expect.equal(
				serde.encode("json", FxStageMath.snapshotFrames({ 0, MAX_LIFE * 60 }, MAX_LIFE)),
				`[0,{MAX_LIFE * 60}]`
			)
			for _, bad in
				{ {}, { -1 }, { 1.5 }, { MAX_LIFE * 60 + 1 }, { 0 / 0 }, { "6" }, 6, "0", { a = 1 } } :: { any }
			do
				local fr, why = FxStageMath.snapshotFrames(bad, MAX_LIFE)
				expect.equal(fr, nil, `refused {serde.encode("json", bad)}`)
				expect.truthy(
					type(why) == "string" and string.find(why :: string, "snapshot: frames", 1, true) == 1,
					why
				)
			end
			local def = FxStageMath.snapshotFrames(nil, MAX_LIFE) :: { number }
			def[1] = 99
			expect.equal(FxStageMath.SNAPSHOT_FRAMES[1], 0, "the default is copied, not shared")
		end
	)

	test("5. pins: controller ops, reset unpins, both services park before the mode changes", function()
		local ctl = read("src/client/Controllers/FxStageController.luau")
		expect.truthy(string.find(ctl, "\tstep = step,", 1, true) ~= nil, "OPS.step")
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
		local setC = stepBody
			and string.find(stepBody, "\tkit.setClock(e)\n\tkit.step()\n\tpinned = e\n", 1, true)
		expect.truthy(setC ~= nil, "step pins through kit.setClock(e) + kit.step()")
		local snapBody = string.match(ctl, "local function snapshot%(args: Args%).-\nend\n") :: string
		expect.truthy(
			snapBody ~= nil
				and string.find(
					snapBody,
					"FxStageMath.snapshotFrames(args.frames, (Config.Anim.Fx :: any).Kit.MaxLife)",
					1,
					true
				) ~= nil
				and string.find(snapBody, 'format = "net-props/1", source = "kit", fps = 60', 1, true) ~= nil
				and string.find(snapBody, "\t\tkit.setClock(f / 60)\n\t\tkit.step()\n", 1, true) ~= nil
				and string.find(snapBody, "HttpService:JSONDecode(kit.snapshot())", 1, true) ~= nil
				and string.find(snapBody, "\tkit.setClock(pinned)", 1, true) ~= nil,
			"snapshot = README §4's loop, then back to the pin"
		)
		expect.truthy(string.find(ctl, "\tsnapshot = snapshot,", 1, true) ~= nil, "OPS.snapshot")
		local resetBody = string.match(ctl, "local function reset%(%).-\nend\n") :: string
		local unpin = string.find(resetBody, "\n\tkit.setClock(nil)", 1, true)
		local stop = string.find(resetBody, "\n\tkit.stop()", 1, true)
		expect.truthy(
			unpin ~= nil and stop ~= nil and unpin < stop,
			"reset unpins, then stops every FxKit play"
		)
		expect.truthy(
			string.find(ctl, "require(script.Parent.Parent.Fx.FxKitHost)", 1, true) ~= nil,
			"the host's kit"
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

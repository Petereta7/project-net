--!strict
-- T-135 slice 2: the Ball Physics editor window's pure side (shared/BallPhysicsEditorModel) + its wiring.
--   * open / close table = the hitbox editor's, plus: never opens while another camera tool holds the camera
--     (mutation: the hitbox editor's table alone is caught).
--   * camera views: Baseline behind side A's baseline looking at the contact; Behind close behind it; Side outside the
--     -Z sideline; all inside the free camera's bounds.
--   * the stand-in: root = contact - facing x Back - up x Down, facing the flat aim, for every mode and yaw.
--   * the demo loop: hold / fly / rest at -3..+3 frames around both boundaries at 30 / 60 / 144 fps; the ball is
--     continuous at the touch (the Receive's served ball arrives at the contact exactly at t = 0; mutation: a served
--     ball solved for the wrong time is caught), follows the flight, rests at the landing, wraps, survives NaN.
--   * poses exist; slider bar maths; merge (latest wins, order kept, a pair dragged up through the real Tune is never
--     clamped); the readout (in / out / net); Reset batches stay under TuneService's 20 / s.
--   * wiring: owner menu tile + camera tool + layout count, the controller only sends Net.TuneRequest, decides access
--     by Tune.canEdit + OwnerMenuModel.isOwner, and its debug bridge is Studio-only.

local fs = require("@lune/fs")

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local HitboxEditorModel = require("../src/shared/HitboxEditorModel")
local OwnerMenuModel = require("../src/shared/OwnerMenuModel")
local OwnerWindowLayout = require("../src/shared/OwnerWindowLayout")
local ReplayCam = require("../src/shared/ReplayCam")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local C = Config.BallPhysicsEditor
local MODES = BallPhysicsEdit.MODES
local CONTROLLER = "src/client/Controllers/BallPhysicsController.luau"

local function near(a: Vector3, b: Vector3, tol: number): boolean
	return (a - b).Magnitude <= tol
end

local function flightOf(mode: BallPhysicsEdit.Mode, yaw: number?, pitch: number?): BallPhysicsEdit.Flight
	return BallPhysicsEdit.flight(
		BallPhysicsEdit.demoShot(mode, yaw or 0, pitch or (C.DefaultPitch :: any)[mode], C.DefaultCharge)
	)
end

-- The demo's ball-continuity failures for `mode` (nil = none); `incoming` overrides the served ball (the mutation).
local function continuity(mode: BallPhysicsEdit.Mode, incoming: Trajectory.Trajectory?): string?
	local f = flightOf(mode)
	local inc = incoming or BallPhysicsEditorModel.incoming(mode)
	local hold = BallPhysicsEditorModel.holdTime(mode)
	local before = BallPhysicsEditorModel.demoAt(mode, f, hold - 1e-6, inc)
	local after = BallPhysicsEditorModel.demoAt(mode, f, hold + 1e-6, inc)
	if before.phase ~= "hold" or after.phase ~= "fly" then
		return `{mode}: phases {before.phase} -> {after.phase}`
	end
	if not near(before.pos, after.pos, 0.01) then
		return `{mode}: jump at the touch {before.pos} -> {after.pos}`
	end
	return nil
end

return function(test)
	test(
		"T-135 s2: open / close = the hitbox editor's table, never over another camera tool (+ mutation)",
		function()
			local events: { HitboxEditorModel.Event } = { "toggle", "escape", "died", "replay", "revoked" }
			local function ctxs(): { BallPhysicsEditorModel.Context }
				local out = {}
				for _, canEdit in { true, false } do
					for _, alive in { true, false } do
						for _, inReplay in { true, false } do
							for _, locked in { true, false } do
								for _, injected in { true, false } do
									for _, otherOpen in { true, false } do
										table.insert(out, {
											canEdit = canEdit,
											alive = alive,
											inReplay = inReplay,
											locked = locked,
											injected = injected,
											otherOpen = otherOpen,
										})
									end
								end
							end
						end
					end
				end
				return out
			end
			local function check(decide: typeof(BallPhysicsEditorModel.decide)): string?
				for _, open in { true, false } do
					for _, e in events do
						for _, ctx in ctxs() do
							local got = decide(open, e, ctx)
							local want = if not open and ctx.otherOpen
								then nil
								else HitboxEditorModel.decide(open, e, ctx)
							if got ~= want then
								return `open {open} {e} other {ctx.otherOpen}: {got} want {want}`
							end
						end
					end
				end
				return nil
			end
			expect.equal(check(BallPhysicsEditorModel.decide), nil)
			-- open while another tool is open: still closes (only entering is refused)
			expect.equal(
				BallPhysicsEditorModel.decide(true, "escape", {
					canEdit = true,
					alive = true,
					inReplay = false,
					locked = false,
					otherOpen = true,
				}),
				"exit"
			)
			local mutant = function(
				open: boolean,
				e: HitboxEditorModel.Event,
				ctx: BallPhysicsEditorModel.Context
			)
				return HitboxEditorModel.decide(open, e, ctx)
			end
			expect.truthy(check(mutant) ~= nil, "mutation: ignoring the other camera tool is caught")
		end
	)

	test(
		"T-135 s2: camera views — Baseline behind side A's baseline at the contact, Behind, Side; inside bounds",
		function()
			local lo, hi = ReplayCam.bounds()
			for _, mode in MODES do
				local contact = BallPhysicsEdit.contact(mode)
				for _, view in BallPhysicsEditorModel.VIEWS do
					local cam = BallPhysicsEditorModel.cameraFor(mode, view, C.CameraSpeed)
					expect.equal(cam.baseSpeed, C.CameraSpeed)
					local p = cam.pos
					expect.truthy(
						p.X >= lo.X
							and p.X <= hi.X
							and p.Y >= lo.Y
							and p.Y <= hi.Y
							and p.Z >= lo.Z
							and p.Z <= hi.Z,
						`{mode} {view} inside bounds`
					)
					local look = ReplayCam.lookVector(cam.yaw, cam.pitch)
					if view == "Baseline" then
						expect.truthy(
							p.X < -Court.halfLength(),
							`{mode} Baseline behind the baseline ({p.X})`
						)
						expect.truthy(
							look:Dot((contact - p).Unit) > 0.999,
							`{mode} Baseline looks at the contact`
						)
					elseif view == "Behind" then
						expect.truthy(
							p.X < contact.X and (p - contact).Magnitude < 25,
							`{mode} Behind near the contact`
						)
						expect.truthy(look.X > 0.9, `{mode} Behind looks down the court`)
					else
						expect.truthy(p.Z < -Court.halfWidth(), `{mode} Side outside the -Z sideline`)
						expect.truthy(look.Z > 0.5, `{mode} Side looks across`)
					end
				end
			end
			expect.equal(BallPhysicsEditorModel.nextView("Baseline"), "Behind")
			expect.equal(BallPhysicsEditorModel.nextView("Behind"), "Side")
			expect.equal(BallPhysicsEditorModel.nextView("Side"), "Baseline")
			expect.equal(BallPhysicsEditorModel.nextView("Nope" :: any), "Baseline")
		end
	)

	test(
		"T-135 s2: the stand-in stands so its hands are at the contact, facing the flat aim (every mode x yaw)",
		function()
			for _, mode in MODES do
				local off = (C.RootOffset :: any)[mode]
				for _, yaw in { -C.YawRange, -30, 0, 17, C.YawRange } do
					-- Vector3 is float32 (Roblox), so a contact 45 studs out carries ~5e-6 of rounding
					local cf = BallPhysicsEditorModel.rootFor(mode, yaw)
					local aim = BallPhysicsEdit.aim(yaw, 0)
					local flat = Vector3.new(aim.X, 0, aim.Z).Unit
					expect.truthy(near(cf.LookVector, flat, 1e-5), `{mode} yaw {yaw} faces the aim`)
					local back = BallPhysicsEdit.contact(mode) - cf.Position
					expect.truthy(
						near(back, flat * off.Back + Vector3.yAxis * off.Down, 1e-4),
						`{mode} yaw {yaw} offset`
					)
					expect.truthy(cf.Position.Y > 0, `{mode} root above the floor`)
					expect.truthy(math.abs(cf.UpVector.Y - 1) < 1e-9, `{mode} upright`)
				end
			end
		end
	)

	test(
		"T-135 s2: demo loop — phases at -3..+3 frames of each boundary x 30/60/144 fps, positions, wrap, NaN",
		function()
			for _, mode in MODES do
				local f = flightOf(mode)
				local inc = BallPhysicsEditorModel.incoming(mode)
				local hold = BallPhysicsEditorModel.holdTime(mode)
				local fly = f.landTime
				local loop = BallPhysicsEditorModel.loopLength(mode, f)
				expect.truthy(math.abs(loop - (hold + fly + C.LingerTime)) < 1e-9, `{mode} loop length`)
				for _, fps in { 30, 60, 144 } do
					local dt = 1 / fps
					for k = -3, 3 do
						local shift = k * dt + (if k == 0 then 1e-9 else 0)
						local a = BallPhysicsEditorModel.demoAt(mode, f, hold + shift, inc)
						expect.equal(
							a.phase,
							if shift < 0 then "hold" else "fly",
							`{mode} {fps} fps touch {k}`
						)
						local b = BallPhysicsEditorModel.demoAt(mode, f, hold + fly + shift, inc)
						expect.equal(
							b.phase,
							if shift < 0 then "fly" else "rest",
							`{mode} {fps} fps landing {k}`
						)
						if b.phase == "fly" then
							local want = BallPhysicsEdit.positionAt(f, fly + shift)
							expect.truthy(near(b.pos, want, 1e-9), `{mode} fly follows the flight`)
						else
							expect.truthy(near(b.pos, f.landPos, 1e-9), `{mode} rests at the landing`)
						end
					end
				end
				for _, t in { 0.1, hold + fly * 0.4, hold + fly + 0.3 } do
					local a = BallPhysicsEditorModel.demoAt(mode, f, t, inc)
					local w = BallPhysicsEditorModel.demoAt(mode, f, t + 3 * loop, inc)
					expect.equal(a.phase, w.phase, `{mode} wrap phase`)
					expect.truthy(near(a.pos, w.pos, 1e-6), `{mode} wrap position`)
				end
				local n = BallPhysicsEditorModel.demoAt(mode, f, 0 / 0, inc)
				expect.equal(n.phase, "hold", `{mode} NaN -> hold`)
				expect.equal(continuity(mode, nil), nil)
			end
			expect.equal(BallPhysicsEditorModel.incoming("Spike"), nil)
			expect.equal(BallPhysicsEditorModel.incoming("Set"), nil)
			local inc = BallPhysicsEditorModel.incoming("Receive") :: Trajectory.Trajectory
			expect.truthy(inc.p0.X > 0, "the served ball comes from side B")
			expect.truthy(
				-- 1e-4: Lune's Vector3 is float32 (~4e-6 at 45 studs; the T-155 flight time lands it 4e-6 off)
				near(Trajectory.positionAt(inc, 0), BallPhysicsEdit.contact("Receive"), 1e-4),
				"the served ball reaches the contact at the touch"
			)
			-- mutation: a served ball solved for 0.2 s too long arrives late -> a jump at the touch
			local g, k = BallSim.feelFor("Serve")
			local from = inc.p0
			local bad = Trajectory.new(
				from,
				BallSim.solveLaunch(from, BallPhysicsEdit.contact("Receive"), C.IncomingTime + 0.2, g, k),
				-C.IncomingTime,
				nil,
				g,
				k
			)
			expect.truthy(continuity("Receive", bad) ~= nil, "mutation: a late served ball is caught")
		end
	)

	test(
		"T-135 s2: poses exist, slider bar maths, merge order + a dragged pair through the real Tune",
		function()
			local poses = Config.Anim.Poses :: any
			for _, mode in MODES do
				for _, phase in { "hold", "fly", "rest" } do
					local p = BallPhysicsEditorModel.poseFor(mode, phase :: any)
					expect.truthy(p == "SpikeCharge" or poses[p] ~= nil, `{mode} {phase} pose {p}`)
				end
			end
			expect.equal(BallPhysicsEditorModel.fraction(1, 0.5, 1.5), 0.5)
			expect.equal(BallPhysicsEditorModel.fraction(9, 0.5, 1.5), 1)
			expect.equal(BallPhysicsEditorModel.fraction(-9, 0.5, 1.5), 0)
			expect.equal(BallPhysicsEditorModel.fraction(0 / 0, 0.5, 1.5), 0)
			expect.equal(BallPhysicsEditorModel.fraction(1, 1, 1), 0)
			expect.equal(BallPhysicsEditorModel.valueAt(0.25, 0, 4), 1)
			expect.equal(BallPhysicsEditorModel.valueAt(2, 0, 4), 4)
			expect.equal(BallPhysicsEditorModel.valueAt(0 / 0, 1, 4), 1)
			for _, f in { 0, 0.1, 0.37, 0.5, 0.99, 1 } do
				local v = BallPhysicsEditorModel.valueAt(f, -60, 60)
				expect.truthy(
					math.abs(BallPhysicsEditorModel.fraction(v, -60, 60) - f) < 1e-12,
					`bar round trip {f}`
				)
			end
			expect.equal(BallPhysicsEditorModel.sliderText(1.256), "x1.26")

			local merged = BallPhysicsEditorModel.merge({}, {
				{ path = "Spike.MaxSpeed", value = 150 },
				{ path = "Spike.MinSpeed", value = 50 },
			})
			merged = BallPhysicsEditorModel.merge(merged, {
				{ path = "Spike.MaxSpeed", value = 160 },
				{ path = "Spike.MinSpeed", value = 55 },
				{ path = "BallFeel.Spike.Drag", value = 0.1 },
			})
			expect.equal(#merged, 3)
			expect.equal(merged[1].path, "Spike.MaxSpeed")
			expect.equal(merged[1].value, 160)
			expect.equal(merged[2].value, 55)
			expect.equal(merged[3].path, "BallFeel.Spike.Drag")

			-- a drag of every pair slider from its min to its max in 12 steps, sent as merged batches every 3 steps
			for _, mode in MODES do
				for _, s in BallPhysicsEdit.sliders(mode) do
					if #s.paths > 1 then
						Tune.resetAll()
						for _, v in { s.min } do
							for _, ch in BallPhysicsEdit.changes(mode, s.key, v) do
								Tune.set(ch.path, ch.value)
							end
						end
						local pending: { BallPhysicsEditorModel.Request } = {}
						for i = 1, 12 do
							local v = s.min + (s.max - s.min) * i / 12
							pending =
								BallPhysicsEditorModel.merge(pending, BallPhysicsEdit.changes(mode, s.key, v))
							if i % 3 == 0 then
								for _, r in pending do
									Tune.set(r.path, r.value)
								end
								pending = {}
								local want = s.min + (s.max - s.min) * i / 12
								for _, p in s.paths do
									local d = Tune.default(p) :: number
									expect.truthy(
										math.abs(Tune.get(p) - d * want) < 1e-3,
										`{mode}.{s.key} step {i}: {p} = {Tune.get(p)}, want {d * want}`
									)
								end
							end
						end
					end
				end
			end
			Tune.resetAll()
		end
	)

	test(
		"T-135 s2: the readout — a straight spike lands IN on side B, a steep up one OUT, a -75 one in the net",
		function()
			local straight =
				BallPhysicsEditorModel.summary(flightOf("Spike"), BallPhysicsEdit.contact("Spike"))
			expect.equal(straight.side, "B")
			expect.equal(straight.inCourt, true)
			expect.truthy(straight.time > 0 and straight.distance > 10 and straight.speed > 50, "numbers")
			expect.truthy(straight.speedLeft > 0 and straight.speedLeft < 1, "drag slows it")
			expect.truthy(string.find(straight.text, "IN", 1, true) ~= nil, straight.text)
			local up =
				BallPhysicsEditorModel.summary(flightOf("Spike", 0, 30), BallPhysicsEdit.contact("Spike"))
			expect.equal(up.inCourt, false)
			expect.truthy(string.find(up.text, "OUT", 1, true) ~= nil, up.text)
			local net =
				BallPhysicsEditorModel.summary(flightOf("Spike", 0, -75), BallPhysicsEdit.contact("Spike"))
			expect.equal(net.side, "A")
			expect.truthy(table.find(net.events, "net") ~= nil, "net event")
			expect.truthy(string.find(net.text, "net", 1, true) ~= nil, net.text)
			for _, mode in MODES do
				local f = flightOf(mode)
				local s = BallPhysicsEditorModel.summary(f, BallPhysicsEdit.contact(mode))
				expect.truthy(math.abs(s.time - f.landTime) < 1e-9, `{mode} time = landTime`)
			end
		end
	)

	test(
		"T-153: the editor's light vs full receive peak at two heights (T-156's Tap / Full lines and the peak handle)",
		function()
			local contact = BallPhysicsEdit.contact("Receive")
			local pitch = C.DefaultPitch.Receive
			local lines = BallPhysicsEditorModel.chargeLines("Receive", 0, pitch)
			local arc = TouchMath.receiveArc(pitch) -- T-242: the full apex at the editor's default pitch
			expect.near(lines.tap.apex, arc * 0.4, 1e-3, "Tap (Power bar 0) peaks 0.4 x the pitch's arc")
			expect.near(lines.full.apex, arc, 1e-3, "Full peaks the pitch's arc")
			for charge, want in { [0] = lines.tap.apex, [1] = lines.full.apex } do
				local f = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot("Receive", 0, pitch, charge))
				expect.near(
					BallPhysicsEdit.peakOf(f).Y - contact.Y,
					want,
					1e-6,
					`charge {charge}: peak handle = the line`
				)
			end
			local text = BallPhysicsEditorModel.chargeText(lines)
			local tapWant = string.format("Tap: up %.1f studs", arc * 0.4)
			local fullWant = string.format("Full: up %.1f studs", arc)
			expect.truthy(string.find(text, tapWant, 1, true) ~= nil, `{tapWant} in {text}`)
			expect.truthy(string.find(text, fullWant, 1, true) ~= nil, `{fullWant} in {text}`)
		end
	)

	test(
		"T-135 s2 / R-183: Reset mode — only changed or in-flight paths, in order; the drag queue drops them",
		function()
			for _, mode in MODES do
				local paths = BallPhysicsEdit.resetPaths(mode)
				local never = function()
					return false
				end
				local always = function()
					return true
				end
				expect.equal(
					#BallPhysicsEditorModel.resetRequests(paths, never, never),
					0,
					`{mode} nothing changed`
				)
				expect.equal(
					#BallPhysicsEditorModel.resetRequests(paths, always, never),
					#paths,
					`{mode} every path once`
				)
				expect.equal(
					#BallPhysicsEditorModel.resetRequests(paths, never, always),
					#paths,
					`{mode} in flight`
				)
			end
			local r = BallPhysicsEditorModel.resetRequests({ "a", "b", "c", "d", "e" }, function(p)
				return p == "a" or p == "d"
			end, function(p)
				return p == "c"
			end)
			expect.equal(#r, 3)
			expect.equal(r[1].reset, "a")
			expect.equal(r[2].reset, "c")
			expect.equal(r[3].reset, "d")
			local left = BallPhysicsEditorModel.dropPaths(
				{ { path = "a", value = 1 }, { path = "x", value = 2 }, { path = "c", value = 3 } },
				{ "a", "c" }
			)
			expect.equal(#left, 1)
			expect.equal(left[1].path, "x")
		end
	)

	test(
		"T-135 s2 wiring: owner tile + camera tool + layout count; TuneRequest only; access + Studio-only bridge",
		function()
			expect.truthy(OwnerMenuModel.isChoice(OwnerMenuModel.TOOLS, "BallPhysics"), "Tools tile")
			expect.equal(OwnerMenuModel.CAMERA_TOOLS.BallPhysics, true)
			expect.truthy(OwnerMenuModel.TOOL_INFO.BallPhysics ~= nil, "tile description")
			expect.equal(OwnerWindowLayout.TOOL_TILES, #OwnerMenuModel.TOOLS)
			local src = fs.readFile(CONTROLLER)
			local remotes = {}
			for name in string.gmatch(src, "Net%.(%w+)%(%)") do
				remotes[name] = true
			end
			expect.equal(next(remotes), "TuneRequest")
			expect.equal(next(remotes, "TuneRequest"), nil, "no other remote")
			expect.truthy(
				string.find(
					src,
					"Tune.canEdit(RunService:IsStudio(), Config.Debug.AllowLiveTuning, isOwner)",
					1,
					true
				) ~= nil
			)
			expect.truthy(string.find(src, "OwnerMenuModel.isOwner(", 1, true) ~= nil)
			local bridgeAt = string.find(src, "local function bridge()", 1, true) :: number
			local guardAt = string.find(src, "if not RunService:IsStudio() then", bridgeAt, true) :: number
			expect.truthy(guardAt and guardAt - bridgeAt < 60, "the debug bridge is Studio-only")
			local menu = fs.readFile("src/client/Controllers/OwnerMenuController.luau")
			expect.truthy(
				string.find(menu, 'name == "BallPhysics"', 1, true) ~= nil,
				"owner menu routes the tile"
			)
		end
	)
end

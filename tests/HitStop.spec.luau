--!strict
-- T-162: hit-stop (shared/HitStop) and the camera kick (CameraMath.kick). Rows: the hold lasts Anim.HitStopFrames / 60 s
-- at any frame rate and any shot clock rate, the shot resumes where it held (no pop, no skipped keys, finishes exactly
-- one hold later), a touchdown cuts it, it starts at the hitting hand's contact, 0 frames = off; the camera kick is a
-- rotation only, scales with the charge, eases out over Kick.Decay and is off with the setting; the ball / sim / server
-- never see either (source rows; plus sim --same IDENTICAL in STATUS); BodyAnimator / ActionController wiring.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-03):
--   (m1) HitStop.warp returns e after the hold (no `- (stopEnd - a)`): row 2 "resumes at the contact key" fails (the
--        shot jumps a hold ahead).
--   (m2) HitStop.warp / holding with the hold in shot-clock seconds (`a + stop.len * k`): row 2 fails at k 0.5 / 2.
--   (m3) HitStop.frame ignoring `airborne` (no cut): row 3 fails.
--   (m4) HitStop.contactAt returning keys[2].t for every shot: row 4 fails (Spike 0.1, not the hand's 0.081).
--   (m5) CameraMath.kick with a translation (CFrame.new(0, 0.1, 0) * ...): row 6 "position unchanged" fails.
--   (m6) BodyAnimator's stepCharacter without the hitStopHolds call: row 8 fails (source row).

local fs = require("@lune/fs")

local CameraMath = require("../src/shared/CameraMath")
local Config = require("../src/shared/Config")
local HitStop = require("../src/shared/HitStop")
local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

local ONE_SHOTS = Config.Anim.OneShots :: any
local FRAMES = Config.Anim.HitStopFrames :: number
local LEN = FRAMES / (Config.Anim.HitStop.FrameRate :: number)

-- The spike's fast-arm speeds at the default Tune (BodyAnimator's fastSpeeds).
local function spikeSpeeds(speed: number): { [string]: number }
	local out: { [string]: number } = {}
	for name in ONE_SHOTS.Spike.FastJoints do
		out[name] = speed
	end
	return out
end

-- Plays a stop at a frame rate as BodyAnimator does: returns the frames (e, action, shown shot clock in def seconds).
type Frame = { e: number, action: string, shown: number }
local function play(at: number, k: number, fps: number, phase: number, landAt: number?): { Frame }
	local stop = HitStop.new(at, FRAMES)
	local out: { Frame } = {}
	local shown = 0
	local dt = 1 / fps
	local e = phase * dt
	while e < 1 do
		local airborne = landAt == nil or e < landAt
		local action = HitStop.frame(stop, e, k, airborne)
		if action ~= "hold" then
			shown = HitStop.warp(e, stop, k) * k
		end
		table.insert(out, { e = e, action = action, shown = shown })
		e += dt
	end
	return out
end

local function readAll(dir: string, into: { [string]: string })
	for _, name in fs.readDir(dir) do
		local path = dir .. "/" .. name
		if fs.isDir(path) then
			readAll(path, into)
		elseif string.sub(name, -5) == ".luau" then
			into[path] = fs.readFile(path)
		end
	end
end

return function(test)
	test(
		"T-162 row 1: the hold is Anim.HitStopFrames / 60 s; 0 frames = off; Spike and BlockPress hold, others don't",
		function()
			expect.equal(FRAMES, 3, "default 3 frames (spec)")
			expect.near(HitStop.length(3), 0.05, 1e-12)
			expect.near(HitStop.length(-1), 0, 1e-12)
			expect.equal(HitStop.new(0.1, 0), nil, "0 frames: no stop")
			local stop = HitStop.new(0.1, 3) :: HitStop.Stop
			expect.near(stop.at, 0.1, 1e-12)
			expect.near(stop.len, 0.05, 1e-12)
			expect.truthy(HitStop.holdsOn("Spike") and HitStop.holdsOn("BlockPress"), "spike / block hold")
			for _, name in { "Feint", "Set", "BackSet", "Receive", "Landing", "Takeoff", "SplitStep" } do
				expect.truthy(not HitStop.holdsOn(name), `{name} doesn't hold`)
			end
			expect.equal(HitStop.warp(0.3, nil, 1), 0.3, "no stop: the clock as-is")
			expect.equal(HitStop.frame(nil, 0.3, 1, true), "run")
		end
	)

	test(
		"T-162 row 2: frame-rate independent hold; the shot resumes at its contact key and ends one hold later",
		function()
			local at = 0.0813
			local lines = {}
			for _, k in { 1, 0.5, 2 } do
				for _, fps in { 30, 60, 75, 144, 240 } do
					for _, phase in { 0, 0.37, 0.91 } do
						local frames = play(at, k, fps, phase, nil)
						local dt = 1 / fps
						local a = at / k
						local writeAt: number?, runAt: number? = nil, nil
						local holds, prevShown = 0, -1
						for _, f in frames do
							-- the shown clock never runs backwards and never jumps more than one frame of motion
							expect.truthy(f.shown >= prevShown - 1e-12, `k {k} fps {fps}: clock monotone`)
							if prevShown >= 0 then
								expect.truthy(
									f.shown - prevShown <= dt * k + 1e-9,
									`k {k} fps {fps} phase {phase}: no jump at e {f.e} ({f.shown - prevShown})`
								)
							end
							prevShown = f.shown
							if f.action == "write" then
								expect.equal(writeAt, nil, "one write")
								writeAt = f.e
								expect.near(f.shown, at, 1e-9, "the written pose = the contact key")
							elseif f.action == "hold" then
								holds += 1
								expect.near(f.shown, at, 1e-9, "held at the contact key")
							elseif writeAt and not runAt then
								runAt = f.e
							end
							-- after the hold the clock is exactly one hold behind real time
							if f.e >= a + LEN then
								expect.near(f.shown, (f.e - LEN) * k, 1e-9, `k {k} fps {fps}: one hold late`)
							elseif f.e < a then
								expect.near(f.shown, f.e * k, 1e-9, "before the hold: real time")
							end
						end
						local w, r = writeAt :: number, runAt :: number
						expect.truthy(
							w ~= nil and r ~= nil,
							`k {k} fps {fps} phase {phase}: write and resume`
						)
						expect.truthy(
							w >= a - 1e-12 and w < a + dt,
							"the write is the first frame at the contact"
						)
						local held = r - w
						expect.truthy(
							math.abs(held - LEN) <= dt + 1e-9,
							`k {k} fps {fps} phase {phase}: held {held} s vs {LEN} (+- one frame {dt})`
						)
						if k == 1 and phase == 0 then
							table.insert(lines, string.format("%d fps %.4f s (%d holds)", fps, held, holds))
						end
					end
				end
			end
			print("[T-162] hold length: " .. table.concat(lines, ", "))
		end
	)

	test(
		"T-162 row 3: a touchdown inside the hold ends it at once and the shot runs on from the contact",
		function()
			local at = 0.06
			local frames = play(at, 1, 60, 0.5, at + 0.02)
			local cut = false
			for i, f in frames do
				if f.e >= at + 0.02 then
					expect.truthy(f.action == "run", `after the touchdown: run ({f.action} at {f.e})`)
					if not cut then
						cut = true
						local prev = frames[i - 1]
						expect.truthy(f.shown - prev.shown <= 1 / 60 + 1e-9, "no jump at the cut")
					end
				end
			end
			expect.truthy(cut, "the touchdown frame was reached")
			local stop = HitStop.new(at, FRAMES) :: HitStop.Stop
			expect.equal(HitStop.frame(stop, at + 0.01, 1, false), "run", "grounded inside the hold: run")
			expect.near(stop.cut :: number, at + 0.01, 1e-12, "cut recorded")
			expect.near(HitStop.warp(at + 0.01, stop, 1), at, 1e-12)
			expect.near(HitStop.warp(at + 0.2, stop, 1), at + 0.2 - 0.01, 1e-12, "only the held part is lost")
			expect.equal(HitStop.frame(stop, at + 0.02, 1, true), "run", "a cut hold never comes back")
		end
	)

	test("T-162 row 4: the hold starts when the hitting hand reaches the contact key", function()
		-- the spike's fast arm (T-078): shoulder 0.03 / 2.5 + 0.09 / 2.5 = 0.048, elbow 0.024 + 0.024 = 0.048 -> ties ->
		-- + 1 frame, wrist 0.036 + 0.02 = 0.056 -> before the elbow -> + 1 frame: 0.048 + 2 / 60
		local speed = Config.Anim.SpikeArmSpeed :: number
		expect.equal(speed, 2.5, "the row's arithmetic assumes the T-078 default")
		local spike = HitStop.contactAt(ONE_SHOTS.Spike, spikeSpeeds(speed))
		expect.near(spike, 0.048 + 2 * PoseMath.FastTieFrame, 1e-9, "spike: the wrist's arrival")
		expect.truthy(spike < ONE_SHOTS.Spike.Keys[2].t, "before the trunk's contact key (the whip leads)")
		-- arm speed 1 (no fast joints): the wrist's own window end
		expect.near(
			HitStop.contactAt(ONE_SHOTS.Spike, spikeSpeeds(1)),
			ONE_SHOTS.Spike.Ends.RightWrist,
			1e-12
		)
		expect.near(HitStop.contactAt(ONE_SHOTS.BlockPress, nil), 0.06, 1e-12, "block: the press key")
		print(string.format("[T-162] contact: spike %.4f s, block press %.4f s", spike, 0.06))
	end)

	test("T-162 row 5: the camera kick scales with the charge and eases out over Kick.Decay", function()
		local kick = Config.Camera.Kick :: any
		expect.near(kick.Decay, 0.12, 1e-12, "spec ~0.12 s")
		local function angles(cf: CFrame): (number, number)
			local look, right = cf.LookVector, cf.RightVector
			return math.deg(math.asin(look.Y)), math.deg(math.asin(right.Y))
		end
		local p1, r1 = angles(CameraMath.kick(0, 1, true))
		expect.near(p1, -kick.PitchDeg, 1e-6, "full pitch (down) at charge 1")
		-- YXZ order: the pitch tips the right vector's lift by cos(pitch)
		local wantRoll =
			math.deg(math.asin(math.sin(math.rad(kick.RollDeg)) * math.cos(math.rad(kick.PitchDeg))))
		expect.near(math.abs(r1), wantRoll, 1e-6, "full roll at charge 1")
		local ph = angles(CameraMath.kick(0, 0.5, true))
		expect.near(ph, -kick.PitchDeg / 2, 1e-6, "half at charge 0.5")
		expect.near((angles(CameraMath.kick(0, 0, true))), 0, 1e-9, "charge 0: none")
		local last = math.huge
		for i = 0, 12 do
			local age = i * 0.01
			local p = math.abs((angles(CameraMath.kick(age, 1, true))))
			expect.truthy(p <= last + 1e-12, `eases out (age {age})`)
			expect.near(p, kick.PitchDeg * (1 - age / kick.Decay) ^ 2, 1e-6, `(1 - age / Decay)^2 at {age}`)
			last = p
		end
		for _, age in { 0.12, 0.2, -0.01 } do
			expect.truthy(CameraMath.kick(age, 1, true) == CFrame.identity, `none at age {age}`)
		end
		expect.truthy(CameraMath.kick(0, 1, false) == CFrame.identity, "setting off: none")
		-- T-189 part C: the on/off became the Screen effects slider (default 100 %); kick(charge x scale, scale > 0)
		expect.equal((Config.Settings.Defaults :: any).CameraKick, nil, "CameraKick replaced")
		expect.equal(Config.Settings.Defaults.ScreenEffects, 100, "a player setting, default 100 %")
	end)

	test("T-162 row 6: the kick is a rotation only (the camera never moves, the aim angles stay)", function()
		local cam = CFrame.new(3, 7, -2) * CameraMath.rotation(30, -10)
		for _, age in { 0, 0.03, 0.09 } do
			local kicked = cam * CameraMath.kick(age, 1, true)
			expect.vecNear(kicked.Position, cam.Position, 1e-9, `position unchanged at {age}`)
		end
		local k = CameraMath.kick(0, 1, true)
		expect.vecNear(k.Position, Vector3.zero, 1e-12, "no translation")
		-- the controller's aim is its yaw / pitch (CameraMath.gameplayLook with LockMouse), not the drawn camera
		local src = fs.readFile("src/client/Controllers/CameraController.luau")
		local kickUse = string.find(src, "table.insert(effects, CameraMath.kick(", 1, true) -- T-189 part C: composed
		expect.truthy(kickUse ~= nil, "applied as a post-multiplied rotation on the drawn camera")
		local _, yawWrites = string.gsub(src, "\n%s*yaw = ", "")
		local fnStart = string.find(src, "function CameraController:Kick(", 1, true) :: number
		local fnEnd = string.find(src, "\nend\n", fnStart, true) :: number
		local body = string.sub(src, fnStart, fnEnd)
		expect.truthy(
			not string.find(body, "yaw", 1, true) and not string.find(body, "pitch", 1, true),
			"Kick() doesn't touch the aim angles"
		)
		expect.truthy(yawWrites > 0, "sanity: yaw is written elsewhere")
	end)

	test("T-162 row 7: the ball, the sim and the server never see the hit-stop or the kick", function()
		local files: { [string]: string } = {}
		readAll("src", files)
		local users: { string } = {}
		for path, src in files do
			if string.find(src, "HitStop", 1, true) or string.find(src, "HitStopFrames", 1, true) then
				table.insert(users, path)
			end
		end
		table.sort(users)
		for _, path in users do
			local ok = path == "src/shared/HitStop.luau"
				or path == "src/shared/Config.luau"
				or path == "src/shared/TuneList.luau"
				or path == "src/client/Controllers/BodyAnimator.luau"
				or path == "src/shared/JointWriter.luau" -- R-227: BodyAnimator's joint writer (the release cap)
			expect.truthy(ok, `only the animator uses HitStop ({path})`)
		end
		local kickUsers: { string } = {}
		for path, src in files do
			if
				string.find(src, "CameraMath.kick(", 1, true)
				or string.find(src, "CameraController:Kick(", 1, true)
			then
				table.insert(kickUsers, path)
			end
		end
		table.sort(kickUsers)
		for _, path in kickUsers do
			expect.truthy(
				path == "src/client/Controllers/CameraController.luau"
					or path == "src/client/Controllers/ActionController.luau"
					or path == "src/shared/CameraMath.luau",
				`only the local camera kicks ({path})`
			)
		end
		-- HitStop reads nothing of the ball / the net / the server
		local hs = files["src/shared/HitStop.luau"]
		for _, word in { "BallSim", "Net", "TouchService", "Workspace", "game:" } do
			expect.truthy(not string.find(hs, word, 1, true), `HitStop doesn't touch {word}`)
		end
	end)

	test("T-162 row 8: BodyAnimator / ActionController wiring", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function at(needle: string): number
			local i = string.find(src, needle, 1, true)
			expect.truthy(i ~= nil, `BodyAnimator has {needle}`)
			return i :: number
		end
		-- the shot's clock is the warped one
		at("local t = HitStop.warp(now - shot.start, shot.stop, clockRate(shot)) * (shot.speed or 1)")
		-- the hold is decided after the take-off / landing edges, before any pose work, and keeps the joints
		local fn = at("local function stepCharacter(")
		local edges = string.find(src, "PoseMath.jumpEdgeStep(", fn, true) :: number
		local holds = string.find(src, "local held, heldAtTouch = hitStopHolds(st, now, airborne)", fn, true) -- R-227
		expect.truthy(holds ~= nil, "stepCharacter calls hitStopHolds")
		local holdsAt = holds :: number
		local netPose = string.find(src, 'local netPose, charge = "None", 0', fn, true) :: number
		expect.truthy(edges < holdsAt and holdsAt < netPose, "edges -> hit-stop -> pose")
		local after = string.sub(src, holdsAt, holdsAt + 120)
		expect.truthy(string.find(after, "holdJoints(st)", 1, true) ~= nil, "holds the written joints")
		-- the stop goes on Spike / BlockPress at their start, but our own swing waits for its touch
		at("if not ownSpike and not pre then") -- T-202 part 2c item 6: a pre-started receive arms its hold at the touch
		at('startOneShot(st, name, nil, name == "Spike", frames)') -- T-188 part C: + the own press's hold
		at("ActionController.SpikeContact:Connect(")
		at('Tune.get("Anim.HitStopFrames")')
		local ac = fs.readFile("src/client/Controllers/ActionController.luau")
		local fire = string.find(ac, "local function fireSpike(", 1, true) :: number
		local fireEnd = string.find(ac, "\nend\n", fire, true) :: number
		local body = string.sub(ac, fire, fireEnd)
		local feintGate = string.find(body, "if not feint then", 1, true)
		local signal = string.find(body, "ActionController.SpikeContact:Fire(charge)", 1, true)
		local kick = string.find(body, "CameraController:Kick(charge)", 1, true)
		local send = string.find(body, "sendTouch(payload)", 1, true)
		expect.truthy(
			feintGate and signal and kick and send,
			"fireSpike: send, then (not a feint) signal + kick"
		)
		expect.truthy(
			(send :: number) < (feintGate :: number) and (feintGate :: number) < (signal :: number),
			"order"
		)
	end)
	-- T-188 part C. Mutations (seen failing, then reverted; 2026-12-05): (g1) HitStop.frame ignoring `ground` (a
	-- touchdown always cuts): the grounded row gets "run" on frame 1; (g2) HitStop.resize resizing a written stop: the
	-- "written keeps its length" row fails.
	test("T-188 part C: a grounded hold isn't cut by the floor; resize before the write only", function()
		local g = HitStop.new(0.1, 3, true) :: HitStop.Stop
		expect.equal(HitStop.frame(g, 0.1, 1, false), "write", "grounded: the hold starts on the floor")
		expect.equal(HitStop.frame(g, 0.12, 1, false), "hold", "grounded: still held")
		expect.equal(HitStop.frame(g, 0.1 + 3 / 60 + 1e-6, 1, false), "run", "ends after 3 frames")
		local air = HitStop.new(0.1, 3) :: HitStop.Stop
		expect.equal(HitStop.frame(air, 0.1, 1, false), "run", "T-162: a touchdown still cuts an air hold")
		local r = HitStop.new(0.1, 3) :: HitStop.Stop
		local r2 = HitStop.resize(r, 6) :: HitStop.Stop
		expect.near(r2.len, 6 / 60, 1e-9, "resized before the write")
		expect.equal(HitStop.resize(HitStop.new(0.1, 3), 0), nil, "resize to 0: no hold")
		HitStop.frame(r2, 0.1, 1, true)
		expect.near((HitStop.resize(r2, 1) :: HitStop.Stop).len, 6 / 60, 1e-9, "written keeps its length")
		expect.equal(HitStop.resize(nil, 4), nil, "nil stays nil")
	end)
end

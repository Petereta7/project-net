--!strict
-- T-111 part 1 item 2: HitboxEdit's face / move drags, checked against TouchMath's own boxes (the hit test's shape).

local Config = require("../src/shared/Config")
local HitboxEdit = require("../src/shared/HitboxEdit")
local HitboxEditorModel = require("../src/shared/HitboxEditorModel")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local ROOTS = {
	CFrame.new(0, 3, 0),
	CFrame.new(3, 3, -2) * CFrame.Angles(0, 0.7, 0),
}

local BOXES = { "Receive", "Set", "Block", "Dive" }
local AXES: { HitboxEdit.Axis } = { "X", "Y", "Z" }

-- TouchMath's box for `name` with `values` live.
local function boxOf(name: string, values: { [string]: number }, root: CFrame): (CFrame, Vector3)
	return Tune.withOverrides(values, function()
		if name == "Receive" then
			return TouchMath.receiveBox(root, 1)
		elseif name == "Set" then
			return TouchMath.setBox(root, 1)
		elseif name == "Block" then
			return TouchMath.blockBox(root, 1)
		end
		return TouchMath.diveBox(root, 1)
	end)
end

local function axisVec(cf: CFrame, axis: string): Vector3
	if axis == "X" then
		return cf.RightVector
	elseif axis == "Y" then
		return cf.UpVector
	end
	return cf.LookVector -- the front face
end

local function sizeOn(size: Vector3, axis: string): number
	return if axis == "X" then size.X elseif axis == "Y" then size.Y else size.Z
end

local function faceCentre(cf: CFrame, size: Vector3, axis: string, sign: number): Vector3
	return cf.Position + axisVec(cf, axis) * (sign * sizeOn(size, axis) / 2)
end

local function tilted(name: string, axis: string): boolean
	return name == "Receive" and axis ~= "X"
end

local function near(a: Vector3, b: Vector3, tol: number, msg: string)
	expect.truthy((a - b).Magnitude <= tol, `{msg}: off by {(a - b).Magnitude}`)
end

local function apply(changes: { HitboxEdit.Change })
	for _, ch in changes do
		Tune.set(ch.path, ch.value)
	end
end

return function(test)
	test(
		"face drag: the opposite face stays, the dragged face moves d, size on that axis changes d",
		function()
			for _, name in BOXES do
				local start = HitboxEdit.read(name)
				for _, axis in AXES do
					for _, sign in { 1, -1 } do
						for _, delta in { 1, 0.3, -0.5, 2.6 } do
							local r = HitboxEdit.faceDrag(start, axis, sign, delta)
							local tag = `{name} {axis}{sign > 0 and "+" or "-"} {delta}`
							expect.truthy(
								math.abs(r.delta - HitboxEdit.STEP * 2 * math.round(delta / 0.1)) < 1e-9,
								`{tag} snap`
							)
							for _, root in ROOTS do
								local cf0, s0 = boxOf(name, start.values, root)
								local cf1, s1 = boxOf(name, r.box.values, root)
								-- T-244: 4e-6 = Vector3's float32 rounding on the new receive box (offset centre, 1.35e-6 seen; was 1e-6)
								local tol = if tilted(name, axis) then r.residual + 4e-6 else 4e-6
								near(
									faceCentre(cf1, s1, axis, -sign),
									faceCentre(cf0, s0, axis, -sign),
									tol,
									`{tag} opposite`
								)
								near(
									faceCentre(cf1, s1, axis, sign),
									faceCentre(cf0, s0, axis, sign) + axisVec(cf0, axis) * (sign * r.delta),
									tol,
									`{tag} dragged face`
								)
								for _, other in AXES do
									local want = sizeOn(s0, other) + (if other == axis then r.delta else 0)
									expect.truthy(
										math.abs(sizeOn(s1, other) - want) < 1e-6,
										`{tag} size {other}`
									)
								end
							end
							if tilted(name, axis) then
								expect.truthy(
									r.residual <= HitboxEdit.STEP * 0.71,
									`{tag} residual {r.residual}`
								)
							else
								expect.equal(r.residual, 0, `{tag} residual`)
							end
						end
					end
				end
			end
		end
	)

	test("face drag on the sphere (Spike) grows the one radius by d, centre fixed, on every face", function()
		local start = HitboxEdit.read("Spike")
		for _, axis in AXES do
			for _, sign in { 1, -1 } do
				local r = HitboxEdit.faceDrag(start, axis, sign, 0.37)
				expect.equal(r.delta, 0.35, "snapped to the step")
				expect.equal(#r.changes, 1, "radius only")
				expect.equal(r.changes[1].path, "Spike.HitboxRadius", "radius key")
				local c0, rad0 = Tune.withOverrides(start.values, TouchMath.spikeHand, ROOTS[2], 1)
				local c1, rad1 = Tune.withOverrides(r.box.values, TouchMath.spikeHand, ROOTS[2], 1)
				near(c1, c0, 1e-6, "centre")
				expect.truthy(math.abs(rad1 - rad0 - 0.35) < 1e-9, "radius + d")
			end
		end
	end)

	test(
		"move drag shifts the centre along right / up / forward only; sizes unchanged; Dive's up is BoxDown",
		function()
			local root = ROOTS[2]
			local facing = TouchMath.flatUnit(root.LookVector) :: Vector3
			local dirs = { X = facing:Cross(Vector3.yAxis), Y = Vector3.yAxis, Z = facing }
			for _, name in BOXES do
				local start = HitboxEdit.read(name)
				for _, axis in AXES do
					local r = HitboxEdit.moveDrag(start, axis, -0.83)
					expect.equal(r.delta, -0.85, `{name} {axis} snap`)
					expect.equal(#r.changes, 1, `{name} {axis} one key`)
					local cf0, s0 = boxOf(name, start.values, root)
					local cf1, s1 = boxOf(name, r.box.values, root)
					near(cf1.Position, cf0.Position + dirs[axis] * -0.85, 1e-6, `{name} {axis} centre`)
					near(s1, s0, 1e-9, `{name} {axis} size`)
					near(cf1.LookVector, cf0.LookVector, 1e-6, `{name} {axis} look`)
					near(cf1.UpVector, cf0.UpVector, 1e-6, `{name} {axis} up`)
				end
			end
			local dive = HitboxEdit.moveDrag(HitboxEdit.read("Dive"), "Y", 0.5)
			expect.equal(dive.changes[1].path, "Dive.BoxDown", "Dive up key")
			expect.equal(dive.changes[1].value, Tune.get("Dive.BoxDown") - 0.5, "up 0.5 = BoxDown - 0.5")
			local spike = HitboxEdit.moveDrag(HitboxEdit.read("Spike"), "Z", 1)
			local c0 = TouchMath.spikeHand(root, 1)
			local c1 = Tune.withOverrides(spike.box.values, TouchMath.spikeHand, root, 1)
			near(c1, c0 + facing, 1e-6, "Spike forward 1")
		end
	)

	test(
		"snap: face drags on the 0.1 grid (centre on the 0.05 grid), sphere and move drags on 0.05",
		function()
			local set = HitboxEdit.read("Set")
			for _, case in { { 0.37, 0.4 }, { 0.04, 0 }, { 0.051, 0.1 }, { -0.06, -0.1 }, { 1, 1 } } do
				local r = HitboxEdit.faceDrag(set, "X", 1, case[1])
				expect.equal(r.delta, case[2], `face {case[1]}`)
				expect.equal(r.box.values["Set.BoxSide"], case[2] / 2, `face {case[1]} centre`)
			end
			expect.equal(
				#HitboxEdit.faceDrag(set, "Y", 1, 0.04).changes,
				0,
				"below half a grid step: no change"
			)
			for _, case in { { 0.37, 0.35 }, { 0.024, 0 }, { 0.026, 0.05 }, { -0.074, -0.05 } } do
				expect.equal(HitboxEdit.moveDrag(set, "Z", case[1]).delta, case[2], `move {case[1]}`)
			end
		end
	)

	test("clamp: sizes stay in [0.05, 40], offsets in +-10, and the opposite face still stays", function()
		for _, name in BOXES do
			local start = HitboxEdit.read(name)
			for _, axis in AXES do
				for _, sign in { 1, -1 } do
					for _, delta in { 100, -100 } do
						local r = HitboxEdit.faceDrag(start, axis, sign, delta)
						for path, v in r.box.values do
							local e = HitboxEditorModel.entry(path) :: any
							expect.truthy(
								v >= e.min - 1e-9 and v <= e.max + 1e-9,
								`{name} {path} = {v} in range`
							)
						end
						local size = r.box.values[HitboxEdit.sizeKey(name, axis)]
						expect.truthy(size >= 0.05 - 1e-9, `{name} {axis} size {size}`)
						if not tilted(name, axis) then
							local cf0, s0 = boxOf(name, start.values, ROOTS[1])
							local cf1, s1 = boxOf(name, r.box.values, ROOTS[1])
							near(
								faceCentre(cf1, s1, axis, -sign),
								faceCentre(cf0, s0, axis, -sign),
								1e-6,
								`{name} clamped`
							)
						end
					end
				end
			end
		end
		-- Block BoxUp (T-127: 0.2): the top face rises d while the centre rises d / 2, until BoxUp hits its max 10
		-- (d = 2 x (10 - BoxUp), T-127: 19.6), before the 40 height cap (Height + d, T-127: 26.4).
		local upMax = (HitboxEditorModel.entry("Block.BoxUp") :: any).max
		local heightMax = (HitboxEditorModel.entry("Block.Height") :: any).max
		local wantD = 2 * (upMax - Config.Block.BoxUp)
		expect.truthy(
			Config.Block.Height + wantD < heightMax,
			"the offset range is the limit, not the size cap"
		)
		local up = HitboxEdit.faceDrag(HitboxEdit.read("Block"), "Y", 1, 100)
		expect.near(up.delta, wantD, 1e-9, "limited by the offset range")
		expect.equal(up.box.values["Block.BoxUp"], upMax, "BoxUp at its max")
		expect.near(up.box.values["Block.Height"], Config.Block.Height + wantD, 1e-9, "height + d")
		-- shrinking: Block depth 1.2 -> the smallest size on the 0.1 grid above the 0.05 floor
		local thin = HitboxEdit.faceDrag(HitboxEdit.read("Block"), "Z", 1, -5)
		expect.equal(thin.box.values["Block.Depth"], 0.1, "depth floor")
		local move = HitboxEdit.moveDrag(HitboxEdit.read("Set"), "Y", 50)
		expect.equal(move.box.values["Set.BoxUp"], 10, "move clamped")
		local sphere = HitboxEdit.faceDrag(HitboxEdit.read("Spike"), "X", 1, -50)
		expect.equal(sphere.box.values["Spike.HitboxRadius"], 0.05, "radius floor")
	end)

	test("key map: each box-local axis maps to its Config keys", function()
		local sizes = {
			Receive = {
				X = "Receive.BoxSize.Width",
				Y = "Receive.BoxSize.Thickness",
				Z = "Receive.BoxSize.Length",
			},
			Set = { X = "Set.BoxSize.Width", Y = "Set.BoxSize.Height", Z = "Set.BoxSize.Depth" },
			Block = { X = "Block.Width", Y = "Block.Height", Z = "Block.Depth" },
			Dive = { X = "Dive.BoxSize.Width", Y = "Dive.BoxSize.Height", Z = "Dive.BoxSize.Length" },
			Spike = { X = "Spike.HitboxRadius", Y = "Spike.HitboxRadius", Z = "Spike.HitboxRadius" },
		}
		local offs = {
			Receive = { X = "Receive.BoxSide", Y = "Receive.BoxUp", Z = "Receive.BoxForward" },
			Set = { X = "Set.BoxSide", Y = "Set.BoxUp", Z = "Set.BoxForward" },
			Block = { X = "Block.BoxSide", Y = "Block.BoxUp", Z = "Block.BoxForward" },
			Dive = { X = "Dive.BoxSide", Y = "Dive.BoxDown", Z = "Dive.BoxForward" },
			Spike = { X = "Spike.HandSide", Y = "Spike.HandUp", Z = "Spike.HandForward" },
		}
		for name, byAxis in sizes do
			for axis, path in byAxis do
				expect.equal(HitboxEdit.sizeKey(name, axis :: any), path, `{name} {axis} size`)
				local flat = HitboxEdit.offsetKeys(name, axis :: any, nil, true)
				expect.equal(#flat, 1, `{name} {axis} one flat key`)
				expect.equal(flat[1].path, (offs :: any)[name][axis], `{name} {axis} offset`)
				expect.equal(
					flat[1].coef,
					if name == "Dive" and axis == "Y" then -1 else 1,
					`{name} {axis} coef`
				)
			end
		end
		-- the tilted receive (30 deg, front edge down): Y / Z each move Forward and Up
		expect.equal(#HitboxEdit.offsetKeys("Receive", "Y"), 2, "receive Y tilted")
		local flat0 = HitboxEdit.offsetKeys("Receive", "Z", { ["Receive.BoxTiltFromFlat"] = 0 })
		expect.equal(flat0[1].coef, 1, "tilt 0: front = forward")
		expect.truthy(math.abs(flat0[2].coef) < 1e-12, "tilt 0: no up part")
		for name, axis in { Right = "X", Left = "X", Top = "Y", Bottom = "Y", Front = "Z", Back = "Z" } do
			local a, s = HitboxEdit.face(name)
			expect.equal(a, axis, `{name} axis`)
			expect.equal(
				s,
				if name == "Right" or name == "Top" or name == "Front" then 1 else -1,
				`{name} sign`
			)
		end
		expect.equal(HitboxEdit.face("Nope"), nil, "unknown face")
	end)

	test(
		"round trip: key -> box -> drag -> key through Tune, and a drag then its reverse is bit-exact",
		function()
			Tune.resetAll()
			for _, b in HitboxEditorModel.Boxes do
				local start = HitboxEdit.read(b.name)
				local face = HitboxEdit.faceDrag(start, "Y", 1, 0.7)
				local r = HitboxEdit.moveDrag(face.box, "X", -0.45)
				expect.truthy(#face.changes >= 1 and #r.changes == 1, `{b.name} changes`)
				apply(face.changes)
				apply(r.changes)
				local again = HitboxEdit.read(b.name)
				for path, v in r.box.values do
					expect.equal(again.values[path], v, `{b.name} {path} through Tune`)
				end
				local back = HitboxEdit.moveDrag(HitboxEdit.faceDrag(again, "Y", 1, -0.7).box, "X", 0.45)
				for path, v in start.values do
					expect.equal(back.box.values[path], v, `{b.name} {path} reversed`)
				end
			end
			Tune.resetAll()
		end
	)
	test(
		"drag session: absolute-from-start updates, only changed snapped values pending, take marks them sent",
		function()
			Tune.resetAll()
			local start = HitboxEdit.read("Set")
			local s = HitboxEdit.begin("Resize", "Right", start) :: HitboxEdit.Session
			expect.truthy(s, "session")
			HitboxEdit.update(s, 1)
			local first = HitboxEdit.take(s)
			expect.equal(#first, 2, "width + side")
			expect.equal(first[1].path, "Set.BoxSize.Width")
			expect.near(first[1].value, start.values["Set.BoxSize.Width"] + 1, 1e-9, "width +1")
			expect.equal(first[2].path, "Set.BoxSide")
			expect.near(first[2].value, start.values["Set.BoxSide"] + 0.5, 1e-9, "centre +0.5")
			-- the same distance again (Handles report from the drag start): nothing new, never stacked
			HitboxEdit.update(s, 1)
			expect.equal(#HitboxEdit.take(s), 0, "no repeat")
			-- a sub-step wiggle snaps to the same value: nothing to send
			HitboxEdit.update(s, 1.04)
			expect.equal(#HitboxEdit.take(s), 0, "same snapped value")
			-- back to 0: the start values go out again
			HitboxEdit.update(s, 0)
			local back = HitboxEdit.take(s)
			expect.equal(#back, 2, "both back")
			expect.equal(back[1].value, start.values["Set.BoxSize.Width"])
			expect.equal(back[2].value, start.values["Set.BoxSide"])
			expect.equal(#HitboxEdit.take(s), 0, "take empties pending")
		end
	)

	test(
		"drag session: Move along a face normal (Left / Bottom = the other way), Dive's BoxDown sign, sphere resize",
		function()
			Tune.resetAll()
			local set = HitboxEdit.read("Set")
			local m = HitboxEdit.begin("Move", "Left", set) :: HitboxEdit.Session
			HitboxEdit.update(m, 0.5)
			local mc = HitboxEdit.take(m)
			expect.equal(#mc, 1, "move changes one key")
			expect.equal(mc[1].path, "Set.BoxSide")
			expect.near(
				mc[1].value,
				set.values["Set.BoxSide"] - 0.5,
				1e-9,
				"Left handle moves the centre left"
			)
			local dive = HitboxEdit.read("Dive")
			local d = HitboxEdit.begin("Move", "Top", dive) :: HitboxEdit.Session
			HitboxEdit.update(d, 0.25)
			local dc = HitboxEdit.take(d)
			expect.equal(dc[1].path, "Dive.BoxDown")
			expect.near(dc[1].value, dive.values["Dive.BoxDown"] - 0.25, 1e-9, "up = less BoxDown")
			local spike = HitboxEdit.read("Spike")
			for _, f in { "Right", "Left", "Top", "Bottom", "Front", "Back" } do
				local sp = HitboxEdit.begin("Resize", f, spike) :: HitboxEdit.Session
				HitboxEdit.update(sp, 0.3)
				local sc = HitboxEdit.take(sp)
				expect.equal(#sc, 1, `{f}: radius only`)
				expect.equal(sc[1].path, "Spike.HitboxRadius")
				expect.near(sc[1].value, spike.values["Spike.HitboxRadius"] + 0.3, 1e-9, `{f}: radius +0.3`)
			end
			expect.equal(HitboxEdit.begin("Resize", "Nope", set), nil, "unknown face")
			expect.equal(HitboxEdit.begin("Spin" :: any, "Top", set), nil, "unknown mode")
		end
	)
	test(
		"R-096: finish hands out the unsent last step, so the next drag starts where the user let go",
		function()
			Tune.resetAll()
			local start = HitboxEdit.read("Block")
			local h0 = start.values["Block.Height"]
			local sent = table.clone(start.values) -- the controller's `expected`: only values that went out
			local function send(changes: { HitboxEdit.Change })
				for _, ch in changes do
					sent[ch.path] = ch.value
				end
			end
			local s = HitboxEdit.begin("Resize", "Top", start) :: HitboxEdit.Session
			HitboxEdit.update(s, 0.5)
			send(HitboxEdit.take(s)) -- a due flush
			HitboxEdit.update(s, 1.0) -- the last step; released before the next flush is due
			local function get(path: string): number
				return sent[path]
			end
			-- the bug: a new session begun now reads one step behind
			expect.near(
				HitboxEdit.read("Block", get).values["Block.Height"],
				h0 + 0.5,
				1e-9,
				"sent-only start"
			)
			local last = HitboxEdit.finish(s)
			expect.equal(#last >= 1, true, "the pending step is handed out")
			send(last)
			expect.equal(#HitboxEdit.finish(s), 0, "finish empties pending")
			local nextStart = HitboxEdit.read("Block", get)
			expect.near(nextStart.values["Block.Height"], h0 + 1.0, 1e-9, "next drag starts at start + 1.0")
			local s2 = HitboxEdit.begin("Resize", "Front", nextStart) :: HitboxEdit.Session
			HitboxEdit.update(s2, 0.5)
			local c2 = HitboxEdit.finish(s2)
			for _, ch in c2 do
				expect.equal(ch.path ~= "Block.Height", true, "the second drag doesn't touch the height")
			end
			Tune.resetAll()
		end
	)
	test(
		"shapeSwitch: size carried over, centre kept, shape sent last, no-op when already that shape",
		function()
			Tune.resetAll()
			local root = CFrame.new(2, 3, -1) * CFrame.Angles(0, 0.4, 0)
			for _, b in HitboxEditorModel.Boxes do
				local name = b.name
				local values = HitboxEdit.read(name).values
				local sphereNow = values[b.shape.path] >= 0.5
				expect.equal(
					#HitboxEdit.shapeSwitch(name, sphereNow, values),
					0,
					`{name}: already that shape`
				)
				local before = Tune.withOverrides(values, function()
					return TouchMath.hitShape(name :: any, root, 1, 0)
				end)
				local changes = HitboxEdit.shapeSwitch(name, not sphereNow, values)
				expect.equal(changes[#changes].path, b.shape.path, `{name}: shape last`)
				expect.equal(changes[#changes].value, if sphereNow then 0 else 1, `{name}: shape value`)
				local after = table.clone(values)
				for _, ch in changes do
					local e = HitboxEditorModel.entry(ch.path) :: any
					expect.equal(ch.value >= e.min and ch.value <= e.max, true, `{name} {ch.path} in range`)
					after[ch.path] = ch.value
				end
				local shape = Tune.withOverrides(after, function()
					return TouchMath.hitShape(name :: any, root, 1, 0)
				end)
				expect.equal(shape.sphere, not sphereNow, `{name}: switched`)
				near(shape.centre, before.centre, 1e-6, `{name}: centre kept`)
				if sphereNow then
					local d = 2 * values[b.radius.path]
					expect.near(shape.size.X, d, 1e-9, `{name}: cube X`)
					expect.near(shape.size.Y, d, 1e-9, `{name}: cube Y`)
					expect.near(shape.size.Z, d, 1e-9, `{name}: cube Z`)
				else
					local largest = 0
					for _, row in b.sizes do
						largest = math.max(largest, values[row.path])
					end
					expect.near(
						shape.radius,
						math.round(largest / 2 / HitboxEdit.STEP) * HitboxEdit.STEP,
						1e-9,
						`{name}: radius`
					)
				end
				-- and back: the switch is reversible as a shape (sizes follow the carry-over rule, not the old box)
				local back = HitboxEdit.shapeSwitch(name, sphereNow, after)
				expect.equal(back[#back].path, b.shape.path, `{name}: back, shape last`)
			end
			-- a Box with a non-grid largest side snaps the radius onto the step grid
			local odd = HitboxEdit.read("Set").values
			-- (T-225: the largest side is the Height since the human's 4.9; was the Width)
			odd["Set.BoxSize.Height"] = 5.35
			local c = HitboxEdit.shapeSwitch("Set", true, odd)
			expect.equal(c[1].path, "Set.Radius")
			local m = c[1].value % HitboxEdit.STEP
			expect.near(
				math.min(m, HitboxEdit.STEP - m),
				0,
				1e-9,
				"on the grid (either side of a step: float mod)"
			)
			expect.equal(math.abs(c[1].value - 5.35 / 2) <= HitboxEdit.STEP / 2 + 1e-9, true, "nearest step")
			Tune.resetAll()
		end
	)
	test("botWarning: only when a hitbox's shape differs from its default", function()
		expect.equal(HitboxEditorModel.botWarning("Receive", 0), nil)
		expect.equal(HitboxEditorModel.botWarning("Receive", 1), "bots still plan with the Box")
		expect.equal(HitboxEditorModel.botWarning("Spike", 1), nil)
		expect.equal(HitboxEditorModel.botWarning("Spike", 0), "bots still plan with the Sphere")
		expect.equal(HitboxEditorModel.botWarning("Nope", 1), nil)
	end)
end

--!strict
-- T-111 part 1a: every hitbox's size and centre offset is a TUNE in the TuneList group "Hitboxes" (ranges, step 0.05),
-- and every box function (receiveBox / setBox / blockBox / diveBox / spikeHand) reads them through Tune.get, including
-- the new side offset along the horizontal facing's right. Defaults = today's Config, bit for bit (the pre-T-111
-- formulas are re-derived here from Config and compared component by component).

local BlockResolve = require("../src/shared/BlockResolve")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

-- Roots: facing +X (right = +Z), a yawed one, and one facing -Z (right = -X).
local ROOTS = {
	CFrame.lookAt(Vector3.new(-1, 5, 0), Vector3.new(0, 5, 0)),
	CFrame.new(Vector3.new(-7.3, 4.25, 3.1)) * CFrame.Angles(0, math.rad(37), 0),
	CFrame.lookAt(Vector3.new(2, 3, 4), Vector3.new(2, 3, -4)),
}
local MULTS = { 1, 1.15 }

local SIZE_KEYS = {
	"Receive.BoxSize.Width",
	"Receive.BoxSize.Thickness",
	"Receive.BoxSize.Length",
	"Set.BoxSize.Width",
	"Set.BoxSize.Height",
	"Set.BoxSize.Depth",
	"Block.Width",
	"Block.Height",
	"Block.Depth",
	"Dive.BoxSize.Width",
	"Dive.BoxSize.Height",
	"Dive.BoxSize.Length",
	"Spike.HitboxRadius",
}
local OFFSET_KEYS = {
	"Receive.BoxForward",
	"Receive.BoxUp",
	"Receive.BoxSide",
	"Set.BoxForward",
	"Set.BoxUp",
	"Set.BoxSide",
	"Block.BoxForward",
	"Block.BoxUp",
	"Block.BoxSide",
	"Dive.BoxForward",
	"Dive.BoxDown",
	"Dive.BoxSide",
	"Spike.HandForward",
	"Spike.HandUp",
	"Spike.HandSide",
}

local function entryOf(path: string): TuneList.Entry?
	for _, e in TuneList.Entries do
		if e.path == path then
			return e
		end
	end
	return nil
end

local function sameCFrame(got: CFrame, want: CFrame, label: string)
	local g, w = { got:GetComponents() }, { want:GetComponents() }
	for i = 1, 12 do
		expect.equal(g[i], w[i], `{label}: component {i}`)
	end
end

local function facingOf(root: CFrame): Vector3
	return TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
end

-- The pre-T-111 formulas, straight from Config.
local function oldReceive(root: CFrame, mult: number): (CFrame, Vector3)
	local r = Config.Receive
	local facing = facingOf(root)
	local centre = root.Position + facing * r.BoxForward + Vector3.yAxis * r.BoxUp
	local tilt = if r.BoxTiltFrontUp then r.BoxTiltFromFlat else -r.BoxTiltFromFlat
	return CFrame.new(centre, centre + facing) * CFrame.Angles(math.rad(tilt), 0, 0),
		Vector3.new(r.BoxSize.Width, r.BoxSize.Thickness, r.BoxSize.Length) * mult
end
local function oldSet(root: CFrame, mult: number): (CFrame, Vector3)
	local c = Config.Set
	local facing = facingOf(root)
	local centre = root.Position + facing * c.BoxForward + Vector3.yAxis * c.BoxUp
	return CFrame.new(centre, centre + facing),
		Vector3.new(c.BoxSize.Width, c.BoxSize.Height, c.BoxSize.Depth) * mult
end
local function oldBlock(root: CFrame, mult: number, lean: number?): (CFrame, Vector3)
	local b = Config.Block
	local facing = facingOf(root)
	local size = Vector3.new(b.Width, b.Height, b.Depth) * mult
	if lean == nil or lean == 0 then
		local centre = root.Position + Vector3.yAxis * b.BoxUp + facing * b.BoxForward
		return CFrame.new(centre, centre + facing), size
	end
	local a = math.rad(b.LeanAngle) * lean
	local right = facing:Cross(Vector3.yAxis)
	local c, s = math.cos(a), math.sin(a)
	local up = Vector3.yAxis * c + right * s
	local centre = root.Position + up * b.BoxUp + facing * b.BoxForward
	return CFrame.fromMatrix(centre, right * c - Vector3.yAxis * s, up), size
end
local function oldDive(root: CFrame, mult: number): (CFrame, Vector3)
	local d = Config.Dive
	local facing = facingOf(root)
	local centre = root.Position + facing * d.BoxForward - Vector3.yAxis * d.BoxDown
	return CFrame.new(centre, centre + facing),
		Vector3.new(d.BoxSize.Width, d.BoxSize.Height, d.BoxSize.Length) * mult
end
local function oldSpike(root: CFrame, mult: number): (Vector3, number)
	local s = Config.Spike
	return root.Position + Vector3.yAxis * s.HandUp + facingOf(root) * s.HandForward, s.HitboxRadius * mult
end

-- The box centre (or the spike sphere centre) a key belongs to, for root `root`.
local function centreFor(path: string, root: CFrame): Vector3
	local kind = string.match(path, "^[^%.]+") :: string
	if kind == "Receive" then
		return (TouchMath.receiveBox(root, 1)).Position
	elseif kind == "Set" then
		return (TouchMath.setBox(root, 1)).Position
	elseif kind == "Block" then
		return (TouchMath.blockBox(root, 1)).Position
	elseif kind == "Dive" then
		return (TouchMath.diveBox(root, 1)).Position
	end
	return (TouchMath.spikeHand(root, 1))
end

-- The world direction one stud of an offset key moves the centre.
local function axisFor(path: string, root: CFrame): Vector3
	local facing = facingOf(root)
	if string.find(path, "Forward") then
		return facing
	elseif string.find(path, "Down") then
		return -Vector3.yAxis
	elseif string.find(path, "Up") then
		return Vector3.yAxis
	end
	return facing:Cross(Vector3.yAxis)
end

return function(test)
	test(
		"the Hitboxes group lists every size and offset once: step 0.05, sizes > 0, offsets within +-10",
		function()
			expect.truthy(table.find(TuneList.Groups, "Hitboxes") ~= nil, "group listed")
			local seen: { [string]: number } = {}
			for _, e in TuneList.Entries do
				seen[e.path] = (seen[e.path] or 0) + 1
			end
			for _, path in SIZE_KEYS do
				local e = entryOf(path) :: TuneList.Entry
				expect.truthy(e ~= nil, `{path} listed`)
				expect.equal(seen[path], 1, `{path} once`)
				expect.equal(e.group, "Hitboxes", `{path} group`)
				expect.equal(e.step, 0.05, `{path} step`)
				expect.truthy(e.min > 0, `{path} min > 0`)
				local d = TuneList.defaultOf(path) :: number
				expect.truthy(d >= e.min and d <= e.max, `{path} default in range`)
			end
			for _, path in OFFSET_KEYS do
				local e = entryOf(path) :: TuneList.Entry
				expect.truthy(e ~= nil, `{path} listed`)
				expect.equal(seen[path], 1, `{path} once`)
				expect.equal(e.group, "Hitboxes", `{path} group`)
				expect.equal(e.step, 0.05, `{path} step`)
				expect.equal(e.min, -10, `{path} min`)
				expect.equal(e.max, 10, `{path} max`)
			end
			local tilt = entryOf("Receive.BoxTiltFromFlat") :: TuneList.Entry
			expect.truthy(
				tilt ~= nil and tilt.group == "Hitboxes" and tilt.step == 0.05,
				"receive tilt listed"
			)
			for _, path in
				{ "Receive.BoxSide", "Set.BoxSide", "Block.BoxSide", "Dive.BoxSide", "Spike.HandSide" }
			do
				expect.equal(TuneList.defaultOf(path), 0, `{path} default 0`)
			end
		end
	)

	test("defaults: every box is the pre-T-111 box bit for bit (roots, Zone multiplier, lean)", function()
		for ri, root in ROOTS do
			for _, mult in MULTS do
				local label = `root {ri} x{mult}`
				local box, size = TouchMath.receiveBox(root, mult)
				local wbox, wsize = oldReceive(root, mult)
				sameCFrame(box, wbox, `receive {label}`)
				expect.equal(size, wsize, `receive size {label}`)
				box, size = TouchMath.setBox(root, mult)
				wbox, wsize = oldSet(root, mult)
				sameCFrame(box, wbox, `set {label}`)
				expect.equal(size, wsize, `set size {label}`)
				for _, lean in { nil :: number?, 0, -1, 1 } do
					box, size = TouchMath.blockBox(root, mult, lean)
					wbox, wsize = oldBlock(root, mult, lean)
					sameCFrame(box, wbox, `block lean {lean} {label}`)
					expect.equal(size, wsize, `block size {label}`)
				end
				box, size = TouchMath.diveBox(root, mult)
				wbox, wsize = oldDive(root, mult)
				sameCFrame(box, wbox, `dive {label}`)
				expect.equal(size, wsize, `dive size {label}`)
				local c, r = TouchMath.spikeHand(root, mult)
				local wc, wr = oldSpike(root, mult)
				expect.equal(c, wc, `spike centre {label}`)
				expect.equal(r, wr, `spike radius {label}`)
			end
		end
	end)

	test("each size key changes only its own box extent through Tune", function()
		local root = ROOTS[2]
		-- path -> (box kind, size axis); Spike's radius is "X".
		local axisOf: { [string]: string } = {}
		for _, path in SIZE_KEYS do
			local last = string.match(path, "([^%.]+)$") :: string
			axisOf[path] = if last == "Width" or last == "HitboxRadius"
				then "X"
				elseif last == "Height" or last == "Thickness" then "Y"
				else "Z"
		end
		local function sizeVector(path: string): Vector3
			local kind = string.match(path, "^[^%.]+") :: string
			local size: Vector3
			if kind == "Receive" then
				_, size = TouchMath.receiveBox(root, 1)
			elseif kind == "Set" then
				_, size = TouchMath.setBox(root, 1)
			elseif kind == "Block" then
				_, size = TouchMath.blockBox(root, 1)
			elseif kind == "Dive" then
				_, size = TouchMath.diveBox(root, 1)
			else
				local _, r = TouchMath.spikeHand(root, 1)
				size = Vector3.new(r, r, r)
			end
			return size
		end
		local function sizeAlong(path: string): number
			local size, a = sizeVector(path), axisOf[path]
			return if a == "X" then size.X elseif a == "Y" then size.Y else size.Z
		end
		for _, path in SIZE_KEYS do
			local value = (TuneList.defaultOf(path) :: number) + 1.25
			local before = sizeVector(path)
			local centre = centreFor(path, root)
			Tune.withOverrides({ [path] = value }, function()
				expect.near(sizeAlong(path), value, 1e-5, `{path} size`)
				local after = sizeVector(path)
				for _, a in { "X", "Y", "Z" } do
					if a ~= axisOf[path] and string.find(path, "Spike") == nil then
						local pick = function(v: Vector3)
							return if a == "X" then v.X elseif a == "Y" then v.Y else v.Z
						end
						expect.equal(pick(after), pick(before), `{path} leaves {a}`)
					end
				end
				expect.vecNear(centreFor(path, root), centre, 1e-6, `{path} keeps the centre`)
			end)
			expect.equal(sizeVector(path), before, `{path} restored`)
		end
	end)

	test("each offset key moves its centre along forward / up / down / the facing's right", function()
		for ri, root in ROOTS do
			for _, path in OFFSET_KEYS do
				local before = centreFor(path, root)
				local delta = -2.35
				local value = (TuneList.defaultOf(path) :: number) + delta
				Tune.withOverrides({ [path] = value }, function()
					expect.vecNear(
						centreFor(path, root) - before,
						axisFor(path, root) * delta,
						1e-5,
						`{path} root {ri}`
					)
				end)
			end
		end
		-- Root 1 faces +X: its right is +Z (the T-109 convention: right = facing x up).
		Tune.withOverrides({ ["Set.BoxSide"] = 1 }, function()
			expect.vecNear(
				(TouchMath.setBox(ROOTS[1], 1)).Position,
				ROOTS[1].Position + Vector3.new(0, Config.Set.BoxUp, 1), -- T-225: Config (was 1.6)
				1e-6,
				"+Z"
			)
		end)
	end)

	test("a leaned block rolls the side offset with the box; the receive tilt is a TUNE", function()
		local root = ROOTS[1]
		for _, lean in { -1, 1 } do
			local box0 = TouchMath.blockBox(root, 1, lean)
			Tune.withOverrides({ ["Block.BoxSide"] = 1.5 }, function()
				local box = TouchMath.blockBox(root, 1, lean)
				expect.vecNear(
					box.Position - box0.Position,
					box0.RightVector * 1.5,
					1e-5,
					`lean {lean}: along rolled right`
				)
				sameCFrame(box - box.Position, box0 - box0.Position, `lean {lean}: same rotation`)
			end)
		end
		Tune.withOverrides({ ["Receive.BoxTiltFromFlat"] = 10 }, function()
			local want = if Config.Receive.BoxTiltFrontUp then 10 else -10
			expect.equal(TouchMath.receiveTiltDegrees(), want, "tilt")
			local box = TouchMath.receiveBox(root, 1)
			expect.near(math.deg(math.asin(box.LookVector.Y)), want, 1e-4, "box tilted")
		end)
	end)

	test("BlockResolve.reach covers a side-offset box (ball touching the far corner)", function()
		local base = BlockResolve.reach()
		Tune.withOverrides({ ["Block.BoxSide"] = -3 }, function()
			local reach = BlockResolve.reach()
			expect.truthy(
				reach - base > 2.5 and reach - base <= 3 + 1e-6,
				`grows by about |side| ({reach - base})`
			)
			-- Root at the max net distance facing along the net (+Z, right = -X): the side offset pushes the box away
			-- from the net. Every corner + the ball radius stays within the reach.
			local x = -Config.Block.MaxNetDistance
			for _, lean in { 0, -1, 1 } do
				local root = CFrame.lookAt(Vector3.new(x, 5, 0), Vector3.new(x, 5, 1))
				local box, size = TouchMath.blockBox(root, 1, lean)
				local far = 0
				for _, sx in { -1, 1 } do
					for _, sy in { -1, 1 } do
						for _, sz in { -1, 1 } do
							local corner = box:PointToWorldSpace(size / 2 * Vector3.new(sx, sy, sz))
							far = math.max(far, math.abs(corner.X))
						end
					end
				end
				expect.truthy(
					far + Config.Ball.Diameter / 2 <= reach + 1e-6,
					`lean {lean}: far {far} within reach {reach}`
				)
			end
		end)
	end)
end

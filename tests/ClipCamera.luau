--!strict
-- Test / tool helper (not a spec), T-180 part 5: the run's forward-arm measures and an offline stand-in for the
-- Studio clip-camera head-ray check, on a RigFK rig (part name -> { cf }). tools/run_fit and tests/RunCycle.spec use it.
--
-- The camera is the one parts 3 / 4 placed in Studio: the eye at hip height on the runner's near (left) side, 12°
-- ahead of square, 6.5 studs from the hips (the rig runs toward -Z, so its left is -X). headRays casts 9 x 9 rays to
-- each of the head box's two most camera-facing faces and counts those no other part's box is in the way of (Studio:
-- 162 rays). Boxes, not meshes, so read the count as relative; on part 4's keys it gave 63 / 65 / 17 / 9 where the
-- Studio session gave 62 / 64 / 13 / 8, and on the Q-140 arm scan 35 / 33 where Studio gave 34 / 31.
-- Needs the Roblox datatypes as globals (tests/run injects them; tools inject them the same way).

local RigFK = require("./RigFK")

local ClipCamera = {}

ClipCamera.DISTANCE = 6.5
ClipCamera.AHEAD = 12 -- degrees ahead of square

-- Does the segment o -> o + d (t in [0, 1]) pass through the box (cf, size)? The box is shrunk by a hair so that
-- touching faces don't count.
function ClipCamera.hitsBox(o: Vector3, d: Vector3, cf: CFrame, size: Vector3): boolean
	local lo = cf:PointToObjectSpace(o)
	local ld = cf:VectorToObjectSpace(d)
	local h = size / 2 - Vector3.new(0.005, 0.005, 0.005)
	local t0, t1 = 0, 1
	for _, axis in { { lo.X, ld.X, h.X }, { lo.Y, ld.Y, h.Y }, { lo.Z, ld.Z, h.Z } } do
		local oo, dd, hh = axis[1], axis[2], axis[3]
		if math.abs(dd) < 1e-9 then
			if oo < -hh or oo > hh then
				return false
			end
		else
			local a, b = (-hh - oo) / dd, (hh - oo) / dd
			if a > b then
				a, b = b, a
			end
			t0, t1 = math.max(t0, a), math.min(t1, b)
			if t0 > t1 then
				return false
			end
		end
	end
	return true
end

-- The clip camera's eye for a rig.
function ClipCamera.eye(rig: any): Vector3
	local hip: Vector3 = rig.LowerTorso.cf.Position
	local a = math.rad(ClipCamera.AHEAD)
	return hip + Vector3.new(-math.cos(a), 0, -math.sin(a)) * ClipCamera.DISTANCE
end

-- Head rays (of 162) from the clip camera that reach the head unblocked.
function ClipCamera.headRays(rig: any, rigName: string): number
	local eye = ClipCamera.eye(rig)
	local head: CFrame = rig.Head.cf
	local hs = RigFK.size("Head", rigName :: any)
	local faces = {}
	for _, n in
		{ Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis }
	do
		local c = head:PointToWorldSpace(n * hs / 2)
		table.insert(faces, { n = n, score = head:VectorToWorldSpace(n):Dot((eye - c).Unit) })
	end
	table.sort(faces, function(a, b)
		return a.score > b.score
	end)
	local seen = 0
	for fi = 1, 2 do
		local n: Vector3 = faces[fi].n
		local u = if math.abs(n.X) > 0.5 then Vector3.yAxis else Vector3.xAxis
		local v = n:Cross(u)
		for i = 1, 9 do
			for j = 1, 9 do
				local a, b = (i - 5) / 4 * 0.9, (j - 5) / 4 * 0.9
				local target = head:PointToWorldSpace(
					n * (hs / 2 + Vector3.one * 0.01) + u * hs / 2 * a + v * hs / 2 * b
				)
				local d = target - eye
				local blocked = false
				for part, pv in rig do
					if part ~= "Head" and part ~= "HumanoidRootPart" then
						if ClipCamera.hitsBox(eye, d, pv.cf, RigFK.size(part, rigName :: any)) then
							blocked = true
							break
						end
					end
				end
				if not blocked then
					seen += 1
				end
			end
		end
	end
	return seen
end

export type Arm = {
	elevation: number, -- degrees the upper arm points above level (- = below)
	elbowChin: number, -- studs the elbow joint sits above the chin (the head's bottom; - = below)
	elbowChest: number, -- studs the elbow joint sits above the chest (the UpperTorso's centre)
	handOut: number, -- studs the hand's centre sits out from the chest's midline on its own side (- = past the midline)
	handChest: number, -- studs the hand's centre sits above the chest
}

-- The `side` ("Left" / "Right") arm's measures.
function ClipCamera.arm(rig: any, side: string, rigName: string): Arm
	local upper: CFrame = rig[side .. "UpperArm"].cf
	local d = -upper.UpVector
	local a0 = RigFK.joint(side .. "Elbow", rigName :: any)
	local elbow = upper:PointToWorldSpace(a0)
	local chin = rig.Head.cf.Position.Y - RigFK.size("Head", rigName :: any).Y / 2
	local chest: CFrame = rig.UpperTorso.cf
	local hand: Vector3 = rig[side .. "Hand"].cf.Position
	local lateral = (hand - chest.Position):Dot(chest.RightVector)
	return {
		elevation = math.deg(math.atan2(d.Y, math.sqrt(d.X * d.X + d.Z * d.Z))),
		elbowChin = elbow.Y - chin,
		elbowChest = elbow.Y - chest.Position.Y,
		handOut = if side == "Left" then -lateral else lateral,
		handChest = hand.Y - chest.Position.Y,
	}
end

return ClipCamera

--!strict
-- T-106 offline fit of the §10.7c pancake-dive keys (lune run tools/dive_pancake_fit): for each key, starts from the
-- Config pose (or a pose in DRAFT below), nudges the pitch of the joints that set each §10.7c column until the
-- world-segment angles (tests/DiveAngles) sit on the targets, then sets Root Y so the lowest part touches the floor.
-- Prints the fitted pitches, the angles vs the targets and each part's lowest point. Copy the values into Config by
-- hand. `lune run tools/dive_pancake_fit check` only measures Config (no fitting). Not part of the game build.

local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local DiveAngles = require("../tests/DiveAngles")
local DiveSample = require("../tests/DiveSample")
local RigFK = require("../tests/RigFK")

local checkOnly = process.args[1] == "check"

-- A-068: the keys inside the kick-hip exception window (KickRise .. recovery start) clamp the kick hip (RightHip, the
-- unmirrored sheet) at PoseMath.DIVE_KICK_HIP_EXT_MAX instead of -30, as BodyAnimator plays them.
local KICK: { [string]: string } = {}
for _, k in PoseMath.diveKeys(DiveSample.TOTAL, Config.Anim.DivePhases) do
	local hip = PoseMath.diveKickHip(k.t, DiveSample.TOTAL, Config.Anim.DivePhases, false)
	if hip then
		KICK[k.pose] = hip
	end
end

-- column -> joint whose pitch moves it, and the sign (knees bend negative in R15).
local DRIVE = {
	trunk = { "Root", 1 },
	reachShoulder = { "RightShoulder", 1 },
	reachElbow = { "RightElbow", 1 },
	supportShoulder = { "LeftShoulder", 1 },
	supportElbow = { "LeftElbow", 1 },
	stepHip = { "LeftHip", 1 },
	stepKnee = { "LeftKnee", -1 },
	kickHip = { "RightHip", 1 },
	kickKnee = { "RightKnee", -1 },
}

local PARTS = {
	"Head",
	"UpperTorso",
	"LowerTorso",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
}

local function copy(p: PoseMath.Pose): PoseMath.Pose
	local out: PoseMath.Pose = {}
	for k, v in p do
		out[k] = table.clone(v)
	end
	return out
end

local function lowestPart(p: PoseMath.Pose, kickHip: string?): (number, string)
	local rig = RigFK.fk(p, nil, "T062", kickHip)
	local m, who = math.huge, ""
	for _, name in PARTS do
		local y = DiveSample.lowest(rig[name])
		if y < m then
			m, who = y, name
		end
	end
	return m, who
end

-- Floor rules per key (§10.7c / T-106): from Contact on the reach hand is on the floor; from Land on the chest is; from
-- Slide on the hips are too. Values = the highest the part's lowest point may sit (studs above the floor).
local FLOOR = {
	DiveContact = { RightHand = 0.08 },
	DiveContactHold = { RightHand = 0.08 }, -- T-186 part C slice 2: the moving hold keeps the hand down
	-- Q-030: R15 arms are as deep as the torso, so while the support arm absorbs (bent under the chest) the chest can't
	-- reach the floor; it lands as the arm comes back along the body (Slide).
	-- (tools scan: >= 0.46 below the chest at Land within +-12 of 42 / 70, >= 0.16 at Slide); the chest lands as the arm
	-- comes back along the body, on the floor by KickPeak.
	DiveLand = { RightHand = 0.08, UpperTorso = 0.55 },
	DiveSlide = { RightHand = 0.08, UpperTorso = 0.2, LowerTorso = 0.25 },
	DiveKickPeak = { RightHand = 0.08, UpperTorso = 0.02, LowerTorso = 0.04 },
} :: { [string]: { [string]: number } }

-- Inner fit: joint pitches so each column sits on `goal` (clamped to §8), then Root Y so the lowest part touches.
-- Free axes the search may also move (joint, axis, min, max): the reach wrist (hand flat on the floor).
-- The waist arch and the support arm's roll / yaw are set by hand in Config (a smooth progression key to key; a free
-- search made the support arm jump between keys).
local FREE = {
	{ "RightWrist", "pitch", -60, 20 },
}

-- Joints whose pitch the fit leaves as Config has it, per key (hand-set for a smooth path between keys: a support elbow
-- driven to its column flipped 120 -> 30 between Land and Slide).
local PIN = {
	DiveContact = { LeftElbow = true },
	DiveLand = { LeftElbow = true },
} :: { [string]: { [string]: boolean } }

local function solve(
	name: string,
	base: PoseMath.Pose,
	goal: { [string]: number },
	free: { number }
): PoseMath.Pose
	local pins = PIN[name] or {}
	local kick = KICK[name]
	local p = copy(base)
	for i, f in FREE do
		local jp = p[f[1]] or {}
		p[f[1]] = jp;
		(jp :: any)[f[2]] = free[i]
	end
	for _ = 1, 30 do
		local a = DiveAngles.ofPose(p, nil, nil, kick)
		for col, drive in DRIVE do
			local joint, sign = drive[1], drive[2]
			if pins[joint] then
				continue
			end
			local err = goal[col] - (a :: any)[col]
			local jp = p[joint] or {}
			p[joint] = jp
			jp.pitch = (jp.pitch or 0) + sign * err * 0.8
			jp.pitch = PoseMath.clampJoint(joint, jp, nil, kick).pitch
			if joint == "RightElbow" or joint == "LeftElbow" then
				jp.pitch = math.max(jp.pitch :: number, 2) -- never parked on the clamp (a frozen elbow)
			end
		end
	end
	for _, jp in p do
		if jp.pitch then
			jp.pitch = math.floor(jp.pitch * 2 + 0.5) / 2
		end
	end
	local root = p.Root
	local off = root.offset or Vector3.zero
	root.offset = Vector3.new(off.X, 0, off.Z)
	local low = lowestPart(p, kick)
	root.offset = Vector3.new(off.X, math.floor(-low * 1000 + 0.5) / 1000, off.Z)
	return p
end

local function cost(name: string, p: PoseMath.Pose, _delta: { [string]: number }): number
	local target = DiveAngles.TARGETS[name] :: any
	local kick = KICK[name]
	local a = DiveAngles.ofPose(p, nil, nil, kick) :: any
	local c = 0
	for _, col in DiveAngles.COLUMNS do
		local off = a[col] - target[col]
		c += (off / 8) ^ 2
		-- Q-030 / A-068: the kick hip on its extension clamp is the best the rig can do; don't trade other columns for it
		local hipMin = if kick then PoseMath.DIVE_KICK_HIP_EXT_MAX else PoseMath.Limits.RightHip.pitch.min
		local clamped = col == "kickHip" and ((p.RightHip or {}).pitch or 0) <= hipMin + 0.1
		if math.abs(off) > 10 and not clamped then
			c += 50 * (math.abs(off) - 10) ^ 2
		end
	end
	local rules = FLOOR[name]
	if rules then
		local rig = RigFK.fk(p, nil, "T062", kick)
		for part, top in rules do
			local y = DiveSample.lowest(rig[part])
			if y > top then
				c += 2000 * (y - top) ^ 2
			end
		end
	end
	return c
end

local function fit(name: string): PoseMath.Pose
	local base = copy(PoseMath.expand(Config.Anim.Poses[name]))
	if checkOnly then
		return base
	end
	local target = DiveAngles.TARGETS[name] :: any
	local delta: { [string]: number } = {}
	for _, col in DiveAngles.COLUMNS do
		delta[col] = 0
	end
	local free: { number } = {}
	for i, f in FREE do
		free[i] = ((base[f[1]] or {}) :: any)[f[2]] or 0
	end
	local function eval(): (number, PoseMath.Pose)
		local goal = {}
		for col, d in delta do
			goal[col] = target[col] + d
		end
		local p = solve(name, base, goal, free)
		return cost(name, p, delta), p
	end
	local best, bestPose = eval()
	for _, step in { 4, 2, 1 } do
		local improved = true
		local rounds = 0
		while improved and rounds < 25 do
			improved, rounds = false, rounds + 1
			for _, col in DiveAngles.COLUMNS do
				for _, dir in { -1, 1 } do
					local old = delta[col]
					delta[col] = math.clamp(old + dir * step, -10, 10)
					local c, p = eval()
					if c < best - 1e-6 then
						best, bestPose, improved = c, p, true
					else
						delta[col] = old
					end
				end
			end
			for i, f in FREE do
				for _, dir in { -1, 1 } do
					local old = free[i]
					free[i] = math.clamp(old + dir * step * 2, f[3], f[4])
					local c, p = eval()
					if c < best - 1e-6 then
						best, bestPose, improved = c, p, true
					else
						free[i] = old
					end
				end
			end
		end
	end
	print(string.format("   fit cost %.2f", best))
	return bestPose
end

for _, name in DiveAngles.KEYS do
	local p = fit(name)
	local a = DiveAngles.ofPose(p, nil, nil, KICK[name])
	local t = DiveAngles.TARGETS[name]
	print(`== {name}  Root Y {string.format("%.3f", (p.Root.offset or Vector3.zero).Y)}`)
	local line = ""
	for _, col in DiveAngles.COLUMNS do
		line ..= string.format(" %s %.1f/%g", col, (a :: any)[col], (t :: any)[col])
	end
	print(" " .. line)
	local misses = DiveAngles.misses(a, t)
	if #misses > 0 then
		print("  MISS: " .. table.concat(misses, ", "))
	end
	local pitches = ""
	for _, j in PoseMath.Joints do
		local jp = p[j]
		if jp then
			pitches ..= ` {j}=({jp.pitch or 0},{jp.roll or 0},{jp.yaw or 0})`
		end
	end
	print("  pitch:" .. pitches)
	if process.args[1] == "emit" then
		local lines = {}
		for _, j in PoseMath.Joints do
			local jp = p[j]
			if jp then
				local parts = {}
				for _, ax in { "pitch", "roll", "yaw" } do
					local v = (jp :: any)[ax]
					if v and v ~= 0 or ax == "pitch" then
						table.insert(parts, `{ax} = {v or 0}`)
					end
				end
				if j == "Root" then
					table.insert(
						parts,
						string.format("offset = Vector3.new(0, %.3f, 0)", (jp.offset or Vector3.zero).Y)
					)
				end
				table.insert(lines, "\t\t\t\t" .. j .. " = { " .. table.concat(parts, ", ") .. " },")
			end
		end
		print("EMIT " .. name .. "\n" .. table.concat(lines, "\n"))
	end
	local rig = RigFK.fk(p, nil, "T062", KICK[name])
	local lows = ""
	for _, part in PARTS do
		lows ..= string.format(" %s %.2f", part, DiveSample.lowest(rig[part]))
	end
	print("  low:" .. lows)
end

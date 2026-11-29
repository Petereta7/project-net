-- T-046 Studio harness (paste into MCP execute_luau, datamodel = Client, during Play; not part of the game build).
-- For each pose: force it through the Studio-only character attribute NetAnimForce (BodyAnimator), wait for it to
-- settle, read the live R15 parts into PoseMetrics.measure, and print measured / target / delta for every world-space
-- target of docs/ANIMATION_RESEARCH.md §1-6 (+ the §10 sheet rows: toeOut = hip yaw, ankle = the foot vs shin joint
-- value for airborne rows, stance width vs shoulder width), plus the §8 clamp hits and the §11 checks.
-- Targets: `R.` / `L.` = that side only, otherwise both sides are checked. `tol` = §7 tolerance (8, or 12 for the
-- brief in-air spike / feint / dive moments). A target of nil = report the value only.

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PoseMetrics = require(RS.Shared.PoseMetrics)
local PoseMath = require(RS.Shared.PoseMath)
local Config = require(RS.Shared.Config)

local ONLY = nil -- e.g. { Stance = true } to measure a subset
local SETTLE = 0.45

local TARGETS = {
	{ "Ready", 8, { trunk = 20, knee = 140, upperArm = 25, toeOut = 12 } },
	{ "Stance", 8, { trunk = 28, knee = 135, thigh = 46, elbow = 159, upperArm = 25, toeOut = 10 } },
	{ "ReceiveContact", 8, { trunk = 20, knee = 147, thigh = 31, elbow = 172, upperArm = 51, toeOut = 10 } },
	{ "ReceiveEnd", 8, { trunk = 20, knee = 159, thigh = 19, elbow = 170, upperArm = 86, toeOut = 10 } },
	{ "SetReady", 8, { trunk = 5, knee = 120, upperArm = 145, abduction = 40, elbow = 70, toeOut = 8 } },
	{ "SetExtend", 8, { trunk = 0, knee = 165, upperArm = 165, abduction = 25, elbow = 165, toeOut = 8 } },
	{ "BackSetExtend", 8, { trunk = -15, upperArm = 170, abduction = 25, elbow = 150 } },
	-- §10.4 sheet ("arms swung back, ~parallel to the floor in world") supersedes §6 "-50 behind".
	{ "Dip", 8, { trunk = 25, knee = 95, upperArm = -90 } },
	{ "Takeoff", 8, { upperArm = 150, ankle = -35 } },
	{ "Landing", 8, { trunk = 15, knee = 120 } },
	{
		"SpikeCocked",
		12,
		-- R-018: the hitting arm is checked by the §3 bow checks (BOW line below), not by upper-arm elevation.
		-- T-087 step 3 / A-063: knees retargeted to the accepted T-076 cocked legs (heels kicked up, L -95 / R -110; was
		-- knee 90 both: R measured 70).
		{ trunk = -15, trunkYaw = -30, ["R.elbow"] = 100, ["L.knee"] = 85, ["R.knee"] = 70, ankle = -30 },
	},
	{
		"SpikeAction",
		12,
		-- A-063: the accepted T-076 contact arm is fully extended above the head (was upperArm 140 / elbow 155).
		{ trunk = 15, trunkYaw = 10, ["R.upperArm"] = 155, ["R.elbow"] = 170, ankle = -30 },
	},
	-- A-063: trunk retargeted to the accepted T-076 mild pike (Waist -15, was -30; trunk target was 30, measures 14.5).
	{ "SpikeFollow", 12, { trunk = 15, trunkYaw = 20, ["R.upperArm"] = 40, ["R.elbow"] = 170, ankle = -20 } },
	{ "Feint", 12, { ["R.upperArm"] = 172, ["R.elbow"] = 175 } },
	{ "BlockReady", 8, { trunk = 10, upperArm = 70, elbow = 90, toeOut = 0 } },
	{ "Block", 8, { trunk = 5, upperArm = 155, elbow = 175, abduction = 8, ankle = -30 } },
	{ "BlockLanding", 8, { trunk = 15, upperArm = 60, elbow = 100 } },
	-- T-106 §10.7c pancake (one-hand reach = Right, kick leg = Right, step leg = Left; the full ±12 angle table is
	-- tests/DiveAngles, measured offline): trunk = lean from vertical (90 = flat), R.elbow = included angle.
	{ "DiveLunge", 12, { trunk = 70, ["R.elbow"] = 168 } },
	{ "DiveContact", 12, { trunk = 100, ["R.elbow"] = 176, ankle = -40 } },
	{ "DiveLand", 12, { trunk = 95, ["R.elbow"] = 177, ankle = -40 } },
	{ "Recharge", 8, { trunk = 50, elbow = 165, knee = 150 } }, -- T-055: hands on thighs via PoseMetrics.rechargeFails
}

local PARTS = {
	"HumanoidRootPart",
	"UpperTorso",
	"LowerTorso",
	"Head",
	"LeftUpperArm",
	"LeftLowerArm",
	"RightUpperArm",
	"RightLowerArm",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"RightUpperLeg",
	"RightLowerLeg",
	"LeftFoot",
	"RightFoot",
	"LeftHand",
	"RightHand",
}

local character = Players.LocalPlayer.Character or Players.LocalPlayer.CharacterAdded:Wait()
local function rig()
	local out = {}
	for _, n in PARTS do
		local p = character:FindFirstChild(n)
		if p then
			out[n] = { cf = p.CFrame, size = p.Size }
		end
	end
	return out
end

local function fmt(x)
	return if x == nil then "  -  " else string.format("%6.1f", x)
end

local lines = {}
local worstBy = {}
for _, row in TARGETS do
	local name, tol, targets = row[1], row[2], row[3]
	if (ONLY and not ONLY[name]) or not Config.Anim.Poses[name] then
		continue
	end
	character:SetAttribute("NetAnimForce", name)
	task.wait(SETTLE)
	local r = rig()
	local m = PoseMetrics.measure(r)
	-- §10 ankle row: foot vs shin pitch (the joint value, + = toes up; 0 at rest), only for airborne rows (grounded
	-- holds are foot-planted, reported as footPitch).
	for _, s in { "Left", "Right" } do
		local shin, foot = r[s .. "LowerLeg"], r[s .. "Foot"]
		if shin and foot then
			local v = shin.cf:VectorToObjectSpace(foot.cf.LookVector)
			m[s].ankle = math.deg(math.atan2(v.Y, -v.Z))
		end
	end
	local shoulderWidth = r.UpperTorso and r.UpperTorso.size.X
	local worst, bad = 0, {}
	local parts = {}
	local keys = {}
	for k in targets do
		table.insert(keys, k)
	end
	table.sort(keys)
	for _, key in keys do
		local target = targets[key]
		local sides = {}
		local side, metric = string.match(key, "^(%a)%.(%w+)$")
		if side then
			sides = { if side == "R" then "Right" else "Left" }
		elseif m[key] ~= nil or key == "trunk" or key == "trunkYaw" then
			sides = { false }
		else
			sides = { "Left", "Right" }
			metric = key
		end
		metric = metric or key
		for _, s in sides do
			local v = if s then m[s][metric] else m[metric]
			local d = PoseMetrics.delta(v, target)
			local label = if s then string.sub(s, 1, 1) .. "." .. metric else metric
			if d and math.abs(d) > worst then
				worst = math.abs(d)
			end
			if d and math.abs(d) > tol then
				table.insert(bad, label)
			end
			table.insert(parts, string.format("%s %s/%s/%s", label, fmt(v), fmt(target), fmt(d)))
		end
	end
	local _, clamped = PoseMath.clampPose(PoseMath.expand(Config.Anim.Poses[name]), name == "SpikeCocked")
	local feet = string.format(
		"footPitch L%s R%s | kneeOverToe L%s R%s (half %s) | stance %s (shoulders %s) | head %s",
		fmt(m.Left.footPitch),
		fmt(m.Right.footPitch),
		fmt(m.Left.kneeOverToe),
		fmt(m.Right.kneeOverToe),
		fmt(m.Left.footHalfWidth),
		fmt(m.stanceWidth),
		fmt(shoulderWidth),
		fmt(m.headPitch)
	)
	worstBy[name] = worst
	if name == "SpikeCocked" then
		local b = PoseMetrics.bow(r, "Right", {
			RightShoulder = character.UpperTorso.RightShoulderRigAttachment.WorldPosition,
			RightElbow = character.RightUpperArm.RightElbowRigAttachment.WorldPosition,
		})
		if b then
			local fails = PoseMetrics.bowFails(b)
			feet ..= string.format(
				"\n   BOW elbow up %.2f out %.2f back %.2f | forearm %.1f back %.2f | hand out %.2f up %.2f back %.2f | %s",
				b.elbowUp,
				b.elbowOut,
				b.elbowBack,
				b.forearm,
				b.forearmBack,
				b.handOut,
				b.handUp,
				b.handBack,
				if #fails == 0 then "bow FIT" else "bow OUT: " .. table.concat(fails, ",")
			)
			if #fails > 0 then
				table.insert(bad, "bow")
			end
		end
	end
	table.insert(
		lines,
		string.format(
			"%-14s tol %d worst %5.1f %s\n   %s\n   %s%s",
			name,
			tol,
			worst,
			if #bad == 0 then "FIT" else "OUT: " .. table.concat(bad, ","),
			table.concat(parts, " | "),
			feet,
			if #clamped > 0 then "\n   CLAMPED: " .. table.concat(clamped, ",") else ""
		)
	)
end
character:SetAttribute("NetAnimForce", nil)
return table.concat(lines, "\n")

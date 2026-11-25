-- T-046 pass 2–3 one-shot harness (paste into MCP execute_luau, datamodel = Client, during Play; not part of the game build).
-- For each one-shot: force its starting hold (NetAnimForce), start the one-shot through the Studio-only NetAnimShot
-- bridge in slow motion (NetAnimShotSpeed), sample the live parts every PostSimulation, and report per joint:
--   start  = first time the joint's relative rotation has moved > START_DEG from its t = 0 orientation
--   end    = first speed minimum after the start below 25 % of the fastest speed so far (QuadOut: ~0 on the key)
--   peak   = time of peak angular speed (the §9 order check: proximal -> distal for pushes / hits)
-- Plus, per shot: the largest sideways foot roll while grounded (§11 rule 1) and the ankle step in the last sample
-- scaled to a real 60 Hz frame (a pop when the shot hands back to the hold).
-- Joint angles are the full relative rotation of the child part vs its parent part (twist included), so a
-- shoulder's internal-rotation whip counts. Times are in one-shot seconds (wall time x speed).
-- Windows are docs/ANIMATION_RESEARCH.md §9 / §10.2-10.5 (start, end); tolerance ±0.03 s (§7).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local SPEED = 0.2 -- 5x slow motion: ~3.3 ms of one-shot time per 60 Hz frame
local START_DEG = 1.5
local TOL = 0.03

local JOINTS = {
	trunk = { "HumanoidRootPart", "UpperTorso" },
	waist = { "LowerTorso", "UpperTorso" },
	hipR = { "LowerTorso", "RightUpperLeg" },
	kneeR = { "RightUpperLeg", "RightLowerLeg" },
	ankleR = { "RightLowerLeg", "RightFoot" },
	shoulderR = { "UpperTorso", "RightUpperArm" },
	elbowR = { "RightUpperArm", "RightLowerArm" },
	wristR = { "RightLowerArm", "RightHand" },
	shoulderL = { "UpperTorso", "LeftUpperArm" },
	hipL = { "LowerTorso", "LeftUpperLeg" },
	kneeL = { "LeftUpperLeg", "LeftLowerLeg" },
}

-- { shot, hold to force first, length (s), windows { joint = { start, end } }, chain order }
local SHOTS = {
	{
		"Spike",
		"SpikeCocked",
		0.5,
		{
			trunk = { 0, 0.10 },
			shoulderL = { 0, 0.10 },
			shoulderR = { 0.03, 0.12 },
			elbowR = { 0.06, 0.12 },
			wristR = { 0.09, 0.14 },
		},
		{ "trunk", "shoulderR", "elbowR", "wristR" },
	},
	{
		"Receive",
		"Stance",
		0.5,
		{ kneeR = { 0, 0.12 }, hipR = { 0, 0.12 }, shoulderR = { 0.03, 0.12 } },
		{ "kneeR", "shoulderR" },
	},
	{
		"Set",
		"SetReady",
		0.55,
		{ kneeR = { 0, 0.12 }, shoulderR = { 0.02, 0.12 }, elbowR = { 0.02, 0.12 }, wristR = { 0.05, 0.12 } },
		{ "kneeR", "elbowR", "wristR" },
	},
	{
		"BackSet",
		"SetReady",
		0.55,
		{ kneeR = { 0, 0.12 }, shoulderR = { 0.02, 0.12 }, elbowR = { 0.02, 0.12 }, wristR = { 0.05, 0.12 } },
		{ "kneeR", "elbowR", "wristR" },
	},
	{
		"Takeoff",
		"Dip",
		0.35,
		{ hipR = { 0, 0.10 }, kneeR = { 0.03, 0.13 }, ankleR = { 0.06, 0.15 }, shoulderR = { 0, 0.15 } },
		{ "hipR", "kneeR", "ankleR" },
	},
	{
		"Landing",
		"Airborne",
		0.35,
		{ kneeR = { 0.03, 0.12 }, hipR = { 0.05, 0.14 } },
		{ "kneeR", "hipR" },
	},
	{ "Feint", "Airborne", 0.4, { shoulderR = { 0, 0.20 } }, { "shoulderR", "wristR" } },
	-- pass 3: §10.7 dive timeline (NetAnimShot "Dive" = right reach; push leg = left). Lunge 0-0.10: push leg first,
	-- trunk 0.03 later, arms 0.05 later. 6th field: key times every listed joint must arrive at (speed minima, ±TOL).
	{
		"Dive",
		"Ready",
		1.15,
		{
			hipL = { 0, 0.10 },
			kneeL = { 0, 0.10 },
			trunk = { 0.03, 0.10 },
			shoulderR = { 0.05, 0.10 },
			elbowR = { 0.05, 0.10 },
		},
		{ "hipL", "trunk", "shoulderR" },
		{ trunk = { 0.10, 0.25, 0.32 }, shoulderR = { 0.10, 0.25, 0.32 }, kneeR = { 0.10, 0.25, 0.32 } },
	},
}

local character = Players.LocalPlayer.Character or Players.LocalPlayer.CharacterAdded:Wait()

local function rel(j)
	local a, b = character:FindFirstChild(j[1]), character:FindFirstChild(j[2])
	if not a or not b then
		return nil
	end
	return a.CFrame.Rotation:ToObjectSpace(b.CFrame.Rotation)
end

local function angleOf(cf: CFrame): number
	local _, angle = cf:ToAxisAngle()
	return math.deg(math.abs(angle))
end

local function run(shot, hold, length, windows, chain, keyTimes)
	character:SetAttribute("NetAnimForce", hold)
	task.wait(0.6)
	local samples = {} -- { t, rel = { joint = CFrame } }
	local started, t0 = false, 0
	local done = false
	local conn
	conn = RunService.PostSimulation:Connect(function()
		if not started then
			if character:GetAttribute("NetAnimShot") == nil then
				started, t0 = true, os.clock()
			else
				return
			end
		end
		local t = (os.clock() - t0) * SPEED
		local r = {}
		for name, j in JOINTS do
			r[name] = rel(j)
		end
		local roll = 0
		for _, side in { "LeftFoot", "RightFoot" } do
			local f = character:FindFirstChild(side)
			if f then
				roll =
					math.max(roll, math.abs(math.deg(math.asin(math.clamp(f.CFrame.RightVector.Y, -1, 1)))))
			end
		end
		table.insert(samples, { t = t, rel = r, roll = roll })
		if t > length + 0.02 then
			done = true
			conn:Disconnect()
		end
	end)
	character:SetAttribute("NetAnimShotSpeed", SPEED)
	character:SetAttribute("NetAnimShot", shot)
	while not done do
		task.wait()
	end
	character:SetAttribute("NetAnimShotSpeed", nil)

	local lines = { string.format("%s (from %s, %d samples)", shot, hold, #samples) }
	local peakAt = {}
	local names = {}
	for name in JOINTS do
		table.insert(names, name)
	end
	table.sort(names)
	local worst = 0
	for _, name in names do
		local first = samples[1].rel[name]
		if not first then
			continue
		end
		local start, peak, peakT, endT = nil, 0, nil, nil
		local speeds = {}
		for i = 2, #samples do
			local a, b = samples[i - 1], samples[i]
			local dt = b.t - a.t
			local sp = if dt > 0 then angleOf(a.rel[name]:ToObjectSpace(b.rel[name])) / dt else 0
			speeds[i] = { t = (a.t + b.t) / 2, v = sp }
			if not start and angleOf(first:ToObjectSpace(b.rel[name])) > START_DEG then
				start = a.t
			end
			if sp > peak then
				peak, peakT = sp, (a.t + b.t) / 2
			end
		end
		if start then
			local fastest = 0
			for i = 3, #samples - 1 do
				local sp = speeds[i]
				fastest = math.max(fastest, speeds[i - 1].v)
				if
					sp.t > start
					and sp.v <= speeds[i - 1].v
					and sp.v <= speeds[i + 1].v
					and sp.v < 0.25 * fastest
				then
					endT = sp.t
					break
				end
			end
		end
		peakAt[name] = peakT
		if keyTimes and keyTimes[name] then
			-- every expected key: the nearest local speed minimum (the joint arrives and turns / stops there)
			local got = {}
			for _, want in keyTimes[name] do
				local best = nil
				for i = 3, #samples - 1 do
					local sp = speeds[i]
					if sp.v <= speeds[i - 1].v and sp.v <= speeds[i + 1].v then
						if not best or math.abs(sp.t - want) < math.abs(best - want) then
							best = sp.t
						end
					end
				end
				local d = if best then best - want else math.huge
				worst = math.max(worst, math.abs(d))
				table.insert(
					got,
					string.format(
						"%.2f->%s %s",
						want,
						if best then string.format("%.3f", best) else "-",
						if math.abs(d) <= TOL then "OK" else "OUT"
					)
				)
			end
			table.insert(lines, string.format("   %-9s keys %s", name, table.concat(got, ", ")))
		end
		local w = windows[name]
		local verdict = ""
		if w and start and endT then
			local ds, de = start - w[1], endT - w[2]
			worst = math.max(worst, math.abs(ds), math.abs(de))
			verdict = string.format(
				" | table %.2f-%.2f  d %+.3f / %+.3f %s",
				w[1],
				w[2],
				ds,
				de,
				if math.abs(ds) <= TOL and math.abs(de) <= TOL then "OK" else "OUT"
			)
		elseif w then
			verdict = " | table " .. string.format("%.2f-%.2f", w[1], w[2]) .. " (no move / no end found) OUT"
		end
		if peak > 1 or w then
			table.insert(
				lines,
				string.format(
					"   %-9s start %s end %s peak %s (%4.0f deg/s)%s",
					name,
					if start then string.format("%.3f", start) else "  -  ",
					if endT then string.format("%.3f", endT) else "  -  ",
					if peakT then string.format("%.3f", peakT) else "  -  ",
					peak,
					verdict
				)
			)
		end
	end
	local maxRoll = 0
	for _, smp in samples do
		maxRoll = math.max(maxRoll, smp.roll)
	end
	-- the ankle's largest single-sample step after the last key, as degrees per real 60 Hz frame
	local pop = 0
	for i = 2, #samples do
		local a, b = samples[i - 1], samples[i]
		if a.t >= length - 0.05 and a.rel.ankleR and b.rel.ankleR then
			local step = angleOf(a.rel.ankleR:ToObjectSpace(b.rel.ankleR))
			pop = math.max(pop, step / math.max(b.t - a.t, 1e-6) / 60)
		end
	end
	table.insert(
		lines,
		string.format("   max foot roll %.1f deg | ankle end step %.2f deg/frame", maxRoll, pop)
	)
	local order = {}
	for _, n in chain do
		if peakAt[n] then
			table.insert(order, n)
		end
	end
	table.sort(order, function(a, b)
		return peakAt[a] < peakAt[b]
	end)
	local ok = #order == #chain
	for i, n in order do
		ok = ok and n == chain[i]
	end
	table.insert(
		lines,
		string.format(
			"   chain %s -> %s  worst timing %.3f",
			table.concat(order, " > "),
			if ok then "IN ORDER" else "OUT OF ORDER (want " .. table.concat(chain, " > ") .. ")",
			worst
		)
	)
	return table.concat(lines, "\n")
end

local ONLY = nil -- e.g. { Spike = true }
local out = {}
for _, s in SHOTS do
	if not ONLY or ONLY[s[1]] then
		table.insert(out, run(s[1], s[2], s[3], s[4], s[5], s[6]))
	end
end
character:SetAttribute("NetAnimForce", nil)
return table.concat(out, "\n")

--!strict
-- T-110 part B: angular-velocity spike detector over joint-angle series (rules: tests/AngleSpikes.luau). Not part of the
-- game build.
--
--   lune run tools/angle_spikes <file.json> [--window <segment>:<t0>:<t1>]... [--dive-keys] [--all]
--       a measured series (the docs/analysis/dive-pancake-angles-2026-11-28.json format): spike / out-and-back / L-R swap /
--       low-visibility / physiological-cap flags per joint. --dive-keys adds the eight §10.7c key windows on step5
--       (key time from the read = step5's first frame, ±2 frames, the medians' span) and re-derives the keys from the
--       raw and the swap-corrected series. --all prints every flag (default: the windows' flags + a summary).
--   lune run tools/angle_spikes --game [--fps 30,60,144] [--all]
--       every Config.Anim one-shot, the dive (both sides) and the five §9 flights sampled at each fps (tests/AngleTimelines);
--       relative / out-and-back / swap checks only. Key windows = ±2 frames around each named key of a one-shot / the
--       dive phases.
-- Exit 1 if any flag is raised inside a key window, 0 otherwise; 2 on bad input.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any
local serde = require("@lune/serde")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame" } do
	globals[name] = roblox[name]
end

local AngleSpikes = require("../tests/AngleSpikes")

-- §10.7c measured key poses (docs/ANIMATION_RESEARCH.md): step 5 time from the read, and the published columns.
local DIVE_KEYS = {
	{
		name = "0 ready / read",
		at = 0.0,
		trunk = 30,
		stepHip = 84,
		stepKnee = 44,
		kickHip = 62,
		kickKnee = 34,
		reachShoulder = 89,
		reachElbow = 6,
		supportShoulder = 66,
		supportElbow = 27,
	},
	{
		name = "1 lunge",
		at = 0.47,
		trunk = 0,
		stepHip = 79,
		stepKnee = 46,
		kickHip = 48,
		kickKnee = 19,
		reachShoulder = 129,
		reachElbow = 16,
		supportShoulder = 113,
		supportElbow = 29,
	},
	{
		name = "2 push-off",
		at = 0.80,
		trunk = -8,
		stepHip = 90,
		stepKnee = 30,
		kickHip = 16,
		kickKnee = 18,
		reachShoulder = 147,
		reachElbow = 7,
		supportShoulder = 120,
		supportElbow = 24,
	},
	{
		name = "3 kick rises",
		at = 1.00,
		trunk = -10,
		stepHip = 51,
		stepKnee = 4,
		kickHip = -12,
		kickKnee = 11,
		reachShoulder = 158,
		reachElbow = 12,
		supportShoulder = 102,
		supportElbow = 45,
	},
	{
		name = "4 pancake contact",
		at = 1.20,
		trunk = -10,
		stepHip = 44,
		stepKnee = 7,
		kickHip = -16,
		kickKnee = 28,
		reachShoulder = 168,
		reachElbow = 4,
		supportShoulder = 70,
		supportElbow = 74,
	},
	{
		name = "5 chest lands",
		at = 1.54,
		trunk = -5,
		stepHip = 9,
		stepKnee = 8,
		kickHip = -35,
		kickKnee = 36,
		reachShoulder = 174,
		reachElbow = 0,
		supportShoulder = 36,
		supportElbow = 70,
	},
	{
		name = "6 slide, hips down",
		at = 1.87,
		trunk = -4,
		stepHip = -2,
		stepKnee = 33,
		kickHip = -68,
		kickKnee = 20,
		reachShoulder = 186,
		reachElbow = 1,
		supportShoulder = 12,
		supportElbow = 47,
	},
	{
		name = "7 slide, kick peak",
		at = 2.14,
		trunk = 0,
		stepHip = -3,
		stepKnee = 70,
		kickHip = -78,
		kickKnee = 9,
		reachShoulder = 189,
		reachElbow = 4,
		supportShoulder = 6,
		supportElbow = 24,
	},
}
local DIVE_SEGMENT = "step5"
local DIVE_TRUNK_OFFSET = 18.5 -- §10.7c: a flat body reads -18.5° in step 5 (perspective)

local argv = process.args
local path: string? = nil
local windows: { AngleSpikes.Window } = {}
local diveKeys, game, all = false, false, false
local fpsList = { 30, 60, 144 }
local i = 1
while i <= #argv do
	local a = argv[i]
	if a == "--window" then
		local seg, t0, t1 = string.match(argv[i + 1] or "", "^(.+):([%d%.%-]+):([%d%.%-]+)$")
		if not seg then
			print("angle_spikes: --window wants <segment>:<t0>:<t1>")
			process.exit(2)
		end
		table.insert(
			windows,
			{ segment = seg :: string, t0 = tonumber(t0) :: number, t1 = tonumber(t1) :: number }
		)
		i += 1
	elseif a == "--dive-keys" then
		diveKeys = true
	elseif a == "--game" then
		game = true
	elseif a == "--all" then
		all = true
	elseif a == "--fps" then
		fpsList = {}
		for f in string.gmatch(argv[i + 1] or "", "[^,]+") do
			table.insert(fpsList, tonumber(f) :: number)
		end
		i += 1
	elseif string.sub(a, 1, 2) == "--" then
		print(`angle_spikes: unknown option {a}`)
		process.exit(2)
	else
		path = a
	end
	i += 1
end

local function fmt(x: number): string
	return string.format("%.0f", x)
end

local function printFlags(flags: { AngleSpikes.Flag }, wins: { AngleSpikes.Window }, everything: boolean)
	for _, f in flags do
		local w = AngleSpikes.inWindow(f, wins)
		if everything or w then
			print(
				string.format(
					"  %-28s t %7.3f  %-20s ω %7s °/s  %-17s%s",
					f.segment,
					f.t,
					f.joint,
					fmt(f.omega),
					f.reason,
					if w then `  [key {w.name or "window"}]` else ""
				)
			)
		end
	end
end

local function printSummary(flags: { AngleSpikes.Flag }, wins: { AngleSpikes.Window }): number
	local by, inside = AngleSpikes.summary(flags, wins)
	local parts = {}
	for _, r in { "spike", "out_and_back", "lr_swap", "low_visibility", "physiological_cap" } do
		table.insert(parts, `{r} {by[r] or 0}`)
	end
	print(`summary: {#flags} flags ({table.concat(parts, ", ")}); {inside} inside the {#wins} key windows`)
	return inside
end

if game then
	local AngleTimelines = require("../tests/AngleTimelines")
	local Config = require("../src/shared/Config") :: any
	local insideTotal = 0
	for _, fps in fpsList do
		local input = AngleTimelines.all(fps)
		local wins: { AngleSpikes.Window } = {}
		local half = 2 / fps
		for name, def in Config.Anim.OneShots do
			for _, k in def.Keys do
				if string.sub(k.pose, 1, 1) ~= "@" then
					table.insert(
						wins,
						{ segment = `{name}@{fps}`, t0 = k.t - half, t1 = k.t + half, name = k.pose }
					)
				end
			end
		end
		for key, at in Config.Anim.DivePhases do
			if key ~= "RecoverTime" and key ~= "HandsUnder" and key ~= "Push" then
				for _, side in { "right", "left" } do
					table.insert(
						wins,
						{ segment = `Dive ({side} reach)@{fps}`, t0 = at - half, t1 = at + half, name = key }
					)
				end
			end
		end
		local flags = AngleSpikes.scan(input, { pairs = AngleSpikes.GAME_PAIRS })
		print(`== game timelines at {fps} fps ==`)
		printFlags(flags, wins, all)
		insideTotal += printSummary(flags, wins)
	end
	process.exit(if insideTotal > 0 then 1 else 0)
end

if not path then
	print(
		"usage: lune run tools/angle_spikes <file.json> [--window seg:t0:t1] [--dive-keys] [--all] | --game"
	)
	process.exit(2)
end
local ok, decoded = pcall(serde.decode, "json", fs.readFile(path :: string))
if
	not ok
	or type(decoded) ~= "table"
	or type(decoded.segments) ~= "table"
	or type(decoded.fps) ~= "number"
then
	print(`angle_spikes: {path} is not an fps + segments series`)
	process.exit(2)
end
local input = decoded :: AngleSpikes.Input

if diveKeys then
	local rows = input.segments[DIVE_SEGMENT]
	if not rows or #rows == 0 then
		print(`angle_spikes: --dive-keys needs a {DIVE_SEGMENT} segment`)
		process.exit(2)
	end
	for _, k in DIVE_KEYS do
		local _, i0, i1 = AngleSpikes.nearestWindow(rows, rows[1].t + k.at, 2)
		table.insert(windows, { segment = DIVE_SEGMENT, t0 = rows[i0].t, t1 = rows[i1].t, name = k.name })
	end
end

local flags = AngleSpikes.scan(input, { measured = true, pairs = AngleSpikes.MEASURED_PAIRS })
print(`== {path} ({input.fps} fps, measured) ==`)
printFlags(flags, windows, all or #windows == 0)
local inside = printSummary(flags, windows)

if diveKeys then
	local rows = input.segments[DIVE_SEGMENT]
	local corrected, fixed = AngleSpikes.correctSwaps(rows, AngleSpikes.MEASURED_PAIRS)
	for name, ts in fixed do
		local s = {}
		for _, t in ts do
			table.insert(s, string.format("%.3f", t))
		end
		print(`relabelled {name} frames: {if #s > 0 then table.concat(s, " ") else "none"}`)
	end
	print(
		"§10.7c keys (step5): published / raw re-derived / swap-corrected; Δ = corrected − published (Δraw = corrected − raw)"
	)
	local cols = AngleSpikes.KEY_COLUMNS
	local maxD = 0
	for _, k in DIVE_KEYS do
		local at = rows[1].t + k.at
		local raw = AngleSpikes.keyPose(rows, at, 2, DIVE_TRUNK_OFFSET) :: any
		local cor = AngleSpikes.keyPose(corrected, at, 2, DIVE_TRUNK_OFFSET) :: any
		local parts = {}
		for _, c in cols do
			local pub = (k :: any)[c] :: number
			local d = cor[c] - pub
			maxD = math.max(maxD, math.abs(d))
			table.insert(
				parts,
				string.format("%s %d/%d/%d (Δ%+d, Δraw%+d)", c, pub, raw[c], cor[c], d, cor[c] - raw[c])
			)
		end
		print(
			string.format("  %-20s t %.3f (%d frames): %s", k.name, at, cor.frames, table.concat(parts, "; "))
		)
	end
	print(string.format("largest |corrected − published| = %.1f°", maxD))
end

process.exit(if inside > 0 then 1 else 0)

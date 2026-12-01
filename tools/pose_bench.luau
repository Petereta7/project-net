--!strict
-- T-139 suspect 1, step 1 (Coder A): the client pose path, measured offline (tests/PoseBench mirrors
-- BodyAnimator.stepCharacter's pure PoseMath chain for N characters x F frames).
--
-- Two runs of the same script:
--   1. plain: per-frame ms and heap growth (KB) for the whole cast (the true cost, no wrappers);
--   2. wrapped: every PoseMath function in PoseBench.WRAPPED is timed through ServerBench.wrap (inclusive ms, KB per
--      call). The wrapped run's pose digest must equal the plain run's; the tool stops if it doesn't.
-- Prints the frame table, the per-function table (calls per frame, inclusive ms per frame, KB per call / per frame),
-- the GC-sensitive share, and the plain digest (the bit-identical reference for step 2's pooling).
--
-- Usage: lune run tools/pose_bench [chars=12] [frames=600] [fps=60]
-- LUNE_NO_CODEGEN=1 runs it in the interpreter (closer to a Roblox client without native code).
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local PoseBench = require("../tests/PoseBench")
local ServerBench = require("../tests/ServerBench")

local chars = tonumber(process.args[1]) or 12
local frames = tonumber(process.args[2]) or 600
local fps = tonumber(process.args[3]) or 60

local function pct(xs: { number }, p: number): number
	local s = table.clone(xs)
	table.sort(s)
	if #s == 0 then
		return 0
	end
	return s[math.clamp(math.ceil(#s * p), 1, #s)]
end
local function mean(xs: { number }): number
	local t = 0
	for _, x in xs do
		t += x
	end
	return if #xs > 0 then t / #xs else 0
end

-- warm-up (JIT, Tune caches), then the plain run
PoseBench.run({ chars = chars, frames = 60, fps = fps })
local plain = PoseBench.run({ chars = chars, frames = frames, fps = fps })
local kbPos = {}
local gcFrames = 0
for _, kb in plain.frameKb do
	if kb >= 0 then
		table.insert(kbPos, kb)
	else
		gcFrames += 1
	end
end
print(
	string.format(
		"[pose_bench] %d chars x %d frames @ %d fps (%s)",
		chars,
		frames,
		fps,
		if process.env.LUNE_NO_CODEGEN == "1" then "interpreter" else "native"
	)
)
print(
	string.format(
		"  plain frame ms: mean %.3f  p50 %.3f  p99 %.3f  max %.3f  (per char mean %.4f)",
		mean(plain.frameMs),
		pct(plain.frameMs, 0.5),
		pct(plain.frameMs, 0.99),
		pct(plain.frameMs, 1),
		mean(plain.frameMs) / chars
	)
)
print(
	string.format(
		"  plain heap growth KB/frame: mean %.1f  p99 %.1f  (%d of %d frames had a GC step)  -> ~%.1f MB/s at %d fps",
		mean(kbPos),
		pct(kbPos, 0.99),
		gcFrames,
		frames,
		mean(kbPos) * fps / 1024,
		fps
	)
)
print(string.format("  digest %.17g", plain.digest))

-- wrapped run
local b = ServerBench.new()
local undo = PoseBench.wrapPoseMath(function(name, fn)
	return ServerBench.wrap(b, name, fn)
end)
local wrapped = PoseBench.run({
	chars = chars,
	frames = frames,
	fps = fps,
	frameHook = function()
		ServerBench.endFrame(b, 0)
	end,
})
undo()
if wrapped.digest ~= plain.digest then
	print(
		string.format("[pose_bench] FAIL: wrapped digest %.17g ~= plain %.17g", wrapped.digest, plain.digest)
	)
	process.exit(1)
end
print("  wrapped digest identical")

type Line = { name: string, n: number, msPerFrame: number, kbCall: number, kbFrame: number, maxMs: number }
local lines: { Line } = {}
for name, r in b.rows do
	local kbCall = mean(r.kb)
	table.insert(lines, {
		name = name,
		n = r.n,
		msPerFrame = r.sumMs / frames,
		kbCall = kbCall,
		kbFrame = kbCall * r.n / frames,
		maxMs = r.maxMs,
	})
end
table.sort(lines, function(x, y)
	if x.kbFrame ~= y.kbFrame then
		return x.kbFrame > y.kbFrame
	end
	return x.name < y.name
end)
print("  PoseMath (inclusive; nested calls count in their caller too), sorted by KB / frame:")
print("    name               calls/frame  ms/frame  max ms   KB/call  KB/frame")
for _, l in lines do
	print(
		string.format(
			"    %-18s %10.1f  %8.3f  %6.3f  %8.3f  %8.1f",
			l.name,
			l.n / frames,
			l.msPerFrame,
			l.maxMs,
			l.kbCall,
			l.kbFrame
		)
	)
end

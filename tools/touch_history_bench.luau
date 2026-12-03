--!strict
-- T-139 suspect 9 (Coder B): offline microbench of TouchService's per-frame history work, in the same shape as the
-- server code (TouchService.record: one Sample table + one CFrame per actor per Heartbeat, then table.remove(buffer, 1)
-- for every sample older than Config.Net.HistorySeconds; historyBlockers: 5 closures per opposing blocker while a
-- spike path is watched). TouchService itself needs Roblox services, so this copies the shape, not the module; the
-- ring-buffer variant is the candidate fix, timed for comparison only.
--
-- Usage: lune run tools/touch_history_bench [actors=12] [frames=20000]
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Config = require("../src/shared/Config")

local CFrame = roblox.CFrame
local actors = tonumber(process.args[1]) or 12
local frames = tonumber(process.args[2]) or 20000
local hz = 60
local keep = Config.Net.HistorySeconds

local function sample(a: number, t: number, prev: any): any
	return {
		time = t,
		cframe = CFrame.new(a, 3, t),
		grounded = true,
		airborne = false,
		groundedX = if prev then prev.groundedX else a,
		blockHeld = false,
		lean = 0,
	}
end

-- As TouchService.record today.
local function benchShift(): (number, number)
	local hist = {}
	for a = 1, actors do
		hist[a] = {}
	end
	local function step(t: number)
		local cutoff = t - keep
		for a = 1, actors do
			local buffer = hist[a]
			table.insert(buffer, sample(a, t, buffer[#buffer]))
			while #buffer > 0 and buffer[1].time < cutoff do
				table.remove(buffer, 1)
			end
		end
	end
	for i = 1, 2 * hz do
		step(i / hz)
	end
	local c0 = os.clock()
	for i = 2 * hz + 1, 2 * hz + frames do
		step(i / hz)
	end
	return (os.clock() - c0) * 1000 / frames, #hist[1]
end

-- Candidate: a ring buffer (head index + count), no shift.
local function benchRing(): number
	local hist = {}
	for a = 1, actors do
		hist[a] = { items = {}, head = 1, count = 0 }
	end
	local cap = math.ceil(keep * hz) + 4
	local function step(t: number)
		local cutoff = t - keep
		for a = 1, actors do
			local r = hist[a]
			local last = if r.count > 0 then r.items[(r.head + r.count - 2) % cap + 1] else nil
			r.items[(r.head + r.count - 1) % cap + 1] = sample(a, t, last)
			r.count += 1
			while r.count > 0 and r.items[r.head].time < cutoff do
				r.items[r.head] = nil
				r.head = r.head % cap + 1
				r.count -= 1
			end
		end
	end
	for i = 1, 2 * hz do
		step(i / hz)
	end
	local c0 = os.clock()
	for i = 2 * hz + 1, 2 * hz + frames do
		step(i / hz)
	end
	return (os.clock() - c0) * 1000 / frames
end

-- As TouchService.historyBlockers: one record + 5 closures per opposing actor.
local function benchBlockers(): number
	local opposing = math.floor(actors / 2)
	local function build()
		local out = {}
		for a = 1, opposing do
			table.insert(out, {
				id = a,
				rootAt = function(_t: number)
					return a
				end,
				heldAt = function(_t: number)
					return a
				end,
				airborneAt = function(_t: number)
					return a
				end,
				hitboxMult = function(_t: number)
					return 1
				end,
				leanAt = function(_t: number)
					return 0
				end,
			})
		end
		return out
	end
	local c0 = os.clock()
	for _ = 1, frames do
		build()
	end
	return (os.clock() - c0) * 1000 / frames
end

local shiftMs, len = benchShift()
local ringMs = benchRing()
local blockMs = benchBlockers()
print(
	string.format(
		"[touch_history_bench] actors %d, frames %d, history %.2f s (%d samples / actor)",
		actors,
		frames,
		keep,
		len
	)
)
print(string.format("  record (insert + table.remove shift): %.4f ms / frame", shiftMs))
print(string.format("  record (ring buffer candidate):       %.4f ms / frame", ringMs))
print(string.format("  historyBlockers (watched frames):     %.4f ms / frame", blockMs))
print(
	string.format(
		"  allocations / frame: record %d tables + %d CFrames; historyBlockers %d tables + %d closures",
		actors,
		actors,
		math.floor(actors / 2) + 1,
		5 * math.floor(actors / 2)
	)
)

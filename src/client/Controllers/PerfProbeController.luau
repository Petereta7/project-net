--!strict
-- T-139 part 1: the client side of PerfProbe (src/shared/PerfProbe has the tally and the handler wrapper).
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.PerfProbe BindableFunction (op, arg?):
--     "start"           a fresh tally; every wrapped handler is timed and a frame boundary is bound at RenderPriority.First
--                       (dt = os.clock between boundaries = the real frame time, gcinfo() at each boundary)
--     "stop"            stops timing and unbinds the boundary (the tally is kept for "summary" / "format")
--     "mark", label     tags the current frame (rally start, swap, menu open ... set by the harness)
--     "summary"         PerfProbe.summary of the tally (nil if never started)
--     "format", n?      PerfProbe.format text (n handler rows, default 15)
-- Nothing runs per frame unless started, so the bridge costs nothing in normal Studio play.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)

local PerfProbeController = {}

local FRAME_STEP = "NetPerfProbeFrame"

local tally: PerfProbe.Tally? = nil
local bound = false
local lastClock = 0

local function boundary()
	local t = tally
	if not t then
		return
	end
	local now = os.clock()
	PerfProbe.endFrame(t, (now - lastClock) * 1000, gcinfo())
	lastClock = now
end

local function stop()
	PerfProbe.setActive(nil)
	if bound then
		RunService:UnbindFromRenderStep(FRAME_STEP)
		bound = false
	end
end

function PerfProbeController:Init() end

function PerfProbeController:Start()
	if not RunService:IsStudio() then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
	folder.Name = "NetDebugClient"
	folder.Parent = ReplicatedStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "PerfProbe"
	fn.OnInvoke = function(op: string, arg: any): any
		if op == "start" then
			stop()
			local t = PerfProbe.newTally()
			tally = t
			-- The first boundary only sets the clock and the heap (the open frame is a partial one).
			lastClock = os.clock()
			t.lastHeapKb = gcinfo()
			PerfProbe.setActive(t)
			RunService:BindToRenderStep(FRAME_STEP, Enum.RenderPriority.First.Value, boundary)
			bound = true
			return true
		elseif op == "stop" then
			stop()
			return true
		elseif op == "mark" then
			if tally then
				PerfProbe.mark(tally, tostring(arg))
			end
			return tally ~= nil
		elseif op == "summary" then
			return if tally then PerfProbe.summary(tally) else nil
		elseif op == "format" then
			return if tally then PerfProbe.format(PerfProbe.summary(tally), arg) else nil
		end
		error(`PerfProbe: unknown op {op}`)
	end
	fn.Parent = folder
end

return PerfProbeController

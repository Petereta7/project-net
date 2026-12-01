--!strict
-- T-139 part 1 step 3: the server side of PerfProbe (src/shared/PerfProbe has the tally and the handler wrapper).
--
-- Debug bridge (Studio / engine-test tasks: DebugGate): ServerStorage.NetDebug.PerfProbe BindableFunction (op, arg?):
--     "start"           a fresh tally; every wrapped handler (all on Heartbeat) is timed; the frame boundary is a
--                       PreSimulation connection (before every Heartbeat handler), dt = os.clock between boundaries
--     "stop", "mark", label, "summary", "format", n?   as the client's NetDebugClient.PerfProbe
-- summary.our = every wrapped Heartbeat handler summed per frame (T-139: a server step > 8 ms or a spike > 30 ms is a finding).
-- Nothing runs per frame unless started.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local DebugGate = require(script.Parent.Parent.DebugGate)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)

local PerfProbeService = {}

local tally: PerfProbe.Tally? = nil
local conn: RBXScriptConnection? = nil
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
	if conn then
		conn:Disconnect()
		conn = nil
	end
end

function PerfProbeService:Init() end

function PerfProbeService:Start()
	if not DebugGate.on() then
		return
	end
	local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
	folder.Name = "NetDebug"
	folder.Parent = ServerStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "PerfProbe"
	fn.OnInvoke = function(op: string, arg: any): any
		if op == "start" then
			stop()
			local t = PerfProbe.newTally()
			tally = t
			lastClock = os.clock()
			t.lastHeapKb = gcinfo()
			PerfProbe.setActive(t)
			conn = RunService.PreSimulation:Connect(boundary)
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

return PerfProbeService

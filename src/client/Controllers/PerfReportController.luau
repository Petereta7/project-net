--!strict
-- T-139 part 2: the client's once-a-minute perf report for the live recording (src/shared/PerfMinute has the tally,
-- the payload and the server's validation). Every rendered frame's dt goes into the tally (frames, spike frames longer
-- than Recording.PerfSpikeMs, the worst frame); once per Recording.PerfSeconds (summed frame time, no clock read) the
-- report + Stats memory (MB) goes to the server on the reliable ReplayState remote. Nothing else is sent; the server
-- drops it unless a match records. Off with Recording.Live false outside Studio (nothing would record it).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PerfMinute = require(ReplicatedStorage.Shared.PerfMinute)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)

local R = Config.Recording

local PerfReportController = {}

local tally = PerfMinute.newClient()
local remote: RemoteEvent? = nil

local function memoryMb(): number
	local ok, mb = pcall(function(): number
		return Stats:GetTotalMemoryUsageMb()
	end)
	return if ok and type(mb) == "number" then mb else 0
end

local function frame(dt: number)
	if PerfMinute.clientStep(tally, dt, R) then
		local r = remote
		local payload = PerfMinute.clientReport(tally, memoryMb())
		if r then
			r:FireServer(payload)
		end
	end
end

function PerfReportController:Init() end

function PerfReportController:Start()
	if not R.Live and not RunService:IsStudio() then
		return
	end
	remote = Net.ReplayState()
	RunService.PreRender:Connect(PerfProbe.wrap("PerfReportController.frame", frame))
end

return PerfReportController

--!strict
-- Single source of RemoteEvent names. The server creates them in ReplicatedStorage.Remotes at boot
-- (Net.createRemotes); clients wait for them. Payload types are documented in Types.luau.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "Remotes"

local Net = {}

Net.Names = table.freeze({
	"BallTrajectory", -- Types.BallTrajectoryPayload, server -> all
	"TouchRequest", -- Types.TouchRequestPayload, client -> server
	"TouchRejected", -- Types.TouchRejectedPayload, server -> client
	"MatchState", -- Types.MatchStatePayload, server -> all
	"PlayerState", -- Types.PlayerStatePayload, server -> client
	"ActionState", -- Types.ActionStatePayload, client -> server (T-009)
	"PracticeCommand", -- Types.PracticeCommandPayload, client -> server (T-013)
	"TuneRequest", -- Types.TuneRequestPayload, client -> server (T-031)
	"TuneState", -- Types.TuneStatePayload, server -> all (T-031)
	"SettingsState", -- saved settings (SettingsSchema shape, partial), server -> one client on join (T-041)
	"SettingsSave", -- the client's settings (SettingsSchema shape), client -> server, debounced (T-041)
	"ServeToss", -- Types.ServeTossPayload, client -> server (T-048)
	"TechniqueRequest", -- Types.TechniqueRequestPayload, client -> server (T-067)
	"TechniqueResult", -- Types.TechniqueResultPayload, server -> the requesting client (T-067)
	"Freeze", -- Types.FreezePayload, server -> all (T-067 Stillpoint)
	"StillpointPick", -- Types.StillpointPickPayload, client -> server (T-068)
	"PracticeDummies", -- Types.PracticeDummiesPayload, client -> server (T-068)
	"FaceRequest", -- Types.FaceRequestPayload, server -> one client (R-043)
	"ReplayList", -- C->S anything (request) / S->C { rounds = { ReplayTrack.Header } } (T-086)
	"ReplayFetch", -- C->S { roundId } / S->C { roundId, index, count, data: buffer } chunks (T-086)
	"ReplayState", -- C->S { open: boolean }: the replay menu opened / closed (T-086, NetInReplay)
	"ActionRejected", -- Types.ActionRejectedPayload, server -> one client: a refused dive (R-040)
	"RootReport", -- Types.RootReportPayload, client -> server: the client's own root at its clientTime (R-064)
})

-- Server only. Creates the Remotes folder and one RemoteEvent per name. Idempotent.
function Net.createRemotes()
	assert(RunService:IsServer(), "Net.createRemotes is server-only")
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		local newFolder = Instance.new("Folder")
		newFolder.Name = FOLDER_NAME
		newFolder.Parent = ReplicatedStorage
		folder = newFolder
	end
	assert(folder, "Remotes folder missing")
	for _, name in Net.Names do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

local function getRemote(name: string): RemoteEvent
	local folder: Instance
	if RunService:IsServer() then
		local found = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		assert(found, "Net.createRemotes must run before remotes are used")
		folder = found
	else
		folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	end
	local remote = if RunService:IsServer() then folder:FindFirstChild(name) else folder:WaitForChild(name)
	assert(remote and remote:IsA("RemoteEvent"), `Remote {name} missing`)
	return remote
end

function Net.BallTrajectory(): RemoteEvent
	return getRemote("BallTrajectory")
end

function Net.TouchRequest(): RemoteEvent
	return getRemote("TouchRequest")
end

function Net.TouchRejected(): RemoteEvent
	return getRemote("TouchRejected")
end

function Net.MatchState(): RemoteEvent
	return getRemote("MatchState")
end

function Net.PlayerState(): RemoteEvent
	return getRemote("PlayerState")
end

function Net.ActionState(): RemoteEvent
	return getRemote("ActionState")
end

function Net.PracticeCommand(): RemoteEvent
	return getRemote("PracticeCommand")
end

function Net.TuneRequest(): RemoteEvent
	return getRemote("TuneRequest")
end

function Net.TuneState(): RemoteEvent
	return getRemote("TuneState")
end

function Net.SettingsState(): RemoteEvent
	return getRemote("SettingsState")
end

function Net.SettingsSave(): RemoteEvent
	return getRemote("SettingsSave")
end

function Net.ServeToss(): RemoteEvent
	return getRemote("ServeToss")
end

function Net.ActionRejected(): RemoteEvent
	return getRemote("ActionRejected")
end

function Net.RootReport(): RemoteEvent
	return getRemote("RootReport")
end

function Net.FaceRequest(): RemoteEvent
	return getRemote("FaceRequest")
end

function Net.TechniqueRequest(): RemoteEvent
	return getRemote("TechniqueRequest")
end

function Net.TechniqueResult(): RemoteEvent
	return getRemote("TechniqueResult")
end

function Net.Freeze(): RemoteEvent
	return getRemote("Freeze")
end

function Net.StillpointPick(): RemoteEvent
	return getRemote("StillpointPick")
end

function Net.PracticeDummies(): RemoteEvent
	return getRemote("PracticeDummies")
end

function Net.ReplayList(): RemoteEvent
	return getRemote("ReplayList")
end

function Net.ReplayFetch(): RemoteEvent
	return getRemote("ReplayFetch")
end

function Net.ReplayState(): RemoteEvent
	return getRemote("ReplayState")
end

return Net

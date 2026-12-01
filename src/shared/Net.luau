--!strict
-- Single source of RemoteEvent names. The server creates them in ReplicatedStorage.Remotes at boot
-- (Net.createRemotes); clients wait for them. Payload types are documented in Types.luau.
-- R-067: names in NetNames.Unreliable are UnreliableRemoteEvents (RootReport); every other remote is a RemoteEvent.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NetNames = require("./NetNames")

local FOLDER_NAME = "Remotes"

local Net = {}

-- Names and the reliable / unreliable split live in the pure NetNames module (R-067).
Net.Names = NetNames.Names

-- Server only. Creates the Remotes folder and one remote per name, of NetNames.className(name). Idempotent; a child
-- of the wrong class (a stale saved place) is replaced.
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
		local className = NetNames.className(name)
		local existing = folder:FindFirstChild(name)
		if existing and existing.ClassName ~= className then
			existing:Destroy()
			existing = nil
		end
		if not existing then
			local remote = Instance.new(className :: any)
			remote.Name = name
			remote.Parent = folder
		end
	end
end

local function findRemote(name: string): Instance?
	local folder: Instance
	if RunService:IsServer() then
		local found = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		assert(found, "Net.createRemotes must run before remotes are used")
		folder = found
	else
		folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	end
	return if RunService:IsServer() then folder:FindFirstChild(name) else folder:WaitForChild(name)
end

local function getRemote(name: string): RemoteEvent
	assert(not NetNames.isUnreliable(name), `Remote {name} is unreliable; use getUnreliable`)
	local remote = findRemote(name)
	assert(remote and remote:IsA("RemoteEvent"), `Remote {name} missing`)
	return remote
end

local function getUnreliable(name: string): UnreliableRemoteEvent
	assert(NetNames.isUnreliable(name), `Remote {name} is reliable; use getRemote`)
	local remote = findRemote(name)
	assert(remote and remote:IsA("UnreliableRemoteEvent"), `Remote {name} missing`)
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

-- R-067: unreliable (a lost report never holds back a touch claim; HistoryStamp drops out-of-order ones).
function Net.RootReport(): UnreliableRemoteEvent
	return getUnreliable("RootReport")
end

-- T-099 part 2: the team heat map (HeatMapService). The server sends a team's map only to that team's players.
function Net.HeatMap(): RemoteEvent
	return getRemote("HeatMap")
end

-- T-118: the owner menu's People switch (client -> server; RoleService, owner-gated).
function Net.OwnerCommand(): RemoteEvent
	return getRemote("OwnerCommand")
end

-- T-136: the set call (client -> server request; server -> the caller's team: the active call / a refusal).
function Net.SetCall(): RemoteEvent
	return getRemote("SetCall")
end

function Net.AutoPosition(): RemoteEvent
	return getRemote("AutoPosition")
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

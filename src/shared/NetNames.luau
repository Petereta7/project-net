--!strict
-- NetNames (R-067): the pure half of Net. Every remote's name, which ones are unreliable, and a conservative size
-- estimate for payloads sent on an unreliable remote. No Roblox services, so the Lune tests can require it.
--
-- Reliable vs unreliable (R-067, class K replication order / G latency):
--   * A RemoteEvent is reliable and ordered: one lost packet holds back every later message on that player's
--     channel until it is resent, including touch claims queued behind it.
--   * An UnreliableRemoteEvent may drop or reorder a message and never holds anything back.
--   * Only streams whose old messages are worthless go unreliable. Today that is RootReport: HistoryStamp drops an
--     out-of-order report ("out_of_order", not a trust failure) and a gap only falls back to the server root.
--   * Every touch / action / state remote stays reliable.
--
-- payloadBytes(v) is an upper-bound estimate of Roblox's binary encoding (per value: a type tag plus the data;
-- numbers as doubles, a CFrame as 12 float32s, a string as length + bytes, a table as its entries). Roblox drops an
-- unreliable message over Config.Net.UnreliableMaxBytes, so a payload must estimate under it with room to spare.

local NetNames = {}

NetNames.Names = table.freeze({
	"BallTrajectory", -- Types.BallTrajectoryPayload, server -> all
	"TouchRequest", -- Types.TouchRequestPayload, client -> server
	"TouchRejected", -- Types.TouchRejectedPayload, server -> client
	"MatchState", -- Types.MatchStatePayload, server -> all
	"PlayerState", -- Types.PlayerStatePayload, server -> client
	"ActionState", -- Types.ActionStatePayload, client -> server (T-009)
	"PracticeCommand", -- Types.PracticeCommandPayload, client -> server (T-013)
	"TuneRequest", -- C->S Types.TuneRequestPayload (T-031) / S->C Types.TuneAckPayload, the requester only (R-183)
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
	"ReplayState", -- C->S { open: boolean }: the replay menu opened / closed (T-086, NetInReplay); also C->S { perf }: the
	-- client's once-a-minute perf report (T-139 part 2, PerfMinute; RecorderService takes it, ReplayService ignores it)
	"ActionRejected", -- Types.ActionRejectedPayload, server -> one client: a refused dive (R-040)
	"RootReport", -- Types.RootReportPayload, client -> server: the client's own root at its clientTime (R-064), UNRELIABLE (R-067)
	"HeatMap", -- C->S anything (request; the server decides the team) / S->C HeatMapFeed.Payload, own team only (T-099)
	"OwnerCommand", -- Types.OwnerCommandPayload, client -> server, owner only (T-118: { kind = "role", userId, role })
	"SetCall", -- C->S Types.SetCallRequestPayload / S->C Types.SetCallPayload, the caller's team only (T-136)
	"AutoPosition", -- AutoPositions.FadePayload, server -> the moved player: it was put on its rally-start spot (T-132 slice 2)
})

-- The remotes created as UnreliableRemoteEvent. Everything else is a RemoteEvent.
NetNames.Unreliable = table.freeze({
	RootReport = true,
} :: { [string]: boolean })

function NetNames.isUnreliable(name: string): boolean
	return NetNames.Unreliable[name] == true
end

-- The instance class Net.createRemotes makes for a name.
function NetNames.className(name: string): string
	return if NetNames.isUnreliable(name) then "UnreliableRemoteEvent" else "RemoteEvent"
end

local TAG = 1

-- Upper-bound encoded size of one value, in bytes (see the header). Unknown types count 64 bytes.
function NetNames.payloadBytes(value: unknown): number
	local kind = typeof(value)
	if kind == "nil" or kind == "boolean" then
		return TAG + 1
	elseif kind == "number" then
		return TAG + 8
	elseif kind == "string" then
		return TAG + 4 + #(value :: string)
	elseif kind == "Vector3" then
		return TAG + 12
	elseif kind == "CFrame" then
		return TAG + 48
	elseif kind == "buffer" then
		return TAG + 4 + buffer.len(value :: buffer)
	elseif kind == "table" then
		local total = TAG + 4
		for k, v in value :: { [unknown]: unknown } do
			total += NetNames.payloadBytes(k) + NetNames.payloadBytes(v)
		end
		return total
	end
	return 64
end

return NetNames

--!strict
-- T-114 part 2: when the server's debug bridges (ServerStorage.NetDebug.*) exist. In Studio (MCP execute_luau runs in
-- another VM and reaches the live services only through these BindableFunctions), and in an engine-test task on the
-- private test place: the task script sets Workspace attribute NetEngineTest before it requires anything
-- (tests/EngineCloud.taskScript), so the services see it at Start. A client can't set a server attribute (attributes
-- replicate server -> client only), and the real game's scripts never set it, so a live game server never has them.
-- The scenarios (tests/engine) drive the game only through these bridges, so the same scenario runs in Studio too.

local DebugGate = {}

DebugGate.ENGINE_ATTRIBUTE = "NetEngineTest"

-- The rule, pure (tests/DebugGate.spec): Studio, or the engine-test attribute is exactly `true`.
function DebugGate.allowed(isStudio: boolean, engineAttribute: unknown): boolean
	return isStudio == true or engineAttribute == true
end

function DebugGate.on(): boolean
	return DebugGate.allowed(
		game:GetService("RunService"):IsStudio(),
		workspace:GetAttribute(DebugGate.ENGINE_ATTRIBUTE)
	)
end

return DebugGate

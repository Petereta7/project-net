--!strict
-- T-114: start the game's server inside an engine-test task (the place's own scripts don't start by themselves in a
-- Luau Execution task): Net.createRemotes + every Service Init / Start, as src/server/init.server.luau does. Once per
-- task VM. When the services already run (ServerStorage.NetDebug.BotDebug exists: Studio Play with the game's own
-- bootstrap, or a scenario that already booted), it does nothing, so a scenario can be dry-run in Studio too.
-- Then the debug bridges the scenarios use (DebugGate: Studio or NetEngineTest) are looked up.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Boot = {}

export type Info = { booted: boolean, count: number, names: { string } }

function Boot.services(): Info
	local nd = ServerStorage:FindFirstChild("NetDebug")
	if nd and nd:FindFirstChild("BotDebug") then
		return { booted = false, count = 0, names = {} }
	end
	local server = ServerScriptService:WaitForChild("Server", 5)
	assert(server, "ServerScriptService.Server is missing")
	local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net")) :: any
	Net.createRemotes()
	local folder = server:WaitForChild("Services")
	local children = folder:GetChildren()
	table.sort(children, function(a: Instance, b: Instance): boolean
		return a.Name < b.Name
	end)
	local mods: { any } = {}
	local names: { string } = {}
	for _, c in children do
		if c:IsA("ModuleScript") then
			table.insert(mods, require(c) :: any)
			table.insert(names, c.Name)
		end
	end
	for _, m in mods do
		m:Init()
	end
	for _, m in mods do
		m:Start()
	end
	print(`[ENGINE] boot services = {#mods}`)
	return { booted = true, count = #mods, names = names }
end

-- A debug bridge (BindableFunction under ServerStorage.NetDebug); errors when it's missing.
function Boot.bridge(name: string): BindableFunction
	local nd = ServerStorage:WaitForChild("NetDebug", 5)
	local fn = nd and nd:FindFirstChild(name)
	assert(fn and fn:IsA("BindableFunction"), `no ServerStorage.NetDebug.{name}`)
	return fn
end

return Boot

--!strict
-- Server bootstrap: create remotes, require every Service, Init all, then Start all (ARCHITECTURE 2).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local DebugGate = require(script.DebugGate)
local Net = require(ReplicatedStorage.Shared.Net)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Tune = require(ReplicatedStorage.Shared.Tune)

-- R-159: an unlisted Tune path errors in Studio (found while building); in the live game it warns once and uses Config.
Tune.setStrict(RunService:IsStudio())
-- T-139: before any Start, so every per-frame handler is wrapped (Studio / engine test, or the live flag); else a no-op.
PerfProbe.setAvailable(DebugGate.on() or Config.Debug.PerfProbe == true)

type Module = {
	Init: (self: any) -> (),
	Start: (self: any) -> (),
}

local function loadModules(folder: Instance): { Module }
	local children = folder:GetChildren()
	table.sort(children, function(a: Instance, b: Instance): boolean
		return a.Name < b.Name
	end)
	local modules: { Module } = {}
	for _, child in children do
		if child:IsA("ModuleScript") then
			local module = (require(child) :: any) :: Module
			assert(type(module.Init) == "function", `{child.Name} is missing Init`)
			assert(type(module.Start) == "function", `{child.Name} is missing Start`)
			table.insert(modules, module)
		end
	end
	return modules
end

Net.createRemotes()

local services = loadModules(script:WaitForChild("Services"))
for _, service in services do
	service:Init()
end
for _, service in services do
	service:Start()
end

print("[NET] Server ready")

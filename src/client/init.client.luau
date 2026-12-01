--!strict
-- Client bootstrap: require every Controller, Init all, then Start all (ARCHITECTURE 2).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Tune = require(ReplicatedStorage.Shared.Tune)

-- R-159: an unlisted Tune path errors in Studio (found while building); in the live game it warns once and uses Config.
Tune.setStrict(RunService:IsStudio())
-- T-139: before any Start, so every per-frame handler is wrapped (Studio, or the live flag); otherwise wrap is a no-op.
PerfProbe.setAvailable(RunService:IsStudio() or Config.Debug.PerfProbe == true)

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

local controllers = loadModules(script:WaitForChild("Controllers"))
for _, controller in controllers do
	controller:Init()
end
for _, controller in controllers do
	controller:Start()
end

print("[NET] Client ready")

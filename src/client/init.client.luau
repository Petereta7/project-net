--!strict
-- Client bootstrap: require every Controller, Init all, then Start all (ARCHITECTURE 2).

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

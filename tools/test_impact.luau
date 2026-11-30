--!strict
-- T-123 part 2: print which specs `lune run tools/check_all` would run for the working tree (tests/TestImpact), and why.
-- Usage (repo root): lune run tools/test_impact [<changed path> ...]
--   no paths: the change since `git merge-base HEAD origin/main` + untracked (what check_all uses)
--   paths:    pretend exactly these files changed (to see what a change would select)
local process = require("@lune/process")
local ImpactIO = require("./ImpactIO")
local TestImpact = require("../tests/TestImpact")

local sel: TestImpact.Selection
if #process.args > 0 then
	local g = ImpactIO.graph()
	if g == nil then
		print("test_impact: git ls-files failed; run from the repo root")
		process.exit(1)
	end
	sel = TestImpact.select(g :: TestImpact.Graph, process.args)
else
	sel = ImpactIO.select()
end
print(`changed ({#sel.changed}): {table.concat(sel.changed, " ")}`)
print(TestImpact.summary(sel))
if not sel.full then
	for _, s in sel.specs do
		print(`  {s}  <- {sel.why[s]}`)
	end
	for i = #sel.specs + 1, #sel.lines do
		print(`  {sel.lines[i]}  <- smoke`)
	end
end

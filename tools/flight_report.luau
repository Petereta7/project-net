--!strict
-- T-076 §9: prints the flight metric (tests/FlightSim) per scenario: the longest still run and the largest speed jump per
-- joint. Usage: lune run tools/flight_report
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local FlightSim = require("../tests/FlightSim")

for _, scn in FlightSim.scenarios() do
	local rep = FlightSim.report(FlightSim.run(scn))
	print(string.format("== %s (air %.3f s)", scn.name, rep.airTime))
	for _, j in FlightSim.JOINTS do
		print(
			string.format(
				"  %-14s still %d @ %.3f   jump %6.1f @ %.3f   hold-only jump %6.1f @ %.3f",
				j,
				rep.stillRun[j] or 0,
				rep.stillAt[j] or 0,
				rep.maxJump[j] or 0,
				rep.maxJumpAt[j] or 0,
				rep.holdJump[j] or 0,
				rep.holdJumpAt[j] or 0
			)
		)
	end
end

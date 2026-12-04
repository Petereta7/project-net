--!strict
-- T-160 item 4: the determinism lint's allow-file (tests/DeterminismLint.luau has the rules; the spec runs them).
-- One entry per (file, rule): `max` caps the count, `reason` says why each hit is safe. A new hit over the cap fails the
-- spec: remove it (GameClock / the sim's own clock, a seeded Random, sorted keys or an array walk), or raise the cap here
-- with a reason a reviewer can check. "Audited" = every hit in that file was read at T-160 and is order-free (a lookup,
-- a per-key write, a key list that is sorted next, an integer count). "Grandfathered" = not read loop by loop yet.
local DeterminismLint = require("./DeterminismLint")

local KEYED = DeterminismLint.KEYED

local ALLOW: { DeterminismLint.Allow } = {
	-- Engine / wall-clock modules in src/shared (not on the sim path)
	{
		file = "src/shared/GameClock.luau",
		kind = "game:",
		max = 2,
		reason = "the one game clock: GetService(RunService / Workspace) for the server time and freeze state",
	},
	{
		file = "src/shared/GameClock.luau",
		kind = "os.clock",
		max = 1,
		reason = "the local clock GameClock builds game time from (tests/ClockLint caps it too)",
	},
	{
		file = "src/shared/GameClock.luau",
		kind = "GetServerTimeNow",
		max = 1,
		reason = "realNow: the server time GameClock builds game time from (the one place it is read; STANDBY Dec 4 rule)",
	},
	{
		file = "src/shared/Net.luau",
		kind = "game:",
		max = 2,
		reason = "the remotes' home: GetService(ReplicatedStorage / RunService); never required by the sim",
	},
	-- Sim path: wall-clock timing that never feeds play
	{
		file = "src/shared/PerfProbe.luau",
		kind = "os.clock",
		max = 2,
		reason = "T-139 frame probe: the default (injectable) clock measures real handler ms; play never reads it",
	},
	{
		file = "tests/MatchSim.luau",
		kind = "os.clock",
		max = 2,
		reason = "the optional onStep hook (pass_land / ReadCause readers) gets the step's real ms; play never reads it",
	},
	{
		file = "tools/match_record.luau",
		kind = "os.clock",
		max = 2,
		reason = "each match's wall time on its printed progress line; play never reads it",
	},
	-- Sim path: keyed loops, audited (order-free)
	{
		file = "src/shared/JumpSetTally.luau",
		kind = KEYED,
		max = 2,
		reason = "audited: addWhy adds integer counts per key; listOf sorts the keys it collects",
	},
	{
		file = "src/shared/MatchLog.luau",
		kind = KEYED,
		max = 2,
		reason = "audited: isArray only checks key types / counts; the encoder collects keys and sorts them",
	},
	{
		file = "src/shared/PerfMinute.luau",
		kind = KEYED,
		max = 1,
		reason = "audited: copies reports into a string-keyed map (per-key write; JSON output)",
	},
	{
		file = "src/shared/PerfProbe.luau",
		kind = KEYED,
		max = 2,
		reason = "audited: both collect rows that are sorted (by ms, then name) before use; perf only",
	},
	{
		file = "src/shared/StillpointMath.luau",
		kind = KEYED,
		max = 3,
		reason = "audited: cellCentres returns an array (n = cell index); defs keys are sorted before the walk",
	},
	{
		file = "src/shared/TeamIntent.luau",
		kind = KEYED,
		max = 2,
		reason = "audited: claims() writes per id; coverage() counts integer claims per cell, then walks the snapshot",
	},
	{
		file = "src/shared/Tune.luau",
		kind = KEYED,
		max = 6,
		reason = "audited: path lists are sorted, the change test is a boolean, overrides are per-key writes / checks",
	},
	{
		file = "tests/BotParams.luau",
		kind = KEYED,
		max = 3,
		reason = "audited: per-key copy, per-key validation (first error may differ: a message only), encode sorts",
	},
	{
		file = "tests/MatchMetrics.luau",
		kind = KEYED,
		max = 3,
		reason = "audited: per-team sums over arrays, per-key flags, per-key list fills (report only)",
	},
	{
		file = "tests/MatchRecord.luau",
		kind = KEYED,
		max = 5,
		reason = "audited: tune per-key copies; edges is an array (k = index); reason lines are report text only",
	},
	{
		file = "tools/match_record.luau",
		kind = KEYED,
		max = 2,
		reason = "audited: decoded params JSON copied per key into the team / tune sets (per-key writes)",
	},
	-- Sim path: keyed loops, grandfathered (lane B's bot files + MatchSim; audit owed by B, see STATUS-C T-160)
	{
		file = "src/shared/BotBrain.luau",
		kind = KEYED,
		max = 13,
		reason = "grandfathered at T-160: loops by bot id over picks / claims / covers; hash stable on one Luau build",
	},
	{
		file = "src/shared/BotDriver.luau",
		kind = KEYED,
		max = 13,
		reason = "grandfathered at T-160: per-body task loops keyed by bot id; hash stable on one Luau build",
	},
	{
		file = "src/shared/BotTeam.luau",
		kind = KEYED,
		max = 5,
		reason = "grandfathered at T-160: defender / column maps (VISIBLE_FIELDS is a set check); not read loop by loop",
	},
	{
		file = "tests/MatchSim.luau",
		kind = KEYED,
		max = 4,
		reason = "grandfathered at T-160: team params, a record copy, task / start-spot maps keyed by bot id",
	},
}

return ALLOW

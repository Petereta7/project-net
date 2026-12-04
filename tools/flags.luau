--!strict
-- T-160 item 2 (A2, docs/handbook/07): the flag ledger report from the FLAG tags in src/shared/Config.luau
-- (tests/FlagLedger): BUILT / MEASURED (undecided) / KILLED-not-deleted / FLIPPED-not-deleted / RELEASE, plus
-- malformed tags, untagged switches and state / default mismatches. Exit 0 always (a report, never a gate; check_all
-- prints the same warnings).
--
-- Usage (repo root): lune run tools/flags
local fs = require("@lune/fs")
local FlagLedger = require("../tests/FlagLedger")

local stdio = require("@lune/stdio")

stdio.write(FlagLedger.report(FlagLedger.parse(fs.readFile(FlagLedger.CONFIG))))

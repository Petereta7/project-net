--!strict
-- T-119: print the guarded tree's fingerprint (tests/CommitGuard, the value tools/check_all writes to the pass file).
-- check_all --host runs it on the VM before and after the remote test_all; anyone may run it to compare two trees.
--
-- Usage (repo root): lune run tools/guard_fingerprint
local process = require("@lune/process")
local CommitGuard = require("../tests/CommitGuard")
local deps = require("./GuardDeps")

local fp = CommitGuard.currentFingerprint(deps)
if fp == nil then
	print("guard_fingerprint: `git ls-files` failed; run from the repo root")
	process.exit(1)
end
print(fp)

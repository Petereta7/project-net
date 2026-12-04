--!strict
-- T-160 item 1 (O2): measure this tree's default hash and, with --record, write it to tools/default_hash.txt (the
-- record check_all compares against; tests/DefaultHash).
--
-- It runs `sim_sweep <DefaultHash.ARGS> --phases 1 --metrics-only` into a fresh folder: a sweep registered with the same
-- inputs (any finished --phases 1 run of these seeds on the same sim closure) is a cache hit, checked by one re-run
-- seed (~1 min); otherwise the 60 sets run (~15 min local). The hash is that sweep's p0 report hash (= the plain
-- 60 x set default sweep's). --record also writes the sha, the input key and the per-file manifest, so check_all can
-- name the files that changed since.
--
-- --check: run nothing; print check_all's gate lines (`[check_all] default hash: <recorded> -> <now>`, tests/DefaultHash)
-- and exit 0 (3 when a line is a WARN). check_all runs this as a subprocess (Config needs tests/Loader's Roblox types).
--
-- Usage (repo root): lune run tools/default_hash [--record | --check]
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local fs = require("@lune/fs")
local process = require("@lune/process")
local DateTime = require("@lune/datetime")
local DefaultHash = require("../tests/DefaultHash")
local DefaultHashIO = require("./DefaultHashIO")

local record = false
local check = false
for _, a in process.args do
	if a == "--record" then
		record = true
	elseif a == "--check" then
		check = true
	else
		print(`default_hash: unknown option {a}`)
		print("usage: lune run tools/default_hash [--record | --check]")
		process.exit(2)
	end
end
if check then
	local lines, warn = DefaultHashIO.checkLines()
	for _, l in lines do
		print(l)
	end
	process.exit(if warn then 3 else 0)
end

local before = DefaultHashIO.now()
if before.off then
	print(`default_hash: no sim input key ({before.off}); can't tie a hash to this tree`)
	process.exit(1)
end
local N = 1
local key = before.keys[N]
local out = `.cache/sweeps/defaulthash/{string.sub(key, 1, 12)}-{DateTime.now().unixTimestampMillis}`
local args = { "run", "tools/sim_sweep" }
for _, a in DefaultHash.ARGS do
	table.insert(args, a)
end
for _, a in { "--phases", tostring(N), "--metrics-only", "--out", out } do
	table.insert(args, a)
end
print(`default_hash: lune {table.concat(args, " ")}`)
local res = process.exec("lune", args, { stdio = "inherit" })
if not res.ok then
	print(`default_hash: sim_sweep failed (exit {res.code})`)
	process.exit(1)
end
local hash = DefaultHashIO.p0Hash(out)
if hash == nil then
	print(`default_hash: no p0 report hash in {out}`)
	process.exit(1)
end
local after = DefaultHashIO.now()
if after.keys[N] ~= key then
	print("default_hash: the sim inputs changed while the sweep ran; run it again")
	process.exit(1)
end
local okSha, shaRes = pcall(process.exec, "git", { "rev-parse", "--short=8", "HEAD" })
local sha = if okSha and shaRes.ok then (string.gsub(shaRes.stdout, "%s+$", "")) else "unknown"
print(`default_hash: {hash} (inputs {string.sub(key, 1, 12)}, HEAD {sha}; {out})`)
if record then
	fs.writeFile(
		DefaultHash.RECORD,
		DefaultHash.encode({ hash = hash, sha = sha, phases = N, key = key, files = after.files })
	)
	print(`default_hash: recorded in {DefaultHash.RECORD}`)
end

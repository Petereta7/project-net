--!strict
-- T-160 item 3 (handbook 02 rule M1): the claim check's pure half. tools/hook_claim is the IO (a git `commit-msg` hook
-- that tools/setup installs); tests/ClaimCheck.spec.luau holds the rows. **Warning only**: the hook always exits 0.
--
-- A commit whose subject starts with a unit ID (`T-160: …`, `T-168.1: …`, `R-187 …`, `A-163 (Q-118, …)`) and whose
-- staged paths touch src/ or tests/ should have a claim line for that ID in the committer's own
-- coord/coder/CLAIMS-<lane>.md (the working-tree copy, so a claim riding in the same commit counts). A claim line is
-- any line whose first token is that ID (handbook 02: "the claim line's first token is the exact ID"). IDs compare by
-- their base (`T-168.1` and `T-168 slice 2` both match a `T-168…` claim): sub-units are claimed under many spellings.
-- A-### units count like T / R ones (the Architect queues answers as units: A-159, A-163). Commits that don't start
-- with an ID (claims, `architect:`, `X-###: results`, `refactor:`) aren't checked.
--
-- The lane: `git config pnet.lane` (tools/setup --lane sets it), else the clone's folder name (project-net = A,
-- project-net-b = B, project-net-c = C, as PROTOCOL.md "Two Coders" / "Third Coder" name them). Unknown -> a
-- one-line hint instead of a check.

local ClaimCheck = {}

ClaimCheck.CODE_DIRS = { "src/", "tests/" }

-- The subject's unit ID (base form, e.g. "T-168"), or nil when the subject doesn't start with one.
function ClaimCheck.commitId(message: string): string?
	for line in string.gmatch(message, "[^\r\n]+") do
		if string.sub(line, 1, 1) ~= "#" and string.match(line, "%S") then
			return string.match(line, "^%s*([TRA]%-%d+)%f[^%d]")
		end
	end
	return nil
end

function ClaimCheck.touchesCode(paths: { string }): boolean
	for _, p in paths do
		for _, d in ClaimCheck.CODE_DIRS do
			if string.sub(p, 1, #d) == d then
				return true
			end
		end
	end
	return false
end

-- Base IDs of every claim line (first token) in a CLAIMS file.
function ClaimCheck.claimIds(text: string): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		local id = string.match(line, "^[%s%-%*]*([TRA]%-%d+)%f[^%d]")
		if id then
			out[id] = true
		end
	end
	return out
end

-- "A" / "B" / "C" or nil. `configured` = `git config pnet.lane` (nil / "" when unset); `top` = the repo's top folder.
function ClaimCheck.laneOf(configured: string?, top: string): string?
	local c = if configured then string.upper((string.gsub(configured, "%s", ""))) else ""
	if c == "A" or c == "B" or c == "C" then
		return c
	end
	local name = string.lower(string.match(top, "([^/\\]+)[/\\]*$") or "")
	if name == "project-net" then
		return "A"
	end
	local suffix = string.match(name, "^project%-net%-([bc])$")
	return if suffix then string.upper(suffix) else nil
end

function ClaimCheck.claimsFile(lane: string): string
	return `coord/coder/CLAIMS-{lane}.md`
end

-- nil = nothing to say; else the warning line(s). `claimsText` nil = the lane's CLAIMS file can't be read.
function ClaimCheck.decide(message: string, staged: { string }, lane: string?, claimsText: string?): string?
	local id = ClaimCheck.commitId(message)
	if id == nil or not ClaimCheck.touchesCode(staged) then
		return nil
	end
	if lane == nil then
		return `claim check: {id} touches src/ or tests/, but this clone's lane is unknown `
			.. "(run `lune run tools/setup --lane A|B|C`); not checked"
	end
	local file = ClaimCheck.claimsFile(lane)
	if claimsText == nil then
		return `claim check: {id} touches src/ or tests/, but {file} can't be read; not checked`
	end
	if ClaimCheck.claimIds(claimsText)[id] then
		return nil
	end
	return `claim check (warning only): {id} touches src/ or tests/ but {file} has no line starting with {id}. `
		.. "Handbook 02 (M1): claim and push the claim before editing src/."
end

return ClaimCheck

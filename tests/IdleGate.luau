--!strict
-- T-174 part 2 (plan U1): the pure half of the coder loops' idle gate (IO: tools/idle_gate.luau; callers:
-- tools/coder-loop.ps1 / .sh).
--
-- After an IDLE result a lane waits 2 -> 4 -> 8 -> 15 min (STEPS; a WORKED / error / wake resets the streak). The
-- wait costs 0 tokens: every PollEvery s the loop runs `idle_gate poll`, which fetches origin and wakes the lane at
-- once when
--   * a file in WATCH changed between the lane's last-seen sha (`idle_gate mark`, written at every iteration start to
--     .cache/idlegate-<lane>) and origin/main. A commit that only changes coord/architect/STATE.md (or anything else
--     not in WATCH) never wakes it;
--   * origin/main's head commit has a failed check run (RED_CONCLUSIONS) the lane hasn't woken for yet (redSeen: one
--     wake per red head, not one per poll).
-- The longest step is 15 min, so a lane runs at least once every 15 min regardless.
-- A gate error (fetch / diff failed) sleeps: the 15-min cap bounds the delay, and a broken network must not burn tokens.

local IdleGate = {}

IdleGate.STEPS = { 120, 240, 480, 900 }
IdleGate.PollEvery = 20
-- Seconds between red-main checks: through `gh api` (authenticated), or the public REST API by curl when gh is
-- missing (60 unauthenticated calls per hour per IP, shared by three lanes: 3 x 12 = 36).
IdleGate.RedEveryGh = 60
IdleGate.RedEveryCurl = 300

-- Exact paths, plus every coord/coder/CLAIMS-<lane>.md (isWatched).
IdleGate.WATCH = {
	"coord/architect/TASKS.md",
	"coord/architect/REVIEWS.md",
	"coord/architect/ANSWERS.md",
	"coord/architect/RUN_REQUESTS.md",
	"coord/PROTOCOL.md",
	"tools/coder-prompt.md",
	"coord/HUMAN.md",
}
IdleGate.CLAIMS_PATTERN = "^coord/coder/CLAIMS%-[^/]+%.md$"

IdleGate.RED_CONCLUSIONS = { failure = true, timed_out = true, startup_failure = true }

-- The wait after the n-th IDLE in a row (n >= 1).
function IdleGate.backoff(n: number): number
	local i = math.clamp(math.floor(n), 1, #IdleGate.STEPS)
	return IdleGate.STEPS[i]
end

function IdleGate.isWatched(path: string): boolean
	local p = string.gsub(path, "\\", "/")
	p = string.gsub(p, "^%./", "")
	if table.find(IdleGate.WATCH, p) then
		return true
	end
	return string.match(p, IdleGate.CLAIMS_PATTERN) ~= nil
end

-- The watched paths in `git diff --name-only` output (any line ending).
function IdleGate.hits(nameOnly: string): { string }
	local out = {}
	for line in string.gmatch(nameOnly, "[^\r\n]+") do
		local p = string.match(line, "^%s*(.-)%s*$") :: string
		if p ~= "" and IdleGate.isWatched(p) then
			table.insert(out, p)
		end
	end
	return out
end

-- True when a decoded `GET /repos/{o}/{r}/commits/{sha}/check-runs` body has a completed run with a red conclusion.
-- Runs still in progress, skipped, neutral, cancelled or successful are not red.
function IdleGate.isRed(body: any): boolean
	if type(body) ~= "table" or type(body.check_runs) ~= "table" then
		return false
	end
	for _, run in body.check_runs do
		if
			type(run) == "table"
			and run.status == "completed"
			and IdleGate.RED_CONCLUSIONS[run.conclusion]
		then
			return true
		end
	end
	return false
end

-- "owner/repo" from a GitHub remote URL (https or ssh, with or without .git); nil for anything else.
function IdleGate.repoSlug(url: string): string?
	local u = string.match(url, "^%s*(.-)%s*$") :: string
	local slug = string.match(u, "^https?://[^/]*github%.com/([^/]+/[^/]+)$")
		or string.match(u, "^git@github%.com:([^/]+/[^/]+)$")
		or string.match(u, "^ssh://git@github%.com/([^/]+/[^/]+)$")
	if not slug then
		return nil
	end
	slug = string.gsub(slug, "%.git$", "")
	slug = string.gsub(slug, "/$", "")
	return slug
end

export type State = { lastSeen: string?, redSeen: string?, redNextAt: number }

function IdleGate.parseState(text: string?): State
	local s: State = { redNextAt = 0 }
	if not text then
		return s
	end
	for line in string.gmatch(text, "[^\r\n]+") do
		local k, v = string.match(line, "^%s*(%a+)=(%S*)%s*$")
		if k == "lastSeen" and v ~= "" then
			s.lastSeen = v
		elseif k == "redSeen" and v ~= "" then
			s.redSeen = v
		elseif k == "redNextAt" then
			s.redNextAt = tonumber(v) or 0
		end
	end
	return s
end

function IdleGate.formatState(s: State): string
	local lines = {}
	if s.lastSeen then
		table.insert(lines, `lastSeen={s.lastSeen}`)
	end
	if s.redSeen then
		table.insert(lines, `redSeen={s.redSeen}`)
	end
	table.insert(lines, `redNextAt={math.floor(s.redNextAt)}`)
	return table.concat(lines, "\n") .. "\n"
end

-- Whether this poll should ask GitHub about the head's check runs (redNextAt = the last check + its source's period).
function IdleGate.redDue(now: number, nextAt: number): boolean
	return now >= nextAt
end

export type PollInput = {
	head: string, -- origin/main after the fetch
	changed: string?, -- `git diff --name-only <lastSeen> <head>`; nil when the diff failed
	red: boolean?, -- nil when not checked this poll (or the check failed)
	redSeen: string?, -- the red head this lane already woke for
}
export type Decision = { wake: boolean, reason: string, redSeen: string? }

function IdleGate.decide(input: PollInput): Decision
	local redSeen = input.redSeen
	local redNew = input.red == true and input.head ~= input.redSeen
	if input.red == true then
		redSeen = input.head -- whatever wakes this poll, the iteration sees this red head
	end
	local hits = if input.changed then IdleGate.hits(input.changed) else {}
	if #hits > 0 then
		return { wake = true, reason = `watched: {table.concat(hits, " ")}`, redSeen = redSeen }
	end
	if redNew then
		return { wake = true, reason = `red main {string.sub(input.head, 1, 7)}`, redSeen = redSeen }
	end
	if input.changed == nil then
		return { wake = false, reason = "gate error (no diff)", redSeen = redSeen }
	end
	return { wake = false, reason = "nothing watched changed", redSeen = redSeen }
end

return IdleGate

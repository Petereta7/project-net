--!strict
-- T-079 bug-class lints over every src/**/*.luau (comments stripped):
--   class E (clock discipline): GetServerTimeNow, os.clock(, tick(, time( only where ALLOW says, with a reason. Game logic
--     reads GameClock (it stands still during a Stillpoint freeze); a raw clock elsewhere keeps running in the freeze.
--     Each entry caps how many calls the file may have, so a new call in an allowed file still needs a reason here.
--   class J (float32 time): SetAttribute(name, value) whose value is a Vector3.new / Vector2.new / CFrame / Color3 built
--     from a time-named variable. Those types store float32: a server time (~1.7e9 s, or even a few hours of os.clock)
--     loses its fraction. Heuristic; see FLOAT32_CATCHES for what it flags.
local fs = require("@lune/fs")
local expect = require("./expect")

type Allow = { file: string, call: string, max: number, reason: string }

local ALLOW: { Allow } = {
	{
		file = "client/Controllers/InputController.luau",
		call = "os.clock(",
		max = 1,
		reason = "T-220 the move keys' press order (only the order matters; a real key press, not game time)",
	},
	{
		file = "client/Controllers/PerfProbeController.luau",
		call = "os.clock(",
		max = 2,
		reason = "T-139 Studio frame probe: a frame's real duration (a stall is real time; a freeze must not hide it)",
	},
	{
		file = "server/Services/PerfProbeService.luau",
		call = "os.clock(",
		max = 2,
		reason = "T-139 Studio frame probe: a server frame's real duration",
	},
	{
		file = "shared/GameClock.luau",
		call = "GetServerTimeNow",
		max = 1,
		reason = "the one place the server clock is read",
	},
	{
		file = "shared/GameClock.luau",
		call = "os.clock(",
		max = 2,
		reason = "the local / frozen clock is os.clock minus frozen time",
	},
	{
		file = "client/Controllers/BallRenderer.luau",
		call = "os.clock(",
		max = 6,
		reason = "latency timers: the prediction's sentAt / timeout and the [NET] log frame clock (real time by design; R-035: PredictToss's sentAt; R-168: PredictFaultDrop's sentAt)",
	},
	{
		file = "client/ChatFocus.luau",
		call = "os.clock(",
		max = 2,
		reason = "T-122 owner rows: when a TextBox / the chat bar lost focus, so the Esc / Enter that released it still counts as typed (a key-routing gap of ~1 ms, real time by design; a freeze must not stretch it)",
	},
	{
		file = "client/Controllers/BallPhysicsController.luau",
		call = "os.clock(",
		max = 13,
		reason = "T-135 slice 2: the owner tool's demo loop (a drawn loop, not gameplay; it must keep looping through a freeze), the slider drag's TuneRequest flush throttle (TuneService's per-second rate limit) and how long a sent value is trusted before the server's echo: real time by design. T-143 slice 2 (+6): the handle drag's solve throttle (DragSolveEvery) and the sent-value stamps of a drag / undo / the live layer: the same tool clocks",
	},
	{
		file = "client/Controllers/HitboxEditorController.luau",
		call = "os.clock(",
		max = 3,
		reason = "T-111 part 2b: the drag's TuneRequest flush throttle (TuneService's per-second rate limit) and how long a sent value is trusted before the server's echo: real time by design (a freeze must not stall it)",
	},
	{
		file = "server/Services/ReplayService.luau",
		call = "os.clock(",
		max = 2,
		reason = "T-086 sampler budget (CPU time around Sample, measured, not game time)",
	},
	{
		file = "client/Controllers/BodyAnimator.luau",
		call = "os.clock(",
		max = 2,
		reason = "T-087 step 3 replay checkpoint warm-up CPU budget per render frame (GetServerTimeNow does not advance within a frame)",
	},
	{
		file = "server/Services/SettingsService.luau",
		call = "os.clock(",
		max = 8,
		reason = "DataStore budget / write-interval / close waits (real time, not game time)",
	},
	{
		file = "server/Services/AvatarService.luau",
		call = "os.clock(",
		max = 2,
		reason = "the appearance-load wait deadline",
	},
	{
		file = "server/Services/TuneService.luau",
		call = "os.clock(",
		max = 1,
		reason = "the per-player tune request rate window",
	},
	{
		file = "client/Controllers/ContactFeedback.luau",
		call = "os.clock(",
		max = 2,
		reason = "the contact puff (cosmetic; keeps moving during a freeze — fine)",
	},
	{
		file = "client/Controllers/HitboxVisualizer.luau",
		call = "os.clock(",
		max = 1,
		reason = "the hitbox pulse (cosmetic; keeps moving during a freeze — fine)",
	},
	{
		file = "client/Controllers/CameraController.luau",
		call = "os.clock(",
		max = 11,
		reason = "the Stillpoint map-view tween in / out (it runs during the freeze, so it must be real time), T-087's ease back from the replay camera, T-117's ease back from the test lock's free camera, T-118's ease back from the spectator camera, T-162's spike camera kick (start + age; cosmetic, 0.12 s of screen time) and T-189 part C's FOV punch / push kick / shake noise (screen time, cosmetic)",
	},
	{
		file = "client/Controllers/SfxPlayer.luau",
		call = "os.clock(",
		max = 4,
		reason = "T-189 part C: the crowd duck's 0.23 s envelope (screen / ear time, cosmetic; a freeze doesn't stop sound)",
	},
	{
		file = "client/FlashGate.luau",
		call = "os.clock(",
		max = 1,
		reason = "T-189 part C: the flash limiter counts flashes on the screen in real seconds (WCAG), not game time",
	},
	{
		file = "client/Controllers/StillpointController.luau",
		call = "os.clock(",
		max = 9,
		reason = "during the freeze (real time by design): the pick resend / interval gate, the rejected-cell flash, "
			.. "the map build's per-frame ms budget, and R-246's predicted-pick timeout (against pick.sentAt, os.clock)",
	},
	{
		file = "server/Services/BotService.luau",
		call = "os.clock(",
		max = 4,
		reason = "R-182: a bot's Stillpoint map / pick CPU budget per frame (MapPace; server CPU spent, not game time)",
	},
}

local CLOCK_CALLS: { { name: string, pattern: string } } = {
	{ name = "GetServerTimeNow", pattern = "GetServerTimeNow" },
	{ name = "os.clock(", pattern = "os%.clock%s*%(" },
	-- a bare call, not a method / field (Stamina.tick(, :time() …)
	{ name = "tick(", pattern = "[^%w_%.:]tick%s*%(" },
	{ name = "time(", pattern = "[^%w_%.:]time%s*%(" },
}

-- Comments out, then one-line string literals (a TuneList label like "Float time (s)" is not a call). Good enough: no
-- src string contains "--", and escaped quotes don't matter here.
local function stripComments(src: string): string
	src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	src = string.gsub(src, "%-%-[^\n]*", "")
	src = string.gsub(src, '"[^"\n]*"', '""')
	src = string.gsub(src, "'[^'\n]*'", "''")
	return (string.gsub(src, "`[^`\n]*`", "``"))
end

local function count(src: string, pattern: string): number
	local n = 0
	for _ in string.gmatch("\n" .. src, pattern) do
		n += 1
	end
	return n
end

local function luauFiles(dir: string, out: { string }?): { string }
	local list = out or {}
	for _, entry in fs.readDir(dir) do
		local path = dir .. "/" .. entry
		if fs.isDir(path) then
			luauFiles(path, list)
		elseif string.sub(entry, -5) == ".luau" then
			table.insert(list, path)
		end
	end
	return list
end

-- Each SetAttribute( call's argument text (balanced parens, may span lines).
local function setAttributeArgs(src: string): { string }
	local out = {}
	local from = 1
	while true do
		local s, e = string.find(src, "SetAttribute%s*%(", from)
		if not s then
			break
		end
		local depth, i = 1, e + 1
		while i <= #src and depth > 0 do
			local c = string.sub(src, i, i)
			if c == "(" then
				depth += 1
			elseif c == ")" then
				depth -= 1
			end
			i += 1
		end
		table.insert(out, string.sub(src, e + 1, i - 2))
		from = i
	end
	return out
end

-- The value argument: everything after the first top-level comma.
local function valueArg(args: string): string
	local depth = 0
	for i = 1, #args do
		local c = string.sub(args, i, i)
		if c == "(" or c == "{" or c == "[" then
			depth += 1
		elseif c == ")" or c == "}" or c == "]" then
			depth -= 1
		elseif c == "," and depth == 0 then
			return string.sub(args, i + 1)
		end
	end
	return ""
end

local FLOAT32_TYPES = { "Vector3%.new", "Vector2%.new", "CFrame%.", "Color3%." }

local function timeNamed(ident: string): boolean
	local lower = string.lower(ident)
	return string.find(lower, "time", 1, true) ~= nil
		or string.find(lower, "until", 1, true) ~= nil
		or string.find(ident, "At$") ~= nil
		or ident == "t0"
		or lower == "start"
end

-- nil, or why this SetAttribute value is a float32 time.
local function float32Time(value: string): string?
	local typed = nil
	for _, p in FLOAT32_TYPES do
		if string.find(value, p) then
			typed = p
			break
		end
	end
	if not typed then
		return nil
	end
	-- identifiers, incl. fields (state.zoneUntil -> zoneUntil); called names (CFrame.lookAt(, Vector3.new() are not values
	for ident, after in string.gmatch(value, "([%a_][%w_]*)(%s*%(?)") do
		if string.sub(after, -1) ~= "(" and timeNamed(ident) then
			return string.format("%s built from `%s`", string.gsub(typed, "%%", ""), ident)
		end
	end
	return nil
end

-- What the float32 heuristic flags (true) and passes (false), checked below.
local FLOAT32_CATCHES: { { any } } = {
	{ 'char:SetAttribute("NetZone", Vector3.new(zoneUntil, 0, 0))', true },
	{ 'p:SetAttribute("T", Vector3.new(t0, x, y))', true },
	{ 'p:SetAttribute("Dive", Vector2.new(state.diveAt, 1))', true },
	{ 'p:SetAttribute("C", Color3.new(serverTime % 1, 0, 0))', true },
	{ 'p:SetAttribute("F", CFrame.new(start, 0, 0))', true },
	{ 'p:SetAttribute("Tw", Vector3.new(\n\tstartTime,\n\t0,\n\t0\n))', true },
	{ 'p:SetAttribute("Pos", Vector3.new(x, y, z))', false },
	{ 'p:SetAttribute("NetZoneUntil", zoneUntil)', false }, -- a number attribute is a double: fine
	{ 'p:SetAttribute("Look", CFrame.lookAt(eye, centre))', false },
}

return function(test)
	local files = luauFiles("src")

	test("T-079 class E: raw clocks only where the allow-list says (GameClock elsewhere)", function()
		expect.truthy(#files > 20, `found only {#files} src files`)
		local bad: { string } = {}
		local seen: { [string]: number } = {}
		for _, path in files do
			local rel = string.sub(path, 5) -- strip "src/"
			local src = stripComments(fs.readFile(path))
			for _, call in CLOCK_CALLS do
				local n = count(src, call.pattern)
				if n > 0 then
					local cap = 0
					for _, a in ALLOW do
						if a.file == rel and a.call == call.name then
							cap = a.max
							seen[rel .. " " .. call.name] = n
						end
					end
					if n > cap then
						table.insert(bad, string.format("%s: %d x %s (allowed %d)", rel, n, call.name, cap))
					end
				end
			end
		end
		expect.equal(
			#bad,
			0,
			"use GameClock, or add an ALLOW entry with a reason: " .. table.concat(bad, "; ")
		)
		-- every entry still matches something (stale entries hide nothing, but keep the list honest)
		for _, a in ALLOW do
			expect.truthy(seen[a.file .. " " .. a.call] ~= nil, `stale ALLOW entry {a.file} {a.call}`)
			expect.truthy(#a.reason > 10, `{a.file}: reason`)
		end
	end)

	test(
		"T-079 class E: the lint itself (comments and strings ignored, methods / fields not bare calls)",
		function()
			local src = stripComments(
				'local a = os.clock() -- os.clock()\n--[[ tick() ]]\nStamina.tick(s)\nx:time()\nf("a time (s)")\n'
			)
			expect.equal(count(src, CLOCK_CALLS[2].pattern), 1, "os.clock in code only")
			expect.equal(count(src, CLOCK_CALLS[3].pattern), 0, "Stamina.tick is not tick(")
			expect.equal(count(src, CLOCK_CALLS[4].pattern), 0, ":time() is not time(")
			expect.equal(count("tick()", CLOCK_CALLS[3].pattern), 1, "bare tick() at the file start")
			expect.equal(count("local t = time()", CLOCK_CALLS[4].pattern), 1, "bare time()")
		end
	)

	test("T-079 class J: the float32-time heuristic flags what FLOAT32_CATCHES says", function()
		for _, row in FLOAT32_CATCHES do
			local args = setAttributeArgs(row[1])
			expect.equal(#args, 1, row[1])
			expect.equal(float32Time(valueArg(args[1])) ~= nil, row[2], row[1])
		end
	end)

	test("T-079 class J: no SetAttribute stores a time in a Vector3 / Vector2 / CFrame / Color3", function()
		local bad: { string } = {}
		local calls = 0
		for _, path in files do
			for _, args in setAttributeArgs(stripComments(fs.readFile(path))) do
				calls += 1
				local why = float32Time(valueArg(args))
				if why then
					table.insert(bad, string.format("%s: SetAttribute(%s): %s", path, args, why))
				end
			end
		end
		expect.truthy(calls > 10, `found only {calls} SetAttribute calls`)
		expect.equal(#bad, 0, table.concat(bad, "; "))
	end)
end

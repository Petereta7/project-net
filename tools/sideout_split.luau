--!strict
-- T-104 part 2 (A-072.4): where the side-out goes. Reads MatchLog files (a directory reads every *.jsonl under it,
-- one level of worker folders too) and splits each rally the receiving team wins:
--   * first-ball side-out: won before the serving team played the ball again (a Block doesn't count as playing it);
--   * transition side-out: won after the serving team dug / played it at least once.
-- Also: the attacking team's errors (a rally lost by the team of its last Spike / Feint, the ball landing Out or a
-- fault), the stamina-empty share, and the glide events (T-104 part 2's `glide`; 0 with Bot.BlockGlide off).
-- Usage: lune run tools/sideout_split <dir-or-log> [more...]
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

local paths: { string } = {}
local function add(path: string)
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				add(full)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(paths, full)
			end
		end
	else
		table.insert(paths, path)
	end
end
for _, arg in process.args do
	add(arg)
end
if #paths == 0 then
	print("usage: lune run tools/sideout_split <dir-or-log> [more...]")
	process.exit(2)
end

local c = {
	rallies = 0,
	sideOuts = 0,
	firstBall = 0,
	transition = 0,
	firstBallChances = 0, -- rallies with a receiving-team first attack
	attackErrors = 0,
	attacks = 0,
	glides = 0,
	glideSides = { [-1] = 0, [0] = 0, [1] = 0 },
}

for _, path in paths do
	local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
	local serving: string? = nil
	local touches: { any } = {}
	for _, e in events do
		local ev = e.ev
		if ev == "rally" then
			serving = e.serving
			touches = {}
		elseif ev == "touch" and e.accepted then
			table.insert(touches, e)
		elseif ev == "glide" then
			c.glides += 1
			local s = tonumber(e.side) or 0
			c.glideSides[s] = (c.glideSides[s] or 0) + 1
		elseif ev == "point" and serving then
			c.rallies += 1
			local played = false -- the serving team touched it again (not a block) before the end
			local firstAttack = false
			for i = 2, #touches do
				local t = touches[i]
				if t.team == serving and t.kind ~= "Block" then
					played = true
					break
				end
				if t.team ~= serving and (t.kind == "Spike" or t.kind == "Feint") then
					firstAttack = true
				end
			end
			if firstAttack then
				c.firstBallChances += 1
			end
			if e.team ~= serving then
				c.sideOuts += 1
				if played then
					c.transition += 1
				else
					c.firstBall += 1
				end
			end
			local last: any = nil
			for _, t in touches do
				if (t.kind == "Spike" or t.kind == "Feint") and not t.serve then
					c.attacks += 1
					last = t
				end
			end
			if last and e.team ~= last.team and e.reason ~= "In" then
				c.attackErrors += 1
			end
			serving = nil
		end
	end
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f %%", 100 * a / b) else "-"
end

print(`logs {#paths}  rallies {c.rallies}`)
print(
	`side-out {pct(c.sideOuts, c.rallies)} = first-ball {pct(c.firstBall, c.rallies)} + transition {pct(
		c.transition,
		c.rallies
	)}  (first-ball when the receivers attacked first: {pct(c.firstBall, c.firstBallChances)})`
)
print(
	`attacking-team errors {c.attackErrors} ({pct(c.attackErrors, c.rallies)} of rallies)  attacks {c.attacks}`
)
print(`glides {c.glides}  (side -1 {c.glideSides[-1]}, square {c.glideSides[0]}, +1 {c.glideSides[1]})`)

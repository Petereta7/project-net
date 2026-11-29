--!strict
-- R-089 (T-104 part 2): when do bot blockers change their glide side in the air? Reads a sim_sweep / match_record
-- folder (<dir>/w<k>/*.jsonl) and counts the in-air glide changes (MatchSim "glide" events, BotDriver airReaim)
-- that come after the opposing hitter's contact, and after an opposing Stillpoint freeze in the same attack. The
-- Stillpoint map carries the glide pressed so far (BotDriver.glideView), so only a later press can differ from it.
-- Usage: lune run tools/glide_timing <sweep dir>
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "CFrame" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local dir = process.args[1]
if not dir then
	print("usage: lune run tools/glide_timing <sweep dir>")
	process.exit(2)
end
local n, afterFreeze, afterContact, freezes = 0, 0, 0, 0
local postFreezeAttacksWithGlide = 0
for _, w in fs.readDir(dir) do
	local wd = dir .. "/" .. w
	if fs.isDir(wd) then
		for _, f in fs.readDir(wd) do
			if string.sub(f, -6) == ".jsonl" then
				-- the latest opposing freeze of the attack in play: kept through the hitter's spike / feint, cleared by any
				-- other touch (the next attack is a new one)
				local freeze: { team: string, glided: boolean }? = nil
				local last: any = nil
				for _, e in MatchRecord.decodeAll(MatchLog.split(fs.readFile(wd .. "/" .. f))) do
					if e.ev == "touch" and e.accepted then
						last = e
						if e.kind ~= "Spike" and e.kind ~= "Feint" then
							freeze = nil
						end
					elseif e.ev == "freeze" then
						freezes += 1
						freeze = { team = e.team, glided = false }
					elseif e.ev == "glide" then
						n += 1
						local team = if e.who > 100 then "B" else "A"
						if freeze and freeze.team ~= team then
							afterFreeze += 1
							if not freeze.glided then
								freeze.glided = true
								postFreezeAttacksWithGlide += 1
							end
						end
						if
							last
							and last.team ~= team
							and (last.kind == "Spike" or last.kind == "Feint")
							and not last.serve
						then
							afterContact += 1
						end
					end
				end
			end
		end
	end
end
print(
	`glide changes in the air {n}; after the opposing hitter's contact {afterContact}; after an opposing Stillpoint freeze (same attack) {afterFreeze}; freezes {freezes}, freezes followed by >= 1 glide change {postFreezeAttacksWithGlide}`
)

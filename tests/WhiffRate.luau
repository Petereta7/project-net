--!strict
-- T-173 part 1: the whiff rate of bot spikes in MatchLog events: a bot Spike press (`decision` action "press", kind
-- "Spike") on an attack task (the bot's last task decision; jump serves are not counted) with no accepted Spike
-- touch by that bot inside the press window [press, press + Spike.BufferTime + one frame]. A rally event closes
-- every open press (no touch = a whiff).

local Tune = require("../src/shared/Tune")

local WhiffRate = {}

export type Counts = { presses: number, touched: number, whiffs: number }

function WhiffRate.new(): Counts
	return { presses = 0, touched = 0, whiffs = 0 }
end

-- Adds one log's events (decoded, in order) to `c`. `fps` = the log's frame rate (header), for the one-frame slack.
function WhiffRate.add(c: Counts, events: { any }, fps: number?)
	local window = Tune.get("Spike.BufferTime") + 1 / (fps or 60) + 1e-6
	local lastTask: { [number]: string } = {}
	local open: { [number]: number } = {} -- bot -> press time
	local function close(bot: number, touched: boolean)
		open[bot] = nil
		if touched then
			c.touched += 1
		else
			c.whiffs += 1
		end
	end
	local function expire(t: number)
		local late: { number } = {}
		for bot, at in open do
			if t - at > window then
				table.insert(late, bot)
			end
		end
		table.sort(late)
		for _, bot in late do
			close(bot, false)
		end
	end
	for _, e in events do
		local ev = e.ev
		if ev == "header" then
			window = Tune.get("Spike.BufferTime") + 1 / (tonumber(e.fps) or fps or 60) + 1e-6
		elseif ev == "rally" then
			local bots: { number } = {}
			for bot in open do
				table.insert(bots, bot)
			end
			table.sort(bots)
			for _, bot in bots do
				close(bot, false)
			end
			table.clear(lastTask)
		elseif ev == "decision" then
			local p = e.params
			local bot = tonumber(e.bot)
			if bot and type(p) == "table" then
				if e.action == "press" and p.kind == "Spike" then
					expire(tonumber(e.t) or 0)
					if lastTask[bot] == "attack" then
						if open[bot] then
							close(bot, false)
						end
						c.presses += 1
						open[bot] = tonumber(e.t) or 0
					end
				elseif type(p.kind) == "string" and e.action == p.kind then
					lastTask[bot] = p.kind
				end
			end
		elseif ev == "touch" and e.accepted and e.kind == "Spike" and not e.serve then
			local who = tonumber(e.who)
			local t = tonumber(e.t) or 0
			expire(t)
			if who and open[who] and t >= open[who] - 1e-6 then
				close(who, true)
			end
		end
	end
	local bots: { number } = {}
	for bot in open do
		table.insert(bots, bot)
	end
	table.sort(bots)
	for _, bot in bots do
		close(bot, false)
	end
end

function WhiffRate.percent(c: Counts): number
	return if c.presses > 0 then 100 * c.whiffs / c.presses else 0
end

return WhiffRate

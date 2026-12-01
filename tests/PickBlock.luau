--!strict
-- T-130: how often a Stillpoint pick's spike is blocked vs a normal spike, from MatchLog events (tools/pick_block_share
-- reads the logs; tests/StillpointBlock.spec checks the counting).
-- Every accepted non-serve Spike touch is one attack: a pick when its touch carries `pickBlue` (true = the map drew the
-- cell blue, false = red), else a normal spike. It is "blocked" when the next accepted touch is a Block by the other
-- team; a point, a new rally or any other touch first ends it unblocked.
local PickBlock = {}

export type Counts = { n: number, blocked: number }
export type Table = { normal: Counts, pickBlue: Counts, pickRed: Counts }

function PickBlock.new(): Table
	return {
		normal = { n = 0, blocked = 0 },
		pickBlue = { n = 0, blocked = 0 },
		pickRed = { n = 0, blocked = 0 },
	}
end

-- Adds one match's decoded events, in log order.
function PickBlock.add(t: Table, events: { any })
	local open: { counts: Counts, team: any }? = nil
	for _, e in events do
		if e.ev == "point" or e.ev == "rally" then
			open = nil
		elseif e.ev == "touch" and e.accepted ~= false then
			local o = open
			if o then
				if e.kind == "Block" and e.team ~= o.team then
					o.counts.blocked += 1
				end
				open = nil
			end
			if e.kind == "Spike" and not e.serve then
				local c = if e.pickBlue == nil then t.normal elseif e.pickBlue then t.pickBlue else t.pickRed
				c.n += 1
				open = { counts = c, team = e.team }
			end
		end
	end
end

-- The share and its 95 % Wilson interval (0 / 0 / 0 for no attacks).
function PickBlock.share(c: Counts): (number, number, number)
	if c.n == 0 then
		return 0, 0, 0
	end
	local z = 1.96
	local p = c.blocked / c.n
	local den = 1 + z * z / c.n
	local mid = (p + z * z / (2 * c.n)) / den
	local half = z * math.sqrt(p * (1 - p) / c.n + z * z / (4 * c.n * c.n)) / den
	return p, math.max(0, mid - half), math.min(1, mid + half)
end

return PickBlock

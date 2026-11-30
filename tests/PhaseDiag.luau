--!strict
-- R-066 step 1 (test / tool helper, not shipped): why a one-frame phase shift swings dig / side-out %.
-- Reads MatchLog events and collects, per spike (the hitter's last `attack` decision before its accepted Spike touch):
--   * the planAttack grid index k: the plan's tc = planTime + REACTION + 0.2 + phase + k x ATTACK_STEP, so k = 0 is
--     the earliest grid point and a jump in k between phases is the discrete plan choice flipping;
--   * the chosen jump charge (0 / 0.5 / 1) and the set -> contact time;
--   * the spike speed (the touch's power);
--   * execution: the jump's start - the planned jumpAt, the contact - the planned contactAt;
--   * A-088 item 2: each plan's grid offset (its own drawn gridOffset when Bot.AttackGridRandom is on) and the aim
--     error (the spike's unblocked landing vs its committed cell, from the `attack` event);
-- and per dive: the start - the planned diveAt (pre-dives separately). Pure: no sim, no files.

local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")

local PhaseDiag = {}

export type Diag = {
	spikes: number,
	gridK: { [number]: number }, -- grid index -> count
	charge: { [string]: number }, -- "0" / "0.5" / "1" -> count
	setToContact: { number }, -- s, per spike
	power: { number }, -- studs/s, per spike
	jumpErr: { number }, -- s, jump start - planned jumpAt
	contactErr: { number }, -- s, contact - planned contactAt
	aimErr: { number }, -- A-088 item 2: studs, flat distance of the spike's unblocked landing from its committed cell
	offsets: { number }, -- A-088 item 2: s, each matched plan's tc-grid offset (gridOffset, else the header phase)
	diveErr: { number }, -- s, dive start - planned diveAt (non-pre-dive)
	preDiveErr: { number }, -- s, pre-dive start - planned diveAt
	unmatched: number, -- Spike touches with no attack decision before them in the rally
}

function PhaseDiag.new(): Diag
	return {
		spikes = 0,
		gridK = {},
		charge = {},
		setToContact = {},
		power = {},
		jumpErr = {},
		contactErr = {},
		aimErr = {},
		offsets = {},
		diveErr = {},
		preDiveErr = {},
		unmatched = 0,
	}
end

local function chargeKey(c: number): string
	if c < 0.25 then
		return "0"
	elseif c < 0.75 then
		return "0.5"
	end
	return "1"
end

-- A logged vector (a Vector3, or MatchLog's decoded { x, y, z } array) flattened to the floor; nil stays nil.
local function flatOf(v: any): Vector3?
	if v == nil then
		return nil
	elseif typeof(v) == "Vector3" then
		return Vector3.new(v.X, 0, v.Z)
	end
	return Vector3.new(v[1], 0, v[3])
end

-- Add one match's decoded events (MatchRecord.decodeAll) to `d`. `phase` = the header's gridPhase (nil = 0).
function PhaseDiag.add(d: Diag, events: { any })
	local phase = 0
	local plans: { [number]: any } = {} -- bot -> { t, params } of its last attack decision
	local dives: { [number]: any } = {} -- bot -> { params } of its last decision with a diveAt
	local lastTouch: any = nil
	for _, e in events do
		local ev = e.ev
		if ev == "header" then
			phase = e.gridPhase or 0
		elseif ev == "rally" then
			table.clear(plans)
			table.clear(dives)
			lastTouch = nil
		elseif ev == "decision" then
			local p = e.params
			if e.action == "attack" and p and p.contactAt then
				plans[e.bot] = { t = e.t, params = p, jumpErr = nil }
			end
			if p and p.diveAt and e.action ~= "dive" then
				dives[e.bot] = p
			end
			if e.action == "jump" then
				local plan = plans[e.bot]
				if plan and plan.params.jumpAt and plan.jumpErr == nil then
					plan.jumpErr = e.t - plan.params.jumpAt
				end
			elseif e.action == "dive" then
				local planned = dives[e.bot]
				if planned then
					local err = e.t - planned.diveAt
					table.insert(if p and p.predive then d.preDiveErr else d.diveErr, err)
					dives[e.bot] = nil
				end
			end
		elseif ev == "attack" then
			local cell, landing = flatOf(e.cell), flatOf(e.landing)
			if cell and landing then
				table.insert(d.aimErr, (landing - cell).Magnitude)
			end
		elseif ev == "touch" and e.accepted then
			if e.kind == "Spike" and not e.serve then
				d.spikes += 1
				table.insert(d.power, e.power)
				local plan = plans[e.who]
				if plan then
					local p = plan.params
					local off = p.gridOffset or phase -- A-088 item 2: the plan's own drawn offset
					table.insert(d.offsets, off)
					local k = math.floor(
						(p.contactAt - plan.t - BotLimits.reaction() - 0.2 - off) / BotBrain.ATTACK_STEP + 0.5
					)
					d.gridK[k] = (d.gridK[k] or 0) + 1
					local ck = chargeKey(p.jumpCharge or 0)
					d.charge[ck] = (d.charge[ck] or 0) + 1
					table.insert(d.contactErr, e.t - p.contactAt)
					if plan.jumpErr then
						table.insert(d.jumpErr, plan.jumpErr)
					end
					plans[e.who] = nil
				else
					d.unmatched += 1
				end
				if lastTouch then
					table.insert(d.setToContact, e.t - lastTouch.t)
				end
			end
			lastTouch = e
		end
	end
end

-- Mean, min and max of `xs` (nil when empty).
function PhaseDiag.stats(xs: { number }): (number?, number?, number?)
	if #xs == 0 then
		return nil, nil, nil
	end
	local sum, lo, hi = 0, math.huge, -math.huge
	for _, x in xs do
		sum += x
		lo = math.min(lo, x)
		hi = math.max(hi, x)
	end
	return sum / #xs, lo, hi
end

-- Counts of `xs` in bins of `width` (key = the bin's lower edge, rounded to 1e-6).
function PhaseDiag.bins(xs: { number }, width: number): { [number]: number }
	local out = {}
	for _, x in xs do
		local k = math.floor(x / width + 1e-9) * width
		k = math.floor(k * 1e6 + 0.5) / 1e6
		out[k] = (out[k] or 0) + 1
	end
	return out
end

-- "k=n" pairs in key order, as shares of `total` ("0:41% 1:30% ...").
function PhaseDiag.histLine(h: { [any]: number }, total: number, fmt: string?): string
	local keys = {}
	for k in h do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		return (tonumber(a) or 0) < (tonumber(b) or 0)
	end)
	local parts = {}
	for _, k in keys do
		local label = if fmt then string.format(fmt, tonumber(k) or 0) else tostring(k)
		table.insert(
			parts,
			string.format("%s:%d%%", label, math.floor(100 * h[k] / math.max(total, 1) + 0.5))
		)
	end
	return table.concat(parts, " ")
end

-- The report lines for one arm.
function PhaseDiag.report(d: Diag): { string }
	local out = {}
	local function line(name: string, xs: { number }, scale: number, unit: string)
		local m, lo, hi = PhaseDiag.stats(xs)
		if m then
			table.insert(
				out,
				string.format(
					"  %-15s n %4d  mean %7.3f  min %7.3f  max %7.3f %s",
					name,
					#xs,
					m * scale,
					(lo :: number) * scale,
					(hi :: number) * scale,
					unit
				)
			)
		else
			table.insert(out, string.format("  %-15s n    0", name))
		end
	end
	local matched = d.spikes - d.unmatched
	table.insert(out, string.format("  spikes %d (no plan found %d)", d.spikes, d.unmatched))
	table.insert(out, "  grid k         " .. PhaseDiag.histLine(d.gridK, matched))
	table.insert(out, "  charge         " .. PhaseDiag.histLine(d.charge, matched))
	table.insert(
		out,
		"  set->contact   "
			.. PhaseDiag.histLine(PhaseDiag.bins(d.setToContact, 0.1), #d.setToContact, "%.1f")
	)
	table.insert(
		out,
		"  spike speed    " .. PhaseDiag.histLine(PhaseDiag.bins(d.power, 10), #d.power, "%.0f")
	)
	line("set->contact", d.setToContact, 1, "s")
	line("spike speed", d.power, 1, "studs/s")
	line("jump err", d.jumpErr, 1000, "ms")
	line("contact err", d.contactErr, 1000, "ms")
	line("aim err", d.aimErr, 1, "studs")
	line("grid offset", d.offsets, 1000, "ms")
	line("dive err", d.diveErr, 1000, "ms")
	line("pre-dive err", d.preDiveErr, 1000, "ms")
	return out
end

return PhaseDiag

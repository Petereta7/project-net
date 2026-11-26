--!strict
-- T-086 spec 3: ReplayRecorder — one round being recorded (pure; ReplayService feeds it from the live game, tests from
-- fake actors). Wraps a ReplayTrack writer and adds what the service would otherwise repeat inline:
--   * the actor table is fixed when the round starts (an actor who joins mid-round is not in this round; one who
--     leaves gets a `present false` event at that frame and no samples after it);
--   * `present` events from the samples (true on the first frame an actor is sampled, false when it stops);
--   * attribute changes deduplicated per actor + holder + name (only a real change is written; the service seeds every
--     Net* attribute at the start, so playback starts in the recorded state); values ReplayTrack can't store are
--     counted in `skipped` and dropped;
--   * the end: the first landing (or point) arms `realT + tailSeconds`; `due(realT)` says when to finish. A point's
--     result (score after, winner, ending) is kept for the header.

local ReplayTrack = require("./ReplayTrack")

local ReplayRecorder = {}

export type Options = {
	roundId: number,
	mode: string,
	scoreBefore: { A: number, B: number },
	actors: { ReplayTrack.Actor },
	maxSeconds: number,
	tailSeconds: number,
}

export type Result = { scoreAfter: { A: number, B: number }?, winner: string?, ending: string? }

export type Recorder = {
	roundId: number,
	header: ReplayTrack.Header,
	skipped: number,
	frame: (
		self: Recorder,
		realT: number,
		gameT: number,
		samples: { [number]: ReplayTrack.Sample? },
		ball: Vector3?
	) -> boolean,
	attr: (self: Recorder, actor: number, holder: string, name: string, value: any) -> boolean,
	event: (self: Recorder, ev: ReplayTrack.Event) -> boolean,
	landed: (self: Recorder, realT: number, ending: string?) -> (),
	result: (self: Recorder, r: Result) -> (),
	due: (self: Recorder, realT: number) -> boolean,
	ended: (self: Recorder) -> boolean,
	frameCount: (self: Recorder) -> number,
	bytes: (self: Recorder) -> number,
	templates: (self: Recorder) -> { string },
	finish: (self: Recorder, override: Result?) -> (buffer, ReplayTrack.Header),
}

local function recordable(v: any): boolean
	local t = typeof(v)
	return v == nil or t == "boolean" or t == "number" or t == "string" or t == "Vector3"
end

local function same(a: any, b: any): boolean
	if a ~= a and b ~= b then
		return true -- NaN == NaN for dedupe
	end
	return a == b
end

function ReplayRecorder.new(o: Options): Recorder
	local header: ReplayTrack.Header = {
		roundId = o.roundId,
		mode = o.mode,
		scoreBefore = { A = o.scoreBefore.A, B = o.scoreBefore.B },
		actors = o.actors,
	}
	local w = ReplayTrack.writer(header, o.maxSeconds)
	local present: { [number]: boolean } = {}
	local last: { [string]: any } = {} -- "<actor>|<holder>|<name>" -> value (absent key = nil / never seen)
	local seen: { [string]: boolean } = {}
	local endAt: number? = nil
	local result: Result = {}

	local r = { roundId = o.roundId, header = header, skipped = 0 } :: any

	function r.frame(
		_self: Recorder,
		realT: number,
		gameT: number,
		samples: { [number]: ReplayTrack.Sample? },
		ball: Vector3?
	): boolean
		if not w:frame(realT, gameT, samples, ball) then
			return false
		end
		for i = 1, #o.actors do
			local now = samples[i] ~= nil
			if now ~= (present[i] == true) then
				present[i] = now
				w:event({ kind = "present", actor = i, value = now })
			end
		end
		return true
	end

	function r.attr(self: Recorder, actor: number, holder: string, name: string, value: any): boolean
		if actor < 1 or actor > #o.actors then
			return false
		end
		if not recordable(value) then
			self.skipped += 1
			return false
		end
		local key = `{actor}|{holder}|{name}`
		if seen[key] and same(last[key], value) then
			return false
		end
		seen[key] = true
		last[key] = value
		return w:event({ kind = "attr", actor = actor, name = name, value = value, data = holder })
	end

	function r.event(self: Recorder, ev: ReplayTrack.Event): boolean
		if not recordable(ev.value) then
			self.skipped += 1
			return false
		end
		return w:event(ev)
	end

	function r.landed(_self: Recorder, realT: number, ending: string?)
		if endAt == nil then
			endAt = realT + o.tailSeconds
		end
		if ending and result.ending == nil then
			result.ending = ending
		end
	end

	function r.result(_self: Recorder, res: Result)
		result.scoreAfter = res.scoreAfter or result.scoreAfter
		result.winner = res.winner or result.winner
		result.ending = res.ending or result.ending -- the point's reason beats the landing's In / Out
	end

	function r.due(_self: Recorder, realT: number): boolean
		local at = endAt
		return (at ~= nil and realT >= at) or w:truncated()
	end

	function r.ended(_self: Recorder): boolean
		return endAt ~= nil
	end

	function r.frameCount(_self: Recorder): number
		return w:frameCount()
	end

	function r.bytes(_self: Recorder): number
		return w:bytes()
	end

	function r.templates(_self: Recorder): { string }
		local out: { string } = {}
		for _, a in o.actors do
			if not table.find(out, a.rigTemplate) then
				table.insert(out, a.rigTemplate)
			end
		end
		return out
	end

	function r.finish(_self: Recorder, override: Result?): (buffer, ReplayTrack.Header)
		local res: Result = {
			scoreAfter = result.scoreAfter,
			winner = result.winner,
			ending = result.ending,
		}
		if override then
			res.scoreAfter = override.scoreAfter or res.scoreAfter
			res.winner = override.winner or res.winner
			res.ending = override.ending or res.ending
		end
		local data = w:finish(res)
		return data, ReplayTrack.readHeader(data)
	end

	return r :: Recorder
end

return ReplayRecorder

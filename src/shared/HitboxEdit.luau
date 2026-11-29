--!strict
-- HitboxEdit (T-111 part 1 item 2): the pure drag math of the hitbox editor. The client (T-111 part 2b handles) turns a
-- handle drag into faceDrag / moveDrag and sends one Net.TuneRequest per returned change; the server stays the authority.
--
-- Axes are box-local, named as on the screen: X = the box's right (width; offset Side), Y = the box's up (height /
-- thickness; offset Up, or Dive's BoxDown with sign -1), Z = the box's front (depth / length; offset Forward). sign +1 =
-- the Right / Top / Front face, -1 = Left / Bottom / Back (HitboxEdit.face maps a Roblox NormalId name to them).
--
-- * faceDrag(box, axis, sign, delta): drag one face by `delta` studs along its outward normal. A Box keeps the opposite
--   face where it is: the size on that axis changes by d and the centre moves d / 2 toward the dragged face. d = delta
--   snapped to 2 x TuneList.HITBOX_STEP, so the centre moves on the step grid too, then shortened (toward 0, on the same
--   grid) until the size stays in its TuneList range and every offset the move needs stays in its range. The Receive box
--   is tilted about its X axis (TouchMath.receiveBox), so its Y / Z faces move the centre along a tilted axis: that
--   shift is split into Forward + Up and each part snaps to the step on its own, so the opposite face can move by up to
--   ~0.035 studs (`residual`; 0 for every other face). A Sphere has no faces: any face drag grows the one radius by d
--   (snapped to the step) with the centre fixed, as T-111 2b's "all six drag the one radius" asks. Box or Sphere is
--   the box's live `<name>.Shape` value (T-111 part 1b; in `values`, else Tune.get), so the Spike is a Sphere by
--   default and any hitbox can switch.
-- * moveDrag(box, axis, delta): move the centre by `delta` along the yaw frame's right / up / forward (never tilted, so
--   it changes exactly one offset key), snapped to the step and shortened to the offset's range. Sizes are unchanged.
-- * begin / update / take / finish (T-111 part 2b; finish = R-096): one handle drag as a session (see the comment
--   above HitboxEdit.begin).
-- * shapeSwitch(name, toSphere, values?) (T-111 part 2b): the requests that turn a hitbox into a Sphere or a Box with
--   the size carried over (radius = half the box's largest side; box = a cube of the sphere's diameter).
-- * sizeKey(name, axis) / offsetKeys(name, axis): the Config keys a box-local axis changes (with each key's
--   studs-per-stud coefficient), the map back from the handle to the TUNE.
--
-- Values are read from / returned as plain path -> number maps (`read` defaults to Tune.get), rounded to 4 decimals so a
-- drag and its reverse give back the exact starting number. Lean (Block) and the Zone multiplier are not part of the
-- edit: the editor edits the upright base box, which is what the TUNEs describe.

local Config = require("./Config")
local HitboxEditorModel = require("./HitboxEditorModel")
local Tune = require("./Tune")
local TuneList = require("./TuneList")

local HitboxEdit = {}

export type Axis = "X" | "Y" | "Z"
export type EditBox = { name: string, values: { [string]: number } }
export type Change = { path: string, value: number }
export type Component = { path: string, coef: number }
export type Result = {
	box: EditBox,
	changes: { Change }, -- the paths whose value changed, in panel order
	delta: number, -- the applied drag (studs) after snapping and clamping
	residual: number, -- how far the opposite face moved (studs); 0 except the tilted Receive Y / Z faces
}

HitboxEdit.STEP = TuneList.HITBOX_STEP

local EXACT = 1e-12

-- Round to 4 decimals (the step grid is 0.05, so this only removes float noise); never returns -0.
local function canon(v: number): number
	local r = tonumber(string.format("%.4f", v)) :: number
	return if r == 0 then 0 else r
end

local function snap(x: number, q: number): number
	return math.round(x / q) * q
end

-- Shorten d toward 0 onto the q grid (a bound that is off the grid never gets crossed).
local function truncate(d: number, q: number): number
	local n = math.floor(math.abs(d) / q + 1e-9)
	return if d < 0 then -n * q else n * q
end

local function rangeOf(path: string): (number, number)
	local e = HitboxEditorModel.entry(path)
	assert(e, `HitboxEdit: {path} is not in TuneList`)
	return e.min, e.max
end

-- T-111 part 1b: the shape TUNE rounded (>= 0.5 = Sphere), from `values` when it has it, else the live Tune value.
local function isSphere(b: HitboxEditorModel.Box, values: { [string]: number }?): boolean
	local v = if values then values[b.shape.path] else nil
	return (v or Tune.get(b.shape.path)) >= 0.5
end

local function boxDef(name: string): HitboxEditorModel.Box
	local b = HitboxEditorModel.get(name)
	assert(b, `HitboxEdit: unknown hitbox {name}`)
	return b
end

local function offsetRow(b: HitboxEditorModel.Box, offsetAxis: string): HitboxEditorModel.Row
	for _, row in b.offsets do
		if row.axis == offsetAxis then
			return row
		end
	end
	error(`HitboxEdit: {b.name} has no {offsetAxis} offset`)
end

local OFFSET_OF: { [string]: string } = { X = "Side", Y = "Up", Z = "Forward" }

-- The Receive box's signed tilt (degrees; + = front edge up), from `values` (TouchMath.receiveTiltDegrees' rule).
local function receiveTilt(values: { [string]: number }): number
	local tilt = values["Receive.BoxTiltFromFlat"] or Tune.get("Receive.BoxTiltFromFlat")
	return if Config.Receive.BoxTiltFrontUp then tilt else -tilt
end

-- Every path of the box -> its current value (get defaults to Tune.get).
function HitboxEdit.read(name: string, get: ((string) -> number)?): EditBox
	local g = get or Tune.get
	local values: { [string]: number } = {}
	for _, path in HitboxEditorModel.paths(boxDef(name).name) do
		values[path] = g(path)
	end
	return { name = name, values = values }
end

-- The size key a face drag on `axis` changes (the radius for a Sphere, on every axis). `values` gives the shape (nil
-- = the live Tune value).
function HitboxEdit.sizeKey(name: string, axis: Axis, values: { [string]: number }?): string
	local b = boxDef(name)
	if isSphere(b, values) then
		return b.radius.path
	end
	for _, row in b.sizes do
		if row.axis == axis then
			return row.path
		end
	end
	error(`HitboxEdit: {name} has no {axis} size`)
end

-- The offset keys that moving the centre 1 stud along the box-local +axis changes, with the change per stud. `values`
-- gives the Receive tilt (nil = the live Tune value). `flat` = the yaw frame's axes (moveDrag), ignoring the tilt.
function HitboxEdit.offsetKeys(
	name: string,
	axis: Axis,
	values: { [string]: number }?,
	flat: boolean?
): { Component }
	local b = boxDef(name)
	local function along(a: Axis): Component
		local row = offsetRow(b, OFFSET_OF[a])
		return { path = row.path, coef = row.sign or 1 }
	end
	if axis == "X" or flat or name ~= "Receive" then
		return { along(axis) }
	end
	-- TouchMath.receiveBox: CFrame.lookAt(centre, centre + facing) * Angles(tilt, 0, 0). Box up = up cos t - forward
	-- sin t; box front = forward cos t + up sin t (front edge up for t > 0).
	local t = math.rad(receiveTilt(values or {}))
	local c, s = math.cos(t), math.sin(t)
	local forward, up = along("Z"), along("Y")
	if axis == "Y" then
		return { { path = up.path, coef = up.coef * c }, { path = forward.path, coef = -forward.coef * s } }
	end
	return { { path = forward.path, coef = forward.coef * c }, { path = up.path, coef = up.coef * s } }
end

local function result(box: EditBox, newValues: { [string]: number }, d: number, residual: number): Result
	local changes: { Change } = {}
	for _, path in HitboxEditorModel.paths(box.name) do
		local v = newValues[path]
		if v ~= nil and v ~= box.values[path] then
			table.insert(changes, { path = path, value = v })
		end
	end
	local values = table.clone(box.values)
	for _, ch in changes do
		values[ch.path] = ch.value
	end
	return {
		box = { name = box.name, values = values },
		changes = changes,
		delta = canon(d),
		residual = residual,
	}
end

-- Drag face (axis, sign) by delta studs along its outward normal. See the header for the rules.
function HitboxEdit.faceDrag(box: EditBox, axis: Axis, sign: number, delta: number): Result
	assert(sign == 1 or sign == -1, "HitboxEdit.faceDrag: sign must be 1 or -1")
	local b = boxDef(box.name)
	local sizePath = HitboxEdit.sizeKey(box.name, axis, box.values)
	local size = box.values[sizePath]
	local sMin, sMax = rangeOf(sizePath)
	local STEP = HitboxEdit.STEP
	if isSphere(b, box.values) then
		local d = snap(delta, STEP)
		d = truncate(math.clamp(d, math.min(sMin - size, 0), math.max(sMax - size, 0)), STEP)
		return result(box, { [sizePath] = canon(size + d) }, d, 0)
	end
	local q = 2 * STEP
	local d = snap(delta, q)
	local lo, hi = math.min(sMin - size, 0), math.max(sMax - size, 0)
	local comps = HitboxEdit.offsetKeys(box.name, axis, box.values)
	-- An exact (|coef| = 1) offset shift = sign * d / 2 * coef must stay in that offset's range.
	for _, comp in comps do
		if math.abs(math.abs(comp.coef) - 1) < EXACT then
			local o = box.values[comp.path]
			local oMin, oMax = rangeOf(comp.path)
			local k = sign * comp.coef / 2 -- shift = k * d
			local a, z = (oMin - o) / k, (oMax - o) / k
			if a > z then
				a, z = z, a
			end
			lo, hi = math.max(lo, math.min(a, 0)), math.min(hi, math.max(z, 0))
		end
	end
	d = truncate(math.clamp(d, lo, hi), q)
	local newValues: { [string]: number } = { [sizePath] = canon(size + d) }
	local residual2 = 0
	for _, comp in comps do
		if math.abs(comp.coef) >= EXACT then
			local o = box.values[comp.path]
			local ideal = sign * d / 2 * comp.coef
			local shift = ideal
			if math.abs(math.abs(comp.coef) - 1) >= EXACT then
				local oMin, oMax = rangeOf(comp.path)
				shift = math.clamp(o + snap(ideal, STEP), oMin, oMax) - o
			end
			local v = canon(o + shift)
			newValues[comp.path] = v
			if math.abs(math.abs(comp.coef) - 1) >= EXACT then
				residual2 += (v - o - ideal) ^ 2
			end
		end
	end
	return result(box, newValues, d, math.sqrt(residual2))
end

-- Move the centre by delta studs along the yaw frame's X (right) / Y (up) / Z (forward). See the header.
function HitboxEdit.moveDrag(box: EditBox, axis: Axis, delta: number): Result
	local STEP = HitboxEdit.STEP
	local comp = HitboxEdit.offsetKeys(box.name, axis, box.values, true)[1]
	local o = box.values[comp.path]
	local oMin, oMax = rangeOf(comp.path)
	local d = snap(delta, STEP)
	-- the key moves by d * coef (coef = +-1)
	local a, z = (oMin - o) / comp.coef, (oMax - o) / comp.coef
	if a > z then
		a, z = z, a
	end
	d = truncate(math.clamp(d, math.min(a, 0), math.max(z, 0)), STEP)
	return result(box, { [comp.path] = canon(o + d * comp.coef) }, d, 0)
end

local FACES: { [string]: { axis: Axis, sign: number } } = {
	Right = { axis = "X", sign = 1 },
	Left = { axis = "X", sign = -1 },
	Top = { axis = "Y", sign = 1 },
	Bottom = { axis = "Y", sign = -1 },
	Front = { axis = "Z", sign = 1 },
	Back = { axis = "Z", sign = -1 },
}

-- A Roblox Enum.NormalId name ("Right", "Top", "Front", ...) -> (axis, sign); nil for anything else.
function HitboxEdit.face(normalId: string): (Axis?, number?)
	local f = FACES[normalId]
	if f then
		return f.axis, f.sign
	end
	return nil, nil
end

-- T-111 part 2b: one handle drag. Roblox Handles.MouseDrag gives (face, distance) with the distance measured from where
-- the drag started, so every update is applied to the box as it was at MouseButton1Down (`start`), never stacked.
-- mode "Resize" = faceDrag on that face; "Move" = moveDrag along that face's axis (distance along the face's outward
-- normal, so a Left / Bottom / Back handle moves the centre the other way). `pending` = the values the latest update
-- wants that haven't been sent yet; `take` hands them out (panel order) and marks them sent, so the client sends one
-- Net.TuneRequest per changed path per flush, only for snapped values that actually changed.
export type Mode = "Resize" | "Move"
export type Session = {
	mode: Mode,
	axis: Axis,
	sign: number,
	start: EditBox,
	last: Result?,
	sent: { [string]: number },
	pending: { [string]: number },
}

function HitboxEdit.begin(mode: Mode, normalId: string, start: EditBox): Session?
	local axis, sign = HitboxEdit.face(normalId)
	if not axis or not sign or (mode ~= "Resize" and mode ~= "Move") then
		return nil
	end
	return {
		mode = mode,
		axis = axis :: Axis,
		sign = sign,
		start = start,
		last = nil,
		sent = table.clone(start.values),
		pending = {},
	}
end

-- Apply the drag `distance` (studs from the drag start) and refresh `pending`. Returns the Result.
function HitboxEdit.update(s: Session, distance: number): Result
	local r = if s.mode == "Resize"
		then HitboxEdit.faceDrag(s.start, s.axis, s.sign, distance)
		else HitboxEdit.moveDrag(s.start, s.axis, s.sign * distance)
	s.last = r
	table.clear(s.pending)
	for path, v in r.box.values do
		if s.sent[path] ~= v then
			s.pending[path] = v
		end
	end
	return r
end

-- The pending { path, value } changes in panel order; they count as sent from now on.
function HitboxEdit.take(s: Session): { Change }
	local out: { Change } = {}
	for _, path in HitboxEditorModel.paths(s.start.name) do
		local v = s.pending[path]
		if v ~= nil then
			table.insert(out, { path = path, value = v })
			s.sent[path] = v
		end
	end
	table.clear(s.pending)
	return out
end

-- R-096: end a session: whatever `update` wanted but no flush has sent yet, in panel order (= take). The client calls
-- it before a new drag, a mode switch, a box switch or exit, so a quick re-grab within the flush window never drops
-- the last snapped step (the next session's start would otherwise read only the sent values, one step behind).
function HitboxEdit.finish(s: Session): { Change }
	return HitboxEdit.take(s)
end

-- T-111 part 2b: switch `name` to a Sphere (toSphere) or a Box. Returns the { path, value } requests in send order:
-- the carried-over size first, the `<name>.Shape` change last, so the shape never goes live with a stale size. The
-- centre stays (both shapes share the box centre, TouchMath.hitShape). Sphere radius = half the box's largest side;
-- Box = a cube of the sphere's diameter (every side 2 x radius). Each value is snapped to the step and clamped to its
-- TuneList range; values already equal are left out. Already that shape -> {}. `values` = path -> number (nil = Tune).
function HitboxEdit.shapeSwitch(name: string, toSphere: boolean, values: { [string]: number }?): { Change }
	local b = boxDef(name)
	local function get(path: string): number
		local v = if values then values[path] else nil
		return v or Tune.get(path)
	end
	if isSphere(b, values) == toSphere then
		return {}
	end
	local function fit(path: string, v: number): number
		local lo, hi = rangeOf(path)
		return canon(math.clamp(snap(v, HitboxEdit.STEP), lo, hi))
	end
	local out: { Change } = {}
	local function add(path: string, v: number)
		if v ~= get(path) then
			table.insert(out, { path = path, value = v })
		end
	end
	if toSphere then
		local largest = 0
		for _, row in b.sizes do
			largest = math.max(largest, get(row.path))
		end
		add(b.radius.path, fit(b.radius.path, largest / 2))
	else
		local side = 2 * get(b.radius.path)
		for _, row in b.sizes do
			add(row.path, fit(row.path, side))
		end
	end
	add(b.shape.path, if toSphere then 1 else 0)
	return out
end

return HitboxEdit

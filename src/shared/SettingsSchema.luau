--!strict
-- SettingsSchema (T-041): the shape of a player's saved settings + validation, shared by the server (which trusts
-- nothing) and the client (which applies what the server sends back on join). Pure: no Instances, tested in Lune.
--
-- Saved shape (also the ClientSettings store's shape):
--     {
--         ShiftLock = true,                         -- every key of Config.Settings.Defaults, same type
--         Bindings = { Jump = { "Space" }, ... },    -- action -> list of input names (Enum.KeyCode / Enum.UserInputType names)
--     }
--
--     local clean, why = SettingsSchema.sanitize(payload, function(v) return HttpService:JSONEncode(v) end)
--     -- clean = only the known, valid keys of payload (partial); why = reason when the whole payload is refused
--     saved = SettingsSchema.merge(saved, clean)   -- the server keeps clean values over the previous copy
--     local bindings, swappedWith = SettingsSchema.rebind(current, "Dive", "F") -- swap on conflict
--
-- Rules (sanitize): payload must be a table whose JSON encoding is at most Config.Settings.MaxPayloadBytes; unknown
-- keys are dropped; booleans must be booleans; numbers must be finite and are clamped to their range in `ranges`;
-- Bindings must be a table of known actions (Actions.List minus Move) -> 1..Config.Settings.MaxBindingsPerAction
-- input names from the allowlist (InputNames); anything else in Bindings is dropped entry by entry.

local Actions = require("./Actions")
local Config = require("./Config")

local SettingsSchema = {}

export type Bindings = { [string]: { string } }
export type Range = { min: number, max: number, step: number? }
export type Schema = {
	defaults: { [string]: any }, -- scalar settings (Config.Settings.Defaults)
	ranges: { [string]: Range }, -- numeric settings -> clamp range
}

-- Input names a player may bind (refused: Unknown, Escape, the Windows / Meta keys, W A S D (movement, fixed for
-- now), Slash (opens chat) and everything not listed). Mouse buttons are Enum.UserInputType names.
local KEY_NAMES: { string } = {
	"Space",
	"Tab",
	"CapsLock",
	"LeftShift",
	"RightShift",
	"LeftControl",
	"RightControl",
	"LeftAlt",
	"RightAlt",
	"Return",
	"Backspace",
	"Backquote",
	"Minus",
	"Equals",
	"LeftBracket",
	"RightBracket",
	"BackSlash",
	"Semicolon",
	"Quote",
	"Comma",
	"Period",
	"Up",
	"Down",
	"Left",
	"Right",
	"Insert",
	"Delete",
	"Home",
	"End",
	"PageUp",
	"PageDown",
	"Zero",
	"One",
	"Two",
	"Three",
	"Four",
	"Five",
	"Six",
	"Seven",
	"Eight",
	"Nine",
	"KeypadZero",
	"KeypadOne",
	"KeypadTwo",
	"KeypadThree",
	"KeypadFour",
	"KeypadFive",
	"KeypadSix",
	"KeypadSeven",
	"KeypadEight",
	"KeypadNine",
}
for _, letter in string.split("BCEFGHIJKLMNOPQRTUVXYZ", "") do
	table.insert(KEY_NAMES, letter)
end
local MOUSE_NAMES: { string } = { "MouseButton1", "MouseButton2", "MouseButton3" }

local KEY_SET: { [string]: true } = {}
for _, name in KEY_NAMES do
	KEY_SET[name] = true
end
local MOUSE_SET: { [string]: true } = {}
for _, name in MOUSE_NAMES do
	MOUSE_SET[name] = true
end

SettingsSchema.KeyNames = table.freeze(KEY_NAMES)
SettingsSchema.MouseNames = table.freeze(MOUSE_NAMES)

-- Short keycap text for an input name ("LeftControl" -> "L-Ctrl", "MouseButton1" -> "LMB", "One" -> "1").
local DISPLAY: { [string]: string } = {
	MouseButton1 = "LMB",
	MouseButton2 = "RMB",
	MouseButton3 = "MMB",
	LeftShift = "L-Shift",
	RightShift = "R-Shift",
	LeftControl = "L-Ctrl",
	RightControl = "R-Ctrl",
	LeftAlt = "L-Alt",
	RightAlt = "R-Alt",
	CapsLock = "Caps",
	Return = "Enter",
	Backspace = "Bksp",
	Backquote = "`",
	Minus = "-",
	Equals = "=",
	LeftBracket = "[",
	RightBracket = "]",
	BackSlash = "\\",
	Semicolon = ";",
	Quote = "'",
	Comma = ",",
	Period = ".",
	PageUp = "PgUp",
	PageDown = "PgDn",
	Insert = "Ins",
	Delete = "Del",
	Zero = "0",
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
}
for i, digit in { "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" } do
	DISPLAY[`Keypad{digit}`] = `Num {i - 1}`
end

-- Actions whose bindings may be saved (every action but Move; dev actions only change through a swap).
local BINDABLE: { [string]: true } = {}
for _, action in Actions.List do
	if action ~= "Move" then
		BINDABLE[action] = true
	end
end

-- Rows of the Controls tab, in order. T-118: the owner tools (tuning, hitbox editor, heat map, replays, practice) have no
-- key and no row; they open from the owner menu.
SettingsSchema.ControlsRows = table.freeze({
	"Sprint",
	"Jump",
	"BumpStance",
	"PrimaryHit",
	"SetForward",
	"SetBackward",
	"Dive",
	"Recharge",
	"Zone",
	"Technique1",
	"Technique2",
	"Menu",
	"FreeMouse",
	"ShiftLock",
	"PracticeBall", -- T-134
	"CallSet", -- T-136
} :: { Actions.Action })

SettingsSchema.Default = table.freeze({
	defaults = Config.Settings.Defaults,
	ranges = Config.Settings.Ranges :: any,
} :: Schema)

function SettingsSchema.isInputName(name: unknown): boolean
	return type(name) == "string" and (KEY_SET[name] == true or MOUSE_SET[name] == true)
end

function SettingsSchema.isMouseName(name: string): boolean
	return MOUSE_SET[name] == true
end

function SettingsSchema.isBindable(action: unknown): boolean
	return type(action) == "string" and BINDABLE[action] == true
end

function SettingsSchema.displayName(name: string): string
	return DISPLAY[name] or name
end

-- T-042: a slider value -> clamped to the range and rounded to its step (from min). Float noise is trimmed so
-- 0.2 + 17 * 0.05 reads 1.05, not 1.0500000000000003.
function SettingsSchema.snap(value: number, range: Range): number
	local v = math.clamp(value, range.min, range.max)
	local step = range.step
	if step and step > 0 then
		v = range.min + math.floor((v - range.min) / step + 0.5) * step
		v = math.clamp(math.floor(v * 1e6 + 0.5) / 1e6, range.min, range.max)
	end
	return v
end

-- Enum binding -> input name ("Space", "MouseButton1").
function SettingsSchema.nameOf(binding: Actions.Binding): string
	return binding.Name
end

-- Input name -> Enum binding (nil when not on the allowlist).
function SettingsSchema.toBinding(name: string): Actions.Binding?
	if KEY_SET[name] then
		return (Enum.KeyCode :: any)[name]
	elseif MOUSE_SET[name] then
		return (Enum.UserInputType :: any)[name]
	end
	return nil
end

-- Actions.DefaultBindings as names.
function SettingsSchema.defaultBindings(): Bindings
	local out: Bindings = {}
	for action, list in Actions.DefaultBindings do
		local names = {}
		for _, binding in list do
			table.insert(names, SettingsSchema.nameOf(binding))
		end
		out[action] = names
	end
	return out
end

-- Full defaults: the scalar settings + Bindings (used to build the ClientSettings store).
function SettingsSchema.defaults(schema: Schema?): { [string]: any }
	local s = schema or SettingsSchema.Default
	local out = table.clone(s.defaults)
	out.Bindings = SettingsSchema.defaultBindings()
	return out
end

-- Every action's bindings: `saved` over the defaults (actions missing from saved keep their defaults).
function SettingsSchema.mergeBindings(saved: Bindings?): Bindings
	local out = SettingsSchema.defaultBindings()
	if saved then
		for action, names in saved do
			if BINDABLE[action] then
				out[action] = table.clone(names)
			end
		end
	end
	return out
end

-- Which action (other than `except`) uses `name`, or nil.
function SettingsSchema.userOf(bindings: Bindings, name: string, except: string?): string?
	for action, names in bindings do
		if action ~= except and table.find(names, name) then
			return action
		end
	end
	return nil
end

-- Bind `action` to exactly `name`. If another action used `name`, it takes `action`'s previous first binding
-- (swap). Returns a new table (the input is not changed) and the action swapped with, if any.
function SettingsSchema.rebind(bindings: Bindings, action: string, name: string): (Bindings, string?)
	local out: Bindings = {}
	for a, names in bindings do
		out[a] = table.clone(names)
	end
	local previous = (out[action] or {})[1]
	local other = SettingsSchema.userOf(out, name, action)
	if other then
		local list = out[other]
		local i = table.find(list, name) :: number
		if previous and previous ~= name and not table.find(list, previous) then
			list[i] = previous
		else
			table.remove(list, i)
		end
	end
	out[action] = { name }
	return out, other
end

local function sanitizeBindings(raw: unknown): Bindings?
	if type(raw) ~= "table" then
		return nil
	end
	local out: Bindings = {}
	for action, names in raw :: { [any]: any } do
		if not SettingsSchema.isBindable(action) or type(names) ~= "table" then
			continue
		end
		local list: { string } = {}
		local count = 0
		for _, name in names do
			count += 1
			if count > Config.Settings.MaxBindingsPerAction then
				break
			end
			if SettingsSchema.isInputName(name) and not table.find(list, name) then
				table.insert(list, name)
			end
		end
		if #list > 0 then
			out[action] = list
		end
	end
	return out
end

-- `clean` (a sanitize result) over `base`: scalar keys replaced, Bindings replaced action by action. A payload whose
-- entries were all dropped therefore changes nothing. Returns a new table.
function SettingsSchema.merge(base: { [string]: any }, clean: { [string]: any }): { [string]: any }
	local out = table.clone(base)
	for key, value in clean do
		if key == "Bindings" then
			local bindings: Bindings = table.clone(base.Bindings or {})
			for action, names in value :: Bindings do
				bindings[action] = names
			end
			if next(bindings) ~= nil then
				out.Bindings = bindings
			end
		else
			out[key] = value
		end
	end
	return out
end

-- R-014: the copy a player ends up with when the join load returns. `pending` holds the clean edits that arrived while
-- loading (merged into {} with `merge`, or nil); they win per key over `loaded`. Returns (data, changed) — `changed` is
-- true when the result differs from `loaded`, i.e. it has to be written. Never returns `loaded` itself.
function SettingsSchema.joinMerge(
	loaded: { [string]: any },
	pending: { [string]: any }?,
	encode: (any) -> string
): ({ [string]: any }, boolean)
	if not pending then
		return table.clone(loaded), false
	end
	local data = SettingsSchema.merge(loaded, pending)
	return data, encode(data) ~= encode(loaded)
end

-- See the header. Returns (clean partial settings, nil) or (nil, reason).
function SettingsSchema.sanitize(
	raw: unknown,
	encode: (any) -> string,
	schema: Schema?
): ({ [string]: any }?, string?)
	local s = schema or SettingsSchema.Default
	if type(raw) ~= "table" then
		return nil, "not a table"
	end
	local ok, encoded = pcall(encode, raw)
	if not ok or type(encoded) ~= "string" then
		return nil, "not encodable"
	end
	if #encoded > Config.Settings.MaxPayloadBytes then
		return nil, "too large"
	end
	local out: { [string]: any } = {}
	for key, value in raw :: { [any]: any } do
		if key == "Bindings" then
			out.Bindings = sanitizeBindings(value)
			continue
		end
		if type(key) ~= "string" then
			continue
		end
		local default = s.defaults[key]
		if default == nil or type(value) ~= type(default) then
			continue
		end
		if type(value) == "number" then
			if value ~= value or math.abs(value) == math.huge then
				continue
			end
			local range = s.ranges[key]
			if range then
				value = math.clamp(value, range.min, range.max)
			end
		end
		out[key] = value
	end
	-- T-189 part C: T-162's CameraKick on/off became the Screen effects % slider: an old save's CameraKick (dropped
	-- above, no longer a setting) loads as 100 % / 0 % unless the payload already has a ScreenEffects.
	local legacy = (raw :: any).CameraKick
	if
		type(legacy) == "boolean"
		and out.ScreenEffects == nil
		and type(s.defaults.ScreenEffects) == "number"
	then
		local range = s.ranges.ScreenEffects
		out.ScreenEffects = if legacy
			then (if range then range.max else 100)
			else (if range then range.min else 0)
	end
	return out, nil
end

return SettingsSchema

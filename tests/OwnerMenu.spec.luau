--!strict
-- T-118 part A (GDD 2b): the owner menu model, the removed keys, the spectator camera mode and the chat-safe source lint.
local fs = require("@lune/fs")
local Actions = require("../src/shared/Actions")
local CameraMath = require("../src/shared/CameraMath")
local Config = require("../src/shared/Config")
local OwnerMenuModel = require("../src/shared/OwnerMenuModel")
local PracticeMath = require("../src/shared/PracticeMath")
local RoleRules = require("../src/shared/RoleRules")
local SettingsSchema = require("../src/shared/SettingsSchema")
local expect = require("./expect")

-- The actions T-118 removed (their keys fired while typing in chat; the owner menu opens them now).
local REMOVED_ACTIONS = {
	"TuneMenu",
	"Replay",
	"HeatMap",
	"HitboxEditor",
	"PracticeReceive",
	"PracticeSet",
	"PracticeSpike",
	"PracticeBlock",
	"PracticeServe",
	"PracticeOff",
	"PracticeDummies",
}

local function stripComments(src: string): string
	src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	return (string.gsub(src, "%-%-[^\n]*", ""))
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
	table.sort(list)
	return list
end

-- The chat-safe lint over { path -> source }: returns the violations.
--   (1) only ChatFocus.luau reads GetFocusedTextBox (one rule for "typing": a TextBox or the chat bar);
--   (2) a file whose InputBegan handler reads a KeyCode requires ChatFocus;
--   (3) no file listens for a removed action name.
local function chatLint(sources: { [string]: string }): { string }
	local bad: { string } = {}
	local paths = {}
	for path in sources do
		table.insert(paths, path)
	end
	table.sort(paths)
	for _, path in paths do
		local src = stripComments(sources[path])
		local isGate = string.find(path, "client/ChatFocus.luau", 1, true) ~= nil
		if not isGate and string.find(src, "GetFocusedTextBox", 1, true) then
			table.insert(bad, `{path}: reads GetFocusedTextBox (use ChatFocus.typing)`)
		end
		if
			string.find(src, "InputBegan", 1, true)
			and string.find(src, "KeyCode", 1, true)
			and not string.find(src, "require(script.Parent.Parent.ChatFocus)", 1, true)
			and not isGate
		then
			table.insert(bad, `{path}: a key listener without ChatFocus`)
		end
		for _, action in REMOVED_ACTIONS do
			if
				string.find(src, `action == "{action}"`, 1, true)
				or string.find(src, `action ~= "{action}"`, 1, true)
			then
				table.insert(bad, `{path}: listens for the removed action {action}`)
			end
		end
	end
	return bad
end

local function clientSources(): { [string]: string }
	local out: { [string]: string } = {}
	for _, path in luauFiles("src/client") do
		out[path] = fs.readFile(path)
	end
	return out
end

return function(test)
	test("T-118 model: role / otherRole / isOwner read the server's attributes only", function()
		expect.equal(OwnerMenuModel.role("Spectator"), "Spectator")
		expect.equal(OwnerMenuModel.role("Player"), "Player")
		for _, raw in { nil :: any, "spectator", 1, true, {} } do
			expect.equal(OwnerMenuModel.role(raw), "Player", `default Player for {tostring(raw)}`)
		end
		expect.equal(OwnerMenuModel.otherRole("Player"), "Spectator")
		expect.equal(OwnerMenuModel.otherRole("Spectator"), "Player")
		expect.truthy(OwnerMenuModel.isOwner(42, 42), "owner")
		expect.equal(OwnerMenuModel.isOwner(42, 43), false, "another user")
		expect.equal(OwnerMenuModel.isOwner(42, nil), false, "no owner attribute yet = no button")
		expect.equal(OwnerMenuModel.isOwner(42, "42"), false, "a string is not the attribute's type")
		expect.equal(OwnerMenuModel.isOwner(-1, -1), true, "Studio test client Player1 (negative id)")
		expect.equal(OwnerMenuModel.OWNER_ATTRIBUTE, "NetOwnerUserId", "contract")
		expect.equal(OwnerMenuModel.ROLE_ATTRIBUTE, "NetRole", "contract")
		expect.equal(OwnerMenuModel.COMMAND_REMOTE, "OwnerCommand", "contract")
	end)

	test(
		"T-118 People: owner first, then by name; the switch shows the role and asks for the other",
		function()
			local rows = OwnerMenuModel.people({
				{ userId = 3, name = "zed", role = nil },
				{ userId = 2, name = "Amy", role = "Spectator" },
				{ userId = 9, name = "Owner", role = "Player" },
				{ userId = 1, name = "amy", role = "bogus" },
			}, 9)
			local order = {}
			for _, r in rows do
				table.insert(order, r.userId)
			end
			expect.equal(table.concat(order, ","), "9,1,2,3")
			expect.truthy(rows[1].isOwner, "owner row flagged")
			expect.equal(rows[3].label, "Spectator")
			expect.equal(rows[3].next, "Player")
			expect.equal(rows[2].role, "Player", "a bad attribute reads Player")
			expect.equal(rows[2].next, "Spectator")
			expect.equal(#OwnerMenuModel.people({}, nil), 0)
		end
	)

	test("T-118 OwnerCommand payload: exactly the contract, malformed -> nothing sent", function()
		local p = OwnerMenuModel.roleCommand(7, "Spectator") :: any
		expect.equal(p.kind, "role")
		expect.equal(p.userId, 7)
		expect.equal(p.role, "Spectator")
		local n = 0
		for _ in p do
			n += 1
		end
		expect.equal(n, 3, "three fields")
		for _, case in
			{
				{ 7, "spectator" },
				{ 7, nil },
				{ "7", "Player" },
				{ 7.5, "Player" },
				{ 0 / 0, "Player" },
				{ nil, "Player" },
				{ 7, { "Player" } },
			}
		do
			expect.equal(
				OwnerMenuModel.roleCommand(case[1], case[2]),
				nil,
				`{tostring(case[1])} / {tostring(case[2])}`
			)
		end
	end)

	test(
		"T-224 spot lock: the court picker's buttons, the label <-> real spot map, and every payload parses",
		function()
			expect.equal(OwnerMenuModel.LOCK_ATTRIBUTE, RoleRules.LOCK_ATTRIBUTE, "attribute contract")
			expect.equal(OwnerMenuModel.LOCK_ATTRIBUTE, "NetSpotLock")
			local got = {}
			for _, c in OwnerMenuModel.SPOTS do
				table.insert(got, c.value)
			end
			expect.equal(table.concat(got, ","), "1,2,3,4,5,6,none", "1..6 then None")
			expect.equal(OwnerMenuModel.SPOTS[7].label, "None", "no lock reads None")
			-- the label <-> real spot map (the human's drawing: 1 2 3 front row at the net, 4 5 6 back row; 6 serves)
			local real = {}
			for k = 1, 6 do
				table.insert(real, tostring(OwnerMenuModel.realSpot(tostring(k))))
			end
			expect.equal(table.concat(real, ","), "4,3,2,5,6,1", "picker 1..6 -> real 4 3 2 5 6 1")
			expect.equal(OwnerMenuModel.realSpot("none"), nil, "None has no spot")
			expect.equal(
				table.concat(OwnerMenuModel.SPOT_WORDS, ","),
				"front-left,front-middle,front-right,back-left,back-middle,back-right",
				"the words"
			)
			expect.truthy(
				string.find(OwnerMenuModel.SPOT6_TIP, "serves", 1, true) ~= nil,
				"6's tooltip says it serves"
			)
			for _, c in OwnerMenuModel.SPOTS do
				local p = OwnerMenuModel.lockCommand(7, c.value) :: any
				expect.truthy(p, `{c.value} payload`)
				local n = 0
				for _ in p do
					n += 1
				end
				expect.equal(n, 3, `{c.value}: three fields`)
				local cmd, why = RoleRules.parseCommand(p)
				expect.truthy(cmd, `{c.value} parsed by the server ({tostring(why)})`)
				local parsed = cmd :: any
				expect.equal(parsed.kind, "spotlock")
				expect.equal(parsed.userId, 7)
				expect.equal(parsed.spot, tonumber(c.value), `{c.value} spot`)
			end
			for _, case in
				{
					{ 7, "None" }, -- the label, not the wire word
					{ 7, "0" },
					{ 7, "7" },
					{ 7, 1 }, -- the picker's values are text
					{ 7, nil },
					{ 7, "OH" },
					{ "7", "1" },
					{ 7.5, "1" },
					{ 0 / 0, "1" },
					{ nil, "1" },
				}
			do
				expect.equal(
					OwnerMenuModel.lockCommand(case[1], case[2]),
					nil,
					`{tostring(case[1])} / {tostring(case[2])}`
				)
			end
			-- mutation: sending the button's text instead of a number is refused by the server
			local _, why = RoleRules.parseCommand({ kind = "spotlock", userId = 7, spot = "1" })
			expect.equal(why, "spot", "text on the wire -> refused")
		end
	)

	test("T-224 spot lock: rows read NetSpotLock, one player per spot, the toast settles on it", function()
		for _, raw in { nil :: any, "none", "1", "OH", 0, 7, 2.5, true } do
			expect.equal(OwnerMenuModel.lockOf(raw), "none", `{tostring(raw)} reads none`)
		end
		for k = 1, 6 do
			expect.equal(OwnerMenuModel.lockOf(k), tostring(k), `spot {k}`)
		end
		local rows = OwnerMenuModel.people({
			{ userId = 1, name = "Ana", role = "Player", lock = 1 },
			{ userId = 2, name = "Bo", role = "Player", lock = nil },
			{ userId = 3, name = "Cy", role = "Spectator", lock = "OH" },
		}, 1)
		expect.equal(rows[1].lock, "1")
		expect.equal(rows[2].lock, "none")
		expect.equal(rows[3].lock, "none", "an unknown value (an old role lock) reads none")
		-- one player per spot: Bo can't take Ana's 1; Ana re-locking 1 or anyone choosing None is fine
		local holder = OwnerMenuModel.spotHolder(rows, 2, "1")
		expect.equal(holder and holder.name, "Ana", "spot 1 is Ana's")
		expect.equal(OwnerMenuModel.spotHolder(rows, 1, "1"), nil, "Ana's own spot")
		expect.equal(OwnerMenuModel.spotHolder(rows, 2, "none"), nil, "None is never taken")
		expect.equal(OwnerMenuModel.spotHolder(rows, 2, "2"), nil, "a free spot")
		expect.equal(OwnerMenuModel.spotTakenText("1", "Ana"), "Refused — spot 1 (front-left) is Ana's")
		-- settle: the attribute is nil when unlocked, a number when locked
		local unlock = OwnerMenuModel.pending("spotlock", "none", 10, "Ana")
		local v, text = OwnerMenuModel.settle(unlock, nil, 10, 1)
		expect.equal(v, "done", "None settles on a nil attribute")
		expect.equal(text, "Done — Ana: no spot lock")
		local lock = OwnerMenuModel.pending("spotlock", "6", 10, "Ana")
		expect.equal((OwnerMenuModel.settle(lock, nil, 10.5, 1)), nil, "still waiting")
		v, text = OwnerMenuModel.settle(lock, 6, 10.5, 1)
		expect.equal(v, "done")
		expect.equal(text, "Done — Ana: spot 6 (back-right)")
		v, text = OwnerMenuModel.settle(lock, 2, 11, 1)
		expect.equal(v, "refused")
		expect.equal(text, "Refused — the server kept Ana: spot 2 (front-middle)")
		expect.equal(OwnerMenuModel.sentText("spotlock", "4", "Ana"), "Sent — Ana: spot 4 (back-left)")
		expect.equal(OwnerMenuModel.choiceText("spotlock", "3", "Ana"), "Ana: spot 3 (front-right)")
	end)

	test(
		"T-224 spot lock wiring: the court picker sends, NetSpotLock re-renders and settles, the bridge drives it",
		function()
			local src = fs.readFile("src/client/Controllers/OwnerMenuController.luau")
			for _, text in
				{
					"OwnerMenuModel.lockCommand(userId, lock)",
					"OwnerMenuModel.spotHolder(lockRows(), payload.userId, want)",
					"showToast(OwnerMenuModel.spotTakenText(want, holder.name))",
					"lock = p:GetAttribute(OwnerMenuModel.LOCK_ATTRIBUTE)",
					"GetAttributeChangedSignal(OwnerMenuModel.LOCK_ATTRIBUTE)",
					"check(`spotlock:{p.UserId}`, nil)",
					"for k, choice in OwnerMenuModel.SPOTS do",
					"sendLock(row.userId, choice.value)",
					"if row.lock == choice.value then COLOR_ACCENT",
					"showToast(OwnerMenuModel.SPOT6_TIP)",
					'elseif command == "spotlock" then',
				}
			do
				expect.truthy(string.find(src, text, 1, true), text)
			end
			-- the refusal comes before anything is sent
			local send = src:match("local function sendLock%(.-\nend\n") or ""
			local refuseAt = send:find("spotTakenText", 1, true)
			local fireAt = send:find("FireServer", 1, true)
			expect.truthy(
				refuseAt ~= nil and fireAt ~= nil and refuseAt < fireAt,
				"taken spot refused before sending"
			)
			expect.equal(src:find("rolelock", 1, true), nil, "no role-lock control left")
		end
	)

	test(
		"T-118 keys: P J G H 4 5-9 0 bound to nothing; the owner actions are gone from Actions and Controls",
		function()
			for _, name in OwnerMenuModel.REMOVED_KEYS do
				local code = (Enum.KeyCode :: any)[name]
				for action, list in Actions.DefaultBindings do
					expect.equal(table.find(list, code), nil, `{name} still bound to {action}`)
				end
			end
			for _, action in REMOVED_ACTIONS do
				expect.equal(table.find(Actions.List, action :: any), nil, `{action} in Actions.List`)
				expect.equal((Actions.DefaultBindings :: any)[action], nil, `{action} default binding`)
				expect.equal(
					table.find(SettingsSchema.ControlsRows, action :: any),
					nil,
					`{action} Controls row`
				)
				expect.equal(SettingsSchema.isBindable(action), false, `{action} bindable`)
			end
			expect.truthy(table.find(Actions.List, "Menu"), "everyone keeps the Settings menu")
			expect.equal(Actions.DefaultBindings.Menu[1], Enum.KeyCode.M)
			-- A saved binding from before T-118 is dropped, so P can't come back through the settings store.
			local merged =
				SettingsSchema.mergeBindings({ TuneMenu = { "P" }, Replay = { "H" }, Jump = { "E" } } :: any)
			expect.equal((merged :: any).TuneMenu, nil, "saved TuneMenu dropped")
			expect.equal((merged :: any).Replay, nil, "saved Replay dropped")
			expect.equal(merged.Jump[1], "E", "a real action's saved binding kept")
			local clean = SettingsSchema.sanitize(
				{ Bindings = { HeatMap = { "G" }, Dive = { "Q" } } },
				function()
					return "{}"
				end
			) :: any
			expect.equal(clean.Bindings.HeatMap, nil, "sanitize drops HeatMap")
			expect.equal(clean.Bindings.Dive[1], "Q")
		end
	)

	test("T-118 Bots and drills: the menu's choices are exactly the server's values", function()
		expect.equal(#OwnerMenuModel.OPPONENTS, #PracticeMath.Opponents)
		for i, c in OwnerMenuModel.OPPONENTS do
			expect.equal(c.value, PracticeMath.Opponents[i], "same order as the server list")
			expect.truthy(PracticeMath.isOpponents(c.value))
		end
		local seen = {}
		for _, c in OwnerMenuModel.DRILLS do
			expect.truthy(PracticeMath.isMode(c.value), c.value)
			seen[c.value] = true
		end
		for _, m in { "Serve", "Receive", "Set", "Spike", "Block", "Off" } do
			expect.truthy(seen[m], `drill {m}`)
		end
		expect.equal(#OwnerMenuModel.DRILLS, 6)
		expect.equal(OwnerMenuModel.isChoice(OwnerMenuModel.TOOLS, "Replay"), true)
		expect.equal(OwnerMenuModel.isChoice(OwnerMenuModel.TOOLS, "Nope"), false)
		expect.equal(#OwnerMenuModel.TOOLS, 5)
	end)

	test("T-118 cameraMode: external > test lock > spectate > map > aim (all 16)", function()
		for _, ext in { false, true } do
			for _, locked in { false, true } do
				for _, spec in { false, true } do
					for _, map in { false, true } do
						local want = if ext
							then "external"
							elseif locked then "testFree"
							elseif spec then "spectate"
							elseif map then "map"
							else "aim"
						expect.equal(
							CameraMath.cameraMode(ext, locked, map, spec),
							want,
							`external {ext} locked {locked} spectating {spec} map {map}`
						)
					end
				end
			end
		end
		expect.equal(
			CameraMath.cameraMode(false, false, false),
			"aim",
			"the 3-argument call is not spectating"
		)
		expect.equal(CameraMath.cameraMode(false, false, false, true), "spectate")
		expect.equal(
			CameraMath.cameraMode(false, false, false, false),
			"aim",
			"back to Player = the aim camera"
		)
	end)

	test(
		"T-118 chat-safe lint: one typing rule, every key listener asks it, no removed action is heard",
		function()
			local sources = clientSources()
			local bad = chatLint(sources)
			expect.equal(#bad, 0, table.concat(bad, "; "))
			-- The lint sees the files it must (guards a path change that would make it pass on nothing).
			for _, name in
				{
					"InputController",
					"TuneMenuController",
					"HitboxEditorController",
					"ReplayController",
					"CameraController",
					"OwnerMenuController",
				}
			do
				local src = sources[`src/client/Controllers/{name}.luau`]
				expect.truthy(src, `{name} read`)
				expect.truthy(string.find(src, "ChatFocus", 1, true), `{name} uses ChatFocus`)
			end
			local gate = sources["src/client/ChatFocus.luau"]
			expect.truthy(gate and string.find(gate, "IsFocused", 1, true), "the chat bar's focus is read")
			expect.truthy(string.find(gate, "GetFocusedTextBox", 1, true), "the TextBox focus is read")
			local input = sources["src/client/Controllers/InputController.luau"]
			expect.truthy(
				string.find(
					input,
					'InputGate.passes(inputLocked, "real", true, gameProcessed, typing)',
					1,
					true
				),
				"the action gate takes typing"
			)
		end
	)

	test("T-118 chat-safe lint mutations: each one fails the lint", function()
		local base = clientSources()
		local function mutated(path: string, from: string, to: string): { [string]: string }
			local copy = table.clone(base)
			local src = copy[path]
			expect.truthy(src and string.find(src, from, 1, true), `mutation target in {path}`)
			local s, e = string.find(src, from, 1, true)
			copy[path] = string.sub(src, 1, (s :: number) - 1) .. to .. string.sub(src, (e :: number) + 1)
			return copy
		end
		local cases = {
			{
				"src/client/Controllers/TuneMenuController.luau",
				"local ChatFocus = require(script.Parent.Parent.ChatFocus)",
				"",
			},
			{
				"src/client/Controllers/ReplayController.luau",
				"if ChatFocus.typing() then",
				"if UserInputService:GetFocusedTextBox() then",
			},
			{
				"src/client/Controllers/HeatMapController.luau",
				"function HeatMapController:Init() end",
				'function HeatMapController:Init() end\nlocal function f(action) return action == "HeatMap" end',
			},
		}
		for _, c in cases do
			local bad = chatLint(mutated(c[1], c[2], c[3]))
			expect.truthy(#bad > 0, `mutation in {c[1]} not caught`)
		end
	end)

	test("T-120 part A Bug! payload: markCommand always gives a payload the server accepts", function()
		expect.equal(OwnerMenuModel.MARK_NOTE_MAX, RoleRules.MARK_NOTE_MAX, "client and server agree")
		local cases: { { any } } = {
			{ "", nil },
			{ "   ", nil },
			{ nil, nil },
			{ 5, nil },
			{ "  bot froze  ", "bot froze" },
			{ "two\nlines", "two lines" },
			{ "tab\tin", "tab in" },
			{ string.rep("b", 81), string.rep("b", 80) },
			{ string.rep("é", 90), string.rep("é", 80) },
			{ string.rep("c", 79) .. "   x", string.rep("c", 79) },
			{ "\xff\xfe", nil },
		}
		for i, case in cases do
			local p = OwnerMenuModel.markCommand(case[1]) :: any
			expect.equal(p.kind, "mark", `case {i}`)
			expect.equal(p.note, case[2], `case {i}`)
			for k in p do
				expect.truthy(k == "kind" or k == "note", `case {i} key {k}`)
			end
			local cmd: any, why = RoleRules.parseCommand(p)
			expect.equal(why, nil, `case {i}: the server accepts it`)
			expect.equal(cmd and cmd.note, case[2], `case {i}`)
		end
	end)

	test("T-120 part A Bug! cooldown + reply toast + wiring", function()
		local iv = Config.Roles.MarkInterval
		expect.equal(OwnerMenuModel.markReady(nil, 0, iv), true)
		expect.equal(OwnerMenuModel.markReady(5, 5 + iv - 0.001, iv), false)
		expect.equal(OwnerMenuModel.markReady(5, 5 + iv, iv), true)
		expect.equal(
			OwnerMenuModel.markReplyText({ kind = "marked", recorded = true }),
			"Marked — the next report starts here"
		)
		expect.equal(
			OwnerMenuModel.markReplyText({ kind = "marked", recorded = false }),
			OwnerMenuModel.MARK_NOT_RECORDED
		)
		local bads: { any } = {
			"marked",
			{ kind = "marked" },
			{ kind = "mark", recorded = true },
			{ kind = "marked", recorded = 1 },
			{ kind = "marked", recorded = true, reason = "rate_limited" },
			{ kind = "marked", recorded = false, reason = "other" },
			{ kind = "marked", recorded = false, reason = 1 },
		}
		expect.equal(OwnerMenuModel.markReplyText(nil), nil, "nil")
		for i, bad in bads do
			expect.equal(OwnerMenuModel.markReplyText(bad), nil, `bad {i}`)
		end
		-- R-120 reply table: text + keep the note?
		local replies: { { any } } = {
			{ { kind = "marked", recorded = true }, OwnerMenuModel.MARK_TOAST, false },
			{ { kind = "marked", recorded = false }, OwnerMenuModel.MARK_NOT_RECORDED, false },
			{
				{ kind = "marked", recorded = false, reason = "rate_limited" },
				"Not marked — too soon after the last mark",
				true,
			},
		}
		for i, case in replies do
			local text, keep = OwnerMenuModel.markReplyText(case[1])
			expect.equal(text, case[2], `reply {i} text`)
			expect.equal(keep, case[3], `reply {i} keeps the note`)
		end
		local menu = stripComments(fs.readFile("src/client/Controllers/OwnerMenuController.luau"))
		local from = string.find(menu, "local function sendMark(", 1, true)
		expect.truthy(from, "sendMark exists")
		local send = string.sub(menu, from :: number)
		send = string.sub(send, 1, string.find(send, "\nend\n", 1, true) :: number)
		expect.truthy(string.find(send, "isOwner()", 1, true), "owner only")
		local cooldown = string.find(
			send,
			"if not OwnerMenuModel.markReady(lastMark, now, Config.Roles.MarkInterval) then",
			1,
			true
		)
		expect.truthy(cooldown, "cooldown")
		local tooSoon = string.find(send, "showToast(OwnerMenuModel.MARK_TOO_SOON)", 1, true)
		local fire = string.find(send, "remote:FireServer(", 1, true)
		expect.truthy(
			tooSoon
				and fire
				and (cooldown :: number) < (tooSoon :: number)
				and (tooSoon :: number) < (fire :: number),
			"R-120: a press in the cooldown toasts, and sends nothing"
		)
		local rfrom = string.find(menu, "local function onReply(", 1, true)
		expect.truthy(rfrom, "onReply exists")
		local reply = string.sub(menu, rfrom :: number)
		reply = string.sub(reply, 1, string.find(reply, "\nend\n", 1, true) :: number)
		expect.truthy(
			string.find(reply, "local text, keepNote = OwnerMenuModel.markReplyText(reply)", 1, true)
		)
		expect.truthy(
			string.find(reply, "lastMark = nil", 1, true),
			"R-120: a refusal clears the client cooldown"
		)
		expect.truthy(
			string.find(reply, "if box and not keepNote then", 1, true),
			"R-120: a refusal keeps the note"
		)
		expect.truthy(
			string.find(send, "remote:FireServer(OwnerMenuModel.markCommand(text))", 1, true),
			"the model's payload"
		)
		expect.truthy(
			string.find(menu, "remote.OnClientEvent:Connect(onReply)", 1, true),
			"the reply shows the toast"
		)
		expect.truthy(string.find(menu, 'button("Bug!"', 1, true), "the button")
	end)

	test("T-118 wiring: owner-only button, spectator drops gameplay presses and the controls", function()
		local menu = fs.readFile("src/client/Controllers/OwnerMenuController.luau")
		expect.truthy(
			string.find(
				menu,
				"OwnerMenuModel.isOwner(player.UserId, Workspace:GetAttribute(OwnerMenuModel.OWNER_ATTRIBUTE))",
				1,
				true
			),
			"the button follows the server's owner attribute"
		)
		expect.truthy(
			string.find(menu, "value = value and isOwner()", 1, true),
			"the panel never opens for a non-owner"
		)
		expect.truthy(
			string.find(menu, "b.Visible = false", 1, true),
			"hidden until the owner attribute says so"
		)
		local spec = fs.readFile("src/client/Controllers/SpectatorController.luau")
		expect.truthy(string.find(spec, "InputController:SetMenuOpen(now, OWNER)", 1, true), "menu mode")
		expect.truthy(string.find(spec, "InputController:BlockControls(OWNER, now)", 1, true), "controls off")
		local input = fs.readFile("src/client/Controllers/InputController.luau")
		expect.truthy(
			string.find(
				input,
				'EXCLUSIVE_OWNERS: { string } = { "Replay", "HitboxEditor", "Spectator" }',
				1,
				true
			),
			"Spectator drops every gameplay press"
		)
		local practice = fs.readFile("src/client/Controllers/PracticeController.luau")
		expect.equal(string.find(practice, "nextOpponents", 1, true), nil, "the menu sends an explicit mode")
		expect.equal(string.find(practice, "InputController", 1, true), nil, "no key listener left")
	end)
end

--!strict
-- T-118 part C / T-122 part 1: OwnerGate (who is the owner, GDD §2b: always Config.Owner.UserId), ChatGate (typing), InputGate's typing input, Tune.canEdit's owner.
local fs = require("@lune/fs")

local ChatGate = require("../src/shared/ChatGate")
local Config = require("../src/shared/Config")
local DebugGate = require("../src/server/DebugGate")
local HitboxEditorModel = require("../src/shared/HitboxEditorModel")
local InputGate = require("../src/shared/InputGate")
local OwnerGate = require("../src/shared/OwnerGate")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local ME, FRIEND, GROUP = 101, 202, 9000
local PETER = Config.Owner.UserId

-- Source with `--` comments removed, so a row can't pass on a comment.
local function code(path: string): string
	local src = string.gsub(fs.readFile(path), "%-%-%[(=*)%[.-%]%1%]", "")
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

return function(test)
	test("T-122 Config.Owner: Peter3ta by a fixed positive UserId", function()
		expect.equal(Config.Owner.Username, "Peter3ta")
		expect.equal(PETER, 4668090481, "resolved from users.roblox.com on 2026-11-30")
		expect.equal(PETER % 1, 0, "an integer id")
	end)

	test("T-122 OwnerGate: Peter3ta owns in Studio and live; the first to join does not", function()
		-- a Studio session where another account joined first: join order { FRIEND, PETER }
		local present = { FRIEND, PETER }
		expect.equal(OwnerGate.ownerOf(present, PETER, nil), PETER, "NetOwnerUserId = Peter3ta")
		expect.equal(OwnerGate.isOwner(PETER, PETER, nil), true, "Peter3ta = owner")
		expect.equal(OwnerGate.isOwner(FRIEND, PETER, nil), false, "first to join = not owner")
		-- only another account in the server (Studio Play Solo on someone else's account)
		expect.equal(OwnerGate.ownerOf({ FRIEND }, PETER, nil), 0, "nobody else is ever the owner")
		expect.equal(OwnerGate.isOwner(FRIEND, PETER, nil), false)
	end)

	test(
		"T-122 OwnerGate: live, the place creator / a group owner is not the owner unless it is Peter3ta",
		function()
			-- the rule takes no creator / rank input at all: a creator id (ME) or the group id is just another user id
			for _, uid in { ME, GROUP, FRIEND } do
				expect.equal(OwnerGate.isOwner(uid, PETER, nil), false, `user {uid}`)
				expect.equal(OwnerGate.ownerOf({ uid }, PETER, nil), 0, `server with only {uid}`)
			end
			expect.equal(OwnerGate.isOwner(PETER, PETER, nil), true, "Peter3ta as the creator too")
		end
	)

	test("T-122 OwnerGate: owner leaves -> 0, rejoins -> owner again", function()
		local present = { FRIEND, PETER, ME }
		expect.equal(OwnerGate.ownerOf(present, PETER, nil), PETER, "in the server")
		table.remove(present, table.find(present, PETER) :: number)
		expect.equal(OwnerGate.ownerOf(present, PETER, nil), 0, "left: no owner, no hand-over to FRIEND")
		table.insert(present, PETER) -- rejoins last
		expect.equal(OwnerGate.ownerOf(present, PETER, nil), PETER, "rejoined: owner again")
		expect.equal(OwnerGate.ownerOf({}, PETER, nil), 0, "empty server")
	end)

	test("T-122 OwnerGate: 0 is never an owner; the SetOwner stand-in wins, 0 / nil clears it", function()
		expect.equal(OwnerGate.isOwner(0, 0, nil), false, "unset owner id")
		expect.equal(OwnerGate.ownerOf({ 0 }, 0, nil), 0)
		expect.equal(OwnerGate.isOwner(0, PETER, 0), false)
		-- multi-client Studio harness: Player1 (-1) stands in
		expect.equal(OwnerGate.ownerOf({ -1, -2 }, PETER, -1), -1, "stand-in")
		expect.equal(OwnerGate.isOwner(-1, PETER, -1), true, "stand-in owns")
		expect.equal(OwnerGate.isOwner(PETER, PETER, -1), false, "only the stand-in while it is set")
		expect.equal(OwnerGate.ownerOf({ -1, PETER }, PETER, 0), PETER, "0 = cleared")
		expect.equal(OwnerGate.isOwner(-1, PETER, nil), false, "cleared: the stand-in is nobody again")
	end)

	test(
		"T-122 OwnerService: no creator / group / Studio / first-player rule; SetOwner only under DebugGate",
		function()
			local src = code("src/server/Services/OwnerService.luau")
			for _, gone in
				{ "CreatorId", "CreatorType", "GetRankInGroupAsync", "IsStudio", "joinOrder", "studioOwner" }
			do
				expect.equal(string.find(src, gone, 1, true), nil, `OwnerService still uses {gone}`)
			end
			expect.truthy(
				string.find(src, "OwnerGate.ownerOf(present, Config.Owner.UserId, override)", 1, true),
				"NetOwnerUserId from Config.Owner.UserId"
			)
			expect.truthy(
				string.find(src, "OwnerGate.isOwner(player.UserId, Config.Owner.UserId, override)", 1, true),
				"IsOwner from Config.Owner.UserId"
			)
			-- the bridge (the only writer of `override`) is built only inside `if DebugGate.on() then ... end`
			local gate = string.find(src, "if DebugGate.on() then", 1, true)
			local bridge = string.find(src, 'bridge.Name = "SetOwner"', 1, true)
			local assign = string.find(src, "override = ", 1, true)
			expect.truthy(gate and bridge and assign, "gate / bridge / override write found")
			expect.truthy(
				(gate :: number) < (bridge :: number) and (bridge :: number) < (assign :: number),
				"inside the gate"
			)
			local _, count = string.gsub(src, "override = ", "")
			expect.equal(count, 1, "the bridge is the only writer of the stand-in")
			-- a live server: DebugGate off -> no bridge, so no stand-in, so the owner is Config.Owner.UserId or nobody
			expect.equal(DebugGate.allowed(false, nil), false, "live: DebugGate off")
		end
	)

	test("T-118 ChatGate: typing = any TextBox or the chat bar", function()
		expect.equal(ChatGate.typing(false, false), false)
		expect.equal(ChatGate.typing(true, false), true, "TextBox")
		expect.equal(ChatGate.typing(false, true), true, "chat bar (GetFocusedTextBox can't see it)")
		expect.equal(ChatGate.typing(true, true), true)
	end)

	test(
		"T-118 InputGate: a real press while typing is dropped, its release passes, injected always passes",
		function()
			for _, chatBar in { false, true } do
				local typing = ChatGate.typing(false, chatBar)
				expect.equal(
					InputGate.passes(false, "real", true, false, typing),
					not chatBar,
					`press, chat bar {chatBar}`
				)
				expect.equal(InputGate.passes(false, "real", false, false, typing), true, "release")
				expect.equal(InputGate.passes(false, "inject", true, false, typing), true, "inject")
			end
		end
	)

	test(
		"T-126 Tune.canEdit(isStudio, allowLive, isOwner): Studio, or the owner live with the flag on",
		function()
			expect.equal(
				Tune.canEdit(true, false, false),
				true,
				"Studio (the server's IsOwner reject still comes first)"
			)
			expect.equal(Tune.canEdit(true, true, true), true, "Studio owner")
			expect.equal(Tune.canEdit(false, true, true), true, "live owner, AllowLiveTuning on")
			expect.equal(
				Tune.canEdit(false, true, false),
				false,
				"live friend / place creator who isn't the owner"
			)
			expect.equal(Tune.canEdit(false, false, true), false, "live owner, AllowLiveTuning off")
			expect.equal(Tune.canEdit(false, false, false), false, "live friend, flag off")
		end
	)

	test("T-126 live tuning is on, and the editors say a change is this server only", function()
		expect.equal(Config.Debug.AllowLiveTuning, true)
		local note = HitboxEditorModel.LIVE_NOTE
		expect.truthy(string.find(note, "this server only", 1, true) ~= nil, note)
		expect.truthy(string.find(note, "Export", 1, true) ~= nil, note)
		expect.truthy(string.find(note, "stays if you leave", 1, true) ~= nil, note)
	end)
end

--!strict
-- R-135: a mouse click a GUI took (the gear, the Owner button, the chat bar) or any press under the Roblox Esc menu
-- never reaches the actions. InputGate.passes: unlocked, a real press is dropped when typing, when the Esc menu is
-- open (GuiService.MenuIsOpen), or when it is a pointer (mouse button / touch) with gameProcessed; keys keep ignoring
-- gameProcessed (PlayerModule's CAS binds Space / WASD, which sets it); every unlocked release passes; the lock and
-- injected rules are T-107's. Sequence rows run the same gate through tests/InputSim at 30 / 60 / 144 fps.
-- Mutations: a gate that drops every gameProcessed press (the Space rows fail) and one that ignores `pointer` (the gear
-- rows fail).
local fs = require("@lune/fs")
local InputGate = require("../src/shared/InputGate")
local Sim = require("./InputSim")
local expect = require("./expect")

type Input = Sim.Input

local FPS = { 30, 60, 144 }

-- Everything the controllers did (IC lines are InputController's own notes).
local function actions(r: Sim.Result): { string }
	local out = {}
	for _, entry in r.log do
		if entry.src ~= "IC" then
			table.insert(out, string.format("%d %s %s", entry.frame, entry.src, entry.e))
		end
	end
	return out
end

-- The gear / Owner button click while holding the serve: LMB down + up, both gameProcessed.
local function gearClick(f: number): { Input }
	return {
		{ frame = f, action = "PrimaryHit", down = true, pointer = true, gameProcessed = true },
		{ frame = f + 2, action = "PrimaryHit", down = false, pointer = true, gameProcessed = true },
	}
end

local function serveRun(inputs: { Input }, gate: Sim.Gate?): Sim.Result
	return Sim.run({ frames = 90, holdingServe = { from = 0, to = 90 }, inputs = inputs, gate = gate })
end

local function rallyRun(inputs: { Input }, gate: Sim.Gate?): Sim.Result
	return Sim.run({ frames = 150, inputs = inputs, gate = gate })
end

-- A Space press the core scripts processed (PlayerModule's CAS jump) -> still our Jump.
local function spaceGp(gate: Sim.Gate?): Sim.Result
	return rallyRun({
		{ frame = 10, action = "Jump", down = true, gameProcessed = true },
		{ frame = 20, action = "Jump", down = false, gameProcessed = true },
	}, gate)
end

-- Mutation 1: drop every gameProcessed press (keys too).
local function dropAllGp(
	locked: boolean,
	source: InputGate.Source,
	isPress: boolean,
	gameProcessed: boolean,
	typing: boolean,
	_pointer: boolean?,
	coreMenuOpen: boolean?
): boolean
	return InputGate.passes(locked, source, isPress, gameProcessed, typing, true, coreMenuOpen)
end

-- Mutation 2: ignore `pointer` (the pre-R-135 rule for clicks).
local function ignorePointer(
	locked: boolean,
	source: InputGate.Source,
	isPress: boolean,
	gameProcessed: boolean,
	typing: boolean,
	_pointer: boolean?,
	coreMenuOpen: boolean?
): boolean
	return InputGate.passes(locked, source, isPress, gameProcessed, typing, false, coreMenuOpen)
end

return function(test)
	test(
		"R-135 InputGate table: {Space, Q, LMB, RMB} x gp x typing x Esc menu x lock x press / release",
		function()
			local inputs = { Space = false, Q = false, LMB = true, RMB = true } -- name -> pointer
			local n = 0
			for name, pointer in inputs do
				for _, gp in { false, true } do
					for _, typing in { false, true } do
						for _, menu in { false, true } do
							for _, locked in { false, true } do
								for _, isPress in { true, false } do
									local label = string.format(
										"%s gp %s typing %s menu %s locked %s press %s",
										name,
										tostring(gp),
										tostring(typing),
										tostring(menu),
										tostring(locked),
										tostring(isPress)
									)
									local want: boolean
									if locked then
										want = false
									elseif not isPress then
										want = true
									else
										want = not typing and not menu and not (pointer and gp)
									end
									expect.equal(
										InputGate.passes(locked, "real", isPress, gp, typing, pointer, menu),
										want,
										"real " .. label
									)
									expect.equal(
										InputGate.passes(locked, "inject", isPress, gp, typing, pointer, menu),
										true,
										"inject " .. label
									)
									n += 1
								end
							end
						end
					end
				end
			end
			expect.equal(n, 4 * 2 * 2 * 2 * 2 * 2, "cells")
			-- the named cases from the review
			expect.equal(
				InputGate.passes(false, "real", true, true, false, true, false),
				false,
				"LMB on a GUI dropped"
			)
			expect.equal(
				InputGate.passes(false, "real", true, true, false, false, false),
				true,
				"Space gp passes"
			)
			expect.equal(
				InputGate.passes(false, "real", true, false, false, true, false),
				true,
				"world LMB passes"
			)
			expect.equal(
				InputGate.passes(false, "real", true, false, false, false, true),
				false,
				"Esc menu: key dropped"
			)
			expect.equal(
				InputGate.passes(false, "real", false, true, true, true, true),
				true,
				"release always passes"
			)
			-- the optional args default to the pre-R-135 rule (the key capture's first gate)
			expect.equal(InputGate.passes(false, "real", true, true, false), true, "no pointer / menu args")
			-- CameraController's inputFree shares the rule
			expect.equal(InputGate.inputFree(false, false), true, "free")
			expect.equal(InputGate.inputFree(true, false), false, "typing")
			expect.equal(InputGate.inputFree(false, true), false, "Esc menu")
		end
	)

	test(
		"R-135 sequences at 30 / 60 / 144: gear click, chat-bar click, world click, Esc menu, gp Space",
		function()
			for _, fps in FPS do
				Sim.setFps(fps)
				local cell = `{fps} fps`
				-- holding serve, LMB down + up on the gear -> 0 TossFloater, nothing at all
				local gear = serveRun(gearClick(10))
				expect.equal(#Sim.frames(gear, "TossFloater"), 0, cell .. ": gear click tosses nothing")
				expect.equal(#actions(gear), 0, cell .. ": gear click: " .. table.concat(actions(gear), ", "))
				-- the chat bar: down (gp, not typing yet), up (gp, typing) -> no PrimaryHit at all, in a rally too
				local chatInputs: { Input } = {
					{ frame = 10, action = "PrimaryHit", down = true, pointer = true, gameProcessed = true },
					{
						frame = 14,
						action = "PrimaryHit",
						down = false,
						pointer = true,
						gameProcessed = true,
						typing = true,
					},
				}
				local chatServe = serveRun(chatInputs)
				expect.equal(
					#actions(chatServe),
					0,
					cell .. ": chat bar (serve): " .. table.concat(actions(chatServe), ", ")
				)
				local chatRally = rallyRun(chatInputs)
				expect.equal(
					#actions(chatRally),
					0,
					cell .. ": chat bar (rally): " .. table.concat(actions(chatRally), ", ")
				)
				-- a world LMB on the frame after the gear click -> the normal toss
				local inputs = gearClick(10)
				table.insert(inputs, { frame = 13, action = "PrimaryHit", down = true, pointer = true })
				table.insert(inputs, { frame = 15, action = "PrimaryHit", down = false, pointer = true })
				local world = serveRun(inputs)
				expect.equal(
					table.concat(Sim.frames(world, "TossFloater"), ","),
					"13",
					cell .. ": world click after the gear tosses"
				)
				-- Esc menu open: Space and a click on Resume -> no Jump / PrimaryHit
				local esc = rallyRun({
					{ frame = 10, action = "Jump", down = true, coreMenuOpen = true },
					{ frame = 20, action = "Jump", down = false, coreMenuOpen = true },
					{
						frame = 30,
						action = "PrimaryHit",
						down = true,
						pointer = true,
						gameProcessed = true,
						coreMenuOpen = true,
					},
					{ frame = 32, action = "PrimaryHit", down = false, pointer = true, gameProcessed = true },
				})
				expect.equal(#esc.jumps, 0, cell .. ": no jump under the Esc menu")
				expect.equal(#actions(esc), 0, cell .. ": Esc menu: " .. table.concat(actions(esc), ", "))
				-- a gameProcessed Space (PlayerModule's CAS) still jumps
				expect.equal(#spaceGp().jumps, 1, cell .. ": gp Space jumps")
			end
			Sim.setFps(60)
		end
	)

	test(
		"R-135 mutations: drop every gp press -> gp Space row red; ignore pointer -> gear row red",
		function()
			for _, fps in FPS do
				Sim.setFps(fps)
				expect.equal(#spaceGp(dropAllGp).jumps, 0, `{fps} fps: mutation 1 kills the gp Space jump`)
				expect.equal(
					#Sim.frames(serveRun(gearClick(10), ignorePointer), "TossFloater"),
					1,
					`{fps} fps: mutation 2 tosses on the gear`
				)
			end
			Sim.setFps(60)
		end
	)

	test(
		"R-135 wiring: InputController passes pointer + MenuIsOpen after the capture, MenuOpened releases all",
		function()
			local src = fs.readFile("src/client/Controllers/InputController.luau")
			local capture = string.find(src, "local callback = capture", 1, true)
			expect.truthy(
				string.find(src, "local coreMenu = GuiService.MenuIsOpen", 1, true) ~= nil,
				"Esc menu read"
			)
			-- R-159: the full gate is InputGate.dropReason with the pointer + Esc-menu fields (passes = reason == nil)
			local gate = string.find(src, "local reason = InputGate.dropReason({", 1, true)
			local fields = gate and string.find(src, "pointer = pointer,%s+coreMenuOpen = coreMenu,", gate)
			expect.truthy(
				capture ~= nil and gate ~= nil and gate > capture and fields ~= nil,
				"the full gate runs after the key capture"
			)
			for _, t in { "MouseButton1", "MouseButton2", "MouseButton3", "Touch" } do
				expect.truthy(
					string.find(src, `[Enum.UserInputType.{t}] = true`, 1, true) ~= nil,
					"pointer " .. t
				)
			end
			local opened = string.find(src, "GuiService.MenuOpened:Connect(function()", 1, true)
			expect.truthy(
				opened ~= nil
					and string.find(
							string.sub(src, opened, opened + 80),
							"releaseAll(inputLocked)",
							1,
							true
						)
						~= nil,
				"Esc menu opening force-releases"
			)
			local camera = fs.readFile("src/client/Controllers/CameraController.luau")
			expect.truthy(
				string.find(camera, "InputGate.inputFree(ChatFocus.typing(), GuiService.MenuIsOpen)", 1, true)
					~= nil,
				"CameraController shares the rule"
			)
		end
	)

	test(
		"T-221: a click on the hitbox button is a GUI click: dropped before PrimaryHit at 30 / 60 / 144 fps",
		function()
			-- The button is a TextButton (a GuiButton), so its click reaches InputController as a gameProcessed MouseButton1
			-- (or Touch) press: InputGate.dropReason says "gui" and the serve held under it is not tossed.
			for _, t in { "MouseButton1", "Touch" } do
				expect.equal(
					InputGate.dropReason({
						locked = false,
						source = "real",
						isPress = true,
						gameProcessed = true,
						typing = false,
						pointer = true,
						coreMenuOpen = false,
					}),
					"gui",
					t
				)
			end
			for _, fps in FPS do
				Sim.setFps(fps)
				local r = serveRun(gearClick(10))
				expect.equal(#Sim.frames(r, "TossFloater"), 0, `{fps} fps: no toss from the button click`)
			end
			Sim.setFps(60)
			local src = fs.readFile("src/client/Controllers/HitboxButtonController.luau")
			expect.truthy(string.find(src, 'Instance.new("TextButton")', 1, true) ~= nil, "a GuiButton")
			expect.truthy(
				string.find(src, "button.Activated:Connect(", 1, true) ~= nil,
				"pressed through Activated"
			)
			expect.equal(
				string.find(src, "UserInputService.InputBegan", 1, true),
				nil,
				"no raw input listener of its own"
			)
		end
	)
end

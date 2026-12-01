--!strict
-- T-111 part 2a: the hitbox editor's pure model (box list, enter / exit table, per-box reset, filtered export, camera).

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local HitboxEditorModel = require("../src/shared/HitboxEditorModel")
local ReplayCam = require("../src/shared/ReplayCam")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

-- R-161: a tool that holds the owner's character anchored (hitbox editor, ball-physics stand-in) must place it in a render
-- step bound after CharacterController's shift-lock faceCamera, and unbind that step in exit. Returns the problems.
local function renderOffset(src: string, name: string): number?
	local pat = "BindToRenderStep%(%s*" .. name .. "%s*,%s*Enum%.RenderPriority%.Camera%.Value%s*%+%s*(%d+)"
	local n = string.match(src, pat)
	return if n then tonumber(n) else nil
end

local function holdLint(src: string, stepName: string, faceOffset: number): { string }
	local bad: { string } = {}
	local off = renderOffset(src, stepName)
	if not off then
		table.insert(bad, "no Camera-relative bind for " .. stepName)
	elseif off <= faceOffset then
		table.insert(bad, `{stepName} at Camera + {off} runs before faceCamera (Camera + {faceOffset})`)
	end
	local exitBody = string.match(src, "local function exit%(.-\nend\n")
	if not exitBody or not string.find(exitBody, "UnbindFromRenderStep%(" .. stepName .. "%)") then
		table.insert(bad, "exit does not unbind " .. stepName)
	end
	return bad
end

local CTX_OK = { canEdit = true, alive = true, inReplay = false, locked = false }

local function with(overrides: { [string]: any }): HitboxEditorModel.Context
	local c: { [string]: any } = table.clone(CTX_OK)
	for k, v in overrides do
		c[k] = v
	end
	return c :: any
end

return function(test)
	test(
		"every Hitboxes TUNE belongs to exactly one editor box, and every box path is a Hitboxes TUNE",
		function()
			local seen: { [string]: number } = {}
			for _, b in HitboxEditorModel.Boxes do
				for _, path in HitboxEditorModel.paths(b.name) do
					seen[path] = (seen[path] or 0) + 1
					local e = HitboxEditorModel.entry(path)
					expect.truthy(e, `{path} is listed`)
					expect.equal((e :: TuneList.Entry).group, "Hitboxes", `{path} group`)
					expect.equal(HitboxEditorModel.boxOf(path), b.name, `{path} box`)
				end
			end
			local n = 0
			for _, e in TuneList.Entries do
				if e.group == "Hitboxes" then
					n += 1
					expect.equal(seen[e.path], 1, `{e.path} in exactly one box`)
				end
			end
			local total = 0
			for _ in seen do
				total += 1
			end
			expect.equal(total, n, "no extra paths")
		end
	)

	test(
		"panel order and axes: Receive, Set, Block, Dive, Spike; shape + 3 box sizes + radius + 3 offsets (T-111 part 1b)",
		function()
			local names = {}
			for _, b in HitboxEditorModel.Boxes do
				table.insert(names, b.name)
				expect.equal(b.shape.path, `{b.name}.Shape`, b.name)
				expect.equal(b.shape.axis, "Shape", b.name)
				expect.equal(#b.sizes, 3, b.name)
				expect.equal(b.sizes[1].axis .. b.sizes[2].axis .. b.sizes[3].axis, "XYZ", b.name)
				expect.equal(b.radius.axis, "R", b.name)
				expect.equal(
					b.radius.path,
					if b.name == "Spike" then "Spike.HitboxRadius" else `{b.name}.Radius`,
					b.name
				)
				expect.equal(HitboxEditorModel.paths(b.name)[1], b.shape.path, `{b.name} shape row first`)
				expect.equal(#b.offsets, 3, b.name)
				expect.equal(
					b.offsets[1].axis .. b.offsets[2].axis .. b.offsets[3].axis,
					"ForwardUpSide",
					b.name
				)
			end
			expect.equal(table.concat(names, ","), "Receive,Set,Block,Dive,Spike")
			local dive = HitboxEditorModel.get("Dive") :: HitboxEditorModel.Box
			expect.equal(dive.offsets[2].path, "Dive.BoxDown")
			expect.equal(dive.offsets[2].sign, -1, "dive's Up row is BoxDown (down = +)")
			expect.equal(HitboxEditorModel.get("Nope"), nil)
			expect.equal(HitboxEditorModel.get(5), nil)
			expect.equal(HitboxEditorModel.boxOf("Spike.MaxSpeed"), nil)
		end
	)

	test(
		"decide: enter only on toggle with edit rights, a live character, no replay, lock off (or injected)",
		function()
			expect.equal(HitboxEditorModel.decide(false, "toggle", CTX_OK), "enter")
			expect.equal(
				HitboxEditorModel.decide(false, "toggle", with({ canEdit = false })),
				nil,
				"no rights"
			)
			expect.equal(HitboxEditorModel.decide(false, "toggle", with({ alive = false })), nil, "dead")
			expect.equal(
				HitboxEditorModel.decide(false, "toggle", with({ inReplay = true })),
				nil,
				"in replay"
			)
			expect.equal(
				HitboxEditorModel.decide(false, "toggle", with({ locked = true })),
				nil,
				"real key under lock"
			)
			expect.equal(
				HitboxEditorModel.decide(false, "toggle", with({ locked = true, injected = true })),
				"enter",
				"harness under lock"
			)
			for _, ev in { "escape", "died", "replay", "revoked" } do
				expect.equal(HitboxEditorModel.decide(false, ev :: any, CTX_OK), nil, `closed + {ev}`)
			end
		end
	)

	test(
		"decide: exit on toggle / escape (not a real key under lock), always on died / replay / revoked",
		function()
			expect.equal(HitboxEditorModel.decide(true, "toggle", CTX_OK), "exit")
			expect.equal(HitboxEditorModel.decide(true, "escape", CTX_OK), "exit")
			expect.equal(HitboxEditorModel.decide(true, "toggle", with({ locked = true })), nil)
			expect.equal(HitboxEditorModel.decide(true, "escape", with({ locked = true })), nil)
			expect.equal(
				HitboxEditorModel.decide(true, "escape", with({ locked = true, injected = true })),
				"exit"
			)
			for _, ev in { "died", "replay", "revoked" } do
				for _, ctx in { CTX_OK, with({ locked = true }), with({ canEdit = false, alive = false }) } do
					expect.equal(HitboxEditorModel.decide(true, ev :: any, ctx), "exit", ev)
				end
			end
			-- open + toggle even without rights / alive still exits (never stuck in the editor)
			expect.equal(
				HitboxEditorModel.decide(true, "toggle", with({ canEdit = false, alive = false })),
				"exit"
			)
		end
	)

	test("resetRequests: one reset per changed path of that box only", function()
		local changed = { ["Block.Width"] = true, ["Block.BoxSide"] = true, ["Set.BoxUp"] = true }
		local reqs = HitboxEditorModel.resetRequests("Block", function(p)
			return changed[p] == true
		end)
		expect.equal(#reqs, 2)
		expect.equal(reqs[1].reset, "Block.Width")
		expect.equal(reqs[2].reset, "Block.BoxSide")
		expect.equal(#HitboxEditorModel.resetRequests("Dive", function()
			return false
		end), 0)
		expect.equal(#HitboxEditorModel.resetRequests("Receive", function()
			return true
		end), 9, "receive incl. tilt + shape + radius (T-111 part 1b)")
	end)

	test("filterExport keeps only Hitboxes lines, in order; works on the real Tune.exportLines", function()
		local lines = {
			"Block.Width = 6 -- was 5",
			"Spike.MaxSpeed = 120 -- was 100",
			"Dive.BoxDown = 1.5 -- was 1",
			"Receive.BoxTiltFromFlat = 30 -- was 20",
			"garbage",
		}
		local out = HitboxEditorModel.filterExport(lines)
		expect.equal(
			table.concat(out, "|"),
			"Block.Width = 6 -- was 5|Dive.BoxDown = 1.5 -- was 1|Receive.BoxTiltFromFlat = 30 -- was 20"
		)
		Tune.resetAll()
		local d = Tune.default("Set.BoxUp") :: number
		Tune.set("Set.BoxUp", d + 0.5)
		Tune.set("Spike.MaxSpeed", (Tune.default("Spike.MaxSpeed") :: number) + 1)
		local real = HitboxEditorModel.filterExport(Tune.exportLines())
		Tune.resetAll()
		expect.equal(#real, 1)
		expect.truthy(string.find(real[1], "^Set%.BoxUp = "), real[1])
	end)

	test("cameraStart: in front-right of the character, looking at its chest, inside the bounds", function()
		local roots = {
			CFrame.lookAt(Vector3.new(-10, 3, 0), Vector3.new(0, 3, 0)),
			CFrame.new(Vector3.new(5, 3, -4)) * CFrame.Angles(0, math.rad(123), 0),
		}
		for _, root in roots do
			local cam = HitboxEditorModel.cameraStart(root, 20)
			expect.equal(cam.baseSpeed, 20)
			local chest = root.Position + Vector3.yAxis * HitboxEditorModel.CAMERA_CHEST
			local toChest = (chest - cam.pos).Unit
			local look = ReplayCam.lookVector(cam.yaw, cam.pitch)
			expect.near(look:Dot(toChest), 1, 1e-6, "looks at the chest")
			local rel = cam.pos - chest
			local flatRel = Vector3.new(rel.X, 0, rel.Z).Unit
			local facing = Vector3.new(root.LookVector.X, 0, root.LookVector.Z).Unit
			expect.truthy(flatRel:Dot(facing) > 0.5, "in front")
			expect.truthy(flatRel:Dot(facing:Cross(Vector3.yAxis)) > 0.3, "to the right")
			expect.truthy(cam.pos == ReplayCam.clamp(cam.pos), "inside the bounds")
		end
	end)
	test("part 2b: a pose per box, apex preview only for Block / Spike, the anchored root's rise", function()
		local want = {
			Receive = "Stance",
			Set = "SetReady",
			Block = "Block",
			Dive = "DiveContact",
			Spike = "SpikeCharge",
		}
		for _, b in HitboxEditorModel.Boxes do
			expect.equal(HitboxEditorModel.poseFor(b.name), want[b.name], `{b.name} pose`)
			local pose = want[b.name]
			expect.truthy(
				pose == "SpikeCharge" or (Config.Anim.Poses :: any)[pose] ~= nil,
				`{pose} is a pose`
			)
			expect.equal(
				HitboxEditorModel.apexAllowed(b.name),
				b.name == "Block" or b.name == "Spike",
				`{b.name} apex`
			)
		end
		local h = { standingHip = 2, diveScale = 0.6, maxHeight = 13, runMaxHeight = 14.8 }
		expect.near(HitboxEditorModel.rootRise("Dive", false, h), -0.8, 1e-9, "dive drop")
		expect.near(HitboxEditorModel.rootRise("Dive", true, h), -0.8, 1e-9, "dive ignores apex")
		expect.equal(HitboxEditorModel.rootRise("Block", true, h), 13, "standing apex")
		expect.equal(HitboxEditorModel.rootRise("Spike", true, h), 14.8, "running apex")
		expect.equal(HitboxEditorModel.rootRise("Block", false, h), 0)
		expect.equal(HitboxEditorModel.rootRise("Receive", true, h), 0, "no apex for receive")
		expect.equal(HitboxEditorModel.rootRise("Set", true, h), 0, "no apex for set")
	end)
	test(
		"R-161: held characters are placed after the shift-lock faceCamera and released on exit (+ mutations)",
		function()
			local char = fs.readFile("src/client/Controllers/CharacterController.luau")
			local face = renderOffset(char, '"NetFaceCamera"')
			expect.equal(face, 1, "faceCamera at Camera + 1")
			local f = face :: number
			local tools = {
				{ file = "src/client/Controllers/HitboxEditorController.luau", step = "HOLD_STEP" },
				{ file = "src/client/Controllers/BallPhysicsController.luau", step = "STAND_IN_STEP" },
			}
			for _, t in tools do
				local src = fs.readFile(t.file)
				expect.equal(
					#holdLint(src, t.step, f),
					0,
					t.file .. ": " .. table.concat(holdLint(src, t.step, f), "; ")
				)
			end
			-- mutations on the hitbox editor: bound at Camera + 1 (before / tied with faceCamera), no unbind in exit, no bind
			local src = fs.readFile(tools[1].file)
			local same = string.gsub(
				src,
				'Camera%.Value %+ 2,(%s*PerfProbe%.wrap%("HitboxEditorController%.placeHeld", placeHeld%))',
				"Camera.Value + 1,%1"
			)
			expect.truthy(same ~= src and #holdLint(same, "HOLD_STEP", f) > 0, "Camera + 1 caught")
			local exitStart = string.find(src, "local function exit(", 1, true) :: number
			local noUnbind = string.sub(src, 1, exitStart - 1)
				.. string.gsub(
					string.sub(src, exitStart),
					"RunService:UnbindFromRenderStep%(HOLD_STEP%)\n",
					"",
					1
				)
			expect.truthy(
				noUnbind ~= src and #holdLint(noUnbind, "HOLD_STEP", f) > 0,
				"no unbind in exit caught"
			)
			local noBind =
				string.gsub(src, "RunService:BindToRenderStep%(%s*HOLD_STEP.-placeHeld%)%s*%)\n", "")
			expect.truthy(noBind ~= src and #holdLint(noBind, "HOLD_STEP", f) > 0, "no bind caught")
		end
	)
end

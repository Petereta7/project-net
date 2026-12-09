--!strict
-- Config sanity (T-003): every number finite, durations > 0, multipliers / probabilities in sane ranges.

local Config = require("../src/shared/Config") :: any
local expect = require("./expect")

-- Walk Config, calling visit(path, key, value) for every non-table leaf.
local function walk(node: { [string]: any }, path: string, visit: (string, string, any) -> ())
	for key, value in node do
		local childPath = if path == "" then key else `{path}.{key}`
		if type(value) == "table" then
			walk(value, childPath, visit)
		else
			visit(childPath, key, value)
		end
	end
end

local function endsWith(s: string, suffix: string): boolean
	return string.sub(s, -#suffix) == suffix
end

local function isDurationKey(key: string): boolean
	return endsWith(key, "Time")
		or endsWith(key, "Duration")
		or endsWith(key, "Window")
		or endsWith(key, "Delay")
		or endsWith(key, "Recovery")
		or endsWith(key, "Clock")
		or key == "MaxRewind"
		or key == "LandingGrace"
end

-- T-044: joint angles / offsets / easing names / key pose names (signed, strings, Vector3); PoseMath.spec checks them.
local function isPoseData(path: string): boolean
	return string.sub(path, 1, 11) == "Anim.Poses."
		or (string.sub(path, 1, 14) == "Anim.OneShots." and not endsWith(path, ".Duration"))
		or string.sub(path, 1, 16) == "Anim.ServeCarry." -- T-070: a signed position in the root's space
		or string.sub(path, 1, 20) == "Anim.PressAck.Poses." -- T-187 item 4: signed joint deltas (sheet convention)
		or string.sub(path, 1, 23) == "Anim.ApproachStep.Lift." -- T-211 part A: the step-close's signed leg lift
		-- T-194: the VFX recipe (layer names / enums / signed ZOffset + wind-up EmitAt) and the texture ids ("" = not
		-- uploaded); FxMath.spec row 1 checks them
		or string.sub(path, 1, 15) == "Anim.Fx.Layers."
		or string.sub(path, 1, 17) == "Anim.Fx.Textures."
		-- T-250: the pass-3 sheets' fallback Textures keys (strings; FxMath.spec row 14 checks them)
		or string.sub(path, 1, 24) == "Anim.Fx.TextureFallback."
		-- T-256 part C item 3: the pass-5 sheets' layouts / per-touch Textures keys (SpikeFxModel.spec row 17 checks them)
		or (string.sub(path, 1, 15) == "Anim.Fx.Sheets." and not string.find(path, ".Rotation.", 1, true))
		-- T-258 part C slice 3: the take-off swirl's layer name and Sheets.Layout key (SpikeFxModel.spec row 20 checks them)
		or path == "Anim.Fx.Takeoff.Layer"
		or path == "Anim.Fx.Takeoff.Sheet"
		-- T-271 item 2: a Look's N block (texture keys, palette names, signed offsets) and the kit's texture ids are the
		-- skill's export verbatim; FxKitSpike.spec rows 1-2 check them (the 1:1 sha row)
		or string.sub(path, 1, 14) == "Anim.Fx.Looks."
		or string.sub(path, 1, 21) == "Anim.Fx.Kit.Textures."
end

return function(test)
	test("is deep-frozen", function()
		expect.truthy(table.isfrozen(Config), "Config")
		for groupName, group in Config do
			if type(group) == "table" then
				expect.truthy(table.isfrozen(group), groupName)
			end
		end
		expect.throws(function()
			Config.Ball.Gravity = 1
		end, "writing a frozen value")
	end)

	test("every leaf is a finite number or a boolean", function()
		walk(Config, "", function(path, _, value)
			if type(value) == "boolean" or isPoseData(path) then
				return
			end
			if endsWith(path, "SoundId") then -- T-055: optional asset id, "" = none
				expect.equal(type(value), "string", path)
				return
			end
			-- T-189 part C: sound bank take ids ("" until uploaded) and their SoundGroup names
			if
				string.sub(path, 1, 12) == "Audio.Banks."
				and (string.find(path, ".Ids.", 1, true) or endsWith(path, ".Group"))
			then
				expect.equal(type(value), "string", path)
				return
			end
			if path == "Owner.Username" then -- T-122 part 1: the owner's display handle (the rule reads Owner.UserId)
				expect.equal(type(value), "string", path)
				return
			end
			expect.equal(type(value), "number", path)
			expect.truthy(value == value, `{path} is NaN`)
			expect.truthy(math.abs(value) ~= math.huge, `{path} is infinite`)
		end)
	end)

	test("every number is non-negative", function()
		walk(Config, "", function(path, _, value)
			-- T-055: the breath arm compensation is a signed joint angle (pose data)
			local signedAngle = string.sub(path, 1, 12) == "Anim.Breath." and endsWith(path, "Comp")
				-- T-059: the idle breath's chest / head lifts are signed joint angles too (NeckLift -1 keeps the head level)
				or path == "Anim.IdleBreath.WaistLift"
				or path == "Anim.IdleBreath.NeckLift"
				-- T-168: the run cycle's Start / End keys are signed joint angles (pose data)
				or string.sub(path, 1, 15) == "Anim.Run.Start."
				or string.sub(path, 1, 13) == "Anim.Run.End."
				-- T-168.S1: the run's hip-extension limit is a signed joint angle (-45 .. -30, T-180 part 4)
				or path == "Anim.Run.HipExtendMin"
				-- T-194: the aligned viewers' ParticleEmitter ZOffset (toward the camera is negative)
				or path == "Anim.Fx.AlignedZOffset"
				-- T-250: ParticleEmitter.Rotation's screen sense (-1 = clockwise), a sign
				or path == "Anim.Fx.RotationSense"
				-- T-270 / A-270: a touch look's Rotation is a signed screen angle around v_out's (N13 star -14..14, ink
				-- -60..60)
				or (string.sub(path, 1, 20) == "Anim.Fx.Sheets.Look." and string.find(
					path,
					".Rotation.",
					1,
					true
				) ~= nil)
				-- T-202: the receive zones' heights are signed offsets from the root (the low zone is below the hips)
				or path == "Anim.ReceiveContact.LowY"
				-- T-202 part 2b: the receive zone keys are delta poses (signed joint angles)
				or string.sub(path, 1, 29) == "Anim.ReceiveContact.ZoneKeys."
				-- T-189: the touch thump's pitch shifts are signed semitones (lower = weightier)
				or (string.sub(path, 1, 15) == "Feedback.Tiers." and endsWith(path, "Semitones"))
				-- T-189 part C: the crowd duck is a gain in dB (a cut is negative)
				or path == "Audio.Duck.Db"
				-- T-226: the Spike's fitted Spin is a little negative (gravity x 0.959; TuneList floor -0.5)
				or path == "BallFeel.Spike.Spin"
				-- T-182: the stop lean's knee bend is a signed knee angle (knee - = bend)
				or path == "Anim.AccelLean.StopKnees"
				-- A-251: the held-landing blend's knee threshold is a signed knee angle (knee - = bend)
				or path == "Anim.HeldLand.Knee"
				-- T-242: the 45° set knot's lift is a signed pitch offset (< 0 = flatter than the look)
				or path == "Set.LiftMid"
				-- T-260: the receive platform's sweet point is a signed offset in the root frame (up < 0 = below the root)
				or path == "Bot.ReceiveSweet.up"
				-- T-083: formation spots are signed side-relative coordinates (r < 0 = the team's left)
				or string.sub(path, 1, 15) == "Bot.Formations."
				-- T-132: the auto-position spots' r is signed the same way (fractions of the half width)
				or string.sub(path, 1, 12) == "Match.Spots."
				-- T-188 part A slice 2: ParticleEmitter.Squash is signed (< 0 = wider than tall)
				or (string.sub(path, 1, 23) == "Feedback.Impact.Shapes." and string.find(
					path,
					"Squash",
					1,
					true
				) ~= nil)
				-- T-135: the Ball Physics editor's demo contacts are court coordinates and its pitches signed angles
				or (
					string.sub(path, 1, 18) == "BallPhysicsEditor."
					and (
						string.find(path, "Contact.", 1, true) ~= nil
						or string.find(path, "DefaultPitch.", 1, true) ~= nil
						-- T-146: the look-height presets / compare looks are signed pitches too
						or string.find(path, "LookPresets.", 1, true) ~= nil
						or string.find(path, "CompareLooks.", 1, true) ~= nil
					)
				)
			if type(value) == "number" and not isPoseData(path) and not signedAngle then
				expect.truthy(value >= 0, `{path} = {value} is negative`)
			end
		end)
	end)

	test("durations and cooldowns are > 0", function()
		local count = 0
		walk(Config, "", function(path, key, value)
			if isDurationKey(key) or string.find(path, "Cooldowns", 1, true) then
				count += 1
				expect.truthy(value > 0, `{path} = {value} must be > 0`)
			end
		end)
		expect.truthy(count >= 15, `expected to check many durations, only found {count}`)
	end)

	test("landing grace fits inside the rewind window (R-003)", function()
		expect.truthy(Config.Net.LandingGrace <= Config.Net.MaxRewind, "LandingGrace <= MaxRewind")
	end)

	test(
		"T-268 T3: the landing grace equals the rewind window (a last-instant dig at the full rewind still lands)",
		function()
			expect.equal(Config.Net.LandingGrace, Config.Net.MaxRewind, "LandingGrace == MaxRewind")
		end
	)

	test("multipliers are in (0, 3]", function()
		local count = 0
		walk(Config, "", function(path, key, value)
			if endsWith(key, "Multiplier") then
				count += 1
				expect.truthy(value > 0 and value <= 3, `{path} = {value} out of (0, 3]`)
			end
		end)
		expect.truthy(count >= 8, `expected many multipliers, only found {count}`)
	end)

	test("roll odds sum to 1 and passive bonus range is ordered", function()
		local sum = 0
		for _, p in Config.Techniques.RollOdds do
			expect.truthy(p > 0 and p < 1, "each roll probability in (0, 1)")
			sum += p
		end
		expect.near(sum, 1, 1e-9, "RollOdds sum")
		local t = Config.Techniques
		expect.truthy(t.CommonPassiveMinBonus <= t.CommonPassiveMaxBonus, "passive min <= max")
	end)

	test("min/max pairs are ordered", function()
		expect.truthy(Config.Movement.WalkSpeed < Config.Movement.SprintSpeed, "Walk < Sprint")
		expect.truthy(Config.Jump.MinHeight < Config.Jump.MaxHeight, "Jump min < max")
		expect.truthy(Config.Jump.RunMinHeight < Config.Jump.RunMaxHeight, "Jump run min < run max") -- T-061
		expect.truthy(Config.Jump.MaxHeight < Config.Jump.RunMaxHeight, "standing full < running full") -- T-061
		expect.truthy(
			Config.Movement.WalkSpeed < Config.Jump.RunSpeedThreshold
				and Config.Jump.RunSpeedThreshold <= Config.Movement.SprintSpeed,
			"walking jumps stand, sprinting jumps run"
		) -- T-061
		expect.truthy(Config.Spike.MinSpeed < Config.Spike.MaxSpeed, "Spike min < max")
		expect.truthy(Config.Serve.ShortDepth <= Config.Serve.LongDepth, "Serve short depth <= long depth")
		expect.truthy(
			Config.Rules.DecidingSetPoints <= Config.Rules.PointsToWinSet,
			"the deciding set is not longer than the others"
		) -- T-131
		expect.truthy(
			Config.Rules.SetsToWin >= 1 and Config.Rules.SetsToWin % 1 == 0,
			"SetsToWin is a whole number"
		) -- T-131
	end)

	test("feint is slower than any spike and lands inside the court half", function()
		expect.truthy(Config.Feint.Speed < Config.Spike.MinSpeed, "Feint speed < Spike min speed")
		expect.truthy(
			Config.Feint.MaxLandingDistanceFromNet < Config.Court.Length / 2,
			"Feint landing distance fits in one court half"
		)
	end)

	test("court dimensions are positive", function()
		local c = Config.Court
		expect.truthy(
			c.Length > 0 and c.Width > 0 and c.NetHeight > 0 and c.NetThickness > 0,
			"court dimensions > 0"
		)
	end)

	test("T-060: net top ~ 2.04 x and mesh ~ 1.01 x the normalized character height", function()
		local c = Config.Court
		expect.near(c.CharacterHeight, 5.089, 1e-9, "T-062 normalized R15 height")
		expect.near(c.NetHeight / c.CharacterHeight, 2.04, 0.05, "net top / h")
		expect.near(c.NetDepth / c.CharacterHeight, 1.01, 0.05, "net mesh / h")
		expect.equal(c.NetHeight, 10.4, "round(2.04 x 5.089, 0.1)")
		expect.equal(c.NetDepth, 5.1, "round(1.01 x 5.089, 0.1)")
	end)
end

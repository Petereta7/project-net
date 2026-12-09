--!strict
-- HUDMath (T-025): required cases from the task, real Config values.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local HUDMath = require("../src/shared/HUDMath")
local JumpMath = require("../src/shared/JumpMath")
local expect = require("./expect")

return function(test)
	test("fill clamps and guards max <= 0", function()
		expect.near(HUDMath.fill(73, 100), 0.73, 1e-12)
		expect.equal(HUDMath.fill(150, 100), 1)
		expect.equal(HUDMath.fill(5, 0), 0)
		expect.equal(HUDMath.fill(-5, 100), 0)
	end)

	test("ease is exponential", function()
		expect.near(HUDMath.ease(0, 1, 1 / 60, 12), 1 - math.exp(-0.2), 1e-12)
		expect.near(HUDMath.ease(0, 1, 1 / 60, 12), 0.18127, 1e-5)
		expect.equal(HUDMath.ease(0.4, 0.4, 0.1, 12), 0.4)
	end)

	-- Mutation notes: staminaShown = ease (old behaviour) -> the "drops at once" row fails; instant on regen too -> the
	-- "regen eases" row fails.
	test("T-187 item 9: the stamina bar drops at once on a spend and eases only on regen", function()
		expect.equal(HUDMath.staminaShown(0.8, 0.55, 1 / 60, 12), 0.55, "a spend drops at once")
		expect.equal(HUDMath.staminaShown(0.8, 0.55, 1 / 240, 12), 0.55, "at any frame rate")
		expect.near(
			HUDMath.staminaShown(0.5, 1, 1 / 60, 12),
			HUDMath.ease(0.5, 1, 1 / 60, 12),
			1e-12,
			"regen eases"
		)
		expect.truthy(HUDMath.staminaShown(0.5, 1, 1 / 60, 12) < 0.6, "regen is not instant")
		expect.equal(HUDMath.staminaShown(0.4, 0.4, 0.1, 12), 0.4, "steady")
	end)

	test("T-096 part 2: pickCharge shows the set charge, below Receive, above Jump", function()
		local label, f = HUDMath.pickCharge(0.5, "Set", 0.75)
		expect.equal(label, "Set")
		expect.equal(f, 0.75)
		label = HUDMath.pickCharge(nil, "Set", 0)
		expect.equal(label, "Set", "a tap shows an empty set bar")
	end)

	test("pickCharge priority Spike/Feint > Receive > Jump", function()
		local label, f = HUDMath.pickCharge(0.5, "Spike", 0.25)
		expect.equal(label, "Spike")
		expect.equal(f, 0.25)
		label, f = HUDMath.pickCharge(0.5, nil, 0)
		expect.equal(label, "Jump")
		expect.equal(f, 0.5)
		label, f = HUDMath.pickCharge(nil, "Feint", 0.8)
		expect.equal(label, "Feint")
		expect.equal(f, 0.8)
		label, f = HUDMath.pickCharge(nil, nil, 0)
		expect.equal(label, nil)
		expect.equal(f, 0)
		label, f = HUDMath.pickCharge(0.9, "Receive", 0.3)
		expect.equal(label, "Receive")
		expect.equal(f, 0.3)
	end)

	test("stamina turns low below SpikeCost", function()
		expect.equal(Config.Stamina.SpikeCost, 10)
		expect.equal(HUDMath.staminaColourState(9.9), "low")
		expect.equal(HUDMath.staminaColourState(10), "normal")
	end)

	test("ghostTop covers only drops within GhostTime", function()
		local drops: { HUDMath.Drop } =
			{ { at = 0, from = 1 }, { at = 0.1, from = 0.98 }, { at = 0.3, from = 0.95 } }
		expect.equal(HUDMath.ghostTop(drops, 0.35, 0.4), 1)
		expect.equal(HUDMath.ghostTop(drops, 0.45, 0.4), 0.98)
		expect.equal(#drops, 2)
		expect.equal(HUDMath.ghostTop(drops, 0.65, 0.4), 0.95)
		expect.equal(HUDMath.ghostTop(drops, 0.75, 0.4), nil)
		expect.equal(#drops, 0)
	end)

	test("zoneFill: points, then time left while active", function()
		expect.equal(Config.Zone.Duration, 20)
		expect.near(HUDMath.zoneFill(40, false, 0), 0.4, 1e-12)
		expect.near(HUDMath.zoneFill(100, true, 5), 0.75, 1e-12)
		expect.equal(HUDMath.zoneFill(100, true, 25), 0)
	end)

	test("T-027 zone ready / countdown label", function()
		expect.equal(Config.Zone.MaxPoints, 100)
		expect.equal(HUDMath.zoneReady(100, false), true)
		expect.equal(HUDMath.zoneReady(99, false), false)
		expect.equal(HUDMath.zoneReady(100, true), false)
		expect.equal(HUDMath.zoneSecondsLeft(0), 20)
		expect.equal(HUDMath.zoneSecondsLeft(7.2), 13)
		expect.equal(HUDMath.zoneSecondsLeft(25), 0)
		expect.equal(HUDMath.zoneLabel(40.4, false, 0), "40")
		expect.equal(HUDMath.zoneLabel(0, true, 0.5), "20s")
		expect.equal(HUDMath.zoneLabel(0, true, 19.5), "1s")
	end)

	test("T-027 weak-touch flash window and full charge", function()
		expect.equal(HUDMath.flashOn(nil, 5, 0.3), false)
		expect.equal(HUDMath.flashOn(5, 5, 0.3), true)
		expect.equal(HUDMath.flashOn(5, 5.29, 0.3), true)
		expect.equal(HUDMath.flashOn(5, 5.31, 0.3), false)
		expect.equal(HUDMath.chargeFull(1), true)
		expect.equal(HUDMath.chargeFull(0.99), false)
	end)

	test(
		"R-174: scoreboard, banner, practice line and spectator hint never overlap (1080p / 720p / Studio 1556 x 682)",
		function()
			local hud = Config.HUD
			expect.equal(
				hud.PracticeTop,
				hud.ScoreTop + hud.ScoreHeight + hud.BannerGap + hud.BannerHeight + 4,
				"R-174: the practice line sits 4 px below the banner"
			)
			expect.equal(
				hud.SpectatorTop,
				hud.PracticeTop + hud.PracticeHeight + 4,
				"R-174: the spectator hint sits below it"
			)
			local names = { "Score", "Banner", "Practice", "Spectator" }
			for _, v in { { 1920, 1080 }, { 1280, 720 }, { 1556, 682 } } do
				local w, h = v[1], v[2]
				for _, scale in { 1, 0.75, 1.5 } do
					local r = HUDMath.topRects(w, scale)
					local tag = `{w}x{h} scale {scale}`
					for i = 1, #names do
						for j = i + 1, #names do
							local a: HUDMath.Rect, b: HUDMath.Rect =
								(r :: any)[names[i]], (r :: any)[names[j]]
							expect.equal(HUDMath.overlaps(a, b), false, `{tag} {names[i]}/{names[j]}`)
						end
					end
					for _, name in names do
						local rect: HUDMath.Rect = (r :: any)[name]
						expect.truthy(rect.x >= 0 and rect.x + rect.w <= w, `{tag} {name} fits the width`)
						expect.truthy(rect.y >= 0 and rect.y + rect.h <= h, `{tag} {name} fits the height`)
					end
				end
			end
			-- 1080p, no UIScale (the HUD / practice ScreenGuis carry none): the exact rects.
			local r = HUDMath.topRects(1920, 1)
			expect.equal(r.Score.y, 8)
			expect.equal(r.Banner.y, 34)
			expect.equal(r.Practice.y, 72)
			expect.equal(r.Practice.x, 680)
			expect.equal(r.Spectator.y, 100)
			-- Studio capture R174_Top_Banner: the old spectator hint (y 36, 460 x 28) sat on the set banner.
			expect.equal(HUDMath.overlaps(r.Banner, { x = 730, y = 36, w = 460, h = 28 }), true)
			-- The overlap test itself: the old practice line (y 8, 560 x 24) sat on the scoreboard; touching edges don't overlap.
			expect.equal(HUDMath.overlaps(r.Score, { x = 680, y = 8, w = 560, h = 24 }), true)
			expect.equal(
				HUDMath.overlaps({ x = 0, y = 0, w = 10, h = 10 }, { x = 0, y = 10, w = 10, h = 10 }),
				false
			)
		end
	)

	test("T-221: bottomRects copy HUDController's bars at 1080p", function()
		local r = HUDMath.bottomRects(1920, 1080, 1)
		-- stamina: 320 x 14 centred, 24 px off the bottom; charge 200 x 10, 8 px above it; Zone 90 x 14 left of the
		-- stamina bar by ZoneGap + LabelWidth; status 160 x 16, 2 px above the Zone bar, centred on it.
		expect.equal(r.Stamina.x, 800)
		expect.equal(r.Stamina.y, 1042)
		expect.equal(r.Charge.x, 860)
		expect.equal(r.Charge.y, 1080 - 24 - 14 - 8 - 10)
		expect.equal(r.Zone.x + r.Zone.w, 960 - 160 - 16 - 40)
		expect.equal(r.Zone.y, 1042)
		expect.equal(r.ZoneLabel.x, r.Zone.x + 90 + 6)
		expect.equal(r.ZoneStatus.y + r.ZoneStatus.h, r.Zone.y - 2)
		expect.equal(r.ZoneStatus.x + 80, r.Zone.x + 45)
		-- the Zone label ends at the stamina bar's left edge minus the gap (ZoneGap - 6 px)
		expect.equal(r.Stamina.x - (r.ZoneLabel.x + r.ZoneLabel.w), 10)
	end)

	test(
		"T-221: the hitbox button sits bottom-left and overlaps nothing at 1080p, 1366 x 768 and a phone",
		function()
			local b = Config.HUD.HitboxButton
			expect.equal(b.Width, 110)
			expect.equal(b.Height, 28)
			expect.equal(b.Margin, 12)
			-- The Owner button (OwnerMenuController BUTTON_POS 8, 8, 84 x 32) and the FPS label (8, 4, 80 x 20).
			local owner = { x = 8, y = 8, w = 84, h = 32 }
			local fps = { x = 8, y = 4, w = 80, h = 20 }
			local cases = {
				{ w = 1920, h = 1080, touch = false, x = 12, y = 1080 - 12 - 28 },
				{ w = 1366, h = 768, touch = false, x = 12, y = 768 - 12 - 28 },
				-- a landscape phone (GUI area below the top bar): lifted Margin above the small thumbstick (y 285).
				{ w = 667, h = 375, touch = true, x = 12, y = 375 - 90 - 12 - 28 },
				-- a tablet: the big thumbstick (y 558 .. 678) ends 50 px above the corner, so the button stays in it.
				{ w = 1024, h = 768, touch = true, x = 12, y = 768 - 12 - 28 },
				-- a narrow desktop window: the Zone status line (x 59 .. 219 at 800 wide) is under the corner.
				{ w = 800, h = 600, touch = false, x = 12, y = 600 - 24 - 14 - 2 - 16 - 12 - 28 },
			}
			for _, c in cases do
				local tag = `{c.w}x{c.h}{if c.touch then " touch" else ""}`
				local r = HUDMath.hitboxButtonRect(c.w, c.h, 1, c.touch)
				expect.equal(r.x, c.x, `{tag} x`)
				expect.equal(r.y, c.y, `{tag} y`)
				expect.equal(r.w, 110, `{tag} w`)
				expect.equal(r.h, 28, `{tag} h`)
				expect.truthy(
					r.x >= 0 and r.x + r.w <= c.w and r.y >= 0 and r.y + r.h <= c.h,
					`{tag} inside the screen`
				)
				for name, other in HUDMath.bottomRects(c.w, c.h, 1) :: { [string]: HUDMath.Rect } do
					expect.equal(HUDMath.overlaps(r, other), false, `{tag} vs {name}`)
				end
				if c.touch then
					expect.equal(
						HUDMath.overlaps(r, HUDMath.thumbstickRect(c.w, c.h)),
						false,
						`{tag} vs the thumbstick`
					)
				end
				expect.equal(HUDMath.overlaps(r, owner), false, `{tag} vs the Owner button`)
				expect.equal(HUDMath.overlaps(r, fps), false, `{tag} vs the FPS label`)
			end
			-- scaled (a row can check a UIScale): everything scales from the corner
			local s = HUDMath.hitboxButtonRect(1920, 1080, 1.5, false)
			expect.equal(s.x, 18)
			expect.equal(s.y, 1080 - 18 - 42)
			expect.equal(s.w, 165)
			-- the thumbstick model (PlayerModule TouchThumbstick)
			local small = HUDMath.thumbstickRect(667, 375)
			expect.equal(small.x, 25)
			expect.equal(small.y, 285)
			expect.equal(small.w, 70)
			local big = HUDMath.thumbstickRect(1024, 768)
			expect.equal(big.x, 60)
			expect.equal(big.y, 558)
			expect.equal(big.w, 120)
		end
	)

	-- T-254 rows. Mutation notes: colour lerp reversed (red at 0) -> row 1 fails; visible at charge >= 0 -> row 2 fails;
	-- the Feint drawn on its own key / the jump as a cursor bar -> row 3 fails; the inset added -> row 4 fails; SPIKED's
	-- restart-the-tween-on-every-new-target -> row 5 (the 144 fps ramp lags) fails; no tween / Linear easing -> row 6 fails.
	test("T-254 row 1: chargeBarColour goes green -> red, 0.5 = (128, 128, 0) +- 1, clamped", function()
		local c0 = HUDMath.chargeBarColour(0)
		expect.equal(c0.R, 0)
		expect.equal(c0.G, 255)
		expect.equal(c0.B, 0)
		local c1 = HUDMath.chargeBarColour(1)
		expect.equal(c1.R, 255)
		expect.equal(c1.G, 0)
		expect.equal(c1.B, 0)
		local half = HUDMath.chargeBarColour(0.5)
		expect.truthy(math.abs(half.R - 128) <= 1 and math.abs(half.G - 128) <= 1 and half.B == 0, "half")
		local over = HUDMath.chargeBarColour(1.4)
		expect.equal(over.R, 255)
		local under = HUDMath.chargeBarColour(-0.2)
		expect.equal(under.G, 255)
		-- the colours live in Config (SPIKED's pure green / red)
		expect.equal(Config.HUD.ChargeEmptyColour.G, 255)
		expect.equal(Config.HUD.ChargeFilledColour.R, 255)
	end)

	test(
		"T-254 row 2: a charge bar is up only while its charge is above 0, the same at 30 / 60 / 144",
		function()
			expect.equal(HUDMath.chargeBarVisible(nil), false, "no charge")
			expect.equal(HUDMath.chargeBarVisible(0), false, "charge 0")
			expect.equal(HUDMath.chargeBarVisible(1e-6), true, "first charging frame")
			expect.equal(HUDMath.chargeBarVisible(1), true, "full")
			-- a 0.57 s charge from press to release, sampled per frame: up from the first frame after the press to the
			-- release frame, hidden the frame after (no linger)
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				local frames = math.floor(0.57 * fps)
				for k = 0, frames + 2 do
					local held = k <= frames
					local charge: number? = if held then math.clamp(k * dt / 0.57, 0, 1) else nil
					local want = held and k > 0
					expect.equal(HUDMath.chargeBarVisible(charge), want, `{fps} fps frame {k}`)
					expect.equal(
						HUDMath.cursorBarFor(if held then "Receive" else nil, charge or 0) ~= nil,
						want
					)
				end
			end
		end
	)

	test("T-254 row 3: cursorBarFor gives each action its own bar; the jump is not a cursor bar", function()
		expect.equal(HUDMath.cursorBarFor("Receive", 0.3), "Receive")
		expect.equal(HUDMath.cursorBarFor("Set", 0.3), "Set")
		expect.equal(HUDMath.cursorBarFor("Spike", 0.3), "Spike")
		expect.equal(HUDMath.cursorBarFor("Feint", 0.3), "Spike", "a feint is the converted spike charge")
		expect.equal(HUDMath.cursorBarFor("Toss", 0.3), "Toss")
		expect.equal(HUDMath.cursorBarFor("Jump", 0.3), nil)
		expect.equal(HUDMath.cursorBarFor(nil, 0.3), nil)
		for _, k in { "Receive", "Set", "Spike", "Feint", "Toss" } do
			expect.equal(HUDMath.cursorBarFor(k, 0), nil, `{k} at 0`)
		end
	end)

	test("T-254 row 4: the bar sits HUD.CursorBarOffset above the cursor, minus the GUI inset", function()
		local x, y = HUDMath.cursorBarAnchor(960, 540, 0, 0, Config.HUD.CursorBarOffset)
		expect.equal(x, 960)
		expect.equal(y, 540 - Config.HUD.CursorBarOffset)
		x, y = HUDMath.cursorBarAnchor(960, 598, 0, 58, 26)
		expect.equal(x, 960)
		expect.equal(y, 540 - 26)
		expect.truthy(Config.HUD.CursorBarOffset > Config.HUD.CursorBarHeight, "clear of the cursor")
	end)

	test("T-254 row 5: a running charge is drawn as is at 30 / 60 / 144 (no lag behind the input)", function()
		for _, charge in { 0.33, 0.57, 0.8 } do
			for _, fps in { 30, 60, 144 } do
				local tw = HUDMath.newBarTween()
				local dt = 1 / fps
				local k = 0
				while k * dt <= charge + dt do
					local now = 100 + k * dt
					local target = math.clamp(k * dt / charge, 0, 1)
					local drawn = HUDMath.tweenBar(tw, target, now, Config.HUD.ChargeTweenTime, k == 0)
					expect.near(drawn, target, 1e-9, `{charge} s charge, {fps} fps frame {k}`)
					k += 1
				end
			end
		end
	end)

	test(
		"T-254 row 6: a jump in size eases over HUD.ChargeTweenTime, Quad InOut, the same at 30 / 60 / 144",
		function()
			local T = Config.HUD.ChargeTweenTime
			expect.equal(T, 0.05)
			expect.near(HUDMath.quadInOut(0.25), 0.125, 1e-12)
			expect.near(HUDMath.quadInOut(0.5), 0.5, 1e-12)
			expect.near(HUDMath.quadInOut(0.75), 0.875, 1e-12)
			expect.equal(HUDMath.quadInOut(1.5), 1)
			for _, fps in { 30, 60, 144 } do
				local tw = HUDMath.newBarTween()
				local dt = 1 / fps
				HUDMath.tweenBar(tw, 0.2, 0, T, true)
				HUDMath.tweenBar(tw, 0.2, dt, T, false)
				local jumpAt = 2 * dt
				local mid = false
				for n = 0, math.ceil(T * fps) + 2 do
					local now = jumpAt + n * dt
					local drawn = HUDMath.tweenBar(tw, 0.8, now, T, false)
					local e = now - jumpAt
					local want = 0.8 - 0.6 * (1 - HUDMath.quadInOut(e / T))
					expect.near(drawn, want, 1e-9, `{fps} fps, {e} s after the jump`)
					if e > 0 and e < T then
						mid = mid or (drawn > 0.2 + 1e-6 and drawn < 0.8 - 1e-6)
					end
					if e >= T then
						expect.near(drawn, 0.8, 1e-9, `{fps} fps: done by {T} s`)
					end
				end
				expect.truthy(mid, `{fps} fps: drawn between the two values mid-tween`)
			end
			-- a reset (the bar just appeared) snaps
			local tw = HUDMath.newBarTween()
			HUDMath.tweenBar(tw, 0.1, 0, T, true)
			expect.equal(HUDMath.tweenBar(tw, 0.9, 1 / 60, T, true), 0.9)
		end
	)

	test(
		"T-254 row 7 (real-input rule, 8:2x AM Dec 8): the cursor bar polls the real cursor every rendered frame, no button or delta",
		function()
			-- The real cursor: GetMouseLocation() is the same pixel the Roblox player draws the pointer at, with shift lock
			-- on (screen centre) or off (free cursor), with no button held. A delta / InputChanged / button gate would only
			-- move under RMB or a bridge's injected deltas (T-245's slip). The real-client look stays owed (lane A / human).
			local src = fs.readFile("src/client/Controllers/HUDController.luau")
			local s = string.find(src, "local function update(dt: number)", 1, true)
			local e = string.find(src, "function HUDController:Init()", 1, true)
			expect.truthy(s ~= nil and e ~= nil and e > s, "update() found")
			local body = string.sub(src, s :: number, e :: number)
			expect.truthy(
				string.find(body, "UserInputService:GetMouseLocation()", 1, true) ~= nil,
				"polls the cursor"
			)
			for _, banned in { "GetMouseDelta", "IsMouseButtonPressed", "InputChanged", "MouseBehavior" } do
				expect.equal(string.find(body, banned, 1, true), nil, `no {banned} in the bar's path`)
			end
			expect.truthy(
				string.find(
					src,
					'RunService.RenderStepped:Connect(PerfProbe.wrap("HUDController.update", update))',
					1,
					true
				) ~= nil,
				"every rendered frame"
			)
			local c = string.find(src, "local function buildCursorBars()", 1, true) :: number
			local cEnd = string.find(src, "local function build()", c, true) :: number
			expect.truthy(
				string.find(string.sub(src, c, cEnd), "gui.IgnoreGuiInset = true", 1, true) ~= nil,
				"cursor gui ignores the inset (GetMouseLocation pixels = gui pixels)"
			)
		end
	)

	test("T-221: the button's text follows the setting", function()
		expect.equal(HUDMath.hitboxButtonText(true), "Hitboxes: On")
		expect.equal(HUDMath.hitboxButtonText(false), "Hitboxes: Off")
		expect.equal(HUDMath.HITBOX_SETTING, "HitboxVisuals")
	end)
	-- A-264 item 2: the jump bar's full state is lit while a release gives the full jump (c >= Jump.FullZone), on the
	-- rise and through the start of the drain; not only at c = 1 (with FullHold 0, c is exactly 1 on no frame).
	local J = Config.Jump
	local function jumpBarLit(heldFor: number): (boolean, number)
		local c = JumpMath.chargeAt(heldFor, J.ChargeTime, J.FullHold, J.DrainTime)
		return HUDMath.jumpFull(c, J.FullZone), c
	end
	-- held time at which the charge is `c`: on the rise, and on the drain (JumpMath.drainTimeTo)
	local function riseAt(c: number): number
		return c * J.ChargeTime
	end
	local function drainAt(c: number): number
		return J.ChargeTime + J.FullHold + JumpMath.drainTimeTo(c, J.DrainTime)
	end

	test(
		"A-264 item 2: jumpFull at c = 0.824 / 0.825 / 0.99 / 1.0 (FullZone 0.825, the chargeBonus boundary)",
		function()
			expect.equal(J.FullZone, 0.825)
			expect.equal(J.FullHold, 0)
			expect.equal(HUDMath.jumpFull(0.824, J.FullZone), false)
			expect.equal(HUDMath.jumpFull(0.825, J.FullZone), true)
			expect.equal(HUDMath.jumpFull(0.99, J.FullZone), true)
			expect.equal(HUDMath.jumpFull(1.0, J.FullZone), true)
			expect.equal(HUDMath.jumpFull(0, J.FullZone), false)
			-- lit exactly where the release gives the full bonus
			local full = J.MaxHeight - J.MinHeight
			for _, c in { 0.5, 0.824, 0.825, 0.9, 0.99, 1.0 } do
				local bonusFull = JumpMath.chargeBonus(c, J.MeterBonus, J.FullZone, full) == full
				expect.equal(HUDMath.jumpFull(c, J.FullZone), bonusFull)
			end
		end
	)

	test(
		"A-264 item 2: the jump bar lights on the rise and on the drain (held-time rows, chargeAt)",
		function()
			for _, c in { 0.824, 0.825, 0.99, 1.0 } do
				local want = c >= J.FullZone
				-- the rise: a hair past the time so the float division sits on the side the charge has reached
				local litRise, cRise = jumpBarLit(riseAt(c) + 1e-9)
				expect.equal(litRise, want, `rise c={c} (got c {cRise})`)
				-- the drain (c = 1.0 is the drain's first instant)
				local litDrain, cDrain = jumpBarLit(drainAt(c) - 1e-9)
				expect.equal(litDrain, want, `drain c={c} (got c {cDrain})`)
			end
			-- the drain's lit span is 0.056 s at DrainTime 0.25 (A-264: "through the 0.056 s into the drain")
			expect.truthy(math.abs(JumpMath.drainTimeTo(J.FullZone, J.DrainTime) - 0.0558) < 5e-4)
			-- lit from 0.28 s on the rise (0.825 x 0.33 = 0.272)
			expect.truthy(math.abs(riseAt(J.FullZone) - 0.272) < 1e-3)
		end
	)

	test(
		"A-264 item 2: per frame at 30 / 60 / 144 the bar is lit exactly while c >= FullZone, and on some frame",
		function()
			for _, fps in { 30, 60, 144 } do
				local litFrames, firstLit, lastLit = 0, nil, nil
				local n = math.ceil((J.ChargeTime + J.FullHold + J.DrainTime) * fps)
				for k = 1, n do
					local t = k / fps
					local lit, c = jumpBarLit(t)
					expect.equal(lit, c >= J.FullZone, `fps {fps} frame {k}`)
					if lit then
						litFrames += 1
						firstLit = firstLit or t
						lastLit = t
					end
				end
				-- the full zone spans riseAt(FullZone) .. drainAt(FullZone): (0.33 - 0.272) + 0.056 = 0.114 s
				local span = drainAt(J.FullZone) - riseAt(J.FullZone)
				expect.truthy(litFrames >= math.floor(span * fps) - 1, `fps {fps}: lit on {litFrames} frames`)
				expect.truthy(
					firstLit ~= nil and firstLit - riseAt(J.FullZone) < 1 / fps + 1e-9,
					`fps {fps} first lit`
				)
				expect.truthy(
					lastLit ~= nil and drainAt(J.FullZone) - lastLit < 1 / fps + 1e-9,
					`fps {fps} last lit`
				)
			end
		end
	)

	test(
		"A-264 item 2 mutant: the old full test (>= 1 - 1e-6) is dark at 0.9 and on every frame with FullHold 0",
		function()
			local mutant = HUDMath.chargeFull
			expect.equal(mutant(0.9), false) -- the 0.9 row lit by jumpFull fails this rule
			expect.equal(HUDMath.jumpFull(0.9, J.FullZone), true)
			-- driven at 60 fps the old rule lights at most on the single frame that lands on t = ChargeTime exactly
			local litOld = 0
			for k = 1, math.ceil((J.ChargeTime + J.DrainTime) * 60) do
				local c = JumpMath.chargeAt(k / 60 + 1e-4, J.ChargeTime, J.FullHold, J.DrainTime)
				if mutant(c) then
					litOld += 1
				end
			end
			expect.equal(litOld, 0, "the old rule never lights off the exact top instant")
		end
	)
end

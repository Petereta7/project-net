--!strict
-- HUDMath (T-025): required cases from the task, real Config values.

local Config = require("../src/shared/Config")
local HUDMath = require("../src/shared/HUDMath")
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
end

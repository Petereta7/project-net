-- Studio-only playtest helper (T-082 Pass (a), Coder A). NOT synced by Rojo, not part of the game.
-- Paste into MCP execute_luau (Client) during Play: it drives the local player through the real input path
-- (NetDebugClient.InputInject + CameraLook), never by writing the root CFrame:
--   * camera yaw −90 (aim +X, toward side B); shift lock turns the character with it;
--   * an incoming ball (BallLandingMarker on side A, X < −1): walk / sprint to the marker (Humanoid:MoveTo), then
--     BumpStance + PrimaryHit held (receive charge) once flat < 3 or the falling ball is < 22 studs away;
--     release PrimaryHit when the ball is < 7 studs away and below root + 6 (the T-021 buffer covers early releases);
--     a far ball (flat > 6, falling, < 16 studs) → Dive;
--   * our own first touch coming back to side A → SetForward when the falling ball is < 4.5 studs away;
--   * NetServeHold → PrimaryHit toss, PrimaryHit hit 0.6 s later;
--   * otherwise walk back to READY.
-- Read shared.AP.counts / shared.AP.log afterwards; shared.AP.conn:Disconnect() to stop.
local RS = game:GetService("RunService")
local lp = game.Players.LocalPlayer
local dbg = game.ReplicatedStorage.NetDebugClient
local inj = dbg.InputInject
-- selene: allow(global_usage) -- Studio Command Bar harness: `shared` keeps the one autopilot across re-runs on purpose
if shared.AP and shared.AP.conn then
	shared.AP.conn:Disconnect()
end
local AP = {
	log = {},
	phase = "idle",
	touchNo = 0,
	counts = { chase = 0, release = 0, set = 0, dive = 0, miss = 0, serve = 0 },
}
-- selene: allow(global_usage)
shared.AP = AP
local function log(s)
	table.insert(AP.log, string.format("%.2f %s", workspace:GetServerTimeNow() % 1000, s))
end
local held = {}
local function set(a, d)
	if held[a] ~= d then
		held[a] = d
		inj:Fire(a, d)
	end
end
local function tap(a)
	set(a, true)
	task.delay(0.05, function()
		set(a, false)
	end)
end
local READY = Vector3.new(-36, 0, 0)
local lastServeT, tossT, releasedAt = -100, nil, -100
local prevY = nil
AP.conn = RS.RenderStepped:Connect(function()
	local ch = lp.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not root or not hum then
		return
	end
	dbg.CameraLook:Fire(-90, AP.pitch or 0)
	local now = os.clock()
	if ch:GetAttribute("NetServeHold") == true then
		if tossT == nil and now - lastServeT > 1.5 then
			tap("PrimaryHit")
			tossT = now
			AP.counts.serve += 1
			log("serve toss at " .. tostring(root.Position))
		end
		return
	end
	if tossT then
		if now - tossT > 0.6 then
			tap("PrimaryHit")
			log("serve hit")
			tossT = nil
			lastServeT = now
			AP.touchNo = 3
		end
		return
	end
	local ball = workspace:FindFirstChild("Ball")
	local marker = workspace:FindFirstChild("BallLandingMarker")
	local falling = false
	if ball then
		if prevY then
			falling = ball.Position.Y < prevY
		end
		prevY = ball.Position.Y
	end
	if ball and ball.Parent and marker and marker.Parent and marker.Position.X < -1 then
		local m = marker.Position
		local target = Vector3.new(m.X - 1.0, root.Position.Y, m.Z)
		local flat = Vector3.new(root.Position.X - target.X, 0, root.Position.Z - target.Z).Magnitude
		local d = (ball.Position - root.Position).Magnitude
		local second = AP.touchNo == 1
		if AP.phase == "idle" then
			AP.phase = "chase"
			AP.counts.chase += 1
			log(
				string.format(
					"chase%s marker (%.1f, %.1f) dist %.1f",
					second and "(2nd)" or "",
					m.X,
					m.Z,
					flat
				)
			)
		end
		if AP.phase == "chase" or AP.phase == "stance" then
			if flat > 0.5 then
				hum:MoveTo(target)
			end
			if AP.phase == "chase" then
				set("Sprint", flat > 3)
				if second then
					if d < 4.5 and falling then
						tap("SetForward")
						AP.phase = "released"
						releasedAt = now
						AP.counts.set += 1
						AP.touchNo = 2
						log(string.format("set ballDist %.2f flat %.2f", d, flat))
					end
					return
				end
				if flat > 6 and d < 16 and falling then
					set("Sprint", false)
					tap("Dive")
					AP.phase = "dove"
					releasedAt = now
					AP.counts.dive += 1
					log(string.format("dive flat %.1f ballDist %.1f", flat, d))
					return
				end
				if flat < 3 or (falling and d < 22) then
					set("Sprint", false)
					set("BumpStance", true)
					set("PrimaryHit", true)
					AP.phase = "stance"
					AP.chargeT = now
					log(string.format("stance+charge flat %.1f ballDist %.1f", flat, d))
				end
			elseif d < 7 and ball.Position.Y < root.Position.Y + 6 then
				set("PrimaryHit", false)
				AP.phase = "released"
				releasedAt = now
				AP.counts.release += 1
				AP.touchNo = 1
				log(string.format("release ballDist %.2f flat %.2f charge %.2f", d, flat, now - AP.chargeT))
			end
		end
	else
		if AP.phase == "chase" or AP.phase == "stance" then
			AP.counts.miss += 1
			log("ball gone before touch, phase " .. AP.phase)
			AP.touchNo = 0
		end
		if marker and marker.Parent and marker.Position.X > 1 and AP.phase == "idle" then
			AP.touchNo = 0
		end
		if AP.phase ~= "idle" and now - releasedAt > 0.4 then
			set("PrimaryHit", false)
			set("BumpStance", false)
			set("Sprint", false)
			AP.phase = "idle"
		end
		if AP.phase == "idle" then
			hum:MoveTo(Vector3.new(READY.X, root.Position.Y, READY.Z))
		end
	end
	if (AP.phase == "released" or AP.phase == "dove") and now - releasedAt > 0.5 then
		set("PrimaryHit", false)
		set("BumpStance", false)
		set("Sprint", false)
		AP.phase = "idle"
	end
end)
return "autopilot installed"

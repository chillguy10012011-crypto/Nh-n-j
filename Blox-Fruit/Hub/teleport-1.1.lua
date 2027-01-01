-- @module teleport @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành teleport-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

local function createTeleport()
	-- Teleport: CFrame-tween fly, island/boss lists per sea, waypoints, auto sea travel.
	local Players = game:GetService("Players")
	local TweenService = game:GetService("TweenService")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = { speed = 200, farDist = 5000, farPct = 85 }   -- studs/s; farDist/farPct: a flight longer than farDist goes at farPct % speed (the server pulls you back when far flights are too fast); 200 suits the huge Sea 3 map. Drop to ~100 if anti-cheat kicks/loopbacks.
	M._tween = nil
	M.waypoints = {}

	M.islands = {
		{ name = "Middle Town",        pos = Vector3.new(-1193.9, 12, -549.8) },
		{ name = "Pirate Starter",     pos = Vector3.new(1038, 15, 1550) },
		{ name = "Marine Starter",     pos = Vector3.new(-2674.5, 32.1, 2187.0) },
		{ name = "Jungle",             pos = Vector3.new(-1866.3, 29.9, 21.6) },
		{ name = "Buggy Island",       pos = Vector3.new(-981.0, 30.4, 3966.8) },
		{ name = "Desert Island",      pos = Vector3.new(999.9, 7.6, 4490.3) },
		{ name = "Snow Island",        pos = Vector3.new(1519.5, 78.0, -1510.9) },
		{ name = "Marineford",         pos = Vector3.new(-4763.7, 13.4, 4288.8) },
		{ name = "Sky Islands",        pos = Vector3.new(-4973.7, 280.7, -1119.4) },
		{ name = "Mob Island (Saber)", pos = Vector3.new(-1527.2, 34.1, -33.2) },
		{ name = "Impel Down",         pos = Vector3.new(5278.6, 7.1, 391.6) },
		{ name = "Colosseum",          pos = Vector3.new(-1973.1, 9.0, -2744.9) },
		{ name = "Volcano",            pos = Vector3.new(-5623.8, 17.0, 8314.1) },
		{ name = "Fishman Island",     pos = Vector3.new(3894.3, 4.0, -1915.2) },
		{ name = "Upper Sky Islands",  pos = Vector3.new(-6040.2, 5468.0, 1734.2) },
		{ name = "Water 7",            pos = Vector3.new(5430.4, 78.0, 3953.6) },
	}
	M.islands2 = {
		{ name = "Kingdom of Rose",  pos = Vector3.new(-195.1, 155.3, 279.9) },
		{ name = "Café",             pos = Vector3.new(-380.4, 72.8, 303.2) },
		{ name = "Mansion",          pos = Vector3.new(-393.3, 367.3, 687.5) },
		{ name = "Colosseum",        pos = Vector3.new(-1836.4, 72.8, 1360.2) },
		{ name = "Swan's Room",      pos = Vector3.new(2293.7, 12.5, 663.1) },
		{ name = "Factory",          pos = Vector3.new(431.0, 238.4, -433.2) },
		{ name = "Green Zone",       pos = Vector3.new(-2340.8, 155.3, -3396.3) },
		{ name = "Dark Arena",       pos = Vector3.new(3807.1, 11.8, -3452.2) },
		{ name = "Graveyard Island", pos = Vector3.new(-5577.9, 87.6, -782.2) },
		{ name = "Snow Mountain",    pos = Vector3.new(856.2, 50.3, -5278.3) },
		{ name = "Hot and Cold",     pos = Vector3.new(-5734.3, 49.4, -5146.4) },
		{ name = "Cursed Ship",      pos = Vector3.new(900.9, 144.0, 33072.6) },
		{ name = "Ice Castle",       pos = Vector3.new(6062.3, 155.3, -6880.9) },
		{ name = "Forgotten Island", pos = Vector3.new(-3194.2, 155.3, -10795.3) },
	}
	M.bosses2 = {
		{ name = "Diamond", pos = Vector3.new(-1711.4, 206.0, -97.1) },
		{ name = "Jeremy", pos = Vector3.new(2338.0, 451.4, 700.1) },
		{ name = "Smoke Admiral", pos = Vector3.new(-4857.4, 233.7, -5583.2) },
		{ name = "Awakened Ice Admiral", pos = Vector3.new(6551.8, 325.3, -6989.9) },
		{ name = "rip_indra", pos = Vector3.new(-26952.3, 21.5, 329.4) },
	}
	M.islands3 = {
		{ name = "Port Town",              pos = Vector3.new(-610.4, 57.8, 6436.3) },
		{ name = "Dragon Dojo",            pos = Vector3.new(5704.4, 1168.1, 937.0) },
		{ name = "Castle on the Sea",      pos = Vector3.new(-5436.6, 815.6, -2701.7) },
		{ name = "Floating Turtle",        pos = Vector3.new(-12164.6, -548.9, -8454.9) },
		{ name = "Friendly Arena",         pos = Vector3.new(5012.8, 72.8, -1570.6) },
		{ name = "Great Tree",             pos = Vector3.new(3036.3, 815.6, -7149.9) },
		{ name = "Hydra Island",           pos = Vector3.new(5228.9, 604.2, 345.0) },
		{ name = "Haunted Castle",         pos = Vector3.new(-9530.6, -132.9, 5763.1) },
		{ name = "Beautiful Pirate Domain",pos = Vector3.new(5366.6, 71.2, -225.9) },
		{ name = "Mansion",                pos = Vector3.new(-12547.7, 290.1, -7487.1) },
		{ name = "North Pole",             pos = Vector3.new(-1141.1, 57.8, -14480.7) },
		{ name = "Sea of Treats",          pos = Vector3.new(-1505.3, 57.8, -10724.1) },
		{ name = "Secret Temple",          pos = Vector3.new(5226.2, 63.5, 858.8) },
		{ name = "Tiki Outpost",           pos = Vector3.new(-16641.5, 213.3, 435.4) },
		{ name = "Heavenly Dimension",     pos = Vector3.new(-22709.6, 5259.0, 3886.6) },
		{ name = "Hell Dimension",         pos = Vector3.new(-22737.6, 5120.0, 2234.6) },
	}
	M.bosses3 = {
		{ name = "Kilo Admiral", pos = Vector3.new(2998.3, 508.8, -7344.3) },
		{ name = "Captain Elephant", pos = Vector3.new(-13365.5, 321.2, -8485.0) },
		{ name = "Longma", pos = Vector3.new(-10156.2, 337.8, -9445.9) },
		{ name = "Cake Queen", pos = Vector3.new(-678.5, 381.9, -11114.3) },
		{ name = "Cake Prince", pos = Vector3.new(-2089.9, 4536.9, -14800.0) },
	}
	M.bosses = {
		{ name = "Chef", pos = Vector3.new(-1120.5, 54.7, 4121.2) },
		{ name = "Yeti", pos = Vector3.new(1181.7, 104.0, -1616.9) },
		{ name = "Mob Boss", pos = Vector3.new(-2880.7, 6.7, 5430.9) },
		{ name = "Saber Expert", pos = Vector3.new(-1527.2, 34.1, -33.2) },
		{ name = "Warden", pos = Vector3.new(5623.2, 1.4, 733.8) },
		{ name = "Magma General", pos = Vector3.new(-5625.7, 55.4, 8623.0) },
		{ name = "Fishman Lord", pos = Vector3.new(61352.9, 67.2, 1029.1) },
		{ name = "Sky Warlord", pos = Vector3.new(-6271.6, 5472.8, 1887.8) },
		{ name = "Cyborg", pos = Vector3.new(6252.4, 9.3, 4941.4) },
		{ name = "Ice Admiral", pos = Vector3.new(1212.4, 20.4, -1429.6) },
	}

	function M.hrp() local ch = LP and LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
	function M.cancel() if M._tween then pcall(function() M._tween:Cancel() end); M._tween = nil end; M._goal = nil end

	-- Cancelling on purpose (farm turned off, Stop button) must also abort a multi-step trip such as the Fishman one.
	function M.abort() M._abortGen = (M._abortGen or 0) + 1; M.cancel() end

	-- ===== Portal routes =====
	-- Crossing to/from a far place always goes through the game's own portal (no 30k+ stud flights):
	-- CommF_:InvokeServer("requestEntrance", <destination>) teleports you, and the server only honours it
	-- while you stand at the matching portal, so go() flies to the portal first.
	--   Fishman Island (Sea 1): in at Sea 1's gate, out at the island-side portal.
	--   Cursed Ship    (Sea 2): in at workspace.Map.GhostShip.Teleport, out at workspace.Map.GhostShipInterior.Teleport.
	local FISHMAN_ENTRANCE = Vector3.new(61163.8515625, 11.6796875, 1819.7841796875)
	local FISHMAN_GATE = Vector3.new(3894.3, 4.0, -1915.2)
	local ISLAND_PORTAL = Vector3.new(61126.5, 9.5, 1871.8)   -- measured standing spot next to the island-side portal
	local SURFACE_DEST = Vector3.new(3864.6884765625, 6.736950397491455, -1926.214111328125)
	local SHIP_ENTRANCE = Vector3.new(923, 126, 32852)         -- requestEntrance destination (same as the Port tab's "Cursed Ship")
	local SHIP_GATE = Vector3.new(-6496.9, 89.0, -116.5)           -- workspace.Map.GhostShip.Teleport (fallback if the part is not loaded)
	local SHIP_EXIT = Vector3.new(920.5, 154.9, 32839.0)           -- workspace.Map.GhostShipInterior.Teleport (fallback)
	local SHIP_EXIT_DEST = Vector3.new(-6508.558, 89.035, -132.840)   -- requestEntrance destination for the exit: lands next to the Sea 2 gate
	M._skip = {}

	local function onFishman(p) return (p - FISHMAN_ENTRANCE).Magnitude < 6000 end
	local function onShip(p) return p.Z > 25000 and math.abs(p.X) < 8000 end
	-- true for spots that are only reachable through a portal (Fishman Island, Cursed Ship): go() takes it by itself.
	function M.portalZone(p) return onFishman(p) or onShip(p) end

	local ROUTES = {
		{ id = "fishman_in", sea = "Sea1", label = "Fishman Island",
			from = function(p) return not onFishman(p) end, to = onFishman,
			stand = function() return FISHMAN_GATE + Vector3.new(0, 6, 0) end,
			dest = FISHMAN_ENTRANCE,
			arrived = function(p) return (p - FISHMAN_ENTRANCE).Magnitude < 2500 end },
		{ id = "fishman_out", sea = "Sea1", label = "Fishman Island (exit)",
			from = onFishman, to = function(p) return not onFishman(p) end,
			stand = function() return ISLAND_PORTAL end,   -- used exactly as measured
			dest = SURFACE_DEST,
			arrived = function(p) return (p - FISHMAN_ENTRANCE).Magnitude > 8000 end },
		{ id = "ship_in", sea = "Sea2", label = "Cursed Ship",
			from = function(p) return not onShip(p) end, to = onShip,
			stand = function()
				local map = workspace:FindFirstChild("Map")
				local gs = map and map:FindFirstChild("GhostShip")
				local tp = gs and gs:FindFirstChild("Teleport")
				return (tp and tp:IsA("BasePart") and tp.Position) or SHIP_GATE
			end,
			dest = SHIP_ENTRANCE,
			arrived = onShip },
		{ id = "ship_out", sea = "Sea2", label = "Cursed Ship (exit)",
			from = onShip, to = function(p) return not onShip(p) end,
			stand = function()
				local map = workspace:FindFirstChild("Map")
				local gi = map and map:FindFirstChild("GhostShipInterior")
				local tp = gi and gi:FindFirstChild("Teleport")
				return (tp and tp:IsA("BasePart") and tp.Position) or SHIP_EXIT
			end,
			dest = SHIP_EXIT_DEST,
			arrived = function(p) return not onShip(p) end },
	}

	-- The route to use when going from `from` to `to`, or nil when both are on the same side.
	local function portalRoute(from, to)
		local info = M._core and M._core.modules.info
		local sea = info and info.sea
		for _, r in ipairs(ROUTES) do
			if (not sea or sea == r.sea) and os.clock() >= (M._skip[r.id] or 0) and r.from(from) and r.to(to) then
				return r
			end
		end
		return nil
	end

	-- true: the portal worked. false: it failed (fly there directly). nil: aborted, do nothing.
	local function runPortal(r)
		local rem = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
		local c = rem and rem:FindFirstChild("CommF_")
		if not c then M._skip[r.id] = os.clock() + 120; return false end
		local gen = M._abortGen or 0
		for attempt = 1, 3 do
			local h = M.hrp()
			if not h then return nil end
			local standAt = r.stand()
			-- 1) fly to the portal and wait until the flight ends (a cancel also ends it)
			if (h.Position - standAt).Magnitude > 15 then
				local tw = M.go(standAt)
				if not tw then return nil end
				while M._tween == tw do task.wait(0.2) end
				h = M.hrp()
				if (M._abortGen or 0) ~= gen or not h or (h.Position - standAt).Magnitude > 15 then return nil end
			end
			-- 2) ask the game to take us through
			M.cancel()
			local ok, res = pcall(function() return c:InvokeServer("requestEntrance", r.dest) end)
			if M._core then M._core.info("portal", r.label, "try " .. attempt, "ok=" .. tostring(ok), tostring(res)) end
			for _ = 1, 24 do   -- wait (up to ~6 s) for the portal to move us
				task.wait(0.25)
				if (M._abortGen or 0) ~= gen then return nil end
				local h3 = M.hrp()
				if h3 and r.arrived(h3.Position) then return true end
			end
		end
		M._skip[r.id] = os.clock() + 120   -- stop trying for a while, so the flight is not cancelled again and again
		if M._core then
			M._core.warn("portal (" .. r.label .. ") failed 3x, flying directly instead")
		end
		return false
	end

	local function usePortal(r)
		M.busy = true   -- the farm watchdog must not restart the loop during this (multi-second) trip
		local ok, res = pcall(runPortal, r)
		M.busy = false
		if not ok then
			if M._core then M._core.warn("portal error:", tostring(res)) end
			M._skip[r.id] = os.clock() + 120
			return false
		end
		return res
	end

	function M.go(pos)
		local hrp = M.hrp()
		if not hrp then return end
		-- already flying to (almost) this spot: keep that tween. Restarting it every farm tick made the flight stutter.
		if M._tween and M._goal and (pos - M._goal).Magnitude < 15 then return M._tween end
		local route = portalRoute(hrp.Position, pos)
		if route then
			local gen = M._abortGen or 0
			if usePortal(route) == nil or (M._abortGen or 0) ~= gen then return end
			hrp = M.hrp()
			if not hrp then return end
		end
		local dist = (hrp.Position - pos).Magnitude
		local spd = M.config.speed
		if dist > (M.config.farDist or 5000) then spd = spd * (M.config.farPct or 85) / 100 end   -- long flight: a bit slower
		local t = math.clamp(dist / math.max(spd, 1), 0.05, 900)   -- no 90 s cap: it made long trips far faster than "speed"
		M.cancel()
		M._goal = pos
		local tw = TweenService:Create(hrp, TweenInfo.new(t, Enum.EasingStyle.Linear), { CFrame = CFrame.new(pos) })
		M._tween = tw
		tw.Completed:Connect(function() if M._tween == tw then M._tween = nil; M._goal = nil end end)
		tw:Play()
		if M._core then M._core.info("fly ->", pos) end
		return tw
	end

	-- Fly to another player with the normal tween (M.go). The target keeps moving, so the flight is re-aimed
	-- every 0.15 s (M.go keeps the running tween while the goal moved < 15 studs) until we are next to it.
	-- Starting a new flight, or M.stopFlyPlayer(), ends the previous one. Returns true, or false + reason.
	function M.flyToPlayer(who)
		local p = (typeof(who) == "Instance") and who or Players:FindFirstChild(tostring(who))
		if not (p and p:IsA("Player") and p ~= LP and p.Parent == Players) then return false, "Player is not in this server" end
		if not M.hrp() then return false, "No character" end
		if not M._core then return false, "Not ready" end
		M._plrGen = (M._plrGen or 0) + 1
		local gen = M._plrGen
		local function say(t) if M._ui then M._ui.notify(t) end end
		M._core.spawn(function()
			local t0 = os.clock()
			say("Flying to " .. p.Name)
			while M._plrGen == gen do
				if p.Parent ~= Players then say(p.Name .. " left the server"); break end
				local hrp = M.hrp()
				if not hrp then say("Flight stopped: no character"); break end
				if os.clock() - t0 > 300 then say("Flight stopped: took too long"); break end
				local th = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if th then   -- nil while the target respawns: just wait
					if (hrp.Position - th.Position).Magnitude <= 10 then say("Arrived at " .. p.Name); break end
					M.go(th.Position + Vector3.new(0, 3, 0))
				end
				task.wait(0.15)
			end
		end)
		return true
	end

	function M.stopFlyPlayer() M._plrGen = (M._plrGen or 0) + 1; M.abort() end

	M.secondSea = { captain = Vector3.new(-1130.2, 9.2, 1714.9), level = 700 }

	local function commF()
		local r = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
		return r and r:FindFirstChild("CommF_")
	end
	local function playerLevel()
		local ok, lv = pcall(function() return LP.Data.Level.Value end)
		return (ok and lv) or 0
	end

	function M.setAutoSecondSea(on)
		M._seaOn = on
		if not (on and M._core) then return end
		M._core.spawn(function()
			local function finish(msg)
				if msg and M._ui then M._ui.notify(msg) end
				M._seaOn = false
				if M._seaToggle and M._seaToggle.Get() then M._seaToggle.Set(false) end
			end
			local lv = playerLevel()
			if lv < M.secondSea.level then
				finish(("Auto Second Sea: requires level %d (you are %d)"):format(M.secondSea.level, lv))
				return
			end
			M.go(M.secondSea.captain + Vector3.new(0, 4, 0))
			for _ = 1, 80 do
				if not M._seaOn then return end
				local h = M.hrp()
				if h and (h.Position - M.secondSea.captain).Magnitude < 25 then break end
				task.wait(0.25)
			end
			local c = commF()
			if c then
				local ok, res = pcall(function() return c:InvokeServer("TravelDressrosa") end)
				if M._core then M._core.info("Auto Second Sea", "TravelDressrosa", "ok=" .. tostring(ok), tostring(res)) end
				finish("Traveling to the Second Sea...")
			else
				finish("Auto Second Sea: remote missing")
			end
		end)
	end

	M.thirdSea = { level = 1500 }
	-- ===== Auto Sea 3: tự làm chuỗi nhiệm vụ từ đầu tới lúc sang Sea 3 =====
	-- Mỗi vòng hỏi server đang ở bước nào rồi làm bước đó, nên chết hay chạy lại giữa chừng vẫn tiếp tục đúng.
	-- Không tự đưa trái cho Trevor (mất trái đắt): auto bay tới NPC, bạn bấm đưa trái.
	local COLOSSEUM = Vector3.new(-1926.3, 12.8, 1738.3)   -- King Red Head

	local function s3log(...) if M._core then M._core.info("[sea3]", ...) end end
	local function s3call(...)
		local c = commF()
		if not c then return false end
		local args = table.pack(...)
		local ok, res = pcall(function() return c:InvokeServer(table.unpack(args, 1, args.n)) end)
		return ok, res
	end

	local function s3alive(gen) return M._sea3On and M._sea3Gen == gen end

	local function s3fly(pos, gen)
		local h = M.hrp()
		if not h then return false end
		if (h.Position - pos).Magnitude > 15 then
			local tw = M.go(pos)
			while tw and M._tween == tw and s3alive(gen) do task.wait(0.2) end
		end
		h = M.hrp()
		return s3alive(gen) and h ~= nil and (h.Position - pos).Magnitude < 40
	end

	-- đánh một quái / boss theo tên cho tới khi done() trả true
	local function s3kill(name, pos, gen, done)
		local farm, combat = M._core.modules.farm, M._core.modules.combat
		if combat.setupHitId then combat.setupHitId() end
		local nextCheck, waitingSaid = 0, false
		while s3alive(gen) do
			if os.clock() > nextCheck then
				nextCheck = os.clock() + 3
				if done() then return end
			end
			local h = M.hrp()
			local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			if not (h and hum and hum.Health > 0) then return end   -- chết: vòng ngoài làm lại
			local e = farm.nearestMob(name)
			if not e then
				if not waitingSaid then waitingSaid = true; s3log("chờ " .. name .. " xuất hiện") ; if M._ui then M._ui.notify("Chờ " .. name .. " hồi sinh...") end end
				local wait_ = pos + Vector3.new(0, 30, 0)
				if s3fly(wait_, gen) then
					-- giữ nguyên vị trí từng frame trong lúc chờ, nếu không nhân vật rơi xuống rồi lại bay lên
					local till = os.clock() + 1
					while os.clock() < till and s3alive(gen) do
						local hr = M.hrp()
						if not hr then break end
						hr.AssemblyLinearVelocity = Vector3.zero
						hr.CFrame = CFrame.new(wait_)
						game:GetService("RunService").Heartbeat:Wait()
					end
				else
					task.wait(1)
				end
			else
				waitingSaid = false
				local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
				local low = hum.Health / hum.MaxHealth < 0.35
				local spot = part.Position + Vector3.new(0, low and 150 or 30, 0)
				if (h.Position - spot).Magnitude > 60 then
					s3fly(spot, gen)
				else
					h.AssemblyLinearVelocity = Vector3.zero
					-- bay vòng trên đầu boss để né chiêu (bán kính 25, khoảng 2.5 giây một vòng)
					local a = os.clock() * 2.5
					h.CFrame = CFrame.new(spot + Vector3.new(math.cos(a) * 25, 0, math.sin(a) * 25))
					if not low then
						if os.clock() - (M._s3Hit or 0) >= 0.05 then   -- giữ nhịp đánh như cũ
							M._s3Hit = os.clock()
							farm.equipWeapon("Melee")
							combat.fire({ e })
						end
					end
					game:GetService("RunService").Heartbeat:Wait()
				end
			end
		end
	end

	-- trả về false khi cần dừng hẳn (đã nói lý do trong msg)
	local function s3step(gen)
		local farm = M._core.modules.farm
		local ok, bar = s3call("BartiloQuestProgress", "Bartilo")
		if not ok or type(bar) ~= "number" then s3log("BartiloQuestProgress ->", tostring(bar)); return false, "Không đọc được tiến độ Bartilo (xem log)" end
		s3log("Bartilo =", bar)

		if bar == 0 then   -- 50 Swan Pirate: dùng auto farm nhiệm vụ có sẵn
			local quest
			for _, q in ipairs(farm.currentList()) do if q.id == "BartiloQuest" then quest = q end end
			if not quest then return false, "Không thấy nhiệm vụ Bartilo, hãy đứng ở Sea 2" end
			M._sea3Old, M._sea3Farm = farm.selected, true
			farm.selected = quest
			farm.setFarm(true)
			while s3alive(gen) and farm._farmOn do
				task.wait(4)
				local ok2, b = s3call("BartiloQuestProgress", "Bartilo")
				if ok2 and b ~= 0 then break end
			end
			local stopped = s3alive(gen) and not farm._farmOn
			if farm._farmOn then farm.setFarm(false) end
			farm.selected, M._sea3Farm = M._sea3Old, false
			if stopped then return false, "Auto farm bị tắt nên dừng Auto Sea 3" end
			return true
		elseif bar == 1 then
			s3kill("Jeremy", Vector3.new(2338.0, 451.4, 700.1), gen, function()
				local o, b = s3call("BartiloQuestProgress", "Bartilo"); return o and b ~= 1
			end)
			return true
		elseif bar == 2 then   -- giải đố đấu trường: đạp lần lượt 8 tấm
			if not s3fly(COLOSSEUM, gen) then return true end
			local map = workspace:FindFirstChild("Map")
			local town = map and map:FindFirstChild("Dressrosa")
			local plates = town and town:FindFirstChild("BartiloPlates")
			if not plates then return false, "Không thấy các tấm đá (BartiloPlates), hãy tự giải đố này" end
			for i = 1, 8 do
				local p = plates:FindFirstChild("Plate" .. i)
				local h = M.hrp()
				if not (s3alive(gen) and p and h) then break end
				h.CFrame = p.CFrame + Vector3.new(0, 3, 0)
				if firetouchinterest then pcall(firetouchinterest, h, p, 0); pcall(firetouchinterest, h, p, 1) end
				task.wait(0.8)
			end
			task.wait(2)
			local o, b = s3call("BartiloQuestProgress", "Bartilo")
			if o and b == 2 then return false, "Giải đố chưa được, hãy tự đạp các tấm đá rồi bật lại" end
			return true
		end

		local okU, unlocks = s3call("GetUnlockables")
		if not okU or type(unlocks) ~= "table" then return false, "Không đọc được GetUnlockables" end
		if not unlocks.FlamingoAccess then
			-- bay tới Trevor rồi đứng chờ bạn tự đưa trái; đưa xong auto làm tiếp
			local npc
			for _, root in ipairs({ workspace, game:GetService("ReplicatedStorage") }) do
				local folder = root:FindFirstChild("NPCs")
				npc = folder and folder:FindFirstChild("Trevor")
				if npc then break end
			end
			if not npc then return false, "Không tìm thấy Trevor, hãy tự tới Mansion đưa trái rồi bật lại" end
			if not s3fly(npc:GetPivot().Position + Vector3.new(0, 3, 0), gen) then s3log("chưa tới được Trevor"); return true end
			s3log("đã tới Trevor, chờ đưa trái")
			if M._ui then M._ui.notify("Đưa Trevor 1 trái từ 1.000.000 Beli, auto sẽ làm tiếp", 10) end
			while s3alive(gen) do
				task.wait(3)
				local o, u = s3call("GetUnlockables")
				if o and type(u) == "table" and u.FlamingoAccess then break end
			end
			return true
		end

		local okZ, z = s3call("ZQuestProgress", "Check")
		s3log("ZQuestProgress =", tostring(z))
		if not okZ then return false, "Không đọc được ZQuestProgress" end
		if z == 1 then
			local o, res = s3call("TravelZou")
			s3log("TravelZou", tostring(o), tostring(res))
			return false, "Đã xong nhiệm vụ, đang sang Sea 3"
		elseif z == 0 then   -- đã hạ Don Swan: gặp King Red Head rồi đánh rip_indra
			if not farm.nearestMob("rip_indra") then
				if not s3fly(COLOSSEUM, gen) then return true end
				local o, res = s3call("ZQuestProgress", "Begin")
				s3log("ZQuestProgress Begin", tostring(o), tostring(res))
				task.wait(5)
			end
			s3kill("rip_indra", Vector3.new(-26952.3, 21.5, 329.4), gen, function()
				local o, v = s3call("ZQuestProgress", "Check"); return o and v == 1
			end)
		else
			s3kill("Don Swan", Vector3.new(2293.7, 12.5, 663.1), gen, function()
				local o, v = s3call("ZQuestProgress", "Check"); return o and (v == 0 or v == 1)
			end)
		end
		return true
	end

	function M.setAutoThirdSea(on)
		M._sea3On = on and true or false
		M._sea3Gen = (M._sea3Gen or 0) + 1
		if not M._core then return end
		if not on then
			local farm = M._core.modules.farm
			if M._sea3Farm and farm then farm.setFarm(false); farm.selected, M._sea3Farm = M._sea3Old, false end
			M.abort()
			return
		end
		local gen = M._sea3Gen
		M._core.spawn(function()
			local function finish(msg)
				if M._sea3Gen ~= gen then return end
				if msg then s3log(msg); if M._ui then M._ui.notify(msg, 8) end end
				M._sea3On = false
				if M._sea3Toggle and M._sea3Toggle.Get() then M._sea3Toggle.Set(false) end
			end
			local lv = playerLevel()
			if lv < M.thirdSea.level then
				finish(("Auto Sea 3: cần level %d (bạn đang %d)"):format(M.thirdSea.level, lv))
				return
			end
			local farm = M._core.modules.farm
			local info = M._core.modules.info
			if info and info.sea and info.sea ~= "Sea2" then finish("Auto Sea 3: hãy đứng ở Sea 2"); return end
			if farm._nearestOn then farm.setNearestFarm(false) end
			if farm._bossOn then farm.setBossFarm(false) end
			while s3alive(gen) do
				local ok, go, msg = pcall(s3step, gen)
				if not ok then s3log("lỗi:", tostring(go)); task.wait(3)
				elseif not go then finish(msg); return end
				task.wait(2)
			end
		end)
	end

	function M.stop() M._plrGen = (M._plrGen or 0) + 1; M._destGen = (M._destGen or 0) + 1; M._destOwner = nil; M.abort(); M._seaOn, M._sea3On = false, false end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI

		-- During a tween: zero velocity + noclip. Never Anchor the char — BF then rejects every hit.
		Core.track(RunService.Heartbeat:Connect(function()
			if M._tween then
				local ch = LP.Character
				local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
				if hrp then hrp.AssemblyLinearVelocity = Vector3.zero end
				if ch then
					for _, part in ipairs(ch:GetDescendants()) do
						if part:IsA("BasePart") and part.CanCollide then part.CanCollide = false end
					end
				end
			end
		end))

		-- ===== Walk on water (always on) =====
		-- Our own invisible platform under the character; the game's parts are left untouched.
		local SEA_TOP = 0 -- height of the platform's top; raise if you sink, lower if you float
		local pad
		local last -- position on the previous frame
		local function dropPad() if pad then pad:Destroy(); pad = nil end end
		Core.track(RunService.Heartbeat:Connect(function()
			local hrp = M.hrp()
			if not hrp then return end
			local pos = hrp.Position
			-- crossed the surface from above since the last frame (a skill dash): put the character back on top.
			-- Not during our own fly, and not for long jumps such as portals.
			if last and not M._tween and last.Y >= SEA_TOP and pos.Y < SEA_TOP
				and Vector3.new(pos.X - last.X, 0, pos.Z - last.Z).Magnitude < 300 then
				hrp.CFrame = hrp.CFrame + Vector3.new(0, SEA_TOP + 4 - pos.Y, 0)
				local v = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(v.X, 0, v.Z)
				pos = hrp.Position
			end
			last = pos
			-- removed only well below the sea (underwater areas), so a small dip does not lose it
			if pos.Y < SEA_TOP - 10 then dropPad(); return end
			if not (pad and pad.Parent) then
				pad = Instance.new("Part")
				pad.Name = "BF_WaterWalk"
				pad.Anchored, pad.CanCollide, pad.CanTouch, pad.CanQuery = true, true, false, false
				pad.Transparency, pad.CastShadow = 1, false
				pad.Size = Vector3.new(2048, 2, 2048) -- largest a part can be
				pad.CFrame = CFrame.new(pos.X, SEA_TOP - 1, pos.Z)
				pad.Parent = workspace
			end
			-- re-centre only after moving far, so dashes and lag cannot outrun it
			if math.abs(pos.X - pad.Position.X) > 500 or math.abs(pos.Z - pad.Position.Z) > 500 then
				pad.CFrame = CFrame.new(pos.X, SEA_TOP - 1, pos.Z)
			end
		end))
		Core.onCleanup(dropPad)

		local page = UI.page("Teleport")
		UI.slider(page, "Far flight speed %", "Flights over 5000 studs go at this % of the speed (lower = fewer pull-backs)", 50, 100, M.config.farPct, function(v) M.config.farPct = v end)
		UI.slider(page, "Far flight from (studs)", "Distance from which the slower speed applies", 2000, 15000, M.config.farDist, function(v) M.config.farDist = v end)

		UI.button(UI.page("Info"), "Notify current position", "Show and log your coordinates", function()
			local hrp = M.hrp()
			if not hrp then UI.notify("No character"); return end
			local p = hrp.Position
			UI.notify(("X %.1f   Y %.1f   Z %.1f"):format(p.X, p.Y, p.Z))
			Core.info("pos", ("%.1f, %.1f, %.1f"):format(p.X, p.Y, p.Z))
		end)

		UI.button(page, "Set Spawn Here", "Set your respawn point to this location", function()
			local c = commF()
			if not c then UI.notify("Remote missing"); return end
			local ok, res = pcall(function() return c:InvokeServer("SetSpawnPoint") end)
			local done = ok and res ~= 0 and res ~= nil
			UI.notify(done and "Spawn point set here" or "Set spawn failed (too far from a spawn?)")
			Core.info("SetSpawnPoint", "ok=" .. tostring(ok), tostring(res))
		end)

		-- ===== Fly-to switches =====
		-- ON starts the flight, OFF cancels it; the switch turns itself off on arrival. Only one is ON at a time.
		-- The destination always comes from the coordinate lists at the top of this module (M.islands, M.bosses, ...).
		M._destGen = 0
		local destToggles = {}
		local function destToggle(pg, title, desc, getTarget)
			local tg
			tg = UI.toggle(pg, title, desc, false, function(on)
				if not tg then return end
				if not on then
					if M._destOwner == tg then M._destOwner = nil; M._destGen = M._destGen + 1; M.abort() end
					return
				end
				M._destOwner = tg
				for _, o in ipairs(destToggles) do if o ~= tg and o.Get() then o.Set(false) end end
				M._destGen = M._destGen + 1
				local gen = M._destGen
				local target = getTarget()
				if not target then
					M._destOwner = nil
					UI.notify("Nothing selected")
					task.defer(function() tg.Set(false) end)
					return
				end
				M.stopFlyPlayer()   -- also ends a running player-follow flight
				M._destOwner = tg
				-- target is a Vector3, or a function returning (Vector3 | nil, stopReason): a moving target (a player)
				local dynamic = type(target) == "function"
				Core.spawn(function()
					local t0, reason = os.clock(), nil
					while M._destGen == gen do
						local h = M.hrp()
						if h then
							local pos, gone = target, nil
							if dynamic then pos, gone = target() end
							if gone then reason = gone; break end
							if pos then
								if (h.Position - pos).Magnitude < (dynamic and 10 or 15) then reason = "Arrived"; break end
								M.go(pos)
							end
						end
						if os.clock() - t0 > 1200 then reason = "Flight stopped: took too long"; break end
						task.wait(dynamic and 0.15 or 0.25)
					end
					if M._destGen == gen then
						M._destOwner = nil
						M.cancel()
						if reason then UI.notify(reason) end
						tg.Set(false)
					end
				end)
			end)
			UI._controls[pg.Name .. "/" .. title] = nil   -- a flight is never restored from a saved config
			destToggles[#destToggles + 1] = tg
			return tg
		end

		-- ===== Fly to a player =====
		UI.section(page, "PLAYERS")
		local picker = UI.playerPicker(page)
		destToggle(page, "Fly to player", "Tween-fly to the selected player; re-aims while they move - switch off to cancel", function()
			if not picker.GetPlayer() then return nil end
			return function()
				local p = picker.GetPlayer()
				if not p then return nil, "Player left the server" end
				local th = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if th then return th.Position + Vector3.new(0, 3, 0) end   -- nil while they respawn: keep waiting
			end
		end)

		local groups, dynLists = {}, {}
		local function goList(sea, section, label, hint, list, dynamic)
			local g = groups[sea]; if not g then g = {}; groups[sea] = g end
			g[#g + 1] = UI.section(page, section)
			local names = {}
			for _, e in ipairs(list) do names[#names + 1] = e.name end
			local dd = UI.dropdown(page, label, hint, names, function(_) end)
			if dynamic then dynLists[sea] = { list = list, dd = dd } end
			g[#g + 1] = dd.frame
			local tg = destToggle(page, "Fly to " .. label:lower(), hint .. " - switch off to cancel", function()
				for _, e in ipairs(list) do
					if e.name == dd.Get() then return e.pos + Vector3.new(0, 5, 0) end
				end
			end)
			g[#g + 1] = tg.frame
		end
		goList("Sea1", "ISLANDS", "Island", "Fly to an island", M.islands, true)
		goList("Sea1", "BOSSES", "Boss", "Fly to a boss", M.bosses)
		goList("Sea2", "ISLANDS", "Island 2", "Fly to an island", M.islands2, true)
		goList("Sea2", "BOSSES", "Boss 2", "Fly to a boss", M.bosses2)
		goList("Sea3", "ISLANDS", "Island 3", "Fly to an island", M.islands3, true)
		goList("Sea3", "BOSSES", "Boss 3", "Fly to a boss", M.bosses3)

		-- Đảo còn thiếu trong danh sách tĩnh: bổ sung từ các mốc _WorldOrigin.Locations của sea hiện tại
		-- (cả đảo ngẫu nhiên như Mirage/Kitsune khi chúng đang có trong server). "Island N" là mốc raid nên bỏ qua.
		local function locKey(n) return (n:lower():gsub("[^%w]", "")) end
		local function refreshLocations()
			local d = dynLists[UI._currentSea]
			local wo = workspace:FindFirstChild("_WorldOrigin")
			local loc = wo and wo:FindFirstChild("Locations")
			if not (d and loc) then return end
			local have, added = {}, {}
			for _, e in ipairs(d.list) do have[locKey(e.name)] = true end
			for _, c in ipairs(loc:GetChildren()) do
				local k = c:IsA("BasePart") and locKey(c.Name) or ""
				if k ~= "" and not c.Name:match("^Island%s*%d") and not have[k] then
					have[k] = true
					d.list[#d.list + 1] = { name = c.Name, pos = c.Position }
					added[#added + 1] = c.Name
				end
			end
			if #added > 0 then
				local names = {}
				for _, e in ipairs(d.list) do names[#names + 1] = e.name end
				d.dd.SetOptions(names)
				Core.info("[teleport] đảo thêm từ Locations (" .. tostring(UI._currentSea) .. "): " .. table.concat(added, ", "))
			end
		end

		UI.onSea(function(sea)
			for s, g in pairs(groups) do
				for _, fr in ipairs(g) do fr.Visible = (s == sea) end
			end
			pcall(refreshLocations)
		end)
		Core.spawn(function()
			while true do
				task.wait(20)
				pcall(refreshLocations)
			end
		end)

		UI.section(page, "WAYPOINTS")
		local function addBtn(w) destToggle(page, "Go: " .. w.name, "Saved waypoint - switch off to cancel", function() return w.pos end) end
		for _, w in ipairs(M.waypoints) do addBtn(w) end
		local nameBox = UI.textbox(page, "New waypoint name...")
		UI.button(page, "Save current position", "Store your position as a waypoint", function()
			local hrp = M.hrp()
			if not hrp then UI.notify("No character"); return end
			local name = (nameBox.Text ~= "" and nameBox.Text) or ("WP " .. (#M.waypoints + 1))
			local w = { name = name, pos = hrp.Position }
			M.waypoints[#M.waypoints + 1] = w
			addBtn(w); nameBox.Text = ""
			UI.notify("Saved: " .. name)
		end)

		local seaPage = UI.page("Sea")
		if seaPage then
			UI.section(seaPage, "SECOND SEA")
			M._seaToggle = UI.toggle(seaPage, "Auto Second Sea",
				"Fly to the Experienced Captain and sail to Sea 2 (requires Lv 700)", false,
				function(s) M.setAutoSecondSea(s) end)
			destToggle(seaPage, "Fly to Experienced Captain", "Fly to the Sea 2 ferry NPC - switch off to cancel", function()
				return M.secondSea.captain + Vector3.new(0, 4, 0)
			end)
			UI.section(seaPage, "THIRD SEA")
			M._sea3Toggle = UI.toggle(seaPage, "Auto Third Sea",
				"Tự làm chuỗi nhiệm vụ rồi sang Sea 3 (Lv 1500)", false,
				function(s) M.setAutoThirdSea(s) end)
			UI.button(seaPage, "Copy Sea 3 log", "Gửi log khi bị kẹt", function()
				local out = {}
				for _, e in ipairs(Core.logs) do
					if e.msg:find("[sea3]", 1, true) then out[#out + 1] = ("%.1f %s"):format(e.t, e.msg) end
				end
				if setclipboard then setclipboard(table.concat(out, "\n")); UI.notify("Đã copy " .. #out .. " dòng")
				else UI.notify("Executor không có setclipboard") end
			end)
		end

		Core.register("teleport", M)
		return M
	end

	return M
end

genv.__BF_TELEPORT = createTeleport()

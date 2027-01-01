-- @module raid @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành raid-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

local function createRaid()
	-- Raid: mua chip, bấm nút, dọn từng đảo, lặp lại. Logic đánh lấy từ bản "RaidAuto TEST 4".
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = {
		weapon = "Melee", chip = "Light", pay = "Trái xám",
		autoBuy = false, autoStart = true, retreatOn = true, bossAt = math.huge,
		killFrom = 4,   -- đảo 1..killFrom-1 đánh thường, từ đảo killFrom trở đi mới instant kill
	}
	-- chỉ đổi trái rẻ (Common) lấy chip, rẻ nhất trước
	local TRADE = { "Rocket", "Spin", "Blade", "Chop", "Spring", "Bomb", "Smoke", "Spike" }
	local BOSS_HP = 40000
	local ORBIT_SPEED = 2   -- rad/giây
	local HEIGHT, RADIUS, SPEED = 40, 20, 200   -- cố định
	local KILL_HEIGHT, KILL_RADIUS = 10, 5   -- dùng khi đã bật instant kill
	local killPhase = false
	local function height() return killPhase and KILL_HEIGHT or HEIGHT end
	local function radius() return killPhase and KILL_RADIUS or RADIUS end
	local RETREAT = 0.35   -- máu dưới 35% thì bay lên hồi
	local REACH = 70   -- server bỏ qua đòn lên quái xa hơn khoảng này (theo log test)

	local function weak() return setmetatable({}, { __mode = "k" }) end

	local on, gen = false, 0
	local island, center, goal, anchor = 0, nil, nil, nil
	local sawMobs, emptyAt, healing, boss = false, nil, false, false
	-- recs[quái] = { ws, claimed, pulled, tries, home, hp, at, visitAt }; anchor = điểm gom
	local recs, circle = weak(), false
	local killed = weak()   -- [quái] = lần thử instant kill gần nhất
	local kills, retries = 0, 0   -- đếm giữa hai dòng log
	local raidLeft = nil   -- số giây còn lại đọc được
	local spawnY = weak()   -- [quái] = độ cao lúc mới thấy (xác bị instant kill hay rơi xuyên đất)
	local function safePos(e)
		local p = e.HumanoidRootPart.Position
		return Vector3.new(p.X, math.max(p.Y, spawnY[e] or p.Y), p.Z)
	end
	-- tight: 1 = vòng đủ, 0.5 = thu nửa, 0 = đứng ngay trên đầu (khi không đánh trúng ai)
	local tight, progressAt, turn, combo = 1, 0, 0, 0
	local nextTry, done, flying, label, lastStatus = 0, 0, false, nil, nil
	local busoAt, healAt = 0, 0
	local function log(...) if M._core then M._core.info("[raid]", ...) end end

	local function status(s)
		if label then label.Text = s end
		if s ~= lastStatus then lastStatus = s; log(s) end
	end

	local function hrp() local c = LP.Character; return c and c:FindFirstChild("HumanoidRootPart") end
	local function flat(v) return Vector3.new(v.X, 0, v.Z).Magnitude end

	local function unpull(e, r)
		if not r.pulled then return end
		r.pulled = false
		local part = e:FindFirstChild("HumanoidRootPart")
		if part and r.home then part.CFrame = r.home end
	end

	local function release()
		for e, r in pairs(recs) do
			unpull(e, r)
			local eh = e:FindFirstChildOfClass("Humanoid")
			if eh and r.ws then eh.WalkSpeed = r.ws end
			if eh and r.ar ~= nil then eh.AutoRotate = r.ar end
		end
	end

	local function locations()
		local wo = workspace:FindFirstChild("_WorldOrigin")
		local loc = wo and wo:FindFirstChild("Locations")
		return loc and loc:GetChildren() or {}
	end

	-- marker "Island N" gần điểm from nhất, trong phạm vi maxDist
	local function findIsland(n, from, maxDist)
		local best, bestD
		for _, c in ipairs(locations()) do
			if c:IsA("BasePart") and tonumber(c.Name:match("^Island%s*(%d+)")) == n then
				local d = (c.Position - from).Magnitude
				if d <= maxDist and (not bestD or d < bestD) then best, bestD = c.Position, d end
			end
		end
		return best
	end

	local function reset(why)
		release()
		if island > 0 then
			if island == 5 and sawMobs and emptyAt then done = done + 1 end
			log("rời raid ở đảo " .. island .. ": " .. why .. " | raid xong: " .. done)
		end
		island, center, goal, anchor = 0, nil, nil, nil
		sawMobs, emptyAt, healing, circle = false, nil, false, false
		killPhase = false
	end

	local function enter(n, pos)
		release()
		island, center, sawMobs, emptyAt = n, pos, false, nil
		anchor, circle, tight = nil, false, 1
		killPhase = n >= M.config.killFrom
		status("Đảo " .. n .. "/5" .. (killPhase and " (instant kill)" or " (đánh thường)"))
	end

	local function mobsNear()
		local list, folder = {}, workspace:FindFirstChild("Enemies")
		for _, e in ipairs(folder and folder:GetChildren() or {}) do
			local hum = e:FindFirstChildOfClass("Humanoid")
			local part = e:FindFirstChild("HumanoidRootPart")
			if hum and part and hum.Health > 0 and not killed[e] and not spawnY[e] then spawnY[e] = part.Position.Y end
			local since = killed[e] and os.clock() - killed[e]
			-- đã đặt máu 0 mà sau 1.5 giây vẫn còn đó: server chưa nhận, đánh tiếp như thường
			local alive_ = hum and (hum.Health > 0 or (since and since > 1.5 and since < 25))
			if alive_ and part and flat(part.Position - center) <= 600 then list[#list + 1] = e end
		end
		return list
	end

	local function tools()
		local list = {}
		for _, pool in ipairs({ LP.Character, LP:FindFirstChild("Backpack") }) do
			for _, t in ipairs(pool and pool:GetChildren() or {}) do
				if t:IsA("Tool") then list[#list + 1] = t end
			end
		end
		return list
	end

	local function hasChip()
		for _, t in ipairs(tools()) do
			if t.Name:find("Microchip") then return true end
		end
		return false
	end

	-- một đòn trúng cả đám: RegisterHit(bộPhậnChính, { {quái, bộPhận}, ... }, nil, hitId)
	local function swing(list)
		local h = hrp()
		local mods = RS:FindFirstChild("Modules")
		local net = mods and mods:FindFirstChild("Net")
		local attack = net and net:FindFirstChild("RE/RegisterAttack")
		local hitRemote = net and net:FindFirstChild("RE/RegisterHit")
		if not (h and attack and hitRemote) then return end
		local near = {}
		for _, e in ipairs(list) do
			if (e.HumanoidRootPart.Position - h.Position).Magnitude <= REACH then near[#near + 1] = e end
		end
		if #near == 0 then return end
		turn, combo = turn % #near + 1, combo % 4 + 1   -- đổi con "chính" mỗi đòn
		local others = {}
		for i, e in ipairs(near) do
			if i ~= turn then others[#others + 1] = { e, e.HumanoidRootPart } end
		end
		attack:FireServer(0.4, combo)
		hitRemote:FireServer(near[turn].HumanoidRootPart, others, nil, M._core.modules.combat.lastHitId)
	end

	local function alive(myGen) return on and gen == myGen end

	-- trái đang cầm trên tay (nếu là trái rẻ trong TRADE) hoặc trái rẻ nhất trong túi
	local function isTradeFruit(t)
		for _, name in ipairs(TRADE) do
			if t.Name == name .. " Fruit" then return true end
		end
		return false
	end

	local function pickFruit()
		local held = LP.Character and LP.Character:FindFirstChildOfClass("Tool")
		if held and isTradeFruit(held) then return held end
		for _, name in ipairs(TRADE) do
			for _, t in ipairs(tools()) do
				if t.Name == name .. " Fruit" then return t end
			end
		end
	end

	local function buyChip(myGen)
		local fruit
		if M.config.pay ~= "Beli" then
			fruit = pickFruit()
			if not fruit then status("Không có trái xám (Rocket/Spin/Blade/...) trên tay hoặc trong túi"); return false end
			-- cầm trái lên tay trước khi đổi
			local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			if hum and fruit.Parent ~= LP.Character then pcall(function() hum:EquipTool(fruit) end) end
			for _ = 1, 10 do
				if fruit.Parent == LP.Character then break end
				task.wait(0.1)
			end
			task.wait(0.5)
			if not alive(myGen) then return false end
		end
		local CommF = RS.Remotes.CommF_
		-- thử lần lượt vài kiểu gọi, dừng khi đã có chip; log kết quả từng kiểu để biết kiểu nào đúng
		local attempts
		if fruit then
			attempts = {
				{ "tay", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip) end },
				{ "tay+tool", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip, "Fruit", fruit) end },
				{ "tay+tên", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip, "Fruit", fruit.Name) end },
			}
		else
			attempts = { { "beli", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip, "Beli") end } }
		end
		for _, a in ipairs(attempts) do
			local ok, res = pcall(a[2])
			log("mua chip", M.config.chip, fruit and fruit.Name or "Beli", "[" .. a[1] .. "]", "->", tostring(ok), tostring(res))
			task.wait(1.5)
			if not alive(myGen) then return false end
			if hasChip() then return true end
			if fruit and fruit.Parent == nil then break end   -- trái đã mất mà chưa thấy chip: đừng thử tiếp
		end
		status(fruit and "Chưa nhận được chip, xem log [raid] để biết server trả gì" or "Chưa nhận được chip (Beli đang hồi hoặc chưa đủ 100k)")
		return false
	end

	local function findButton()
		local h, map = hrp(), workspace:FindFirstChild("Map")
		if not (h and map) then return end
		local best, bd
		local function consider(d)
			local part = d.Parent
			if part and part:IsA("BasePart") then
				local dist = (part.Position - h.Position).Magnitude
				if not bd or dist < bd then best, bd = d, dist end
			end
		end
		-- đường dẫn đã biết: Map.CircleIsland.RaidSummon2.Button.Main
		local ci = map:FindFirstChild("CircleIsland")
		local rs = ci and ci:FindFirstChild("RaidSummon2")
		if rs then
			for _, d in ipairs(rs:GetDescendants()) do
				if d:IsA("ClickDetector") then consider(d) end
			end
		end
		if best then return best, bd end
		-- dự phòng: mọi RaidSummon* khác (Sea 3...)
		for _, d in ipairs(map:GetDescendants()) do
			if d:IsA("ClickDetector") and d:GetFullName():find("RaidSummon") then consider(d) end
		end
		return best, bd
	end

	-- ===== tìm phòng raid (không ghi cứng toạ độ) =====
	-- Ở xa thì game chưa tải nút raid. Khi đó dựa vào NPC bán chip, hoặc chỗ nút đã thấy lần trước.
	local HttpService = game:GetService("HttpService")
	local function spotFile() return "BF_raidspot_" .. tostring(game.PlaceId) .. ".json" end
	local savedSpot, spotLoaded = nil, false

	local function loadSpot()
		if spotLoaded then return savedSpot end
		spotLoaded = true
		pcall(function()
			if isfile and readfile and isfile(spotFile()) then
				local t = HttpService:JSONDecode(readfile(spotFile()))
				savedSpot = Vector3.new(t[1], t[2], t[3])
			end
		end)
		return savedSpot
	end

	local function saveSpot(p)
		if savedSpot and (savedSpot - p).Magnitude < 5 then return end
		savedSpot, spotLoaded = p, true
		pcall(function()
			if writefile then writefile(spotFile(), HttpService:JSONEncode({ p.X, p.Y, p.Z })) end
		end)
	end

	-- NPC "Mysterious Scientist": thử thư mục NPCs, rồi tìm toàn workspace (chỉ khi NPC đã được tải)
	local npcCache
	local function npcSpot()
		if npcCache and npcCache.Parent then
			local ok, cf = pcall(function() return npcCache:GetPivot() end)
			if ok and cf then return cf.Position end
		end
		npcCache = nil
		for _, root in ipairs({ workspace, RS }) do
			local folder = root:FindFirstChild("NPCs")
			local npc = folder and folder:FindFirstChild("Mysterious Scientist")
			if npc then npcCache = npc; break end
		end
		if not npcCache then
			for _, d in ipairs(workspace:GetDescendants()) do
				if d:IsA("Model") and d.Name:find("Scientist") then npcCache = d; break end
			end
		end
		if npcCache then
			local ok, cf = pcall(function() return npcCache:GetPivot() end)
			if ok and cf then return cf.Position end
		end
	end

	-- dự phòng khi NPC/nút chưa tải (ở xa): phòng raid mỗi sea. Bay tới đó game sẽ tải NPC + nút,
	-- rồi saveSpot lưu vị trí nút thật cho lần sau.
	local FALLBACK = {
		[4442272183] = {   -- Sea 2: nút raid (đo bằng explorer), rồi vị trí NPC theo trí nhớ
			Vector3.new(-6529.4, 306.5, -4799.8),
			Vector3.new(-6438.7, 250.6, -4501.5),
		},
		[7449423635] = { Vector3.new(-5017.4, 314.8, -2823.0) },   -- Sea 3 (chưa kiểm chứng)
	}

	local function flyTo(pos, myGen)
		local tp = M._core.modules.teleport
		flying = true
		local tw = tp.go(pos)
		while tw and tp._tween == tw and alive(myGen) do task.wait(0.2) end
		flying = false
		local h = hrp()
		return alive(myGen) and h ~= nil and (h.Position - pos).Magnitude < 20
	end

	-- trả về nút raid và khoảng cách; nếu nút chưa tải thì bay tới gần để game tải
	local function locate(myGen)
		local button, dist = findButton()
		if button then saveSpot(button.Parent.Position); return button, dist end
		local tried = {}
		local npc, last = npcSpot(), loadSpot()
		if npc then tried[#tried + 1] = npc end
		if last then tried[#tried + 1] = last end
		for _, p in ipairs(FALLBACK[game.PlaceId] or {}) do tried[#tried + 1] = p end
		for _, spot in ipairs(tried) do
			status("Bay tới phòng raid")
			if flyTo(spot + Vector3.new(0, 4, 0), myGen) then
				pcall(function() LP:RequestStreamAroundAsync(spot) end)
				for _ = 1, 10 do
					if not alive(myGen) then return end
					button, dist = findButton()
					if button then saveSpot(button.Parent.Position); return button, dist end
					task.wait(0.5)
				end
			end
			if not alive(myGen) then return end
			log("tới điểm " .. tostring(spot) .. " nhưng chưa thấy nút RaidSummon")
		end
	end

	-- ngoài raid: tới phòng raid, lấy chip, bấm nút
	local function startRaid(myGen)
		local button, dist
		if M.config.autoStart then
			button, dist = locate(myGen)
			if not alive(myGen) then return end
			-- chưa có chip thì cũng bay sẵn tới đó (chỉ khi còn ở xa)
			if button and dist > 150 then
				status("Bay tới phòng raid")
				if not flyTo(button.Parent.Position + Vector3.new(0, 4, 0), myGen) then nextTry = os.clock() + 5; return end
			end
		end
		if not hasChip() then
			if not M.config.autoBuy then status("Chờ chip (hoặc tự vào raid)"); nextTry = os.clock() + 3; return end
			-- phải đứng gần NPC bán chip mới đổi được
			local npc = npcSpot() or (button and button.Parent.Position)
			local h = hrp()
			if not npc then
				status("Không tìm thấy NPC bán chip, hãy bay tới phòng raid một lần"); nextTry = os.clock() + 10; return
			end
			if h and (h.Position - npc).Magnitude > 25 then
				status("Bay tới NPC bán chip")
				if not flyTo(npc + Vector3.new(0, 4, 0), myGen) then nextTry = os.clock() + 5; return end
			end
			if not buyChip(myGen) then nextTry = os.clock() + (M.config.pay == "Beli" and 60 or 15); return end
		end
		if not M.config.autoStart then status("Có chip, hãy bấm nút raid"); nextTry = os.clock() + 3; return end
		if not fireclickdetector then status("Executor không có fireclickdetector, hãy tự bấm nút"); nextTry = os.clock() + 30; return end
		button, dist = findButton()
		if not button then status("Không tìm được phòng raid, hãy đứng ở đó một lần"); nextTry = os.clock() + 10; return end
		if dist > 12 then
			status("Bay tới nút raid")
			if not flyTo(button.Parent.Position + Vector3.new(0, 4, 0), myGen) then nextTry = os.clock() + 5; return end
		end
		log("bấm nút", button:GetFullName())
		fireclickdetector(button)
		status("Đã bấm nút, chờ vào đảo 1")
		nextTry = os.clock() + 45
	end

	-- đọc đồng hồ raid trên màn hình, trả về số giây còn lại (nil nếu không thấy)
	local timerLabel, timerScan, killLogAt, clockLogAt = nil, 0, 0, 0
	local function shown(g)
		while g and not g:IsA("PlayerGui") do
			if g:IsA("GuiObject") and not g.Visible then return false end
			if g:IsA("ScreenGui") and not g.Enabled then return false end
			g = g.Parent
		end
		return g ~= nil
	end
	-- trả về số giây và độ chắc chắn: 2 = chữ "còn lại", 1 = chỉ có chữ timer/time
	local function secondsOf(l)
		-- bỏ qua thông báo (vd "hoàn thành ... thời gian còn lại 08:53"), đó không phải đồng hồ
		if l:GetFullName():find("Notification", 1, true) then return end
		local text = l.Text:lower()
		local m, sec = text:match("(%d+):(%d%d)")
		if not m then return end
		local t = tonumber(m) * 60 + tonumber(sec)
		if text:find("còn lại", 1, true) or text:find("remain", 1, true) or text:find("left", 1, true) then return t, 2 end
		local path = (l.Name .. " " .. (l.Parent and l.Parent.Name or "")):lower()
		if path:find("timer", 1, true) or text:find("time", 1, true) then return t, 1 end
	end
	local function timeLeft()
		if timerLabel and timerLabel.Parent and shown(timerLabel) then
			local t = secondsOf(timerLabel)
			if t then return t end
		end
		timerLabel = nil
		if os.clock() - timerScan < 2 then return end
		timerScan = os.clock()
		local gui = LP:FindFirstChildOfClass("PlayerGui")
		local best, bestT, bestScore = nil, nil, 0
		for _, d in ipairs(gui and gui:GetDescendants() or {}) do
			if d:IsA("TextLabel") and shown(d) then
				local t, score = secondsOf(d)
				if t and score > bestScore then best, bestT, bestScore = d, t, score end
			end
		end
		if best then
			if bestScore == 2 then timerLabel = best end
			log("đồng hồ raid: " .. best:GetFullName() .. " = " .. best.Text)
		end
		return bestT
	end

	-- Đặt máu về 0 khi mình đang giữ quyền. Một lần có thể không ăn (quyền vừa nhận, server trả máu lại)
	-- nên hễ quái còn máu thì thử lại mỗi 0.3 giây.
	local function tryKill(e, eh, mine)
		if not (eh and eh.Health > 0) then return end
		local r = recs[e]
		if not (mine == true or (mine == nil and r and r.pulled)) then return end
		local now = os.clock()
		if killed[e] then
			if now - killed[e] < 0.3 then return end
			retries = retries + 1
		else
			kills = kills + 1
		end
		killed[e] = now
		eh.Health = 0
		pcall(function() eh:ChangeState(Enum.HumanoidStateType.Dead) end)
	end

	-- đảo 5: boss cuối (máu cao nhất, >= BOSS_HP) được để lại tới khi đồng hồ còn <= 8:30
	local function holdBoss(list, left)
		if island ~= 5 or not left or left <= M.config.bossAt then return list end
		local boss_, top = nil, BOSS_HP - 1
		for _, e in ipairs(list) do
			local eh = e:FindFirstChildOfClass("Humanoid")
			if eh.MaxHealth > top then boss_, top = e, eh.MaxHealth end
		end
		if not boss_ then return list end
		local rest = {}
		for _, e in ipairs(list) do
			if e ~= boss_ then rest[#rest + 1] = e end
		end
		return rest, boss_
	end

	-- chỗ chờ an toàn khi còn đang để dành boss: cách boss 350 stud ngang, cao hơn 250 (chiêu boss với tới 150)
	local function awaySpot(boss_, h)
		local bp = boss_.HumanoidRootPart.Position
		local away = Vector3.new(h.Position.X - bp.X, 0, h.Position.Z - bp.Z)
		away = away.Magnitude > 1 and away.Unit or Vector3.new(1, 0, 0)
		return bp + away * 350 + Vector3.new(0, 250, 0)
	end

	local function tick(myGen)
		local farm, combat = M._core.modules.farm, M._core.modules.combat
		local gift = M._core.modules.gift
		if farm._farmOn or farm._nearestOn or farm._bossOn or (gift and gift.isOn()) then
			reset("farm khác đang bật"); status("Tạm dừng: hãy tắt các farm khác"); return
		end
		local h = hrp()
		local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
		if not (h and hum and hum.Health > 0) then
			reset("nhân vật chết"); nextTry = os.clock() + 8; return
		end

		if island == 0 then
			-- đang đứng trong raid nào thì đánh raid đó (chạy lại giữa chừng vẫn được)
			local n, pos, bestD
			for i = 1, 5 do
				local p = findIsland(i, h.Position, 1000)
				if p and (not bestD or (p - h.Position).Magnitude < bestD) then n, pos, bestD = i, p, (p - h.Position).Magnitude end
			end
			if n then combat.setupHitId(); enter(n, pos)
			elseif os.clock() >= nextTry then startRaid(myGen) end
			return
		end
		if flat(h.Position - center) > 4000 or not findIsland(island, center, 100) then
			reset("đã ra khỏi raid"); nextTry = os.clock() + 10; status("Raid kết thúc, đã xong: " .. done); return
		end

		do   -- chạy TRƯỚC phần hồi máu, để đang bay lên hồi vẫn instant kill
			-- instant kill từ lúc vào raid:
			-- quái nào mình giữ quyền (network owner) thì đặt máu về 0, con chưa có quyền vẫn đánh để lấy
			local list, now, farm_ = mobsNear(), os.clock(), farm
			local left = timeLeft()
			if now - clockLogAt > 10 then clockLogAt = now; log(("đảo %d, đồng hồ còn %s giây"):format(island, tostring(left))) end
			killPhase = island >= M.config.killFrom   -- đảo đầu đánh thường, đảo cuối mới instant kill
			raidLeft = left
			list = holdBoss(list, left)   -- không instant kill boss cuối trước 8:30
			if killPhase then
				local pulledN, lost = 0, 0
				for _, e in ipairs(list) do
					local mine = farm_.owns(e.HumanoidRootPart)
					local r = recs[e]
					if r and r.pulled then
						pulledN = pulledN + 1
						if mine == false then lost = lost + 1 end
					end
					tryKill(e, e:FindFirstChildOfClass("Humanoid"), mine)
				end
				if now - killLogAt > 2 then
					killLogAt = now
					log(("instant kill: đảo %d, còn %s giây, quái %d, đã gom %d (mất quyền %d), giết %d, thử lại %d"):format(
						island, tostring(left), #list, pulledN, lost, kills, retries))
					kills, retries = 0, 0
				end
			end
		end

		local hp = hum.Health / hum.MaxHealth
		if M.config.retreatOn and not healing and hp < RETREAT then
			healing, healAt = true, os.clock()
			local left = mobsNear()
			local info = {}
			for _, e in ipairs(left) do
				local eh = e:FindFirstChildOfClass("Humanoid")
				if eh.MaxHealth >= BOSS_HP then info[#info + 1] = e.Name .. " " .. math.floor(eh.Health / eh.MaxHealth * 100) .. "%" end
			end
			log(("đảo %d: máu %d%%, bay lên hồi | quái còn %d %s"):format(island, math.floor(hp * 100), #left, table.concat(info, ",")))
		elseif healing and (hp > 0.65 or not M.config.retreatOn) then
			healing = false
			log(("hồi xong sau %d giây"):format(math.floor(os.clock() - healAt)))
		end
		if healing then
			release()
			anchor, circle = nil, false
			local boss_
			if island == 5 then   -- hồi máu thì tránh xa boss cuối
				for _, e in ipairs(mobsNear()) do
					if e:FindFirstChildOfClass("Humanoid").MaxHealth >= BOSS_HP then boss_ = e end
				end
			end
			goal = boss_ and awaySpot(boss_, h) or center + Vector3.new(0, 150, 0)
			return
		end

		local list, held = holdBoss(mobsNear(), raidLeft)
		if held and #list == 0 then   -- chỉ còn boss: đứng trên cao chờ
			release()
			anchor, circle = nil, false
			goal = awaySpot(held, h)
			sawMobs, emptyAt = true, nil
			status("Chỉ còn boss, chờ đồng hồ còn 8:30")
			return
		end
		if #list == 0 then
			release()
			anchor, circle = nil, false
			goal = center + Vector3.new(0, 60, 0)
			emptyAt = emptyAt or os.clock()
			local waited = os.clock() - emptyAt
			local nextPos = findIsland(island + 1, center, 3000)
			if nextPos and ((sawMobs and waited > 7) or waited > 10) then enter(island + 1, nextPos) end
			return
		end
		sawMobs, emptyAt = true, nil

		local now = os.clock()
		local farm_ = farm
		farm_.equipWeapon(M.config.weapon)
		farm_.boostSim()

		-- ghi nhận quái (kể cả vừa spawn), khóa WalkSpeed tất cả
		local anyPulled, bigBoss = false, nil
		boss = false
		for _, e in ipairs(list) do
			local eh = e:FindFirstChildOfClass("Humanoid")
			local r = recs[e]
			if not r then r = { ws = eh.WalkSpeed, ar = eh.AutoRotate, tries = 0 }; recs[e] = r end
			eh.WalkSpeed = 0
			eh.AutoRotate = false   -- luôn khoá hướng quay
			if eh.MaxHealth >= BOSS_HP then boss, bigBoss = true, e end
			if r.pulled then anyPulled = true end
		end
		if not anyPulled then anchor = nil end

		local function claim(e, r)
			local part = e.HumanoidRootPart
			anchor = anchor or Vector3.new(center.X, safePos(e).Y, center.Z)   -- gom giữa đảo, đứng yên
			r.claimed, r.pulled, r.visitAt = true, true, nil
			r.home, r.seen, r.at = part.CFrame, e:FindFirstChildOfClass("Humanoid").Health, now
			r.rot = part.CFrame - part.CFrame.Position
		end

		-- con nào đã có quyền sẵn thì gom ngay; còn lại chọn con gần nhất để bay tới lấy
		local fetch, fetchD
		-- gom rồi mà mất quyền quá 1.5 giây thì chỉ đứng đó trên máy mình: thả ra để đi lấy lại
		for _, e in ipairs(list) do
			local r = recs[e]
			if r.pulled and farm.owns(e.HumanoidRootPart) == false then
				r.lostAt = r.lostAt or now
				if now - r.lostAt > 1.5 then
					r.claimed, r.lostAt, r.tries, r.badAt = false, nil, r.tries + 1, now
					unpull(e, r)
					log("mất quyền " .. e.Name .. ", đi lấy lại")
				end
			else
				r.lostAt = nil
			end
		end

		for _, e in ipairs(list) do
			local r = recs[e]
			if not r.pulled then
				local mine = farm.owns(e.HumanoidRootPart)
				if (r.claimed and mine ~= false) or (r.tries == 0 and mine == true) then
					claim(e, r)
				elseif r.tries < 3 then
					local d = (e.HumanoidRootPart.Position - h.Position).Magnitude
					if not fetchD or d < fetchD then fetch, fetchD = e, d end
				end
			end
		end
		local function hitAll() swing(list) end
		local function notAttacking()   -- đang bay / đi lấy quái: không tính giờ "không mất máu"
			progressAt = now
			for _, r in pairs(recs) do r.at = now end
		end
		-- con bị bỏ qua được thử gom lại sau 10 giây
		for _, e in ipairs(list) do
			local r = recs[e]
			if r.tries >= 3 and now - r.badAt > 10 then r.tries = 0 end
		end

		local up = Vector3.new(0, height(), 0)
		if fetch then
			local r, part = recs[fetch], fetch.HumanoidRootPart
			circle = false
			goal = safePos(fetch) + up
			notAttacking()
			if (h.Position - goal).Magnitude < 45 then
				local eh = fetch:FindFirstChildOfClass("Humanoid")
				r.visitAt, r.visitHp = r.visitAt or now, r.visitHp or eh.Health
				hitAll()
				local waited = now - r.visitAt
				local mine = farm.owns(part)
				if mine == nil then   -- executor không báo quyền: làm như cũ
					if (waited > 0.15 and eh.Health < r.visitHp) or waited > 0.6 then r.visitHp = nil; claim(fetch, r) end
				elseif mine and waited > 0.15 then
					r.visitHp = nil
					claim(fetch, r)
				elseif waited > 0.8 then   -- chưa có quyền thì không kéo, tránh quái bị giật qua lại
					r.claimed, r.visitAt, r.visitHp, r.tries, r.badAt = false, nil, nil, r.tries + 1, now
				end
			else
				r.visitAt = nil
			end
			return
		end

		-- không còn con nào phải đi lấy: bay vòng trên điểm gom và đánh tất cả
		local spot = anchor or safePos(list[1])
		goal, circle = spot + up, true
		if (h.Position - goal).Magnitude > radius() + 30 then
			notAttacking()
			return
		end
		hitAll()

		local function giveBack(e, r)
			r.claimed, r.tries, r.badAt = false, r.tries + 1, now
			unpull(e, r)
		end

		local any = false
		for _, e in ipairs(list) do
			local r = recs[e]
			local hpNow = e:FindFirstChildOfClass("Humanoid").Health
			if hpNow <= 0 or (r.seen and hpNow < r.seen) then any, r.at, r.tries = true, now, 0 end
			r.seen = hpNow
		end
		if any then progressAt = now end

		if now - progressAt > (tight == 1 and 2 or 5) then
			-- không con nào mất máu: trước hết là do đứng xa, thu vòng lại
			progressAt = now
			if tight == 1 then
				tight = 0.6
				log("không ai mất máu, thu hẹp vòng bay")
			else
				tight = 1
				log("vòng hẹp vẫn không trúng, gom lại từ đầu")
				for _, e in ipairs(list) do
					if recs[e].pulled then giveBack(e, recs[e]) end
				end
			end
		elseif any then
			-- con khác mất máu mà con này không: server không nhận vị trí của nó, đi lấy lại
			for _, e in ipairs(list) do
				local r = recs[e]
				if r.pulled and now - r.at > 3 and farm.owns(e.HumanoidRootPart) ~= true then
					giveBack(e, r)
					log("lấy lại " .. e.Name .. " (lần " .. r.tries .. ")")
				end
			end
		end
	end

	-- mỗi frame: bay tới goal và giữ quái đã gom
	local function move(dt)
		local h = hrp()
		if not (on and not flying and h and island > 0 and goal) then return end
		h.AssemblyLinearVelocity = Vector3.zero
		local dest = goal
		if circle and (h.Position - goal).Magnitude < radius() + 40 then
			local r = radius() * tight
			local a = os.clock() * ORBIT_SPEED
			dest = goal + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		end
		if anchor then
			for e, rec in pairs(recs) do
				local part = rec.pulled and e:FindFirstChild("HumanoidRootPart")
				local eh = part and e:FindFirstChildOfClass("Humanoid")
				if eh and (eh.Health > 0 or killed[e]) then
					for _, bp in ipairs(e:GetChildren()) do
						if bp:IsA("BasePart") then bp.CanCollide = false end
					end
					eh.WalkSpeed = 0
					part.CFrame = CFrame.new(anchor) * (rec.rot or CFrame.identity)
					part.AssemblyLinearVelocity = Vector3.zero
					part.AssemblyAngularVelocity = Vector3.zero
					-- quyền có thể chỉ có trong chốc lát: xét mỗi frame
					if killPhase then tryKill(e, eh, M._core.modules.farm.owns(part)) end
				end
			end
		end
		local diff = dest - h.Position
		local step = math.min(diff.Magnitude, SPEED * dt)
		if step > 0.01 then h.CFrame = CFrame.new(h.Position + diff.Unit * step) end
	end

	function M.set(v)
		v = v and true or false
		if v == on then return end
		on, gen, nextTry = v, gen + 1, 0
		if not on then
			reset("tắt")
			if flying and M._core then M._core.modules.teleport.abort() end
			flying = false
			status("Đang tắt")
			return
		end
		local myGen = gen
		M._core.spawn(function()
			task.wait(1)   -- chờ config cũ nạp xong rồi mới mua / đổi
			while alive(myGen) do
				local ok, err = pcall(tick, myGen)
				if not ok then flying = false; log("lỗi:", tostring(err)); task.wait(1) end
				task.wait(0.03)
			end
		end)
	end

	function M.stop() M.set(false) end

	function M.init(Core, UI)
		M._core = Core
		local page = UI.page("Raid")
		UI.toggle(page, "Auto Raid", "Đánh hết 5 đảo rồi làm raid tiếp (tắt các farm khác)", false, function(s) M.set(s) end)
		label = UI.stat(page, "Trạng thái")
		label.Text = "Đang tắt"
		UI.toggle(page, "Auto start raid", "Bay tới nút raid và bấm khi đã có chip", true, function(s) M.config.autoStart = s end)
		UI.toggle(page, "Auto buy chip", "Đổi trái xám hoặc trả 100k Beli", false, function(s) M.config.autoBuy = s end)
		UI.dropdown(page, "Pay with", "Beli hồi 2 giờ, đổi trái thì không", { "Trái xám", "Beli" }, function(s) M.config.pay = s end)
		UI.dropdown(page, "Chip", "Loại raid", { "Light", "Flame", "Ice", "Quake", "Dark", "Spider", "Magma", "Buddha", "Sand" },
			function(s) M.config.chip = s end)
		UI.dropdown(page, "Weapon", "Vũ khí đánh raid", { "Melee", "Sword" }, function(s) M.config.weapon = s end)
		UI.dropdown(page, "Instant kill from island", "Các đảo trước đó đánh thường, từ đảo này mới instant kill", { "4", "3", "5", "2", "1" },
			function(s) M.config.killFrom = tonumber(s) or 4 end)
		UI.toggle(page, "Retreat at 35% HP", "Máu dưới 35% thì bay lên hồi", M.config.retreatOn, function(s) M.config.retreatOn = s and true or false end)
		UI.button(page, "Copy raid log", "Copy toàn bộ log raid để gửi khi có lỗi", function()
			local out = {}
			for _, e in ipairs(Core.logs) do
				if e.msg:find("[raid]", 1, true) then out[#out + 1] = ("%.1f %s"):format(e.t, e.msg) end
			end
			if setclipboard then setclipboard(table.concat(out, "\n")); UI.notify("Đã copy " .. #out .. " dòng")
			else UI.notify("Executor không có setclipboard") end
		end)
		Core.track(RunService.Heartbeat:Connect(move))
		Core.register("raid", M)
		return M
	end

	return M
end

genv.__BF_RAID = createRaid()

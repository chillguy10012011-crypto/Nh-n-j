-- @module extras @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành extras-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

local function createExtras()
	-- Extras: auto chest, auto fruit, auto Katakuri (Cake Prince), server age, theme.
	local Players = game:GetService("Players")
	local CollectionService = game:GetService("CollectionService")
	local LP = Players.LocalPlayer
	local OLD_SERVER = 4 * 3600

	local M = {}
	M._visited = setmetatable({}, { __mode = "k" })

	local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
	local function farming()
		local f = M._core.modules.farm
		local g = M._core.modules.gift
		return (g and g.isOn()) or (f and (f._farmOn or f._bossOn or f._nearestOn))
	end
	local function serverAge() return workspace.DistributedGameTime end

	-- fly to a part and touch it; true when we arrived
	-- retarget(part) -> true: a better target appeared, stop (returns false, true).
	local function reach(part, alive, retarget)
		local tp = M._core.modules.teleport
		local deadline = os.clock() + 90
		local spins = 0
		while alive() and part.Parent and part.CanTouch and not part:GetAttribute("IsDisabled") and os.clock() < deadline do
			local h = hrp()
			if not h then return false end
			if (h.Position - part.Position).Magnitude < 8 then
				local loadT = os.clock() + 5
				while part.Parent and not part:IsDescendantOf(workspace) and os.clock() < loadT do task.wait(0.1) end
				if not part:IsDescendantOf(workspace) then return false end
				if firetouchinterest then
					pcall(function() firetouchinterest(h, part, 0); firetouchinterest(h, part, 1) end)
				end
				h.CFrame = part.CFrame
				local untilT = os.clock() + 0.5
				while part.Parent and part.CanTouch and not part:GetAttribute("IsDisabled") and os.clock() < untilT do task.wait(0.05) end
				return not (part.Parent and part.CanTouch and not part:GetAttribute("IsDisabled"))
			end
			spins = spins + 1
			if retarget and spins % 3 == 0 and retarget(part) then return false, true end
			tp.go(part.Position)
			task.wait(0.15)
		end
		return false
	end

	local function nearest(list)
		local h, best, bestDist = hrp(), nil, math.huge
		if not h then return nil end
		for _, e in ipairs(list) do
			local d = (e.part.Position - h.Position).Magnitude
			if d < bestDist then best, bestDist = e, d end
		end
		return best
	end

	-- ===== Chests =====
	-- The client keeps far chests too (tagged, parked under ReplicatedStorage.Unloaded), so the
	-- tag list is enough: no island tour. Places further than MAX_RANGE are skipped, except the portal zones
	-- (Fishman Island, Cursed Ship): Teleport.go takes the portal there by itself.
	local MAX_RANGE = 15000
	function M.nearestChest()
		local list = {}
		local tp = M._core and M._core.modules.teleport
		for _, o in ipairs(CollectionService:GetTagged("_ChestTagged")) do
			local part = o:IsA("BasePart") and o or o:FindFirstChildWhichIsA("BasePart")
			if part and part.CanTouch and not (o:GetAttribute("IsDisabled") or part:GetAttribute("IsDisabled"))
				and (part.Position.Magnitude < MAX_RANGE or (tp and tp.portalZone(part.Position))) and (M._visited[part] or 0) < os.clock() then
				list[#list + 1] = { part = part }
			end
		end
		local e = nearest(list)
		return e and e.part
	end

	-- a chest that spawned (or loaded) clearly closer than the one we are flying to takes over
	local function nearer(cur)
		local h = hrp()
		local c = M.nearestChest()
		if not (h and c) or c == cur then return false end
		return (c.Position - h.Position).Magnitude + 40 < (cur.Position - h.Position).Magnitude
	end

	function M.collectChests(alive, limit)
		local n = 0
		while alive() and n < (limit or math.huge) do
			local part = M.nearestChest()
			if not part then break end
			local h0 = hrp()
			if h0 then M._core.info(("chest -> %d studs"):format((part.Position - h0.Position).Magnitude)) end
			local got, switched = reach(part, alive, nearer)
			if got then n = n + 1 end
			-- skip for 30s only (not forever), and not at all if we were interrupted or switched to a nearer chest
			if alive() and not switched then M._visited[part] = os.clock() + 30 end
		end
		M._core.modules.teleport.cancel()
		return n
	end

	function M.setChest(on)
		M._chestOn = on
		M._chestGen = (M._chestGen or 0) + 1
		local gen = M._chestGen
		if not on then if M._core then M._core.modules.teleport.abort() end return end
		M._core.spawn(function()
			local function alive() return M._chestOn and gen == M._chestGen and not farming() end
			while M._chestOn and gen == M._chestGen do
				if alive() then M.collectChests(alive) end
				task.wait(1)
			end
		end)
	end

	-- ===== Fruits (also feeds the existing hook inside the level farm) =====
	function M.nearestGroundFruit(skip)
		local list = {}
		for _, o in ipairs(workspace:GetChildren()) do
			if (o:IsA("Tool") or o:IsA("Model")) and o.Name:find("Fruit") and not (skip and skip[o]) then
				local part = o:FindFirstChild("Handle") or o:FindFirstChildWhichIsA("BasePart")
				if part then list[#list + 1] = { obj = o, part = part } end
			end
		end
		local e = nearest(list)
		if e then return e.obj, e.part end
	end

	function M.setFruit(on)
		M._collect = on
		M._fruitGen = (M._fruitGen or 0) + 1
		local gen = M._fruitGen
		if not on then
			if M._core and not farming() then M._core.modules.teleport.abort() end
			return
		end
		M._core.spawn(function()
			local skip = setmetatable({}, { __mode = "k" })
			local function alive() return M._collect and gen == M._fruitGen and not farming() end
			while M._collect and gen == M._fruitGen do
				if alive() then
					local fruit, part = M.nearestGroundFruit(skip)
					if fruit then
						M._ui.notify("Fruit: " .. fruit.Name)
						reach(part, alive)
						skip[fruit] = true
					end
				end
				task.wait(2)
			end
		end)
	end

	-- ===== Random / store / drop =====
	local function commF(...)
		local args = table.pack(...)
		local ok, res = pcall(function()
			return game:GetService("ReplicatedStorage").Remotes.CommF_:InvokeServer(table.unpack(args, 1, args.n))
		end)
		if ok then return res end
	end

	-- fruit items only (a fruit already eaten has no " Fruit" in its tool name)
	local function heldFruits()
		local list = {}
		for _, pool in ipairs({ LP.Character, LP:FindFirstChild("Backpack") }) do
			if pool then
				for _, t in ipairs(pool:GetChildren()) do
					if t:IsA("Tool") and t.Name:find("Fruit") then list[#list + 1] = t end
				end
			end
		end
		return list
	end

	local function every(key, on, interval, fn)
		M[key] = on
		local gk = key .. "Gen"
		M[gk] = (M[gk] or 0) + 1
		local gen = M[gk]
		if not on then return end
		M._core.spawn(function()
			while M[key] and M[gk] == gen do
				pcall(fn)
				task.wait(interval)
			end
		end)
	end

	-- The gacha has a 2 h cooldown kept by the server. The last roll is saved to a file so the countdown
	-- survives a rejoin; a roll made by hand at the NPC is not seen until the next attempt.
	local ROLL_CD = 2 * 3600
	local ROLL_FILE = "BF_random_" .. tostring(LP.UserId) .. ".txt"
	M._rollReady = nil   -- os.time() when the next roll is allowed; nil = never recorded
	M._rollNote = nil    -- server answer of the last failed roll
	pcall(function() M._rollReady = tonumber(readfile(ROLL_FILE)) end)

	local function saveReady(t)
		M._rollReady, M._rollNote = t, nil
		pcall(writefile, ROLL_FILE, tostring(t))
	end

	-- Game mới quay trái qua RF/GachaNetworkRF (xem Controllers.GachaClient)
	local function gacha(args)
		local RS = game:GetService("ReplicatedStorage")
		local mods = RS:FindFirstChild("Modules")
		local net = mods and mods:FindFirstChild("Net")
		local rf = net and net:FindFirstChild("RF/GachaNetworkRF")
		if not rf then return false, "không thấy GachaNetworkRF" end
		return pcall(function() return rf:InvokeServer(args) end)
	end

	-- TimeEnds của server -> os.time(); chưa rõ đơn vị nên nhận cả giây, mili giây, DateTime
	local function toUnix(v)
		if typeof(v) == "DateTime" then return v.UnixTimestamp end
		v = tonumber(v)
		if not v or v <= 0 then return end
		if v > 1e12 then return math.floor(v / 1000) end
		if v > 1e9 then return math.floor(v) end
		if v <= 86400 then return os.time() + math.floor(v) end
	end

	local function check()
		return gacha({ Context = "Check", BoxName = "ZiolesGacha", SpokeNPC = "Blox Fruit Gacha" })
	end

	local function note(text)
		M._rollNote = text
		M._core.info("random fruit:", text)
	end

	local function roll()
		local ok, info = check()
		if not (ok and type(info) == "table") then note("không kiểm tra được: " .. tostring(info)) return end
		if info.Level and info.Level.RequirementMet == false then note("cần level " .. tostring(info.Level.Value)) return end
		if info.Cooldown and info.Cooldown.RequirementMet == false then
			M._core.info("random fruit: còn hồi, TimeEnds =", tostring(info.Cooldown.TimeEnds))
			saveReady(toUnix(info.Cooldown.TimeEnds) or os.time() + 600)
			return
		end
		local silver = info.Keys and info.Keys.Silver and info.Keys.Silver.RequirementMet
		if info.Price and info.Price.RequirementMet == false and not silver then note("không đủ Beli") return end

		local done, bought, err = pcall(function()
			local RS = game:GetService("ReplicatedStorage")
			return RS.Modules.Net["RF/GachaNetworkRF"]:InvokeServer({ Context = "Purchase", BoxName = "ZiolesGacha" })
		end)
		M._core.info("random fruit:", tostring(done), tostring(bought), type(err) == "table" and tostring(err.ErrorMessage) or tostring(err))
		if done and bought then
			local ok2, after = check()
			local ends = ok2 and type(after) == "table" and after.Cooldown and toUnix(after.Cooldown.TimeEnds)
			saveReady((ends and ends > os.time()) and ends or os.time() + ROLL_CD)
		else
			note(type(err) == "table" and tostring(err.ErrorMessage) or tostring(done and "server từ chối" or bought))
		end
	end

	function M.rollStatus()
		local left = M._rollReady and (M._rollReady - os.time()) or 0
		if left > 0 then
			return ("Còn %dh %02dm %02ds"):format(math.floor(left / 3600), math.floor(left % 3600 / 60), left % 60)
		end
		if M._rollNote then return "Chưa được: " .. M._rollNote end
		return M._rollReady and "Sẵn sàng" or "Sẵn sàng (chưa ghi nhận)"
	end

	function M.setRandom(on)
		local tried = -math.huge
		every("_random", on, 1, function()
			if (M._rollReady or 0) > os.time() or os.clock() - tried < 60 then return end
			tried = os.clock()
			roll()
		end)
	end

	function M.setStore(on)
		local failed = setmetatable({}, { __mode = "k" })
		every("_store", on, 3, function()
			for _, t in ipairs(heldFruits()) do
				local name = t:GetAttribute("OriginalName")
				if name and (failed[t] or 0) < os.clock() then
					local res = commF("StoreFruit", name, t)
					if res ~= true then failed[t] = os.clock() + 60 end   -- storage full / already owned
				end
			end
		end)
	end

	function M.setDrop(on)
		every("_drop", on, 2, function()
			local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			local t = heldFruits()[1]
			local eat = t and t:FindFirstChild("EatRemote")
			if not (hum and eat) then return end
			hum:EquipTool(t)
			task.wait(0.3)
			eat:InvokeServer("Drop")
			M._core.info("dropped", t.Name)
		end)
	end

	-- ===== Katakuri / Cake Prince (Sea 3) =====
	local CAKE_MOBS = { "Cookie Crafter", "Cake Guard", "Baking Staff", "Head Baker" }

	-- the raid boss only exists inside the Dimensional Shift (very high up); it is never flown to blindly
	local function findPrince(farm)
		for _, folder in ipairs({ workspace:FindFirstChild("Enemies"), game:GetService("ReplicatedStorage") }) do
			for _, o in ipairs(folder and folder:GetChildren() or {}) do
				local name = o:IsA("Model") and farm.base(o.Name)
				if name == "Cake Prince" or name == "Dough King" then
					local hum = o:FindFirstChildOfClass("Humanoid")
					if not hum or hum.Health > 0 then return o, name end
				end
			end
		end
	end

	local function openMirror()
		local map = workspace:FindFirstChild("Map")
		local cake = map and map:FindFirstChild("CakeLoaf")
		local mirror = cake and cake:FindFirstChild("BigMirror")
		local part = mirror and mirror:FindFirstChild("Other")
		if part and part:IsA("BasePart") and part.Transparency == 0 then return part end
	end

	-- gương Cake Loaf (toạ độ lấy từ các script Cake Prince công khai). Ở xa game chưa tải gương (streaming),
	-- nên openMirror() trả nil dù boss đã ra: phải bay tới đây trước để game tải gương. Gương tải rồi thì
	-- dùng vị trí thật của nó.
	local MIRROR_SPOT = Vector3.new(-2151.8, 149.3, -12404.9)
	local function mirrorAny()
		local map = workspace:FindFirstChild("Map")
		local cake = map and map:FindFirstChild("CakeLoaf")
		local mirror = cake and cake:FindFirstChild("BigMirror")
		local part = mirror and mirror:FindFirstChild("Other")
		if part and part:IsA("BasePart") then return part end
	end

	function M.setKatakuri(on, label)
		local farm = M._core.modules.farm
		M._kataOn = on
		M._kataGen = (M._kataGen or 0) + 1
		local gen = M._kataGen
		local function alive() return M._kataOn and gen == M._kataGen end
		local mode
		local function switch(to, mob)
			if mode == to then return end
			if mode == "boss" then farm.setBossFarm(false) end
			if mode == "mobs" then farm.setFarm(false) end
			mode = to
			if to == "boss" then
				farm.selectedBoss = { name = "Cake Prince", alt = "Dough King", level = 2200 }
				farm.setBossFarm(true)
			elseif to == "mobs" then
				farm.setFarm(true, mob)
			end
		end
		if not on then
			if not M._kataRan then return end   -- restoring a config must not stop another farm
			M._kataRan = false
			farm.setBossFarm(false)
			farm.setFarm(false)
			M._core.modules.teleport.abort()
			label.Text = "Off"
			return
		end
		M._kataRan = true
		M._core.spawn(function()
			local idx, emptyAt, askAt, last, mirrorLogAt = 1, nil, 0, nil, 0
			while alive() do
				local prince, name = findPrince(farm)
				local h = hrp()
				local part = prince and (prince:FindFirstChild("HumanoidRootPart") or prince.PrimaryPart)
				if part and h and (part.Position - h.Position).Magnitude < 3000 then
					last = prince
					switch("boss")
					label.Text = "Đang đánh " .. name
				elseif prince or openMirror() then
					switch("portal")
					local mirror = openMirror()
					if mirror then
						label.Text = "Bay vào gương"
						local ok = reach(mirror, function() return alive() and openMirror() ~= nil end)
						if not ok and alive() and h then   -- reach bỏ qua (CanTouch tắt...): tự bay tới và chạm
							M._core.info("[katakuri] reach không vào được gương, thử chạm tay | CanTouch=" .. tostring(mirror.CanTouch))
							if (h.Position - mirror.Position).Magnitude > 8 then
								M._core.modules.teleport.go(mirror.Position)
							else
								if firetouchinterest then
									pcall(function() firetouchinterest(h, mirror, 0); firetouchinterest(h, mirror, 1) end)
								end
								h.CFrame = mirror.CFrame
							end
						end
					else
						-- gương chưa tải (ở xa) hoặc chưa mở: bay tới chỗ gương để game tải nó
						local any = mirrorAny()
						local spot = any and any.Position or MIRROR_SPOT
						if h and (h.Position - spot).Magnitude > 80 then
							label.Text = "Boss đã ra: bay tới gương"
							M._core.modules.teleport.go(spot)
						else
							label.Text = "Đã tới gương, chờ gương mở"
						end
						if os.clock() - mirrorLogAt > 5 then
							mirrorLogAt = os.clock()
							M._core.info("[katakuri] gương: " .. (any and ("đã tải, Transparency=" .. tostring(any.Transparency) .. ", CanTouch=" .. tostring(any.CanTouch)) or "chưa tải") ..
								" | boss: " .. tostring(prince and prince:GetFullName() or "nil"))
						end
					end
				else
					local hum = last and last:FindFirstChildOfClass("Humanoid")
					if last and (not hum or hum.Health <= 0) and serverAge() > OLD_SERVER then
						switch("chest")
						label.Text = "Server > 4h: nhặt rương"
						M.collectChests(function() return alive() and not farming() end)
					end
					last = nil
					if os.clock() - askAt > 10 then
						askAt = os.clock()
						local res = commF("CakePrinceSpawner")
						if type(res) == "string" then M._kataInfo = res end
					end
					if mode ~= "mobs" then
						switch("mobs", CAKE_MOBS[idx])
						emptyAt = nil
					elseif #farm.aliveMobs(CAKE_MOBS[idx]) == 0 then
						emptyAt = emptyAt or os.clock()
						if os.clock() - emptyAt > 6 then
							idx = idx % #CAKE_MOBS + 1
							emptyAt, mode = nil, nil
							switch("mobs", CAKE_MOBS[idx])
						end
					else
						emptyAt = nil
					end
					label.Text = M._kataInfo or ("Đang farm " .. CAKE_MOBS[idx])
				end
				task.wait(1)
			end
		end)
	end

	function M.stop()
		M._chestOn, M._collect, M._kataOn = false, false, false
		M._random, M._store, M._drop = false, false, false
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI

		local tpPage = UI.page("Collect")
		UI.toggle(tpPage, "Auto chest", "Fly to chests (pauses while farming)", false, function(s) M.setChest(s) end)

		local fp = UI.page("Fruit")
		local tPick, tDrop
		UI.toggle(fp, "Auto random trái", "Mua trái ngẫu nhiên khi hết hồi (tốn Beli)", false, function(s) M.setRandom(s) end)
		local rollStat = UI.stat(fp, "Random")
		Core.spawn(function()
			while true do
				rollStat.Text = M.rollStatus()
				task.wait(1)
			end
		end)
		tPick = UI.toggle(fp, "Auto nhặt trái", "Nhặt trái rơi trên map", false, function(s)
			if s and tDrop and tDrop.Get() then tDrop.Set(false) end
			M.setFruit(s)
		end)
		UI.toggle(fp, "Auto cất trái", "Cất trái vào kho", false, function(s)
			if s and tDrop and tDrop.Get() then tDrop.Set(false) end
			M.setStore(s)
		end)
		tDrop = UI.toggle(fp, "Auto thả trái", "THẢ mọi trái đang cầm trong túi", false, function(s)
			if s then
				if tPick.Get() then tPick.Set(false) end
				local st = UI._controls["Fruit/Auto cất trái"]
				if st and st.get() then st.set(false) end
			end
			M.setDrop(s)
		end)
		UI._controls["Fruit/Auto thả trái"] = nil       -- never restored from a saved config
		UI._controls["Fruit/Auto random trái"] = nil

		local page = UI.page("Katakuri")
		UI.section(page, "KATAKURI")
		local label = UI.stat(page, "Katakuri")
		label.Text = "Off"
		UI.toggle(page, "Auto Katakuri", "Kill Cake Prince; chests after, if server > 4h", false, function(s) M.setKatakuri(s, label) end)

		local info = UI.page("Info")
		UI.section(info, "SERVER")
		local age = UI.stat(info, "Server age")
		Core.spawn(function()
			while true do
				local s = math.floor(serverAge())
				age.Text = ("%dh %02dm"):format(math.floor(s / 3600), math.floor(s % 3600 / 60))
				task.wait(10)
			end
		end)

		UI.toggle(UI.page("Config"), "White theme", "Switch between black and white", false, function(s) UI.setLight(s) end)

		Core.register("fruits", M)
		return M
	end

	return M
end

genv.__BF_EXTRAS = createExtras()

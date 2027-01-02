-- @module port @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành port-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

local function createPort()
	-- Port: features carried over from CuongHub that BF-v3 did not have.
	-- Shop, Utility (fly / no clip / speed / jump / anti AFK / auto haki + race), ESP, Misc (codes, server hop,
	-- teams, graphics), Travel (world travel, portals, NPCs), player teleport / spectate.
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local Lighting = game:GetService("Lighting")
	local TeleportService = game:GetService("TeleportService")
	local HttpService = game:GetService("HttpService")
	local CollectionService = game:GetService("CollectionService")
	local StarterGui = game:GetService("StarterGui")
	local UIS = game:GetService("UserInputService")
	local LP = Players.LocalPlayer

	local M = { _gen = {}, _on = {}, flySpeed = 50, speedValue = 50, jumpValue = 100 }

	local PID = game.PlaceId
	local SEA = ((PID == 2753915549 or PID == 85211729168715) and 1)
		or ((PID == 4442272183 or PID == 79091703265657) and 2)
		or ((PID == 7449423635 or PID == 100117331123089) and 3) or 0

	local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
	local function humanoid() local ch = LP.Character; return ch and ch:FindFirstChildOfClass("Humanoid") end
	local function remote(name)
		local r = RS:FindFirstChild("Remotes")
		return r and r:FindFirstChild(name)
	end
	local function commF(...)
		local r = remote("CommF_")
		if not r then return nil end
		local args = table.pack(...)
		local ok, res = pcall(function() return r:InvokeServer(table.unpack(args, 1, args.n)) end)
		if ok then return res end
	end
	local function commE(...)
		local r = remote("CommE")
		if not r then return end
		local args = table.pack(...)
		pcall(function() r:FireServer(table.unpack(args, 1, args.n)) end)
	end

	-- one background loop per key; turning it off (or on again) retires the older loop
	local function setLoop(key, on, interval, fn)
		M._gen[key] = (M._gen[key] or 0) + 1
		M._on[key] = on and true or false
		if not on then return end
		local gen = M._gen[key]
		M._core.spawn(function()
			while M._on[key] and M._gen[key] == gen do
				pcall(fn)
				task.wait(interval)
			end
		end)
	end

	local function notify(t) if M._ui then M._ui.notify(t) end end

	-- ===================== SHOP =====================
	-- { label, remote args... } : every entry fires CommF_:InvokeServer(args)
	local SHOP = {
		{ "ABILITIES", {
			{ "Buso", "BuyHaki", "Buso" }, { "Geppo", "BuyHaki", "Geppo" },
			{ "Soru", "BuyHaki", "Soru" }, { "Ken", "KenTalk", "Buy" },
		} },
		{ "VÕ V1", {
			{ "Black Leg", "BuyBlackLeg" }, { "Electro", "BuyElectro" }, { "Fishman Karate", "BuyFishmanKarate" },
			{ "Dragon Claw", "BlackbeardReward", "DragonClaw", "2" },
		} },
		{ "VÕ V2", {
			{ "Death Step", "BuyDeathStep" }, { "Sharkman Karate", "BuySharkmanKarate" },
			{ "Electric Claw", "BuyElectricClaw" }, { "Dragon Talon", "BuyDragonTalon" },
		} },
		{ "VÕ ĐẶC BIỆT", {
			{ "Superhuman", "BuySuperhuman" }, { "Godhuman", "BuyGodhuman" }, { "Sanguine Art", "BuySanguineArt" },
		} },
		{ "SWORDS", {
			{ "Cutlass", "BuyItem", "Cutlass" }, { "Katana", "BuyItem", "Katana" }, { "Iron Mace", "BuyItem", "Iron Mace" },
			{ "Duel Katana", "BuyItem", "Duel Katana" }, { "Triple Katana", "BuyItem", "Triple Katana" },
			{ "Pipe", "BuyItem", "Pipe" }, { "Dual-Headed Blade", "BuyItem", "Dual-Headed Blade" },
			{ "Bisento", "BuyItem", "Bisento" }, { "Soul Cane", "BuyItem", "Soul Cane" },
		} },
		{ "GUNS", {
			{ "Slingshot", "BuyItem", "Slingshot" }, { "Musket", "BuyItem", "Musket" },
			{ "Flintlock", "BuyItem", "Flintlock" }, { "Dual Flintlock", "BuyItem", "Dual Flintlock" },
			{ "Refined Flintlock", "BuyItem", "Refined Flintlock" }, { "Cannon", "BuyItem", "Cannon" },
			{ "Kabucha", "BlackbeardReward", "Slingshot", "2" }, { "Bizarre Rifle", "Ectoplasm", "Buy", 1 },
		} },
		{ "ACCESSORIES", {
			{ "Tomoe Ring", "BuyItem", "Tomoe Ring" }, { "Black Cape", "BuyItem", "Black Cape" },
			{ "Swordsman Hat", "BuyItem", "Swordsman Hat" }, { "Ghoul Mask", "Ectoplasm", "Buy", 2 },
		} },
		{ "STATS / RACE", {
			{ "Refund Stats", "BlackbeardReward", "Refund", "2" }, { "Reroll Race", "BlackbeardReward", "Reroll", "2" },
			{ "Ghoul Race", "Ectoplasm", "Change", 4 }, { "Cyborg Race (2.5k fragments)", "CyborgTrainer", "Buy" },
		} },
		{ "SWORD DEALERS", {
			{ "True Triple Katana", "MysteriousMan", "2" }, { "Buso colors", "ColorsDealer", "2" },
		} },
	}

	local function comma(n)
		local t = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
		return (t:gsub("^,", ""))
	end

	-- Khung shop thật là PlayerGui.FruitShopAndDealer.Shop (ScreenGui riêng, không nằm trong Main).
	-- Danh sách bên trong do game vẽ lúc mở, nên thử gọi hàm mở của game trước.
	-- NPC bán trái gọi DialoguesList.Library.openFruitShop("FruitDealer") -> FruitShop:Open
	local function openFruitShop()
		local ok, err = pcall(function() require(RS.Controllers.UI.FruitShop):Open("FruitDealer") end)
		if ok then return end
		M._core.info("[shop]", "FruitShop:Open", tostring(err))
		local ok2, err2 = pcall(function() require(RS.DialoguesList.Library).openFruitShop("FruitDealer") end)
		if ok2 then return end
		M._core.info("[shop]", "Library.openFruitShop", tostring(err2))
		notify("Không mở được shop, xem tab Logs")
	end

	-- giống lựa chọn "Random Fruit" ở NPC Zioles
	local function openGacha()
		local ok, err = pcall(function()
			local rf = RS.Modules.Net["RF/GachaNetworkRF"]
			local info = rf:InvokeServer({ Context = "Check", BoxName = "ZiolesGacha", SpokeNPC = "Blox Fruit Gacha" })
			if info.Level.RequirementMet == false then notify("Cần level " .. tostring(info.Level.Value)) return end
			require(RS.Controllers.UI.GachaWindow):Open("ZiolesGacha", { Name = "Money", Value = info.Price.Value })
		end)
		if not ok then
			M._core.info("[shop]", "GachaWindow:Open", tostring(err))
			notify("Không mở được khung quay, xem tab Logs")
		end
	end

	local function stockText(list)
		local sale = {}
		for _, f in pairs(list) do
			if type(f) == "table" and f.OnSale then sale[#sale + 1] = f end
		end
		table.sort(sale, function(a, b) return (a.Price or 0) < (b.Price or 0) end)
		local lines = {}
		for _, f in ipairs(sale) do
			local name = tostring(f.Name):match("^(.-)%-") or tostring(f.Name)
			lines[#lines + 1] = ("%s  -  $%s"):format(name, comma(f.Price or 0))
		end
		return #lines > 0 and table.concat(lines, "\n") or "Không có trái nào đang bán"
	end

	local function buildFruitStock(UI, page)
		UI.section(page, "SHOP TRÁI")
		UI.button(page, "Mở khung shop bán trái", "Hiện cửa hàng trái của game", openFruitShop)
		UI.button(page, "Mở khung quay trái", "Gacha của Zioles", openGacha)
		local timer = UI.stat(page, "Dealer thường làm mới sau")
		UI.section(page, "DEALER THƯỜNG")
		local normal = UI.output(page)
		UI.section(page, "DEALER MIRAGE")
		local mirage = UI.output(page)
		normal.Text, mirage.Text = "Đang tải...", "Đang tải..."
		local busy, failedAt = false, nil
		local function refresh()
			if busy then return end
			busy, failedAt = true, nil
			task.spawn(function()
				local r = remote("CommF_")
				-- false = kho dealer thường, true = kho thứ hai (Mirage). Gọi không tham số thì server báo lỗi.
				for _, pair in ipairs({ { false, normal }, { true, mirage } }) do
					local list
					local ok, err = pcall(function() list = r:InvokeServer("GetFruits", pair[1]) end)
					if type(list) == "table" then
						pair[2].Text = stockText(list)
					else
						pair[2].Text = "Không đọc được kho trái, tự thử lại sau 15s\n" .. (ok and ("game trả về: " .. typeof(list)) or tostring(err))
						failedAt = os.clock()
					end
				end
				busy = false
			end)
		end
		M._core.spawn(function()
			local last
			while true do
				local now = os.time()   -- UTC epoch: the dealer restocks at 00/04/08/12/16/20 UTC
				local left = 14400 - now % 14400
				local slot = math.floor(now / 7200)   -- đọc lại mỗi 2 giờ
				timer.Text = ("%dh %02dm %02ds"):format(math.floor(left / 3600), math.floor(left % 3600 / 60), left % 60)
				if slot ~= last and (not last or now % 7200 >= 5) then last = slot; refresh()
				elseif failedAt and os.clock() - failedAt > 15 then refresh() end
				task.wait(1)
			end
		end)
	end

	-- { kind, price and requirement }
	local INFO = {
		["Buso"] = { "MUA", "25,000$" },
		["Geppo"] = { "MUA", "10,000$" },
		["Soru"] = { "MUA", "100,000$" },
		["Ken"] = { "NHIỆM VỤ", "750,000$ · lv 300, hạ Saber Expert" },
		["Black Leg"] = { "MUA", "150,000$" },
		["Electro"] = { "MUA", "500,000$" },
		["Fishman Karate"] = { "MUA", "750,000$" },
		["Dragon Claw"] = { "MUA", "1,500F" },
		["Death Step"] = { "NHIỆM VỤ", "2.5M$+5,000F · Black Leg 400, Library Key" },
		["Sharkman Karate"] = { "NHIỆM VỤ", "2.5M$+5,000F · Fishman 400, Water Key" },
		["Electric Claw"] = { "NHIỆM VỤ", "3M$+5,000F · Electro 400, đua tới Mansion" },
		["Dragon Talon"] = { "NHIỆM VỤ", "3M$+5,000F · D.Claw 400, Fire Essence" },
		["Superhuman"] = { "MUA", "3M$ · 4 võ V1 đạt 300" },
		["Godhuman"] = { "NHIỆM VỤ", "5M$+5,000F · 5 võ 400, nguyên liệu" },
		["Sanguine Art"] = { "NHIỆM VỤ", "5M$+5,000F · Leviathan Heart, nguyên liệu" },
		["Cutlass"] = { "MUA", "1,000$" },
		["Katana"] = { "MUA", "1,000$" },
		["Iron Mace"] = { "MUA", "25,000$" },
		["Duel Katana"] = { "MUA", "12,000$" },
		["Triple Katana"] = { "MUA", "60,000$" },
		["Pipe"] = { "MUA", "100,000$" },
		["Dual-Headed Blade"] = { "MUA", "400,000$" },
		["Bisento"] = { "MUA", "1,000,000$" },
		["Soul Cane"] = { "NHIỆM VỤ", "750,000$ · bí mật Magma Village" },
		["Slingshot"] = { "MUA", "5,000$" },
		["Musket"] = { "MUA", "8,000$" },
		["Flintlock"] = { "MUA", "10,500$" },
		["Dual Flintlock"] = { "MUA", "giá: xem ở NPC" },
		["Refined Flintlock"] = { "MUA", "65,000$" },
		["Cannon"] = { "MUA", "100,000$" },
		["Kabucha"] = { "MUA", "1,500F" },
		["Bizarre Rifle"] = { "MUA", "250 Ectoplasm" },
		["Tomoe Ring"] = { "MUA", "500,000$" },
		["Black Cape"] = { "MUA", "50,000$" },
		["Swordsman Hat"] = { "MUA", "150,000$" },
		["Ghoul Mask"] = { "MUA", "50 Ectoplasm" },
		["Refund Stats"] = { "MUA", "2,500F" },
		["Reroll Race"] = { "MUA", "3,000F" },
		["Ghoul Race"] = { "NHIỆM VỤ", "100 Ectoplasm + Hellfire Torch" },
		["Cyborg Race (2.5k fragments)"] = { "NHIỆM VỤ", "2,500F · cần Core Brain" },
		["True Triple Katana"] = { "NHIỆM VỤ", "2M$ · 3 kiếm huyền thoại đạt 300" },
		["Buso colors"] = { "MUA", "giá tuỳ màu" },
	}

	local function buildShop(UI, page)
		buildFruitStock(UI, page)
		for _, group in ipairs(SHOP) do
			UI.section(page, group[1])
			for _, item in ipairs(group[2]) do
				local args = {}
				for i = 2, #item do args[#args + 1] = item[i] end
				local info = INFO[item[1]] or { "MUA", "xem giá ở NPC" }
				UI.button(page, item[1] .. "  [" .. info[1] .. "]", info[2], function()
					local res = commF(table.unpack(args))
					notify(("Buy %s: %s"):format(item[1], res ~= nil and tostring(res) or "sent"))
				end)
			end
		end
		UI.section(page, "LEGENDARY SWORD DEALER")
		UI.button(page, "Legendary Sword  [MUA]", "2M$ mỗi thanh · chỉ khi dealer xuất hiện", function()
			for _, n in ipairs({ "1", "2", "3" }) do commF("LegendarySwordDealer", n) end
			notify("Legendary Sword dealer: sent")
		end)
	end

	-- ===================== TRAVEL =====================
	local PORTALS = {
		["Sky"] = Vector3.new(-7894, 5547, -380),
		["UnderWater"] = Vector3.new(61163, 11, 1819),
		["SwanRoom"] = Vector3.new(2285, 15, 905),
		["Cursed Ship"] = Vector3.new(923, 126, 32852),
		["Castle On The Sea"] = Vector3.new(-5097.93164, 316.447021, -3142.66602),
		["Mansion Cafe"] = Vector3.new(-12471.1699, 374.94024, -7551.6777),
		["Hydra Teleport"] = Vector3.new(5643.4526, 1013.0859, -340.51025),
		["Canvendish Room"] = Vector3.new(5314.5464, 22.56222, -127.06755),
		["Temple of Time"] = Vector3.new(28310.0234, 14895.1123, 109.456741),
	}
	local PORTAL_BY_SEA = {
		[1] = { "Sky", "UnderWater" },
		[2] = { "SwanRoom", "Cursed Ship" },
		[3] = { "Castle On The Sea", "Mansion Cafe", "Hydra Teleport", "Canvendish Room", "Temple of Time" },
	}

	local function npcFolder()
		local f = workspace:FindFirstChild("NPCs")
		if f and #f:GetChildren() > 0 then return f end
		return RS:FindFirstChild("NPCs")
	end
	local function npcNames()
		local names, f = {}, npcFolder()
		if f then for _, n in ipairs(f:GetChildren()) do names[#names + 1] = n.Name end end
		table.sort(names)
		if #names == 0 then names = { "(none)" } end
		return names
	end
	local function npcPos(name)
		local f = npcFolder()
		local n = f and f:FindFirstChild(name)
		if not n then return nil end
		local ok, cf = pcall(function() return n:GetPivot() end)
		return ok and cf.Position or nil
	end

	local function buildTravel(UI, page)
		local tp = M._core.modules.teleport
		UI.section(page, "WORLD TRAVEL")
		UI.button(page, "Travel East Blue (Sea 1)", "TravelMain", function() commF("TravelMain") end)
		UI.button(page, "Travel Dressrosa (Sea 2)", "TravelDressrosa", function() commF("TravelDressrosa") end)
		UI.button(page, "Travel Zou (Sea 3)", "TravelZou", function() commF("TravelZou") end)

		UI.section(page, "PORTALS")
		local plist = PORTAL_BY_SEA[SEA]
		if not plist then
			plist = {}
			for k in pairs(PORTALS) do plist[#plist + 1] = k end
			table.sort(plist)
		end
		local pdd = UI.dropdown(page, "Portal", "Entrance to use (this sea)", plist, function(_) end)
		UI.button(page, "Use portal", "requestEntrance to the selected portal", function()
			local p = PORTALS[pdd.Get()]
			if p then commF("requestEntrance", p) end
		end)

		UI.section(page, "NPCS")
		local ndd = UI.dropdown(page, "NPC", "NPC to fly to", npcNames(), function(_) end)
		M._npcToggle = UI.toggle(page, "Fly to NPC", "Fly to the selected NPC and stop there", false, function(on)
			setLoop("npc", on, 0.6, function()
				local p = npcPos(ndd.Get())
				local h = hrp()
				if not (p and h) then return end
				if (h.Position - p).Magnitude > 12 then
					tp.go(p + Vector3.new(0, 3, 0))
				else
					tp.cancel()
					M._on.npc = false
					task.defer(function() if M._npcToggle then M._npcToggle.Set(false) end end)
				end
			end)
		end)
	end

	-- ===================== PLAYERS (teleport / spectate by name) =====================
	local function findPlayer(txt)
		txt = (txt or ""):lower()
		if txt == "" then return nil end
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LP and (p.Name:lower():sub(1, #txt) == txt or p.DisplayName:lower():sub(1, #txt) == txt) then return p end
		end
	end

	local function buildPlayers(UI, page)
		UI.section(page, "SELECTED PLAYER")
		local box = UI.textbox(page, "Player name (start of name)...")
		UI.button(page, "Fly to player", "Fly to the player typed above", function()
			local p = findPlayer(box.Text)
			local hr = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			if hr then M._core.modules.teleport.go(hr.Position + Vector3.new(0, 3, 0)) else notify("Player not found") end
		end)
		UI.toggle(page, "Spectate player", "Camera follows the player typed above", false, function(on)
			local cam = workspace.CurrentCamera
			if not cam then return end
			if on then
				local p = findPlayer(box.Text)
				local hm = p and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
				if hm then cam.CameraSubject = hm else notify("Player not found") end
			else
				local own = humanoid()
				if own then cam.CameraSubject = own end
			end
		end)
		UI.toggle(page, "Auto enable PvP", "Keeps PvP switched on", false, function(on)
			setLoop("pvp", on, 5, function() commF("EnablePvp") end)
		end)
	end

	-- ===================== UTILITY =====================
	function M.setFly(on)
		if M._flyConn then M._flyConn:Disconnect(); M._flyConn = nil end
		if M._flyBV then M._flyBV:Destroy(); M._flyBV = nil end
		if not on then return end
		M._flyConn = RunService.Heartbeat:Connect(function()
			local h, hm, cam = hrp(), humanoid(), workspace.CurrentCamera
			if not (h and hm and cam) then return end
			if not (M._flyBV and M._flyBV.Parent) then
				local bv = Instance.new("BodyVelocity")
				bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
				bv.Velocity = Vector3.zero
				bv.Parent = h
				M._flyBV = bv
			end
			local dir = hm.MoveDirection
			if dir.Magnitude > 0 then
				local look = cam.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if flat.Magnitude > 0 then
					dir = dir + Vector3.new(0, look.Y * dir:Dot(flat.Unit), 0)
				end
			end
			if UIS:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
			if UIS:IsKeyDown(Enum.KeyCode.LeftShift) then dir = dir - Vector3.new(0, 1, 0) end
			M._flyBV.Velocity = (dir.Magnitude > 0) and (dir.Unit * M.flySpeed) or Vector3.zero
		end)
		M._core.track(M._flyConn)
	end

	function M.setNoClip(on)
		if M._clipConn then M._clipConn:Disconnect(); M._clipConn = nil end
		if not on then return end
		M._clipConn = RunService.Stepped:Connect(function()
			local ch = LP.Character
			if not ch then return end
			for _, p in ipairs(ch:GetDescendants()) do
				if p:IsA("BasePart") then p.CanCollide = false end
			end
		end)
		M._core.track(M._clipConn)
	end

	function M.setAntiAfk(on)
		if M._afkConn then M._afkConn:Disconnect(); M._afkConn = nil end
		if not on then return end
		local VU = game:GetService("VirtualUser")
		M._afkConn = LP.Idled:Connect(function()
			pcall(function() VU:CaptureController(); VU:ClickButton2(Vector2.new()) end)
		end)
		M._core.track(M._afkConn)
	end

	function M.setSpeed(on)
		local hm = humanoid()
		if on and hm and not M._origSpeed then M._origSpeed = hm.WalkSpeed end
		setLoop("speed", on, 0.2, function()
			local h = humanoid()
			if h then h.WalkSpeed = M.speedValue end
		end)
		if not on and hm and M._origSpeed then hm.WalkSpeed = M._origSpeed; M._origSpeed = nil end
	end

	function M.setJump(on)
		local hm = humanoid()
		if on and hm and not M._origJump then M._origJump = hm.JumpPower end
		setLoop("jump", on, 0.2, function()
			local h = humanoid()
			if h then h.UseJumpPower = true; h.JumpPower = M.jumpValue end
		end)
		if not on and hm and M._origJump then hm.JumpPower = M._origJump; M._origJump = nil end
	end

	local function removeVfx(names)
		local eff = RS:FindFirstChild("Effect")
		local box = eff and eff:FindFirstChild("Container")
		if not box then return end
		for _, n in ipairs(names) do
			local o = box:FindFirstChild(n)
			if o then o:Destroy() end
		end
	end

	local function buildUtility(UI, page)
		local combat = M._core.modules.combat

		UI.section(page, "MOVEMENT")
		UI.toggle(page, "Fly", "WASD / thumbstick follows the camera; Space up, Shift down", false, function(on) M.setFly(on) end)
		UI.slider(page, "Fly speed", "Studs per second", 10, 200, M.flySpeed, function(v) M.flySpeed = v end)
		UI.toggle(page, "No clip", "Walk through walls", false, function(on) M.setNoClip(on) end)
		UI.toggle(page, "Custom speed", "Force the walk speed below", false, function(on) M.setSpeed(on) end)
		UI.slider(page, "Walk speed", "Used by Custom speed", 16, 300, M.speedValue, function(v) M.speedValue = v end)
		UI.toggle(page, "Custom jump", "Force the jump power below", false, function(on) M.setJump(on) end)
		UI.slider(page, "Jump power", "Used by Custom jump", 50, 400, M.jumpValue, function(v) M.jumpValue = v end)

		local page = UI.page("Haki")
		UI.section(page, "HAKI / RACE")
		UI.toggle(page, "Auto Observation (Ken)", "Keeps Observation haki on", false, function(on)
			setLoop("ken", on, 1, function() commE("Ken", true) end)
		end)
		UI.toggle(page, "Auto Race V3", "Activates the race ability every 30 s", false, function(on)
			setLoop("v3", on, 30, function() commE("ActivateAbility") end)
		end)
		UI.toggle(page, "Auto Race V4", "Presses Y when the race energy bar is full", false, function(on)
			setLoop("v4", on, 0.5, function()
				local ch = LP.Character
				local e = ch and ch:FindFirstChild("RaceEnergy")
				if e and e.Value == 1 and combat and combat.pressKey then combat.pressKey("Y") end
			end)
		end)
		UI.toggle(page, "Auto set spawn point", "Re-sets the spawn point every 30 s", false, function(on)
			setLoop("spawn", on, 30, function() commF("SetSpawnPoint") end)
		end)

		M.setAntiAfk(true)   -- always on, no button

		local page = UI.page("Effects")
		UI.section(page, "EFFECTS")
		UI.toggle(page, "Remove hit effects", "Deletes slash/hit effects (until you rejoin)", false, function(on)
			setLoop("vfxhit", on, 2, function() removeVfx({ "SlashHit", "CurvedRing", "SwordSlash", "SlashTail" }) end)
		end)
		UI.toggle(page, "Remove death effects", "Deletes death and respawn effects (until you rejoin)", false, function(on)
			setLoop("vfxdeath", on, 2, function() removeVfx({ "Death", "Respawn" }) end)
		end)
	end

	-- ===================== ESP =====================
	local espFolder
	local function ensureFolder()
		if espFolder and espFolder.Parent then return espFolder end
		espFolder = Instance.new("Folder")
		espFolder.Name = "BF_ESP"
		espFolder.Parent = LP:WaitForChild("PlayerGui")
		return espFolder
	end

	local partCache = setmetatable({}, { __mode = "k" })
	local function partOf(o)
		if o:IsA("BasePart") then return o end
		local c = partCache[o]
		if c and c.Parent then return c end
		c = o:FindFirstChild("Handle") or o:FindFirstChildWhichIsA("BasePart", true)
		partCache[o] = c
		return c
	end

	local CATS = {
		Player = { color = Color3.fromRGB(255, 90, 90), scan = function()
			local l = {}
			for _, p in ipairs(Players:GetPlayers()) do
				local hr = p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if hr then l[#l + 1] = { obj = p.Character, part = hr, text = p.Name } end
			end
			return l
		end },
		Chest = { color = Color3.fromRGB(255, 215, 0), scan = function()
			local l = {}
			for _, o in ipairs(CollectionService:GetTagged("_ChestTagged")) do
				local pt = partOf(o)
				if pt and pt.CanTouch and not (o:GetAttribute("IsDisabled") or pt:GetAttribute("IsDisabled")) then l[#l + 1] = { obj = o, part = pt, text = "Chest" } end
			end
			return l
		end },
		Berry = { color = Color3.fromRGB(200, 120, 255), scan = function()
			local l = {}
			for _, o in ipairs(CollectionService:GetTagged("BerryBush")) do
				local pt = partOf(o)
				local names = {}
				for _, v in pairs(o:GetAttributes()) do
					if type(v) == "string" then names[#names + 1] = v end
				end
				if pt and #names > 0 then l[#l + 1] = { obj = o, part = pt, text = table.concat(names, ", ") } end
			end
			return l
		end },
		Fruit = { color = Color3.fromRGB(80, 255, 140), scan = function()
			local l = {}
			for _, o in ipairs(workspace:GetChildren()) do
				if (o:IsA("Tool") or o:IsA("Model")) and o.Name:find("Fruit") then
					local pt = partOf(o)
					if pt then l[#l + 1] = { obj = o, part = pt, text = o.Name } end
				end
			end
			return l
		end },
		Flower = { color = Color3.fromRGB(255, 130, 200), scan = function()
			local l = {}
			for _, n in ipairs({ "Flower1", "Flower2", "Flower3" }) do
				local o = workspace:FindFirstChild(n)
				if o and o:IsA("BasePart") and o.Transparency < 1 then l[#l + 1] = { obj = o, part = o, text = n } end
			end
			return l
		end },
		Island = { color = Color3.fromRGB(120, 200, 255), scan = function()
			local l = {}
			local map = workspace:FindFirstChild("Map")
			if map then
				for _, o in ipairs(map:GetChildren()) do
					if o:IsA("Model") or o:IsA("BasePart") then
						local pt = partOf(o)
						if pt then l[#l + 1] = { obj = o, part = pt, text = o.Name } end
					end
				end
			end
			return l
		end },
	}
	for _, c in pairs(CATS) do c.gui = {} end

	local function clearCat(cat)
		for obj, e in pairs(cat.gui) do e.gui:Destroy(); cat.gui[obj] = nil end
	end

	local function refreshCat(cat)
		local seen, h = {}, hrp()
		for _, e in ipairs(cat.scan()) do
			seen[e.obj] = true
			local g = cat.gui[e.obj]
			if not (g and g.gui.Parent) then
				local b = Instance.new("BillboardGui")
				b.Name = "esp"
				b.AlwaysOnTop = true
				b.Size = UDim2.fromOffset(140, 22)
				b.StudsOffset = Vector3.new(0, 3, 0)
				b.Adornee = e.part
				local t = Instance.new("TextLabel")
				t.BackgroundTransparency = 1
				t.Size = UDim2.fromScale(1, 1)
				t.Font = Enum.Font.GothamBold
				t.TextSize = 13
				t.TextColor3 = cat.color
				t.TextStrokeTransparency = 0.4
				t.Parent = b
				b.Parent = ensureFolder()
				g = { gui = b, lbl = t }
				cat.gui[e.obj] = g
			end
			local d = h and math.floor((h.Position - e.part.Position).Magnitude) or 0
			g.gui.Adornee = e.part
			g.lbl.Text = e.text .. " [" .. d .. "]"
		end
		for obj, g in pairs(cat.gui) do
			if not seen[obj] then g.gui:Destroy(); cat.gui[obj] = nil end
		end
	end

	function M.setEsp(name, on)
		local cat = CATS[name]
		if not cat then return end
		setLoop("esp_" .. name, on, 1, function() refreshCat(cat) end)
		if not on then clearCat(cat) end
	end

	local function buildEsp(UI, page)
		UI.section(page, "WORLD ESP")
		local desc = {
			Player = "Name and distance of other players", Chest = "Chests", Berry = "Berry bushes",
			Fruit = "Fruits lying on the ground", Flower = "Alucard flowers", Island = "Island names",
		}
		for _, name in ipairs({ "Player", "Chest", "Fruit", "Berry", "Flower", "Island" }) do
			UI.toggle(page, "ESP " .. name, desc[name], false, function(on) M.setEsp(name, on) end)
		end
	end

	-- ===================== MISC =====================
	local CODES = {
		"LIGHTNINGABUSE", "1LOSTADMIN", "ADMINFIGHT", "GIFTING_HOURS", "NOMOREHACK", "BANEXPLOIT", "WildDares",
		"BossBuild", "GetPranked", "EARN_FRUITS", "SUB2GAMERROBOT_RESET1", "KITT_RESET", "Bignews", "CHANDLER",
		"Fudd10", "fudd10_v2", "Sub2UncleKizaru", "FIGHT4FRUIT", "kittgaming", "TRIPLEABUSE", "Sub2CaptainMaui",
		"Sub2Fer999", "Enyu_is_Pro", "Magicbus", "JCWK", "Starcodeheo", "Bluxxy", "SUB2GAMERROBOT_EXP1",
		"Sub2NoobMaster123", "Sub2Daigrock", "Axiore", "TantaiGaming", "StrawHatMaine", "Sub2OfficialNoobie",
		"TheGreatAce", "JULYUPDATE_RESET", "ADMINHACKED", "SEATROLLING", "24NOADMIN", "ADMIN_TROLL", "NEWTROLL",
		"SECRET_ADMIN", "staffbattle", "NOEXPLOIT", "NOOB2ADMIN", "CODESLIDE", "fruitconcepts", "krazydares",
	}

	local function redeemAll()
		local r = remote("Redeem")
		if not r then notify("Redeem remote not found"); return end
		M._core.spawn(function()
			for _, c in ipairs(CODES) do
				pcall(function()
					if r:IsA("RemoteFunction") then r:InvokeServer(c) else r:FireServer(c) end
				end)
				task.wait(0.1)
			end
			notify("Codes sent (" .. #CODES .. ")")
		end)
	end

	local function listServers(cursor)
		local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s")
			:format(game.PlaceId, cursor and ("&cursor=" .. cursor) or "")
		local ok, body = pcall(function() return game:HttpGet(url) end)
		if not ok then return nil end
		local ok2, data = pcall(function() return HttpService:JSONDecode(body) end)
		return ok2 and data or nil
	end

	-- mode: "random" | "lowest" (fewest players) | "ping" (best ping)
	local function hop(mode)
		notify("Searching servers...")
		M._core.spawn(function()
			local pool, cursor, pages = {}, nil, 0
			repeat
				local data = listServers(cursor)
				if not (data and data.data) then break end
				for _, s in ipairs(data.data) do
					if s.id ~= game.JobId and s.playing and s.maxPlayers and s.playing < s.maxPlayers then
						pool[#pool + 1] = s
					end
				end
				cursor = data.nextPageCursor
				pages = pages + 1
			until not cursor or pages >= 3
			if #pool == 0 then notify("No server found"); return end
			local best
			if mode == "random" then
				best = pool[math.random(1, #pool)]
			else
				for _, s in ipairs(pool) do
					if not best then best = s
					elseif mode == "lowest" and s.playing < best.playing then best = s
					elseif mode == "ping" and (s.ping or math.huge) < (best.ping or math.huge) then best = s end
				end
			end
			notify(("Hopping (%d players)"):format(best.playing))
			pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, best.id, LP) end)
		end)
	end

	local function fullBright(on)
		if on then
			if not M._lightBackup then
				M._lightBackup = {
					Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd,
					GlobalShadows = Lighting.GlobalShadows, Ambient = Lighting.Ambient,
				}
			end
			setLoop("bright", true, 1, function()
				Lighting.Brightness = 2
				Lighting.ClockTime = 14
				Lighting.FogEnd = 100000
				Lighting.GlobalShadows = false
				Lighting.Ambient = Color3.fromRGB(178, 178, 178)
			end)
		else
			setLoop("bright", false, 1, function() end)
			if M._lightBackup then
				for k, v in pairs(M._lightBackup) do pcall(function() Lighting[k] = v end) end
				M._lightBackup = nil
			end
		end
	end

	local function fastMode()
		M._core.spawn(function()
			local n = 0
			for _, o in ipairs(workspace:GetDescendants()) do
				if o:IsA("BasePart") and not o:IsA("Terrain") then
					pcall(function() o.Material = Enum.Material.Plastic; o.Reflectance = 0 end)
				end
				n = n + 1
				if n % 400 == 0 then task.wait() end
			end
			notify("Fast mode applied")
		end)
	end

	local function lowCpu()
		local terrain = workspace:FindFirstChildOfClass("Terrain")
		if terrain then
			terrain.WaterWaveSize, terrain.WaterWaveSpeed = 0, 0
			terrain.WaterReflectance, terrain.WaterTransparency = 0, 0
		end
		Lighting.GlobalShadows = false
		pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
		for _, o in ipairs(Lighting:GetChildren()) do
			if o:IsA("PostEffect") or o:IsA("Atmosphere") or o:IsA("Sky") then o.Parent = nil end
		end
		notify("Low CPU settings applied")
	end

	local function removeFog()
		for _, n in ipairs({ "BaseAtmosphere", "LightingLayers", "SeaTerrorCC", "Atmosphere" }) do
			local o = Lighting:FindFirstChild(n)
			if o then o:Destroy() end
		end
		Lighting.FogEnd = 100000
		notify("Fog / lighting layers removed")
	end

	local function buildMisc(UI, page)
		UI.section(page, "ACCOUNT")
		UI.button(page, "Redeem all codes", "Sends every known code (expired ones are ignored)", redeemAll)
		UI.button(page, "Set Pirates team", "SetTeam Pirates", function() commF("SetTeam", "Pirates") end)
		UI.button(page, "Set Marines team", "SetTeam Marines", function() commF("SetTeam", "Marines") end)
		UI.button(page, "Open title selection", "getTitles", function() commF("getTitles", true) end)
		UI.button(page, "Open awakening expert", "Shows the awakening window", function()
			pcall(function() LP.PlayerGui.Main.AwakeningToggler.Visible = true end)
		end)
		local hdd = UI.dropdown(page, "Haki color stage", "ChangeBusoStage value", { "0", "1", "2" }, function(_) end)
		UI.button(page, "Apply haki color stage", "Sends the selected stage", function()
			commF("ChangeBusoStage", tonumber(hdd.Get()) or 0)
		end)

		UI.section(page, "SERVER")
		UI.button(page, "Rejoin server", "Teleport back into this place", function()
			pcall(function() TeleportService:Teleport(game.PlaceId, LP) end)
		end)
		UI.button(page, "Hop to a random server", "Not full, not this one", function() hop("random") end)
		UI.button(page, "Hop to fewest players", "Looks at the first 300 servers", function() hop("lowest") end)
		UI.button(page, "Hop to best ping", "Looks at the first 300 servers", function() hop("ping") end)
		local jobBox = UI.textbox(page, "Job ID...")
		UI.button(page, "Teleport to Job ID", "Join the server typed above", function()
			if jobBox.Text == "" then notify("Type a Job ID first"); return end
			pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, jobBox.Text, LP) end)
		end)
		UI.button(page, "Copy this Job ID", "Copies the current server id", function()
			if setclipboard then setclipboard(tostring(game.JobId)); notify("Job ID copied") else notify("No clipboard in this executor") end
		end)

		UI.section(page, "INTERFACE")
		UI.toggle(page, "Hide chat", "Turns the chat window off", false, function(on)
			pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, not on) end)
		end)
		UI.toggle(page, "Hide leaderboard", "Turns the player list off", false, function(on)
			pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, not on) end)
		end)

		UI.section(page, "GRAPHICS")
		UI.toggle(page, "Full bright", "Bright, no fog, no shadows", false, fullBright)
		UI.slider(page, "Clock time", "Hour of day, used by Lock clock", 0, 24, 14, function(v) M.clock = v end)
		UI.toggle(page, "Lock clock", "Keep the time of day fixed", false, function(on)
			setLoop("clock", on, 1, function() Lighting.ClockTime = M.clock or 14 end)
		end)
		UI.button(page, "Remove fog / sky layers", "Deletes atmosphere and sea fog layers", removeFog)
		UI.button(page, "Fast mode", "Plastic material on every part (reduces lag)", fastMode)
		UI.button(page, "Low CPU", "Lower quality, no shadows, no post effects", lowCpu)

	end

	-- ===================== lifecycle =====================
	function M.stop()
		for k in pairs(M._on) do M._on[k] = false end
		for k in pairs(M._gen) do M._gen[k] = (M._gen[k] or 0) + 1 end
		M.setFly(false)
		M.setNoClip(false)
		M.setAntiAfk(false)
		for _, c in pairs(CATS) do clearCat(c) end
		if espFolder then pcall(function() espFolder:Destroy() end); espFolder = nil end
		if M._lightBackup then
			for k, v in pairs(M._lightBackup) do pcall(function() Lighting[k] = v end) end
			M._lightBackup = nil
		end
		local hm = humanoid()
		if hm and M._origSpeed then hm.WalkSpeed = M._origSpeed end
		if hm and M._origJump then hm.JumpPower = M._origJump end
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI
		buildShop(UI, UI.page("Shop"))
		buildUtility(UI, UI.page("Movement"))
		buildEsp(UI, UI.page("ESP"))
		buildMisc(UI, UI.page("Misc"))
		buildTravel(UI, UI.page("Teleport"))
		buildPlayers(UI, UI.page("PVP"))
		Core.register("port", M)
		Core.info("port module loaded (sea " .. SEA .. ")")
		return M
	end

	return M
end

genv.__BF_PORT = createPort()

-- CuongHub Addon (chạy SAU KHI script CuongHub gốc đã hiện menu)
local L_1_ = getgenv().CuongHub_L1
if not L_1_ then
	warn("[Addon] Chưa thấy CuongHub_L1: hãy chạy CuongHub_Base.lua trước, đợi menu hiện rồi mới chạy file này")
	return
end
do
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local StarterGui = game:GetService("StarterGui")
	local lp = Players.LocalPlayer
	local misc = L_1_[93]["Misc"]
	local settings = L_1_[93]["Settings"]
	local quests = L_1_[93]["Quests"]
	local shop = L_1_[93]["Shop"]

	local function notify(title, text)
		pcall(function()
			StarterGui:SetCore("SendNotification", {Title = title, Text = text, Duration = 5})
		end)
	end
	-- mỗi mục chạy riêng, mục nào lỗi chỉ in cảnh báo, không làm hỏng mục khác
	local function section(id, fn)
		local ok, err = pcall(fn)
		if not ok then warn("[Addon] mục " .. id .. " lỗi: " .. tostring(err)) end
	end
	-- 1) Lock Level: tự thoát game khi đạt level đã chọn
	section(1, function()
		misc:AddSection("Level Lock")
		local lockLevel, lockLevelValue = false, 2550
		misc:AddToggle({Name = "Lock Level", Description = "Tự thoát game khi đạt level đã chọn", Default = false, Callback = function(v)
			lockLevel = v
		end})
		misc:AddSlider({Name = "Lock Level At", Min = 1, Max = 2800, Default = 2550, Increment = 1, Callback = function(v)
			lockLevelValue = v
		end})
		task.spawn(function()
			while task.wait(0.5) do
				if lockLevel then
					pcall(function()
						if lp.Data.Level.Value >= lockLevelValue then
							lp:Kick("Lock Level: đã đạt level " .. tostring(lockLevelValue))
						end
					end)
				end
			end
		end)
	end)

	-- 2) Màn hình treo (tắt render 3D để đỡ nặng máy khi treo)
	section(2, function()
		misc:AddToggle({Name = "White Screen", Description = "Tắt render 3D để giảm tải khi treo máy", Default = false, Callback = function(v)
			pcall(function() RunService:Set3dRenderingEnabled(not v) end)
		end})
	end)

	-- 3) Infinity Geppo (cần executor có getgc / getupvalues / setupvalue)
	section(3, function()
		local infGeppo = false
		local geppoScript, geppoHooks = nil, {}
		misc:AddToggle({Name = "Infinity Geppo", Description = "Cần executor hỗ trợ getgc/getupvalues/setupvalue", Default = false, Callback = function(v)
			infGeppo = v
			if v and not (getgc and getupvalues and setupvalue and getfenv) then
				infGeppo = false
				notify("Infinity Geppo", "Executor không hỗ trợ getgc/getupvalues/setupvalue")
			end
		end})
		task.spawn(function()
			while task.wait(0.1) do
				if infGeppo then
					pcall(function()
						local char = lp.Character
						local geppo = char and char:FindFirstChild("Geppo")
						if not geppo then
							geppoScript = nil
							return
						end
						if geppoScript ~= geppo then
							geppoScript, geppoHooks = geppo, {}
							for _, f in next, getgc() do
								if typeof(f) == "function" then
									local ok, env = pcall(getfenv, f)
									if ok and type(env) == "table" and env.script == geppo then
										for i in next, getupvalues(f) do
											if tostring(i) == "9" then
												table.insert(geppoHooks, {f, i})
											end
										end
									end
								end
							end
						end
						for _, h in ipairs(geppoHooks) do
							setupvalue(h[1], h[2], 0)
						end
					end)
				end
			end
		end)
	end)

	-- 4) Tìm trăng tròn: tự đổi server cho tới khi gặp trăng 4/5 hoặc 5/5
	section(4, function()
		local FULL_MOON = {
			["http://www.roblox.com/asset/?id=9709149431"] = true,
			["http://www.roblox.com/asset/?id=9709149052"] = true,
		}
		local hopMoon = false
		misc:AddToggle({Name = "Find Full Moon (Hop Server)", Description = "Tự đổi server tới khi gặp trăng 4/5 hoặc 5/5", Default = false, Callback = function(v)
			hopMoon = v
		end})
		task.spawn(function()
			while task.wait(1) do
				if hopMoon then
					local ok, moon = pcall(Getmoon)
					if ok and moon then
						if FULL_MOON[moon] then
							hopMoon = false
							notify("Find Full Moon", "Đã gặp trăng tròn, dừng đổi server. Hãy tắt công tắc.")
						else
							notify("Find Full Moon", "Chưa có trăng tròn, đang đổi server...")
							Hop()
							task.wait(5)
						end
					end
				end
			end
		end)
	end)

	-- 5) Auto Vampire (Sea 2)
	section(5, function()
		quests:AddSection("Vampire")
		quests:AddToggle({Name = "Auto Vampire", Description = "Sea 2: farm Vampire", Default = false, Callback = function(v)
			_G["AutoVampire"] = v
		end})
		task.spawn(function()
			while task.wait(Sec) do
				if _G["AutoVampire"] and World2 then
					pcall(function()
						local mob = GetConnectionEnemies("Vampire")
						if mob then
							repeat
								task.wait()
								L_1_[4]["Kill"](mob, _G["AutoVampire"])
							until not _G["AutoVampire"] or not mob.Parent or mob.Humanoid.Health <= 0
						else
							_tp(CFrame.new(-6064.45459, 6.42848825, -1292.71606))
						end
					end)
				end
			end
		end)
	end)

	-- 6) Mastery: chọn % máu quái để dùng skill và chọn skill Z/X/C/V/F
	section(6, function()
		settings:AddSection("Mastery Skills")
		_G["MasKillAt"] = 70
		local masKeys = {Z = true, X = true, C = true, V = false, F = false}
		settings:AddSlider({Name = "Mastery: dùng skill khi máu quái <= (%)", Min = 1, Max = 100, Default = 70, Increment = 1, Callback = function(v)
			_G["MasKillAt"] = v
		end})
		for _, k in ipairs({"Z", "X", "C", "V", "F"}) do
			settings:AddToggle({Name = "Mastery Skill " .. k, Description = "", Default = masKeys[k], Callback = function(v)
				masKeys[k] = v
			end})
		end
		local function pressKey(k)
			vim1:SendKeyEvent(true, k, false, game)
			vim1:SendKeyEvent(false, k, false, game)
		end
		L_1_[4]["Mas"] = function(mob, flag)
			if not (mob and flag) then return end
			if not mob:GetAttribute("Locked") then
				mob:SetAttribute("Locked", mob.HumanoidRootPart.CFrame)
			end
			PosMon = (mob:GetAttribute("Locked")).Position
			BringEnemy()
			if mob.Humanoid.Health <= mob.Humanoid.MaxHealth * (_G["MasKillAt"] or 70) / 100 then
				_tp(mob.HumanoidRootPart.CFrame * CFrame.new(0, 20, 0))
				for _, k in ipairs({"Z", "X", "C", "V"}) do
					if masKeys[k] then Useskills("Blox Fruit", k) end
				end
				if masKeys.F then
					weaponSc("Blox Fruit")
					pressKey("F")
				end
			else
				weaponSc("Melee")
				_tp(mob.HumanoidRootPart.CFrame * CFrame.new(0, 30, 0))
			end
		end
		L_1_[4]["Masgun"] = function(mob, flag)
			if not (mob and flag) then return end
			if not mob:GetAttribute("Locked") then
				mob:SetAttribute("Locked", mob.HumanoidRootPart.CFrame)
			end
			PosMon = (mob:GetAttribute("Locked")).Position
			BringEnemy()
			if mob.Humanoid.Health <= mob.Humanoid.MaxHealth * (_G["MasKillAt"] or 70) / 100 then
				_tp(mob.HumanoidRootPart.CFrame * CFrame.new(0, 35, 8))
				if masKeys.Z then Useskills("Gun", "Z") end
				if masKeys.X then Useskills("Gun", "X") end
			else
				weaponSc("Melee")
				_tp(mob.HumanoidRootPart.CFrame * CFrame.new(0, 30, 0))
			end
		end
	end)

	-- 7) Nút mở nhanh giao diện + mua Pole V2
	section(7, function()
		misc:AddButton({Name = "Open Fruit Shop", Description = "", Callback = function()
			pcall(function()
				RS.Remotes.CommF_:InvokeServer("GetFruits")
				lp.PlayerGui.Main.FruitShop.Visible = true
			end)
		end})
		misc:AddButton({Name = "Open Color Haki Menu", Description = "", Callback = function()
			pcall(function() lp.PlayerGui.Main.Colors.Visible = true end)
		end})
		shop:AddButton({Name = "Buy Pole V2 (5,000 Fragments)", Description = "", Callback = function()
			pcall(function() RS.Remotes.CommF_:InvokeServer("ThunderGodTalk") end)
		end})
	end)

end

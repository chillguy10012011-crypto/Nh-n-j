-- @module coords @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành coords-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

local function createCoords()
	-- Coords: live position readout (copied as a Vector3 line) + a test level for the level farm.
	-- The assigned level only changes what the farm module believes your level is (farm.levelOverride):
	-- your real level is untouched and the Sea 2 / Sea 3 level checks still use the real one.
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = { maxLevel = 2700, step = 25, refresh = 0.15 }
	M.level, M.override = 1, false

	local function hrp()
		local ch = LP.Character
		return ch and ch:FindFirstChild("HumanoidRootPart")
	end

	function M.positionText()
		local h = hrp()
		if not h then return nil end
		local p = h.Position
		return ("Vector3.new(%.1f, %.1f, %.1f)"):format(p.X, p.Y, p.Z)
	end

	function M.copyPosition()
		local s = M.positionText()
		if not s then return false, "No character found" end
		local fn = setclipboard or toclipboard
		if not fn then return false, "Executor has no clipboard function" end
		local ok = pcall(fn, s)
		if ok and M._core then M._core.info("copied", s) end
		return ok, (not ok) and "Copy failed" or nil
	end

	function M.apply()
		local farm = M._core and M._core.modules.farm
		if farm then farm.levelOverride = M.override and M.level or nil end
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI
		local page = UI.page("Coords")
		if not page then return M end

		UI.section(page, "TEST LEVEL")
		UI.levelPicker(page, "Assigned level", "Drag, or tap the number to type", 1, M.config.maxLevel, M.level, M.config.step, function(v)
			M.level = v
			M.apply()
		end)
		UI.toggle(page, "Use assigned level", "Farm acts as if you are this level", false, function(on)
			M.override = on
			M.apply()
			Core.info("level override", on and ("ON " .. M.level) or "OFF")
			UI.notify(on and ("Farm level set to " .. M.level) or "Farm uses your real level")
		end)
		UI._controls["Coords/Use assigned level"] = nil   -- test tool: never restored from a saved config

		UI.section(page, "POSITION")
		local label = UI.copyBox(page, "CURRENT POSITION", M.copyPosition)
		label.Text = M.positionText() or "(no character)"
		local acc = 0
		Core.track(RunService.Heartbeat:Connect(function(dt)
			acc = acc + dt
			if acc < M.config.refresh then return end
			acc = 0
			if not page.Visible then return end
			label.Text = M.positionText() or "(no character)"
		end))

		-- ===== RANGE VIEW: see the bring range / scan range in the world, and which mobs fall outside =====
		-- Bring range = farm.config.bringRange, measured from the bring anchor (the spot mobs get stacked on).
		-- Scan range  = combat.config.range ("Attack range" in the Farm tab), measured from you.
		-- Every mob of the farmed type gets a tag: green = inside every shown range, red = outside (would be missed).
		local view = { bring = false, scan = false, marks = {}, balls = {} }
		local viewHost = (gethui and gethui()) or game:GetService("CoreGui")
		local GREEN, RED = Color3.fromRGB(90, 225, 120), Color3.fromRGB(255, 80, 80)

		local function getBall(key, color)
			local b = view.balls[key]
			if b and b.Parent then return b end
			b = Instance.new("Part")
			b.Name = "BF_Range_" .. key
			b.Shape = Enum.PartType.Ball
			b.Anchored, b.CanCollide, b.CanQuery, b.CanTouch, b.CastShadow = true, false, false, false, false
			b.Material = Enum.Material.ForceField
			b.Color, b.Transparency = color, 0.5
			b.Parent = workspace
			view.balls[key] = b
			return b
		end
		local function dropBall(key)
			local b = view.balls[key]
			if b then pcall(function() b:Destroy() end); view.balls[key] = nil end
		end
		local function dropMark(e)
			local m = view.marks[e]
			if m then pcall(function() m.bb:Destroy() end); view.marks[e] = nil end
		end
		local function dropAllMarks() for e in pairs(view.marks) do dropMark(e) end end
		local function makeMark(part)
			local bb = Instance.new("BillboardGui")
			bb.Adornee, bb.Size, bb.StudsOffset, bb.AlwaysOnTop = part, UDim2.fromOffset(120, 36), Vector3.new(0, 4, 0), true
			bb.Parent = viewHost
			local txt = Instance.new("TextLabel")
			txt.Size, txt.BackgroundTransparency = UDim2.fromScale(1, 1), 1
			txt.Font, txt.TextSize, txt.TextStrokeTransparency = Enum.Font.GothamBold, 13, 0.3
			txt.Parent = bb
			return { bb = bb, txt = txt, part = part }
		end
		local function clearView()
			dropBall("bring"); dropBall("scan"); dropAllMarks()
		end
		Core.onCleanup(clearView)

		UI.toggle(page, "Show bring range", "Orange sphere = where Bring mob pulls from", false, function(on)
			view.bring = on
			if not on then dropBall("bring") end
			pcall(M.viewStep)
		end)
		local lblBR = UI.stat(page, "Bring range")
		local lblBC = UI.stat(page, "Bring: in / out")
		UI.toggle(page, "Show scan range", "Cyan sphere = attack/scan radius around you", false, function(on)
			view.scan = on
			if not on then dropBall("scan") end
			pcall(M.viewStep)
		end)
		local lblSR = UI.stat(page, "Scan range")
		local lblSC = UI.stat(page, "Scan: in / out")
		UI._controls["Coords/Show bring range"] = nil   -- test tools: never restored from a saved config
		UI._controls["Coords/Show scan range"] = nil

		function M.viewStep()
			local farm, combat, h = Core.modules.farm, Core.modules.combat, hrp()
			if not (view.bring or view.scan) or not (h and farm and combat) then
				clearView()
				lblBR.Text, lblBC.Text, lblSR.Text, lblSC.Text = "", "", "", ""
				return
			end

			-- centres + radii
			local bringR = farm.pullRange and farm.pullRange() or farm.config.bringRange
			local scanR = combat.config.range
			local bc, bcName = h.Position, "you (no anchor)"
			if farm._anchor then
				bc, bcName = farm._anchor, "anchor"
			else
				local t = farm._target
				local tp = t and t.Parent and (t:FindFirstChild("HumanoidRootPart") or t.PrimaryPart)
				if tp then bc, bcName = tp.Position, "target (no anchor)" end
			end

			if view.bring then
				local b = getBall("bring", Color3.fromRGB(255, 150, 40))
				local d = math.min(2048, bringR * 2)
				b.Size, b.Position = Vector3.new(d, d, d), bc
				lblBR.Text = ("%d studs · %s"):format(bringR, bcName)
			else
				lblBR.Text, lblBC.Text = "", ""
			end
			if view.scan then
				local b = getBall("scan", Color3.fromRGB(60, 200, 255))
				local d = math.min(2048, scanR * 2)
				b.Size, b.Position = Vector3.new(d, d, d), h.Position
				lblSR.Text = ("%d studs · around you"):format(scanR)
			else
				lblSR.Text, lblSC.Text = "", ""
			end

			-- mobs: the farmed type when the farm knows it, otherwise every living enemy
			local folder = workspace:FindFirstChild("Enemies")
			local want = farm._mobName and farm._mobName ~= "*" and farm._mobName:lower()
			local cands = {}
			if folder then
				for _, e in ipairs(folder:GetChildren()) do
					if not want or farm.base(e.Name):lower() == want then
						local hum = e:FindFirstChildOfClass("Humanoid")
						local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
						if hum and hum.Health > 0 and part then
							cands[#cands + 1] = { e = e, part = part, dMe = (part.Position - h.Position).Magnitude, dB = (part.Position - bc).Magnitude }
						end
					end
				end
			end
			table.sort(cands, function(a, b) return a.dMe < b.dMe end)

			local bIn, bOut, sIn, sOut, keep = 0, 0, 0, 0, {}
			for i, c in ipairs(cands) do
				local inB, inS = c.dB <= bringR, c.dMe <= scanR
				if inB then bIn = bIn + 1 else bOut = bOut + 1 end
				if inS then sIn = sIn + 1 else sOut = sOut + 1 end
				if i <= 40 then   -- tag only the 40 nearest so the screen stays readable
					keep[c.e] = true
					local m = view.marks[c.e]
					if m and m.part ~= c.part then dropMark(c.e); m = nil end
					m = m or makeMark(c.part)
					view.marks[c.e] = m
					local lines, ok = {}, true
					if view.bring then
						lines[#lines + 1] = ("Bring %d%s"):format(math.floor(c.dB + 0.5), inB and "" or " OUT")
						ok = ok and inB
					end
					if view.scan then
						lines[#lines + 1] = ("Scan %d%s"):format(math.floor(c.dMe + 0.5), inS and "" or " OUT")
						ok = ok and inS
					end
					m.txt.Text = table.concat(lines, "\n")
					m.txt.TextColor3 = ok and GREEN or RED
				end
			end
			for e in pairs(view.marks) do if not keep[e] then dropMark(e) end end
			if view.bring then lblBC.Text = ("%d in / %d out"):format(bIn, bOut) end
			if view.scan then lblSC.Text = ("%d in / %d out"):format(sIn, sOut) end
		end

		local vacc = 0
		Core.track(RunService.Heartbeat:Connect(function(dt)
			if not (view.bring or view.scan) then return end
			vacc = vacc + dt
			if vacc < 0.2 then return end
			vacc = 0
			pcall(M.viewStep)
		end))

		-- the farm module is cached across reloads, so never leave a stale override behind
		Core.onCleanup(function()
			local farm = Core.modules.farm
			if farm then farm.levelOverride = nil end
		end)
		return M
	end

	return M
end

genv.__BF_COORDS = createCoords()

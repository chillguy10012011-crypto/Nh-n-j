-- @module gift @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành gift-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

local function createGift()
	-- Event: candy farm from Christmas gift boxes (hit the box, then gather and kill its mobs).
	-- Mob handling is shared with the level farm (Farm.huntClaim / huntStrike / pullMobs): ownership-aware
	-- pull, claim of far mobs, sync wait before hitting, stall detection.
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer
	local HEIGHT, BOX_DIST, BRING_RANGE, DELAY = 25, 4, 80, 0.12
	local LOW_HP, OK_HP = 0.5, 0.8
	local SPAWN_GRACE = 0.6   -- box broken and no mob seen at all: wait this long for its mobs, then next box
	local CLEAN_MAX = 20      -- max seconds on the mobs of one broken box; then they are rested and we move on
	local REST = 8            -- seconds a rested mob is left alone

	local M = {}
	local on, gen = false, 0
	local goal, look, anchor, label
	local skip = setmetatable({}, { __mode = "k" })

	local function status(t) if label then label.Text = t end end
	local function partOf(m)
		if m:IsA("BasePart") then return m end
		return m:FindFirstChild("Core") or m:FindFirstChild("HumanoidRootPart") or m:FindFirstChildWhichIsA("BasePart", true)
	end
	local function alivePart(m)
		local p, hum = m:FindFirstChild("HumanoidRootPart"), m:FindFirstChildOfClass("Humanoid")
		if m.Parent and p and hum and hum.Health > 0 then return p end
	end

	-- only boxes that still have their Core (a box without it is already broken)
	local function nextBox(folder, from)
		local best, bestD
		for _, m in ipairs(folder:GetChildren()) do
			local p = partOf(m)
			if p and m:FindFirstChild("Core") and (skip[m] or 0) < os.clock() then
				local d = (p.Position - from).Magnitude
				if not best or d < bestD then best, bestD = m, d end
			end
		end
		return best
	end

	-- alive mobs within BRING_RANGE of the box (mobs the level farm rested are left out)
	local function mobsAround(pos, farm)
		local list = {}
		local enemies = workspace:FindFirstChild("Enemies")
		for _, m in ipairs(enemies and enemies:GetChildren() or {}) do
			local p = alivePart(m)
			if p and not farm.isIgnored(m) and (p.Position - pos).Magnitude <= BRING_RANGE then
				list[#list + 1] = m
			end
		end
		return list
	end

	local function mobSet(list)
		local s = setmetatable({}, { __mode = "k" })
		for _, m in ipairs(list) do s[m] = true end
		return s
	end

	-- uses the hub's flight; true once close enough (Heartbeat then holds the position)
	local function flyTo(h, pos)
		goal = pos
		if (h.Position - pos).Magnitude <= 40 then return true end
		M._core.modules.teleport.go(pos)
		return false
	end

	local function run(myGen)
		local combat, farm, tp = M._core.modules.combat, M._core.modules.farm, M._core.modules.teleport
		combat.setupHitId()
		local box, spot, hits, startHits, lastProgress, brokenAt, healing, low, cleanSince, sawMobs

		-- leave this box: skip it for a while and forget the mob state of the camp
		local function finishBox()
			if box then skip[box] = os.clock() + 30 end
			box, spot, anchor = nil, nil, nil
			brokenAt, cleanSince, sawMobs = nil, nil, nil
			farm.resetCamp()
		end

		while on and gen == myGen do
			task.wait(DELAY)
			local char = LP.Character
			local h = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local folder = workspace:FindFirstChild("ChristmasGiftBoxes")
			if not (h and hum and hum.Health > 0 and folder) or farm._farmOn or farm._bossOn or farm._nearestOn then
				box, spot, anchor, goal = nil, nil, nil, nil
				status(folder and "Waiting (other farm on?)" or "No gift boxes here")
				continue
			end
			farm.equipWeapon("Melee")

			if not spot then
				box = nextBox(folder, h.Position)
				if not box or not partOf(box) then anchor, goal = nil, nil; status("No box, waiting"); continue end
				spot = partOf(box).Position
				hits = box:GetAttribute("GiftBoxHits")
				startHits, low, lastProgress, brokenAt, anchor = hits, false, nil, nil, nil
				cleanSince, sawMobs = nil, nil
			end

			local hp = hum.Health / hum.MaxHealth
			if hp < LOW_HP then healing = true elseif hp > OK_HP then healing = false end
			if healing then
				anchor, look, lastProgress = nil, nil, nil
				farm.resetCamp()
				flyTo(h, spot + Vector3.new(0, 70, 0))
				status("Healing...")
				continue
			end

			local core = box and box.Parent and box:FindFirstChild("Core")
			if core and box:GetAttribute("GiftBoxHits") ~= hits then
				hits, lastProgress = box:GetAttribute("GiftBoxHits"), os.clock()
			end
			if core and box:GetAttribute("GiftBoxState") ~= "Idle" and lastProgress and os.clock() - lastProgress > 3 then
				skip[box], core = os.clock() + 30, nil
			end

			local mobs = mobsAround(spot, farm)
			local center = low and spot - Vector3.new(0, 0, HEIGHT) or spot

			-- box broken: only its mobs are left. No mob -> next box at once (short grace for late spawns).
			if not core then
				brokenAt = brokenAt or os.clock()
				if #mobs > 0 then
					if not sawMobs then
						sawMobs = true
						if M._core then M._core.info("gift: first mob after break", ("%.2fs"):format(os.clock() - brokenAt)) end
					end
					cleanSince = cleanSince or os.clock()
					if os.clock() - cleanSince > CLEAN_MAX then
						for _, m in ipairs(mobs) do farm._rest[m] = os.clock() + REST end
						if M._core then M._core.warn("gift: mobs rested", #mobs) end
						finishBox()
						continue
					end
					-- mobs that are not ours / far away: fly to them one by one and carry them over (like the level farm)
					if farm.huntClaim(mobs, center, combat, tp) then
						anchor, look, goal = nil, nil, farm._hold
						status("Claiming mobs: " .. #mobs)
						continue
					end
				elseif sawMobs or os.clock() - brokenAt > SPAWN_GRACE then
					finishBox()
					continue
				end
			end

			-- hit from above first; after 4 s without a hit, come down next to the box
			if core and lastProgress and hits == startHits and os.clock() - lastProgress > 4 then low = true end
			look = low and spot or nil
			center = low and spot - Vector3.new(0, 0, HEIGHT) or spot
			if not flyTo(h, low and spot + Vector3.new(0, 0, BOX_DIST) or spot + Vector3.new(0, HEIGHT, 0)) then continue end
			lastProgress = lastProgress or os.clock()

			-- Heartbeat pulls these onto the anchor (farm.pullMobs); strike hits the synced ones
			anchor = center
			farm._campSet = mobSet(mobs)

			local lid = core and box:FindFirstChild("GiftBox")
			lid = lid and lid:FindFirstChild("BoxLid")
			local net = RS:FindFirstChild("Modules") and RS.Modules:FindFirstChild("Net")
			local Attack = net and net:FindFirstChild("RE/RegisterAttack")
			local Hit = net and net:FindFirstChild("RE/RegisterHit")
			if lid and Attack and Hit then
				Attack:FireServer(0.4, 1)
				Hit:FireServer(lid)
			end
			farm.huntStrike(mobs, combat)
			status("Hits: " .. tostring(hits) .. " | Mobs: " .. #mobs)

			if core then
				brokenAt, cleanSince, sawMobs = nil, nil, nil
				if os.clock() - lastProgress > 15 then finishBox() end
			end
		end
	end

	function M.set(v)
		on = v and true or false
		gen = gen + 1
		goal, anchor, look = nil, nil, nil
		local farm = M._core and M._core.modules.farm
		if farm and not (farm._farmOn or farm._bossOn or farm._nearestOn) then
			farm._anchor = nil
			farm.resetCamp()
		end
		if not on then
			if M._core then M._core.modules.teleport.abort() end
			status("Off")
			return
		end
		local myGen = gen
		M._core.spawn(run, myGen)
	end
	function M.isOn() return on end
	function M.stop() if on then M.set(false) end end

	function M.init(Core, UI)
		M._core = Core
		local page = UI.page("Gift")
		UI.toggle(page, "Gift box farm", "Farm candy from gift boxes (turn other farms off)", false, function(s) M.set(s) end)
		label = UI.stat(page, "Status")
		status("Off")
		Core.track(RunService.Heartbeat:Connect(function()
			if not on then return end
			local farm = Core.modules.farm
			local h = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
			if farm and farm.pullMobs and h and not (farm._farmOn or farm._bossOn or farm._nearestOn) then
				farm._anchor = anchor
				farm.boostSim()
				farm.pullMobs(h)
			end
			if not (h and goal) then return end
			if (h.Position - goal).Magnitude <= 40 then
				Core.modules.teleport.cancel()
				h.AssemblyLinearVelocity = Vector3.zero
				h.CFrame = look and CFrame.lookAt(goal, look) or CFrame.new(goal)
			end
		end))
		Core.register("gift", M)
	end

	return M
end

genv.__BF_GIFT = createGift()

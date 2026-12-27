-- Gift box farm (test). Nut ON/OFF o giua mep tren man hinh. Chay lai script se tat ban cu.
local SPEED, HEIGHT, DELAY = 150, 25, 0.12
local LOW_HP, OK_HP = 0.5, 0.8 -- mau < 50% thi bay len hoi mau
local BOX_DIST = 4 -- dung canh hop bao nhieu stud

local genv = (getgenv and getgenv()) or _G
if genv.GiftTestStop then genv.GiftTestStop() end

local LP = game:GetService("Players").LocalPlayer
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Net = game:GetService("ReplicatedStorage").Modules.Net
local Attack, Hit = Net["RE/RegisterAttack"], Net["RE/RegisterHit"]

local Enemies = workspace:WaitForChild("Enemies")
local boxMobs = {} -- quai dang bi gom

local anchor = nil -- cho gom quai
local BRING_RANGE = 80
local look, recent = nil, {} -- huong nhin; cac remote game vua goi
local alive, on, hitId, tween, goal, combo = true, false, nil, nil, nil, 0

-- lay hitId that tu don danh cua game (hay tu danh 1 cai sau khi chay script)
if hookmetamethod and getnamecallmethod and checkcaller and newcclosure then
	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		if alive and not checkcaller() and (method == "FireServer" or method == "InvokeServer") then
			if self == Hit and select(4, ...) ~= nil then hitId = select(4, ...) end
			record(self, method, ...)
		end
		return old(self, ...)
	end))
end

local NOISE = { Location = true, DelayedRequestFunction = true }
local function record(remote, method, ...)
	if on or NOISE[remote.Name] then return end
	recent[#recent + 1] = { remote, method, { ... } }
	if #recent > 15 then table.remove(recent, 1) end
end

-- bat ca lenh goi kieu remote.FireServer(remote, ...) ma __namecall khong thay
if hookfunction and newcclosure and checkcaller then
	for _, class in ipairs({ "RemoteEvent", "UnreliableRemoteEvent" }) do
		pcall(function()
			local old
			old = hookfunction(Instance.new(class).FireServer, newcclosure(function(self, ...)
				if alive and not checkcaller() then record(self, "FireServer(direct)", ...) end
				return old(self, ...)
			end))
		end)
	end
end

local gui = Instance.new("ScreenGui")
gui.ResetOnSpawn = false
gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")
local btn = Instance.new("TextButton", gui)
btn.Size, btn.Position = UDim2.fromOffset(130, 40), UDim2.new(0.5, -65, 0, 10)
btn.Text = "Gift farm: OFF"

local function stopTween() if tween then tween:Cancel(); tween = nil end end

btn.MouseButton1Click:Connect(function()
	on = not on
	btn.Text = "Gift farm: " .. (on and "ON" or "OFF")
	if not on then stopTween(); goal, anchor = nil, nil end
end)

local function partOf(m)
	if m:IsA("BasePart") then return m end
	return m:FindFirstChild("Core") or m:FindFirstChild("HumanoidRootPart") or m:FindFirstChildWhichIsA("BasePart", true)
end


local function bring()
	if setsimulationradius then pcall(setsimulationradius, 1e9, 1e9) end
	if sethiddenproperty then pcall(sethiddenproperty, LP, "SimulationRadius", 1e9) end
	for m in pairs(boxMobs) do
		local p, hum = m:FindFirstChild("HumanoidRootPart"), m:FindFirstChildOfClass("Humanoid")
		if m.Parent and p and hum and hum.Health > 0 and (p.Position - anchor).Magnitude <= BRING_RANGE then
			local mine = true
			if isnetworkowner then pcall(function() mine = isnetworkowner(p) end) end
			if mine then
				p.CanCollide = false
				p.CFrame = CFrame.new(anchor)
				p.AssemblyLinearVelocity = Vector3.zero
			end
		end
	end
end

local conn = RunService.Heartbeat:Connect(function()
	if on and anchor then bring() end
	local h = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
	if not (on and h and goal) then return end
	h.AssemblyLinearVelocity = Vector3.zero
	if (h.Position - goal).Magnitude <= 40 then
		stopTween()
		h.CFrame = look and CFrame.lookAt(goal, look) or CFrame.new(goal)
	end
end)

-- khi TU DANH TAY (farm OFF) ma GiftBoxHits tang: copy cac remote game vua goi
local function show(v)
	if typeof(v) == "Instance" then return v:GetFullName() end
	if type(v) ~= "table" then return tostring(v) end
	local t = {}
	for k, x in pairs(v) do t[#t + 1] = tostring(k) .. "=" .. (typeof(x) == "Instance" and x:GetFullName() or tostring(x)) end
	return "{" .. table.concat(t, ", ") .. "}"
end

local watching = {}
local function watch(box)
	watching[#watching + 1] = box:GetAttributeChangedSignal("GiftBoxHits"):Connect(function()
		local msg = "GiftBoxHits=" .. tostring(box:GetAttribute("GiftBoxHits")) .. " State=" .. tostring(box:GetAttribute("GiftBoxState"))
		if not on then
			for _, c in ipairs(recent) do
				local args = {}
				for i = 1, #c[3] do args[i] = show(c[3][i]) end
				msg = msg .. "\n" .. c[1]:GetFullName() .. ":" .. c[2] .. "(" .. table.concat(args, ", ") .. ")"
			end
			if setclipboard then pcall(setclipboard, msg) end
		end
		print(msg)
	end)
end
local boxFolder = workspace:WaitForChild("ChristmasGiftBoxes")
for _, b in ipairs(boxFolder:GetChildren()) do watch(b) end
watching[#watching + 1] = boxFolder.ChildAdded:Connect(watch)

-- phong khi hop mo bang cham / bam / prompt thay vi danh
local function interact(box, h)
	for _, d in ipairs(box:GetDescendants()) do
		if d:IsA("ProximityPrompt") and fireproximityprompt then pcall(fireproximityprompt, d)
		elseif d:IsA("ClickDetector") and fireclickdetector then pcall(fireclickdetector, d)
		elseif d:IsA("TouchTransmitter") and firetouchinterest then
			pcall(firetouchinterest, h, d.Parent, 0)
			pcall(firetouchinterest, h, d.Parent, 1)
		end
	end
end

genv.GiftTestStop = function()
	for _, c in ipairs(watching) do c:Disconnect() end
	alive, on = false, false
	stopTween()
	conn:Disconnect()
	gui:Destroy()
end

local skip = setmetatable({}, { __mode = "k" })

local function nextBox(folder, from)
	local best, bestD
	for _, m in ipairs(folder:GetChildren()) do
		local p = partOf(m)
		if p and (skip[m] or 0) < os.clock() then
			local d = (p.Position - from).Magnitude
			if not best or d < bestD then best, bestD = m, d end
		end
	end
	return best
end

local function mobsAround(pos)
	local list = {}
	for _, m in ipairs(Enemies:GetChildren()) do
		local p, hum = m:FindFirstChild("HumanoidRootPart"), m:FindFirstChildOfClass("Humanoid")
		if p and hum and hum.Health > 0 and (p.Position - pos).Magnitude <= BRING_RANGE then
			boxMobs[m] = true
			list[#list + 1] = p
		end
	end
	return list
end

local function flyTo(h, pos)
	goal = pos
	local dist = (h.Position - pos).Magnitude
	if dist <= 40 then return true end
	if not tween or tween.PlaybackState ~= Enum.PlaybackState.Playing then
		tween = TweenService:Create(h, TweenInfo.new(dist / SPEED, Enum.EasingStyle.Linear), { CFrame = CFrame.new(pos) })
		tween:Play()
	end
	return false
end

task.spawn(function()
	-- box = hop dang lam; spot = vi tri cua no (van giu sau khi hop vo de danh quai)
	local box, spot, hits, lastProgress, brokenAt, healing, low, startHits
	while alive do
		task.wait(DELAY)
		local char = LP.Character
		local h = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local folder = workspace:FindFirstChild("ChristmasGiftBoxes")
		if not (on and h and hum and hum.Health > 0 and folder) then
			box, spot, anchor = nil, nil, nil
			continue
		end
		local tool = char:FindFirstChildOfClass("Tool")
		if not tool then
			for _, t in ipairs(LP.Backpack:GetChildren()) do
				if t:IsA("Tool") and t.ToolTip == "Melee" then hum:EquipTool(t); break end
			end
		end

		if not spot then -- 1) chon hop
			box = nextBox(folder, h.Position)
			if not box then anchor, goal = nil, nil; continue end
			spot = partOf(box).Position
			hits, lastProgress, brokenAt, anchor = box:GetAttribute("GiftBoxHits"), nil, nil, nil
			startHits, low = hits, false
		end

		local hp = hum.Health / hum.MaxHealth
		if hp < LOW_HP then healing = true elseif hp > OK_HP then healing = false end
		if healing then
			anchor, look, lastProgress = nil, nil, nil
			flyTo(h, spot + Vector3.new(0, 70, 0))
			btn.Text = "ON | Hoi mau..."
			continue
		end

		local core = box and box.Parent and box:FindFirstChild("Core")
		if core and box:GetAttribute("GiftBoxHits") ~= hits then
			hits, lastProgress = box:GetAttribute("GiftBoxHits"), os.clock()
		end
		-- hop coi nhu xong: bien mat, hoac het Idle va khong nhan them hit
		if core and box:GetAttribute("GiftBoxState") ~= "Idle" and lastProgress and os.clock() - lastProgress > 3 then
			skip[box], core = os.clock() + 30, nil
		end

		-- 2) bay len tren hop 25 stud; neu tren cao khong an don thi xuong canh hop
		-- thu danh tu tren cao truoc; 4s khong tang hit thi moi xuong canh hop
		if core and lastProgress and hits == startHits and os.clock() - lastProgress > 4 then low = true end
		local pos = low and spot + Vector3.new(0, 0, BOX_DIST) or spot + Vector3.new(0, HEIGHT, 0)
		look = low and spot or nil
		if not flyTo(h, pos) then continue end
		lastProgress = lastProgress or os.clock()

		-- 3) gom quai xuong duoi (xuong gan hop thi day quai ra xa)
		local mobs = mobsAround(spot)
		anchor = low and spot - Vector3.new(0, 0, HEIGHT) or spot

		-- 4) danh quai + hop cung luc
		local targets = {}
		for _, p in ipairs(mobs) do
			if (p.Position - anchor).Magnitude <= 10 then targets[#targets + 1] = p end
		end
		if core then -- giong lenh bat duoc khi danh tay: RegisterHit(BoxLid)
			local gift = box:FindFirstChild("GiftBox")
			local lid = gift and gift:FindFirstChild("BoxLid")
			if lid then
				combo = combo % 4 + 1
				Attack:FireServer(0.4, combo)
				Hit:FireServer(lid)
			end
		end
		if #targets > 0 or (core and low) then
			combo = combo % 4 + 1
			Attack:FireServer(0.4, combo)
			for _, p in ipairs(targets) do Hit:FireServer(p, {}, nil, hitId) end
			if tool then tool:Activate() end
		end
		if low and core then interact(box, h) end
		btn.Text = "ON | Hits: " .. tostring(hits) .. " | Quai: " .. #mobs

		-- 5) chuyen hop
		if core then
			brokenAt = nil
			if os.clock() - lastProgress > 15 then
				skip[box], spot, anchor = os.clock() + 30, nil, nil
			end
		else
			brokenAt = brokenAt or os.clock()
			if #mobs == 0 and os.clock() - brokenAt > 2.5 then -- cho quai trong hop kip sinh ra
				if box then skip[box] = os.clock() + 30 end
				box, spot, anchor = nil, nil, nil
			end
		end
	end
end)

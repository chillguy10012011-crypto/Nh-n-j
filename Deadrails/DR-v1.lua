-- DR-v1: Dead Rails hub (auto bond, loot, fuel, aura, aimbot, ESP)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local LP = Players.LocalPlayer

local G = (getgenv and getgenv()) or _G
if G.DRHub then G.DRHub.stop() end
local Hub = { alive = true, on = {}, conns = {} }
G.DRHub = Hub

local AURA_RANGE, AIM_RANGE = 18, 200
local FRIENDLY = { "horse", "unicorn", "shopkeeper", "merchant", "doctor", "sheriff" }
local FUEL = { "coal", "wood", "barrel", "book", "chair", "newspaper", "zombie", "walker", "runner" }

local function has(list, name)
	name = name:lower()
	for _, w in ipairs(list) do if name:find(w, 1, true) then return true end end
	return false
end
local function root()
	local c = LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function partOf(m)
	if m:IsA("BasePart") then return m end
	return m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
end
-- remotes are looked up by name, so a moved folder does not break the script
local cache = {}
local function remote(name)
	local r = cache[name]
	if r and r.Parent then return r end
	r = RS:FindFirstChild(name, true)
	cache[name] = r
	if not r then warn("DR: khong thay remote " .. name) end
	return r
end
local function items()
	local f = workspace:FindFirstChild("RuntimeItems")
	return f and f:GetChildren() or {}
end

-- NPC list, refreshed once per second (players are never targets)
local mobs = {}
local function scanMobs()
	local list = {}
	for _, h in ipairs(workspace:GetDescendants()) do
		if h:IsA("Humanoid") and h.Health > 0 then
			local m = h.Parent
			if m and not Players:GetPlayerFromCharacter(m) and not has(FRIENDLY, m.Name) then
				list[#list + 1] = m
			end
		end
	end
	mobs = list
end
local function nearestMob(range)
	local r, best, bestD = root(), nil, range
	if not r then return end
	for _, m in ipairs(mobs) do
		local h, p = m:FindFirstChildOfClass("Humanoid"), partOf(m)
		if h and h.Health > 0 and p then
			local d = (p.Position - r.Position).Magnitude
			if d < bestD then best, bestD = m, d end
		end
	end
	return best
end

-- drag an item to a position (used by loot and fuel)
local function dragTo(item, pos)
	local start, stop = remote("RequestStartDrag"), remote("RequestStopDrag")
	local r, p = root(), partOf(item)
	if not (start and stop and r and p) then return end
	local back = r.CFrame
	r.CFrame = CFrame.new(p.Position + Vector3.new(0, 4, 0))
	task.wait(0.25)
	start:FireServer(item)
	task.wait(0.15)
	r.CFrame = back
	if item:IsA("Model") then item:PivotTo(CFrame.new(pos)) else item.CFrame = CFrame.new(pos) end
	task.wait(0.25)
	stop:FireServer()
end

local function loop(key, delay, fn)
	task.spawn(function()
		while Hub.alive do
			if Hub.on[key] then
				local ok, err = pcall(fn)
				if not ok then warn("DR " .. key .. ": " .. tostring(err)) end
			end
			task.wait(delay)
		end
	end)
end

-- one "mover" loop: bond, loot and fuel all move the character, so they must take turns
local tried = setmetatable({}, { __mode = "k" })
local function ready(item) return os.clock() > (tried[item] or 0) end

local function bondStep()
	local act, r = remote("C_ActivateObject"), root()
	if not (act and r) then return false end
	for _, v in ipairs(items()) do
		local p = v.Name:find("Bond") and not v.Name:find("Bond.+Bag") and partOf(v)
		if p and ready(v) then
			tried[v] = os.clock() + 5
			r.CFrame = CFrame.new(p.Position + Vector3.new(0, 3, 0))
			task.wait(0.3)
			act:FireServer(v)
			task.wait(0.2)
			return true
		end
	end
	return false
end

local function fuelStep()
	local zone = workspace:FindFirstChild("FuelZone", true)
	local zp = zone and partOf(zone)
	if not zp then return false end
	for _, v in ipairs(items()) do
		local p = partOf(v)
		if p and ready(v) and (v:GetAttribute("Fuel") or has(FUEL, v.Name))
			and (p.Position - zp.Position).Magnitude > 10 and (p.Position - zp.Position).Magnitude < 250 then
			local h = v:FindFirstChildOfClass("Humanoid")
			if not h or h.Health <= 0 then
				tried[v] = os.clock() + 15
				dragTo(v, zp.Position + Vector3.new(0, 3, 0))
				return true
			end
		end
	end
	return false
end

local lootSpot -- set when auto loot is switched on: stand where you want the pile
local function lootStep()
	if not lootSpot then return false end
	for _, v in ipairs(items()) do
		local p = partOf(v)
		if p and ready(v) and not v:FindFirstChildOfClass("Humanoid") and not v.Name:find("Bond")
			and (p.Position - lootSpot).Magnitude > 15 and (p.Position - lootSpot).Magnitude < 150 then
			tried[v] = os.clock() + 30
			dragTo(v, lootSpot + Vector3.new(0, 3, 0))
			return true
		end
	end
	return false
end

task.spawn(function()
	while Hub.alive do
		local ok, err = pcall(function()
			if Hub.on.bond and bondStep() then return end
			if Hub.on.fuel and fuelStep() then return end
			if Hub.on.loot then lootStep() end
		end)
		if not ok then warn("DR move: " .. tostring(err)) end
		task.wait(0.2)
	end
end)

task.spawn(function()
	while Hub.alive do
		if Hub.on.aura or Hub.on.aim or Hub.on.esp then pcall(scanMobs) end
		task.wait(1)
	end
end)

-- kill aura: melee weapon in hand
loop("aura", 0.15, function()
	local m, r = nearestMob(AURA_RANGE), root()
	local tool = LP.Character and LP.Character:FindFirstChildOfClass("Tool")
	if not (m and r and tool) then return end
	local swing = tool:FindFirstChild("SwingEvent")
	if swing then swing:FireServer((partOf(m).Position - r.Position).Unit) else tool:Activate() end
end)

-- aimbot: turns the camera to the nearest NPC, you fire
table.insert(Hub.conns, Run.RenderStepped:Connect(function()
	if not Hub.on.aim then return end
	local m = nearestMob(AIM_RANGE)
	local p = m and (m:FindFirstChild("Head") or partOf(m))
	local cam = workspace.CurrentCamera
	if p then cam.CFrame = CFrame.lookAt(cam.CFrame.Position, p.Position) end
end))

-- ESP
local marks = {}
local function clearEsp()
	for o, g in pairs(marks) do g:Destroy(); marks[o] = nil end
end
local function mark(o, color)
	local p = partOf(o)
	if not p then return end
	local g = marks[o]
	if not g then
		g = Instance.new("BillboardGui")
		g.AlwaysOnTop, g.Size, g.Adornee = true, UDim2.fromOffset(140, 18), p
		local t = Instance.new("TextLabel", g)
		t.Size, t.BackgroundTransparency, t.TextColor3 = UDim2.fromScale(1, 1), 1, color
		t.TextSize, t.Font, t.TextStrokeTransparency = 12, Enum.Font.GothamBold, 0.3
		g.Parent = p
		marks[o] = g
	end
	local r = root()
	if r then g.TextLabel.Text = o.Name .. " [" .. math.floor((p.Position - r.Position).Magnitude) .. "]" end
end
loop("esp", 1, function()
	for o, g in pairs(marks) do
		local h = o:FindFirstChildOfClass("Humanoid")
		if not o.Parent or (h and h.Health <= 0) then g:Destroy(); marks[o] = nil end
	end
	for _, v in ipairs(items()) do
		if not v:FindFirstChildOfClass("Humanoid") then
			mark(v, v.Name:find("Bond") and Color3.fromRGB(255, 215, 0) or Color3.fromRGB(120, 220, 255))
		end
	end
	for _, m in ipairs(mobs) do mark(m, Color3.fromRGB(255, 80, 80)) end
end)

-- UI
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn = "DRHub", false
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")
local panel = Instance.new("Frame", gui)
panel.Position, panel.Size = UDim2.new(0, 10, 0.2, 0), UDim2.fromOffset(170, 0)
panel.AutomaticSize, panel.BackgroundColor3 = Enum.AutomaticSize.Y, Color3.fromRGB(25, 27, 35)
Instance.new("UIListLayout", panel).Padding = UDim.new(0, 3)

local function button(text, onClick)
	local b = Instance.new("TextButton", panel)
	b.Size, b.Text, b.TextSize = UDim2.new(1, 0, 0, 28), text, 13
	b.Font, b.TextColor3 = Enum.Font.GothamBold, Color3.new(1, 1, 1)
	b.BackgroundColor3 = Color3.fromRGB(50, 54, 68)
	b.MouseButton1Click:Connect(function() onClick(b) end)
	return b
end
local function toggle(label, key, changed)
	button(label .. ": OFF", function(b)
		Hub.on[key] = not Hub.on[key]
		b.Text = label .. (Hub.on[key] and ": ON" or ": OFF")
		b.BackgroundColor3 = Hub.on[key] and Color3.fromRGB(40, 140, 80) or Color3.fromRGB(50, 54, 68)
		if changed then changed(Hub.on[key]) end
	end)
end

button("DR Hub (an/hien)", function(title)
	for _, c in ipairs(panel:GetChildren()) do
		if c:IsA("TextButton") and c ~= title then c.Visible = not c.Visible end
	end
end)
toggle("Auto Bond", "bond")
toggle("Gom do", "loot", function(s) local r = root(); lootSpot = s and r and r.Position or nil end)
toggle("Tiep nhien lieu", "fuel")
toggle("Kill aura", "aura")
toggle("Aimbot", "aim")
toggle("ESP", "esp", function(s) if not s then clearEsp() end end)
button("In thong tin (F9)", function()
	for _, n in ipairs({ "C_ActivateObject", "RequestStartDrag", "RequestStopDrag" }) do
		local r = remote(n)
		print("DR remote", n, r and r:GetFullName() or "KHONG THAY")
	end
	local seen = {}
	for _, v in ipairs(items()) do
		if not seen[v.Name] then seen[v.Name] = true; print("DR item", v.Name) end
	end
	local z = workspace:FindFirstChild("FuelZone", true)
	print("DR FuelZone", z and z:GetFullName() or "KHONG THAY")
end)

function Hub.stop()
	Hub.alive, Hub.on = false, {}
	for _, c in ipairs(Hub.conns) do c:Disconnect() end
	clearEsp()
	gui:Destroy()
end

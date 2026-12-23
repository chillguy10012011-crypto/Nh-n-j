--[[ Explorer + Properties + Respy + Log  (chạy bằng executor Roblox) ]]
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TS = game:GetService("TweenService")
local HS = game:GetService("HttpService")
local GuiService = game:GetService("GuiService")
local LogService = game:GetService("LogService")
local lp = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G

if env.__ES_CLEANUP then pcall(env.__ES_CLEANUP) end
local conns, alive = {}, true
local function conn(c) conns[#conns + 1] = c return c end

local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local GRAY, PANEL, FIELD = Color3.fromRGB(150, 150, 150), Color3.fromRGB(14, 14, 14), Color3.fromRGB(30, 30, 30)
local FONT, FONTB, CODE = Enum.Font.Gotham, Enum.Font.GothamMedium, Enum.Font.Code
local LEFT = Enum.TextXAlignment.Left

---------------------------------------------------------------- LOG
local logLines, logAddUI = {}, nil
local function log(kind, msg)
	local line = string.format("[%s] [%s] %s", os.date("%H:%M:%S"), kind:upper(), tostring(msg))
	logLines[#logLines + 1] = { kind, line }
	if #logLines > 600 then table.remove(logLines, 1) end
	if logAddUI then task.defer(logAddUI, kind, line) end
end
local function safe(f, ...)
	local ok, e = pcall(f, ...)
	if not ok then log("error", e) end
end

---------------------------------------------------------------- UI HELPERS
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function style(o, radius, stroke)
	if radius then new("UICorner", { CornerRadius = UDim.new(0, radius) }, o) end
	if stroke then new("UIStroke", { Color = WHITE, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o) end
end
local function esc(s) return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

local function button(parent, text, pos, size, cb)
	local b = new("TextButton", { Text = text, Position = pos, Size = size, BackgroundColor3 = WHITE, TextColor3 = BLACK,
		Font = FONTB, TextSize = 12, AutoButtonColor = false }, parent)
	style(b, 6)
	local sc = new("UIScale", {}, b)
	b.MouseButton1Down:Connect(function()
		TS:Create(sc, TweenInfo.new(.08), { Scale = .92 }):Play()
		TS:Create(b, TweenInfo.new(.08), { BackgroundColor3 = Color3.fromRGB(150, 150, 150) }):Play()
	end)
	local function up()
		TS:Create(sc, TweenInfo.new(.15, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		TS:Create(b, TweenInfo.new(.15), { BackgroundColor3 = WHITE }):Play()
	end
	b.MouseButton1Up:Connect(up) b.MouseLeave:Connect(up)
	b.MouseButton1Click:Connect(function() if cb then safe(cb) end end)
	return b
end

local function switch(parent, text, pos, default, cb)
	local f = new("Frame", { Size = UDim2.fromOffset(120, 22), Position = pos, BackgroundTransparency = 1 }, parent)
	new("TextLabel", { Size = UDim2.new(1, -40, 1, 0), BackgroundTransparency = 1, Text = text, TextColor3 = WHITE,
		Font = FONT, TextSize = 12, TextXAlignment = LEFT }, f)
	local track = new("TextButton", { Text = "", Size = UDim2.fromOffset(34, 18), Position = UDim2.new(1, -34, .5, -9),
		AutoButtonColor = false, BackgroundColor3 = BLACK }, f)
	style(track, 9, true)
	local knob = new("Frame", { Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(3, 3), BackgroundColor3 = WHITE }, track)
	style(knob, 6)
	local state = default
	local function render(anim)
		local ti = TweenInfo.new(anim and .15 or 0, Enum.EasingStyle.Quad)
		TS:Create(knob, ti, { Position = state and UDim2.fromOffset(19, 3) or UDim2.fromOffset(3, 3),
			BackgroundColor3 = state and BLACK or WHITE }):Play()
		TS:Create(track, ti, { BackgroundColor3 = state and WHITE or BLACK }):Play()
	end
	track.MouseButton1Click:Connect(function() state = not state render(true) if cb then safe(cb, state) end end)
	render(false)
	return { Set = function(v) state = v render(true) end, Get = function() return state end }
end

local function textbox(parent, ph, pos, size)
	local t = new("TextBox", { PlaceholderText = ph, PlaceholderColor3 = GRAY, Text = "", Position = pos, Size = size,
		BackgroundColor3 = FIELD, TextColor3 = WHITE, Font = FONT, TextSize = 12, ClearTextOnFocus = false,
		TextXAlignment = LEFT }, parent)
	style(t, 5, true)
	return t
end

local function scroller(parent, pos, size, auto)
	local s = new("ScrollingFrame", { Position = pos, Size = size, BackgroundColor3 = PANEL, BorderSizePixel = 0,
		ScrollBarThickness = 4, ScrollBarImageColor3 = WHITE, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = auto and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
		ScrollingDirection = auto and Enum.ScrollingDirection.Y or Enum.ScrollingDirection.XY }, parent)
	style(s, 6, true)
	return s
end

---------------------------------------------------------------- GUI ROOT
local gui = new("ScreenGui", { Name = HS:GenerateGUID(false), ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
local okp = pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
if not okp then gui.Parent = lp:WaitForChild("PlayerGui") end

local vp = workspace.CurrentCamera.ViewportSize
local W, H = math.min(640, vp.X - 20), math.min(390, vp.Y - 40)
local main = new("CanvasGroup", { Size = UDim2.fromOffset(W, H), Position = UDim2.new(.5, -W / 2, .5, -H / 2),
	BackgroundColor3 = BLACK, GroupTransparency = 1, Visible = false, Active = true }, gui)
style(main, 10, true)
local mainScale = new("UIScale", { Scale = .85 }, main)

local title = new("Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1 }, main)
local tabs, panes = {}, {}
local function switchTab(name)
	for n, b in pairs(tabs) do
		local on = n == name
		TS:Create(b, TweenInfo.new(.15), { BackgroundColor3 = on and WHITE or BLACK, TextColor3 = on and BLACK or WHITE }):Play()
	end
	for _, plist in pairs(panes) do for _, p in ipairs(plist) do p.Visible = false end end
	for _, p in ipairs(panes[name]) do p.Visible = true end
end
for i, n in ipairs({ "Explorer", "Respy", "Log" }) do
	local b = new("TextButton", { Text = n, Size = UDim2.fromOffset(78, 22), Position = UDim2.fromOffset(8 + (i - 1) * 82, 4),
		Font = FONTB, TextSize = 12, AutoButtonColor = false, BackgroundColor3 = BLACK, TextColor3 = WHITE }, title)
	style(b, 6, true)
	tabs[n] = b
	b.MouseButton1Click:Connect(function() switchTab(n) end)
end

local content = new("Frame", { Position = UDim2.fromOffset(4, 34), Size = UDim2.new(1, -8, 1, -38), BackgroundTransparency = 1 }, main)
local function pane(name, pos, size)
	local f = new("Frame", { Position = pos, Size = size, BackgroundTransparency = 1, Visible = false }, content)
	panes[name] = panes[name] or {}
	table.insert(panes[name], f)
	return f
end
local explorerPane = pane("Explorer", UDim2.new(), UDim2.new(.5, -3, 1, 0))
local respyPane = pane("Respy", UDim2.new(), UDim2.new(.5, -3, 1, 0))
local propsPane = pane("Explorer", UDim2.new(.5, 3, 0, 0), UDim2.new(.5, -3, 1, 0))
table.insert(panes.Respy, propsPane)
local logPane = pane("Log", UDim2.new(), UDim2.new(1, 0, 1, 0))

-- open/close + dragging
local open = false
local function setOpen(v)
	open = v
	if v then
		main.Visible = true
		TS:Create(mainScale, TweenInfo.new(.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		TS:Create(main, TweenInfo.new(.2), { GroupTransparency = 0 }):Play()
	else
		TS:Create(mainScale, TweenInfo.new(.2), { Scale = .85 }):Play()
		local t = TS:Create(main, TweenInfo.new(.2), { GroupTransparency = 1 })
		t.Completed:Connect(function() if not open then main.Visible = false end end)
		t:Play()
	end
end
local function drag(handle, target)
	local dragging, start, orig, moved = false, nil, nil, false
	conn(handle.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, moved, start, orig = true, false, i.Position, target.Position
			i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End then dragging = false end end)
		end
	end))
	conn(UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - start
			if d.Magnitude > 6 then moved = true end
			if moved then target.Position = UDim2.new(orig.X.Scale, orig.X.Offset + d.X, orig.Y.Scale, orig.Y.Offset + d.Y) end
		end
	end))
	return function() return moved end
end
drag(title, main)
local toggleBtn = new("TextButton", { Size = UDim2.fromOffset(40, 40), Position = UDim2.new(.5, -20, 0, 6), Text = "≡",
	Font = FONTB, TextSize = 22, BackgroundColor3 = BLACK, TextColor3 = WHITE, AutoButtonColor = false }, gui)
style(toggleBtn, 20, true)
local tmoved = drag(toggleBtn, toggleBtn)
toggleBtn.MouseButton1Click:Connect(function() if not tmoved() then setOpen(not open) end end)
button(title, "✕", UDim2.new(1, -30, 0, 4), UDim2.fromOffset(24, 22), function() setOpen(false) end)

---------------------------------------------------------------- WEBHOOK
local hookBoxes = {}
local function hookBox(parent, pos, size)
	local t = textbox(parent, "Webhook URL", pos, size)
	hookBoxes[#hookBoxes + 1] = t
	t.FocusLost:Connect(function() for _, o in ipairs(hookBoxes) do o.Text = t.Text end end)
	return t
end
local function sendWebhook(text, long, filename)
	local url = ""
	for _, b in ipairs(hookBoxes) do if b.Text ~= "" then url = b.Text end end
	if not url:match("^https://[%w%.]*discord[%w%.]*/api/webhooks/") then log("error", "Webhook URL không hợp lệ") return end
	local req = (syn and syn.request) or http_request or request or (http and http.request)
	if not req then log("error", "Executor không hỗ trợ request()") return end
	task.spawn(function()
		local ok, res
		if not long and #text <= 1900 then
			ok, res = pcall(req, { Url = url, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
				Body = HS:JSONEncode({ content = "```\n" .. text:gsub("```", "'''") .. "\n```" }) })
		else
			local b = "----ES" .. math.random(1e9)
			local body = "--" .. b .. "\r\nContent-Disposition: form-data; name=\"payload_json\"\r\nContent-Type: application/json\r\n\r\n"
				.. HS:JSONEncode({ content = "📎 " .. filename }) .. "\r\n--" .. b
				.. "\r\nContent-Disposition: form-data; name=\"files[0]\"; filename=\"" .. filename
				.. "\"\r\nContent-Type: text/plain\r\n\r\n" .. text .. "\r\n--" .. b .. "--\r\n"
			ok, res = pcall(req, { Url = url, Method = "POST", Headers = { ["Content-Type"] = "multipart/form-data; boundary=" .. b }, Body = body })
		end
		if ok and res and (res.StatusCode == 200 or res.StatusCode == 204) then log("info", "Đã gửi webhook (" .. filename .. ")")
		else log("error", "Gửi webhook lỗi: " .. tostring(ok and (res and res.StatusCode) or res)) end
	end)
end
local function copy(text)
	local f = setclipboard or toclipboard or (Clipboard and Clipboard.set)
	if f then pcall(f, text) log("info", "Đã copy " .. #text .. " ký tự") else log("warn", "Executor không hỗ trợ setclipboard") end
end

---------------------------------------------------------------- PROPERTIES PANE
local propsBar = propsPane
button(propsBar, "Copy", UDim2.new(), UDim2.new(.5, -2, 0, 24), function() copy(env.__ES_REPORT and env.__ES_REPORT() or "") end)
button(propsBar, "Send", UDim2.new(.5, 2, 0, 0), UDim2.new(.5, -2, 0, 24), function() env.__ES_SEND() end)
hookBox(propsBar, UDim2.fromOffset(0, 28), UDim2.new(1, 0, 0, 24))
local propScroll = scroller(propsBar, UDim2.fromOffset(0, 56), UDim2.new(1, 0, 1, -56), true)
new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, propScroll)
new("UIPadding", { PaddingLeft = UDim.new(0, 3), PaddingTop = UDim.new(0, 3) }, propScroll)

local curRows, curBlocks, curInst = {}, {}, nil
local spyData, spyOrder = {}, {}

local function fmt(v)
	local t = typeof(v)
	if t == "Vector3" then return string.format("%.3f, %.3f, %.3f", v.X, v.Y, v.Z)
	elseif t == "Color3" then return string.format("%d, %d, %d", math.round(v.R * 255), math.round(v.G * 255), math.round(v.B * 255))
	elseif t == "EnumItem" then return v.Name
	elseif t == "Instance" then local ok, p = pcall(v.GetFullName, v) return ok and p or tostring(v)
	elseif t == "number" then return tostring(math.round(v * 1000) / 1000)
	end
	return tostring(v)
end
local EDITABLE = { number = true, boolean = true, string = true, Vector3 = true, Color3 = true, EnumItem = true }
local function nums(s) local r = {} for n in s:gmatch("[%-%d%.eE]+") do r[#r + 1] = tonumber(n) end return r end
local function parseVal(text, cur)
	local t = typeof(cur)
	if t == "boolean" then local l = text:lower() if l == "true" or l == "1" then return true elseif l == "false" or l == "0" then return false end
	elseif t == "number" then return tonumber(text)
	elseif t == "string" then return text
	elseif t == "Vector3" then local n = nums(text) if #n == 3 and n[1] and n[2] and n[3] then return Vector3.new(n[1], n[2], n[3]) end
	elseif t == "Color3" then local n = nums(text) if #n == 3 and n[1] and n[2] and n[3] then return Color3.fromRGB(n[1], n[2], n[3]) end
	elseif t == "EnumItem" then
		for _, it in ipairs(cur.EnumType:GetEnumItems()) do if it.Name:lower() == text:lower() then return it end end
	end
	return nil
end

local renderTree
local function clearProps()
	for _, c in ipairs(propScroll:GetChildren()) do if c:IsA("GuiObject") then c:Destroy() end end
	curRows, curBlocks = {}, {}
end
local order = 0
local function addRow(inst, key, val, editName)
	order += 1
	local entry = { key, val }
	curRows[#curRows + 1] = entry
	local f = new("Frame", { Size = UDim2.new(1, -8, 0, 22), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = order }, propScroll)
	new("TextLabel", { Size = UDim2.new(.36, 0, 0, 22), BackgroundTransparency = 1, Text = key, TextColor3 = GRAY, Font = FONT,
		TextSize = 12, TextXAlignment = LEFT, TextTruncate = Enum.TextTruncate.AtEnd }, f)
	local editable = false
	if editName then local ok, cur = pcall(function() return inst[editName] end) editable = ok and EDITABLE[typeof(cur)] or false end
	local tb = new("TextBox", { Position = UDim2.new(.36, 0, 0, 0), Size = UDim2.new(.64, 0, 0, 22), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = FIELD, TextColor3 = WHITE, Font = FONT, TextSize = 12, Text = val, ClearTextOnFocus = false,
		TextXAlignment = LEFT, TextWrapped = true, MultiLine = not editable, TextEditable = editable }, f)
	style(tb, 4)
	if editable then
		tb.FocusLost:Connect(function()
			local _, cur = pcall(function() return inst[editName] end)
			local v = parseVal(tb.Text, cur)
			if v == nil then log("warn", "Giá trị không hợp lệ cho " .. editName) else
				local ok, e = pcall(function() inst[editName] = v end)
				if ok then log("info", "Set " .. editName .. " = " .. tb.Text) else log("error", e) end
			end
			local ok2, nv = pcall(function() return inst[editName] end)
			if ok2 then tb.Text = fmt(nv) entry[2] = tb.Text end
			if editName == "Name" then renderTree() end
		end)
	end
end
local function addBlock(title, text)
	order += 1
	local entry = { title, text or "" }
	curBlocks[#curBlocks + 1] = entry
	new("TextLabel", { Size = UDim2.new(1, -8, 0, 18), BackgroundTransparency = 1, Text = "— " .. title .. " —", TextColor3 = WHITE,
		Font = FONTB, TextSize = 12, TextXAlignment = LEFT, LayoutOrder = order }, propScroll)
	order += 1
	local holder = new("Frame", { Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = order }, propScroll)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, holder)
	return function(t)
		entry[2] = t
		for _, c in ipairs(holder:GetChildren()) do if c:IsA("TextBox") then c:Destroy() end end
		local i, n = 1, 0
		repeat
			local j = math.min(#t, i + 4999)
			if j < #t then local nl = t:find("\n", j, true) if nl and nl - j < 300 then j = nl end end
			n += 1
			new("TextBox", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = FIELD, TextColor3 = WHITE,
				Font = CODE, TextSize = 11, TextWrapped = true, MultiLine = true, TextEditable = false, ClearTextOnFocus = false,
				TextXAlignment = LEFT, TextYAlignment = Enum.TextYAlignment.Top, Text = t:sub(i, j), LayoutOrder = n }, holder)
			i = j + 1
		until i > #t
	end
end
local function report()
	local t = {}
	for _, r in ipairs(curRows) do t[#t + 1] = r[1] .. ": " .. r[2] end
	for _, b in ipairs(curBlocks) do t[#t + 1] = "\n=== " .. b[1] .. " ===\n" .. b[2] end
	return table.concat(t, "\n")
end
env.__ES_REPORT = report
env.__ES_SEND = function()
	local text = report()
	if text == "" then log("warn", "Chưa có gì trong Properties") return end
	local name = curInst and curInst.Name or "info"
	local isScript = curInst and curInst:IsA("LuaSourceContainer")
	sendWebhook(text, #curBlocks > 0 or #text > 1900, name:gsub("[^%w_%-]", "_") .. (isScript and ".lua" or ".txt"))
end

local function extraProps(inst)
	local l = {}
	local function add(cls, ...) if inst:IsA(cls) then for _, n in ipairs({ ... }) do l[#l + 1] = n end end end
	add("BasePart", "Position", "Size", "Orientation", "Anchored", "CanCollide", "CanTouch", "CanQuery", "Massless", "Transparency", "Color", "Material")
	add("Humanoid", "Health", "MaxHealth", "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight")
	add("GuiObject", "Visible", "Position", "Size", "BackgroundTransparency", "BackgroundColor3")
	add("TextLabel", "Text") add("TextButton", "Text") add("TextBox", "Text")
	add("ValueBase", "Value")
	add("Sound", "SoundId", "Volume", "Playing")
	add("Light", "Brightness", "Range", "Enabled", "Color")
	add("BaseScript", "Disabled")
	add("Camera", "FieldOfView")
	return l
end
local function getSource(inst)
	if decompile then local ok, r = pcall(decompile, inst) if ok and type(r) == "string" and r ~= "" then return r end end
	local ok, r = pcall(function() return inst.Source end)
	if ok and r and r ~= "" then return r end
	return "-- Không đọc được source (executor không có decompile hoặc là script server)"
end

local function showProps(inst)
	clearProps() curInst = inst order = 0
	if typeof(inst) ~= "Instance" then return end
	addRow(inst, "Name", inst.Name, "Name")
	addRow(inst, "ClassName", inst.ClassName)
	addRow(inst, "Path", fmt(inst))
	addRow(inst, "Parent", inst.Parent and fmt(inst.Parent) or "nil")
	addRow(inst, "Children", tostring(#inst:GetChildren()))
	for _, n in ipairs(extraProps(inst)) do
		local ok, v = pcall(function() return inst[n] end)
		if ok then addRow(inst, n, fmt(v), n) end
	end
	for k, v in pairs(inst:GetAttributes()) do addRow(inst, "@" .. k, fmt(v)) end
	local d = spyData[inst]
	if d then
		addRow(inst, "Hits", "x" .. d.count) addRow(inst, "Method", d.method)
		addBlock("Calls (mới nhất trước)", table.concat(d.calls, "\n"))("" .. table.concat(d.calls, "\n"))
	end
	if inst:IsA("LuaSourceContainer") then
		local set = addBlock("Source", "")
		set("-- đang tải...")
		task.spawn(function() local s = getSource(inst) if curInst == inst then set(s) end end)
	end
end

---------------------------------------------------------------- EXPLORER
local nameBox = textbox(explorerPane, "Lọc theo tên", UDim2.new(), UDim2.new(.55, -2, 0, 24))
local classBox = textbox(explorerPane, "Loại (Part, Script...)", UDim2.new(.55, 2, 0, 0), UDim2.new(.45, -2, 0, 24))
local tapSelect = false
switch(explorerPane, "Tap select", UDim2.fromOffset(0, 27), false, function(v)
	tapSelect = v log("info", "Tap select " .. (v and "ON" or "OFF"))
end)
local crumb = new("TextLabel", { Position = UDim2.fromOffset(0, 51), Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, Text = "",
	TextColor3 = GRAY, Font = FONT, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd }, explorerPane)
local tree = scroller(explorerPane, UDim2.fromOffset(0, 70), UDim2.new(1, 0, 1, -70), false)

local ICONS = { Workspace = "🌐", Model = "📦", Folder = "📁", Script = "📜", LocalScript = "📄", ModuleScript = "🧩",
	RemoteEvent = "📡", RemoteFunction = "📞", UnreliableRemoteEvent = "📡", Camera = "🎥", Players = "👥", Player = "🧑", Humanoid = "🏃",
	Lighting = "☀️", Terrain = "⛰️", Tool = "🔧", BindableEvent = "🔔", BindableFunction = "🔔", ScreenGui = "🖼️", Sound = "🔊",
	ReplicatedStorage = "🗄️", ServerStorage = "🗄️", StarterGui = "🖼️", StarterPack = "🎒", StarterPlayer = "🧑", Teams = "🚩", SoundService = "🔊", Chat = "💬" }
local ISA = { { "BaseScript", "📜" }, { "BasePart", "🧱" }, { "GuiObject", "🔲" }, { "ValueBase", "🔢" }, { "Light", "💡" },
	{ "JointInstance", "🔗" }, { "Constraint", "🔗" }, { "Attachment", "📍" }, { "Decal", "🖌️" }, { "ParticleEmitter", "✨" }, { "Accessory", "🎩" } }
local function iconFor(i)
	if i == game then return "🎮" end
	local c = ICONS[i.ClassName] if c then return c end
	for _, p in ipairs(ISA) do if i:IsA(p[1]) then return p[2] end end
	return "▫️"
end

local ROW = 22
local flat, expanded, selected, filterActive, buildId = {}, { [game] = true }, nil, false, 0
local selBox = new("SelectionBox", { Color3 = Color3.fromRGB(0, 170, 255), LineThickness = .04, SurfaceTransparency = 1 }, gui)
local pool = {}
local selectInst, rebuildFlat

local function childCount(i) local ok, c = pcall(i.GetChildren, i) return ok and #c or 0 end
function renderTree()
	local top = math.floor(tree.CanvasPosition.Y / ROW)
	for k, p in ipairs(pool) do
		local e = flat[top + k]
		if e then
			local inst, depth = e[1], e[2]
			p.inst = inst
			local x = depth * 14
			p.row.Visible = true
			p.row.Position = UDim2.fromOffset(0, (top + k - 1) * ROW)
			p.arrow.Position = UDim2.fromOffset(x, 0)
			p.icon.Position = UDim2.fromOffset(x + 18, 0)
			p.name.Position = UDim2.fromOffset(x + 38, 0)
			p.icon.Text = iconFor(inst)
			local ok, nm = pcall(function() return inst.Name end)
			p.name.Text = esc(ok and nm or "?") .. '  <font color="#8a8a8a" size="10">' .. esc(inst.ClassName) .. "</font>"
			p.canExpand = (not filterActive) and childCount(inst) > 0
			p.arrow.Text = p.canExpand and (expanded[inst] and "^" or ">") or ""
			p.row.BackgroundTransparency = (inst == selected) and .8 or 1
		else
			p.row.Visible = false p.inst = nil
		end
	end
	tree.CanvasSize = UDim2.new(0, 900, 0, #flat * ROW + 4)
end
for _ = 1, 40 do
	local r = new("TextButton", { Size = UDim2.fromOffset(900, ROW), BackgroundColor3 = WHITE, BackgroundTransparency = 1, Text = "",
		AutoButtonColor = false, Visible = false }, tree)
	local arrow = new("TextButton", { Size = UDim2.fromOffset(18, ROW), BackgroundTransparency = 1, Text = "", TextColor3 = WHITE, Font = FONTB, TextSize = 13 }, r)
	local icon = new("TextLabel", { Size = UDim2.fromOffset(18, ROW), BackgroundTransparency = 1, Text = "", TextSize = 13, Font = FONT, TextColor3 = WHITE }, r)
	local name = new("TextLabel", { Size = UDim2.new(1, -40, 1, 0), BackgroundTransparency = 1, Text = "", TextColor3 = WHITE, Font = FONT,
		TextSize = 12, TextXAlignment = LEFT, RichText = true }, r)
	local p = { row = r, arrow = arrow, icon = icon, name = name }
	r.MouseButton1Click:Connect(function() if p.inst then selectInst(p.inst, true) end end)
	arrow.MouseButton1Click:Connect(function()
		if p.inst and p.canExpand then expanded[p.inst] = not expanded[p.inst] rebuildFlat() end
	end)
	pool[#pool + 1] = p
end
conn(tree:GetPropertyChangedSignal("CanvasPosition"):Connect(renderTree))

function rebuildFlat(resetScroll)
	buildId += 1
	local my = buildId
	local nameF, classF = nameBox.Text:lower(), classBox.Text
	local classL = classF:lower()
	filterActive = (nameF ~= "" or classL ~= "")
	local nf = {}
	if filterActive then
		task.spawn(function()
			local ok, desc = pcall(game.GetDescendants, game)
			if not ok then return end
			for n, d in ipairs(desc) do
				if n % 3000 == 0 then task.wait() if my ~= buildId then return end end
				local okn, nm = pcall(function() return d.Name:lower() end)
				if okn and (nameF == "" or nm:find(nameF, 1, true)) and
					(classL == "" or d.ClassName:lower():find(classL, 1, true) or d:IsA(classF)) then
					nf[#nf + 1] = { d, 0 }
					if #nf >= 2000 then break end
				end
			end
			if my ~= buildId then return end
			flat = nf
			if resetScroll then tree.CanvasPosition = Vector2.zero end
			renderTree()
			log("info", "Lọc: " .. #nf .. " kết quả")
		end)
	else
		local function walk(i, depth)
			nf[#nf + 1] = { i, depth }
			if expanded[i] then
				local ok, ch = pcall(i.GetChildren, i)
				if ok then for _, c in ipairs(ch) do walk(c, depth + 1) end end
			end
		end
		walk(game, 0)
		flat = nf
		if resetScroll then tree.CanvasPosition = Vector2.zero end
		renderTree()
	end
end
nameBox.FocusLost:Connect(function() rebuildFlat(true) end)
classBox.FocusLost:Connect(function() rebuildFlat(true) end)
button(explorerPane, "Refresh", UDim2.new(1, -62, 0, 27), UDim2.fromOffset(62, 22), function() rebuildFlat() end)

local function crumbOf(inst)
	local t, p = {}, inst
	while p and p ~= game do table.insert(t, 1, p.Name) p = p.Parent end
	return table.concat(t, " > ")
end
function selectInst(inst, fromTree)
	selected = inst
	local a = nil
	if inst and inst ~= workspace.Terrain and (inst:IsA("BasePart") or inst:IsA("Model")) then a = inst end
	selBox.Adornee = a
	crumb.Text = crumbOf(inst)
	showProps(inst)
	if not fromTree then
		nameBox.Text, classBox.Text = "", ""
		local p = inst.Parent
		while p do expanded[p] = true p = p.Parent end
		rebuildFlat()
		for idx, e in ipairs(flat) do
			if e[1] == inst then tree.CanvasPosition = Vector2.new(0, math.max(0, (idx - 3) * ROW)) break end
		end
		renderTree()
	else renderTree() end
	log("info", "Chọn: " .. crumbOf(inst) .. " [" .. inst.ClassName .. "]")
end

-- tap-to-select in the world
local pressPos
conn(UIS.InputBegan:Connect(function(i, gp)
	if tapSelect and not gp and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1) then
		pressPos = i.Position
	end
end))
conn(UIS.InputEnded:Connect(function(i)
	if not (tapSelect and pressPos) then return end
	if i.UserInputType ~= Enum.UserInputType.Touch and i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
	local p0 = pressPos pressPos = nil
	if (i.Position - p0).Magnitude > 12 then return end
	local inset = GuiService:GetGuiInset()
	local sp = Vector2.new(i.Position.X, i.Position.Y) + inset
	for _, o in ipairs({ main, toggleBtn }) do
		if o.Visible then
			local ap, as = o.AbsolutePosition, o.AbsoluteSize
			if sp.X >= ap.X and sp.X <= ap.X + as.X and sp.Y >= ap.Y and sp.Y <= ap.Y + as.Y then return end
		end
	end
	local cam = workspace.CurrentCamera
	local ray = cam:ScreenPointToRay(i.Position.X, i.Position.Y)
	local res = workspace:Raycast(ray.Origin, ray.Direction * 5000)
	if res and res.Instance then
		if not open then setOpen(true) end
		switchTab("Explorer")
		safe(selectInst, res.Instance, false)
	end
end))

---------------------------------------------------------------- RESPY
local spyEnabled = true
local respyRows = scroller(respyPane, UDim2.fromOffset(0, 28), UDim2.new(1, 0, 1, -28), true)
new("UIListLayout", { Padding = UDim.new(0, 2) }, respyRows)
new("UIPadding", { PaddingLeft = UDim.new(0, 3), PaddingTop = UDim.new(0, 3), PaddingRight = UDim.new(0, 6) }, respyRows)
switch(respyPane, "Spy ON", UDim2.fromOffset(0, 3), true, function(v) spyEnabled = v log("info", "Respy " .. (v and "ON" or "OFF")) end)
button(respyPane, "Clear", UDim2.new(1, -62, 0, 3), UDim2.fromOffset(62, 22), function()
	for _, d in ipairs(spyOrder) do if d.btn then d.btn:Destroy() end end
	table.clear(spyData) table.clear(spyOrder)
end)

local function ser(v, d)
	d = d or 0
	local t = typeof(v)
	if t == "string" then return string.format("%q", v)
	elseif t == "table" then
		if d > 3 then return "{...}" end
		local parts, n = {}, 0
		for k, val in pairs(v) do
			n += 1
			if n > 25 then parts[#parts + 1] = "..." break end
			parts[#parts + 1] = "[" .. ser(k, d + 1) .. "]=" .. ser(val, d + 1)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	elseif t == "Instance" then local ok, p = pcall(v.GetFullName, v) return "<" .. v.ClassName .. " " .. (ok and p or "?") .. ">"
	end
	return tostring(v)
end
env.__ES_REC = function(remote, method, args)
	if not spyEnabled then return end
	local ok, cls = pcall(function() return remote.ClassName end)
	if not ok or not cls:find("Remote") then return end
	local d = spyData[remote]
	if not d then
		d = { remote = remote, count = 0, calls = {}, method = method }
		spyData[remote] = d
		spyOrder[#spyOrder + 1] = d
		local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 24), BackgroundColor3 = BLACK, TextColor3 = WHITE, Font = FONT, TextSize = 12,
			TextXAlignment = LEFT, AutoButtonColor = false, Text = "", RichText = true }, respyRows)
		style(b, 5, true)
		b.MouseButton1Click:Connect(function() showProps(remote) end)
		d.btn = b
	end
	d.count += 1
	local parts = {}
	for i = 1, args.n do parts[i] = ser(args[i]) end
	table.insert(d.calls, 1, os.date("%H:%M:%S") .. "  (" .. table.concat(parts, ", ") .. ")")
	if #d.calls > 15 then table.remove(d.calls) end
	d.dirty = true
end
task.spawn(function()
	while alive do
		task.wait(.3)
		for _, d in ipairs(spyOrder) do
			if d.dirty and d.btn then
				d.dirty = false
				d.btn.Text = "  📡 " .. esc(d.remote.Name) .. '  <font color="#ffd54a">hit x' .. d.count .. "</font>"
			end
		end
	end
end)
if not env.__ES_HOOKED then
	if hookmetamethod and getnamecallmethod then
		env.__ES_HOOKED = true
		local nc = newcclosure or function(f) return f end
		local old
		old = hookmetamethod(game, "__namecall", nc(function(self, ...)
			local m = getnamecallmethod()
			if m == "FireServer" or m == "InvokeServer" then
				local rec = env.__ES_REC
				if rec and not (checkcaller and checkcaller()) then
					local args = table.pack(...)
					task.defer(function() pcall(rec, self, m, args) end)
				end
			end
			return old(self, ...)
		end))
		log("info", "Respy hook OK")
	else
		log("warn", "Executor không có hookmetamethod/getnamecallmethod -> Respy không hoạt động")
	end
end

---------------------------------------------------------------- LOG TAB
button(logPane, "Clear", UDim2.new(), UDim2.fromOffset(60, 24), function()
	table.clear(logLines)
	for _, c in ipairs(env.__ES_LOGSCROLL:GetChildren()) do if c:IsA("TextLabel") then c:Destroy() end end
end)
button(logPane, "Copy", UDim2.fromOffset(64, 0), UDim2.fromOffset(60, 24), function()
	local t = {} for _, l in ipairs(logLines) do t[#t + 1] = l[2] end copy(table.concat(t, "\n"))
end)
button(logPane, "Send", UDim2.fromOffset(128, 0), UDim2.fromOffset(60, 24), function()
	local t = {} for _, l in ipairs(logLines) do t[#t + 1] = l[2] end
	sendWebhook(table.concat(t, "\n"), true, "log.txt")
end)
hookBox(logPane, UDim2.fromOffset(194, 0), UDim2.new(1, -194, 0, 24))
local logScroll = scroller(logPane, UDim2.fromOffset(0, 28), UDim2.new(1, 0, 1, -28), true)
env.__ES_LOGSCROLL = logScroll
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, logScroll)
new("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingTop = UDim.new(0, 3) }, logScroll)
local logN = 0
local COLORS = { info = WHITE, warn = Color3.fromRGB(255, 213, 74), error = Color3.fromRGB(255, 90, 90) }
logAddUI = function(kind, line)
	logN += 1
	new("TextLabel", { Size = UDim2.new(1, -10, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Text = line,
		TextColor3 = COLORS[kind] or WHITE, Font = CODE, TextSize = 11, TextWrapped = true, TextXAlignment = LEFT, LayoutOrder = logN }, logScroll)
	local kids = {}
	for _, c in ipairs(logScroll:GetChildren()) do if c:IsA("TextLabel") then kids[#kids + 1] = c end end
	if #kids > 600 then kids[1]:Destroy() end
	task.defer(function() logScroll.CanvasPosition = Vector2.new(0, 1e6) end)
end
for _, l in ipairs(logLines) do logAddUI(l[1], l[2]) end
conn(LogService.MessageOut:Connect(function(msg, t)
	if t == Enum.MessageType.MessageError then log("error", "[game] " .. msg)
	elseif t == Enum.MessageType.MessageWarning then log("warn", "[game] " .. msg) end
end))

---------------------------------------------------------------- START
env.__ES_CLEANUP = function()
	alive = false
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	env.__ES_REC = nil
	gui:Destroy()
end
switchTab("Explorer")
rebuildFlat()
setOpen(true)
log("info", "Explorer/Respy sẵn sàng. Bấm nút ≡ để ẩn/hiện UI.")

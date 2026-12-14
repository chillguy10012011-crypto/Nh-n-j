--[[
	Deobfuscator Pro  |  Bóc tách  •  Anti-Freeze  •  Log
	- Tab "Bóc tách": chạy code có HttpGet/loadstring và bắt lại nội dung script được tải.
	- Tab "Anti-Freeze": chặn vòng lặp gây đơ máy (spam luồng, vòng lặp không wait).
	- Tab "Log": ghi lỗi + chỉ ra dòng code gây lỗi.
	Lưu ý: "Bóc tách" và "Chạy an toàn" CHẠY THẬT code bạn dán. Chỉ dán code bạn tin tưởng.
]]

local Players       = game:GetService("Players")
local RunService    = game:GetService("RunService")
local UIS           = game:GetService("UserInputService")
local TweenService  = game:GetService("TweenService")
local LogService    = game:GetService("LogService")
local CoreGui       = game:GetService("CoreGui")
local HttpService   = game:GetService("HttpService")
local LP            = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.__DGP then pcall(function() env.__DGP.destroy() end) end
if env.__AFG then pcall(function() env.__AFG.destroy() end) end

local App = {}
env.__DGP = App

local realTask, realCo, realSpawn, realDelay = task, coroutine, spawn, delay
local realLoadstring = loadstring
local setfenvFn = setfenv or (debug and debug.setfenv)
local baseEnv = (getfenv and getfenv(1)) or env
local httpReq = request or http_request or (syn and syn.request)
local clipboard = setclipboard or toclipboard or function() end
local hasHook = type(debug) == "table" and type(debug.sethook) == "function"

------------------------------------------------------------------
-- LOG
------------------------------------------------------------------
local LOGS, MAXLOG, logId = {}, 400, 0
local SRC = {}   -- tên chunk -> mã nguồn (để chỉ ra dòng lỗi)

local function log(level, msg, ctx)
	logId += 1
	local e = { id = logId, t = os.date("%H:%M:%S"), lvl = level, msg = tostring(msg):sub(1, 2000), ctx = ctx }
	LOGS[#LOGS + 1] = e
	if #LOGS > MAXLOG then
		local old = table.remove(LOGS, 1)
		if App.onTrim then App.onTrim(old) end
	end
	if App.onLog then App.onLog(e) end
end

-- Tìm "TEN:DONG:" trong thông báo lỗi và in ra vài dòng code quanh đó
local function errContext(err)
	err = tostring(err)
	for name, ln in err:gmatch("([%w_#%.]+):(%d+):") do
		local src = SRC[name]
		if src then
			ln = tonumber(ln)
			local lines = {}
			for l in (src .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
			local out = {}
			for i = math.max(1, ln - 2), math.min(#lines, ln + 2) do
				local text = lines[i]
				if #text > 100 then text = text:sub(1, 100) .. "…" end
				out[#out + 1] = string.format("%s %4d | %s", i == ln and "▶" or " ", i, text)
			end
			return ("Nguồn: %s, dòng %d\n%s"):format(name, ln, table.concat(out, "\n"))
		end
	end
end

local function logError(prefix, err, tb)
	local msg = prefix .. ": " .. tostring(err)
	local ctx = errContext(err)
	if tb and tb ~= "" then
		ctx = (ctx and (ctx .. "\n") or "") .. "Traceback:\n" .. tb:sub(1, 700)
	end
	log("ERR", msg, ctx)
end

------------------------------------------------------------------
-- ANTI-FREEZE GUARD
------------------------------------------------------------------
local Guard = {
	enabled = false, autoKill = false,
	limit = 200,        -- số luồng tối đa mỗi giây
	lagSec = 0.35,      -- frame lâu hơn mức này = lag
	stallSec = 2.5,     -- đứng hình lâu hơn mức này -> ngắt vòng lặp (cần debug.sethook)
	yieldAfter = 0.1,   -- chạy liên tục lâu hơn mức này -> nhường frame
	blocked = 0, killed = 0, yielded = 0, fps = 60,
}
App.Guard = Guard

local oldEnv = {}
for _, k in ipairs({ "task", "coroutine", "spawn", "delay", "loadstring", "__AFGchk" }) do
	oldEnv[k] = rawget(env, k)
end

local lastBeat = os.clock()
local winStart, winCount = os.clock(), 0
local order = {}

local function allow()
	if not Guard.enabled then return true end
	local now = os.clock()
	if now - winStart >= 1 then winStart, winCount = now, 0 end
	winCount += 1
	if winCount > Guard.limit then
		Guard.blocked += 1
		return false
	end
	return true
end

local function hookFn()
	if Guard.enabled and os.clock() - lastBeat > Guard.stallSec then
		Guard.killed += 1
		log("WARN", "Watchdog: ngắt một vòng lặp treo máy")
		error("[Guard] da dung vong lap treo may", 0)
	end
end

local function arm(co)
	if hasHook and Guard.enabled then pcall(debug.sethook, co, hookFn, "", 200000) end
end

local function wrapFn(f)
	if type(f) == "thread" then arm(f) return f end
	if type(f) ~= "function" then return f end
	return function(...)
		arm(realCo.running())
		return f(...)
	end
end

local function track(th)
	if typeof(th) ~= "thread" then return end
	order[#order + 1] = th
	if #order > 500 then table.remove(order, 1) end
end

local function killNewest()
	for i = #order, 1, -1 do
		local th = order[i]
		table.remove(order, i)
		if th and realCo.status(th) ~= "dead" and th ~= realCo.running() then
			pcall(realTask.cancel, th)
			Guard.killed += 1
			return true
		end
	end
	return false
end

env.task = setmetatable({
	spawn = function(f, ...) if not allow() then return end local th = realTask.spawn(wrapFn(f), ...) track(th) return th end,
	defer = function(f, ...) if not allow() then return end local th = realTask.defer(wrapFn(f), ...) track(th) return th end,
	delay = function(t, f, ...) if not allow() then return end local th = realTask.delay(t, wrapFn(f), ...) track(th) return th end,
}, { __index = realTask })
env.spawn = function(f) if not allow() then return end return realSpawn(wrapFn(f)) end
env.delay = function(t, f) if not allow() then return end return realDelay(t, wrapFn(f)) end
env.coroutine = setmetatable({
	wrap = function(f) return realCo.wrap(wrapFn(f)) end,
	create = function(f) return realCo.create(wrapFn(f)) end,
}, { __index = realCo })

-- Chèn lệnh "nhường frame" vào đầu mọi vòng lặp (bỏ qua chuỗi và comment)
local CALL = " __AFGchk() "
local function instrument(src)
	if src:sub(1, 1) == "\27" then return src end
	local out, i, n, last = {}, 1, #src, 1
	while i <= n do
		local c = src:sub(i, i)
		if c == "-" and src:sub(i, i + 1) == "--" then
			local eq = src:match("^%-%-%[(=*)%[", i)
			if eq then
				local _, e = src:find("]" .. eq .. "]", i, true)
				i = e and e + 1 or n + 1
			else
				local e = src:find("\n", i, true)
				i = e and e + 1 or n + 1
			end
		elseif c == '"' or c == "'" or c == "`" then
			local j = i + 1
			while j <= n do
				local d = src:sub(j, j)
				if d == "\\" then j += 2
				elseif d == c then break
				else j += 1 end
			end
			i = j + 1
		elseif c == "[" and src:match("^%[=*%[", i) then
			local eq = src:match("^%[(=*)%[", i)
			local _, e = src:find("]" .. eq .. "]", i, true)
			i = e and e + 1 or n + 1
		elseif c:match("[%a_]") then
			local _, e = src:find("^[%w_]+", i)
			local w = src:sub(i, e)
			if w == "do" or w == "repeat" then
				out[#out + 1] = src:sub(last, e)
				out[#out + 1] = CALL
				last = e + 1
			end
			i = e + 1
		elseif c:match("%d") then
			local _, e = src:find("^0[xX]%x+", i)
			if not e then
				_, e = src:find("^%d+%.?%d*", i)
				local _, x2 = src:find("^[eE][%+%-]?%d+", e + 1)
				if x2 then e = x2 end
			end
			i = e + 1
		else
			i += 1
		end
	end
	out[#out + 1] = src:sub(last, n)
	return table.concat(out)
end

local cnt = 0
env.__AFGchk = function()
	if not Guard.enabled then return end
	cnt += 1
	if cnt >= 20 then
		cnt = 0
		if os.clock() - lastBeat > Guard.yieldAfter then
			Guard.yielded += 1
			pcall(realTask.wait)
		end
	end
end

-- Biên dịch 1 đoạn code: ưu tiên bản đã chèn nhường frame, lỗi thì dùng bản gốc
local function compile(code, name)
	SRC[name] = code
	local fn, err
	if Guard.enabled then
		local ok, new = pcall(instrument, code)
		if ok then fn, err = realLoadstring(new, "=" .. name) end
	end
	if not fn then fn, err = realLoadstring(code, "=" .. name) end
	return fn, err
end

env.loadstring = function(src, chunk)
	if Guard.enabled and type(src) == "string" then
		local ok, new = pcall(instrument, src)
		if ok then
			local f = realLoadstring(new, chunk)
			if f then return f end
		end
	end
	return realLoadstring(src, chunk)
end

-- Quét mẫu nguy hiểm trong mã nguồn
local function lineOf(src, pos)
	local _, n = src:sub(1, pos):gsub("\n", "")
	return n + 1
end
local function hasYield(chunk)
	return chunk:find("wait") or chunk:find("Heartbeat") or chunk:find("RenderStepped")
		or chunk:find("Stepped") or chunk:find("yield")
end
local function scan(src)
	local out = {}
	for _, pat in ipairs({ "while%s+true%s+do", "while%s+1%s+do", "repeat" }) do
		local init = 1
		while true do
			local s, e = src:find(pat, init)
			if not s then break end
			if not hasYield(src:sub(e, e + 600)) then
				out[#out + 1] = ("Dòng %d: vòng lặp '%s' không thấy wait/yield"):format(lineOf(src, s), (pat:gsub("%%s%+", " ")))
			end
			init = e + 1
		end
	end
	for s, cap in src:gmatch("()for%s+[%w_]+%s*=%s*[%w_%.]+%s*,%s*([%w_%.%+%^]+)") do
		local n = tonumber(cap)
		if cap:find("math%.huge") or (n and n >= 1e7) then
			out[#out + 1] = ("Dòng %d: vòng for rất lớn (%s)"):format(lineOf(src, s), cap)
		end
	end
	for s in src:gmatch("()string%.rep%b()") do
		local n = tonumber(src:sub(s, s + 80):match(",%s*(%d+)"))
		if n and n >= 1e7 then
			out[#out + 1] = ("Dòng %d: string.rep rất lớn (%d)"):format(lineOf(src, s), n)
		end
	end
	local _, esc = src:gsub("\\%d%d?%d?", "")
	local _, hex = src:gsub("\\x%x%x", "")
	if esc + hex > 60 then out[#out + 1] = "Script bị làm rối (obfuscate), không quét được hết" end
	if src:find("HttpGet") and src:find("loadstring") then out[#out + 1] = "Script tải thêm code từ mạng, phần đó chưa quét được" end
	return out
end

------------------------------------------------------------------
-- GIAO DIỆN: tiện ích
------------------------------------------------------------------
local C = {
	bg = Color3.fromRGB(17, 19, 26), panel = Color3.fromRGB(26, 29, 39), panel2 = Color3.fromRGB(36, 40, 54),
	stroke = Color3.fromRGB(52, 58, 78), text = Color3.fromRGB(233, 237, 246), sub = Color3.fromRGB(139, 147, 168),
	accent = Color3.fromRGB(99, 102, 241), ok = Color3.fromRGB(52, 199, 120), warn = Color3.fromRGB(245, 180, 60),
	err = Color3.fromRGB(239, 83, 80), info = Color3.fromRGB(96, 165, 250),
}
local LVL = { ERR = C.err, WARN = C.warn, INFO = C.info }

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props or {}) do o[k] = v end
	if parent then o.Parent = parent end
	return o
end
local function round(o, r) return new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o) end
local function stroke(o, col) return new("UIStroke", { Color = col or C.stroke, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o) end
local function pad(o, l, t, r, b)
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t or l),
		PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t or l),
	}, o)
end
local function tween(o, props, t) TweenService:Create(o, TweenInfo.new(t or 0.15, Enum.EasingStyle.Quad), props):Play() end

local function setBase(b, col)
	b:SetAttribute("base", col)
	b.BackgroundColor3 = col
end
local function button(parent, text, col, size, pos)
	local b = new("TextButton", {
		Size = size, Position = pos or UDim2.new(), AutoButtonColor = false, BorderSizePixel = 0,
		Text = text, TextColor3 = C.text, Font = Enum.Font.GothamMedium, TextSize = 12,
	}, parent)
	round(b, 8)
	setBase(b, col or C.panel2)
	b.MouseEnter:Connect(function() tween(b, { BackgroundColor3 = b:GetAttribute("base"):Lerp(Color3.new(1, 1, 1), 0.12) }, 0.1) end)
	b.MouseLeave:Connect(function() tween(b, { BackgroundColor3 = b:GetAttribute("base") }, 0.1) end)
	return b
end
local function label(parent, text, size, col, font, pos, sz)
	return new("TextLabel", {
		BackgroundTransparency = 1, Text = text, TextSize = size or 12, TextColor3 = col or C.text,
		Font = font or Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left,
		Size = sz or UDim2.new(1, 0, 0, 16), Position = pos or UDim2.new(),
	}, parent)
end
local function textbox(parent, size, pos, placeholder, multi)
	local t = new("TextBox", {
		Size = size, Position = pos or UDim2.new(), BackgroundColor3 = C.bg, BorderSizePixel = 0,
		ClearTextOnFocus = false, MultiLine = multi or false, TextWrapped = multi or false,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = multi and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
		PlaceholderText = placeholder or "", PlaceholderColor3 = C.sub, Text = "", TextColor3 = C.text,
		Font = Enum.Font.Code, TextSize = 12, ClipsDescendants = true,
	}, parent)
	round(t, 8) stroke(t) pad(t, 8, 6)
	return t
end
local function scroller(parent, size, pos)
	return new("ScrollingFrame", {
		Size = size, Position = pos or UDim2.new(), BackgroundTransparency = 1, BorderSizePixel = 0,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3, ScrollBarImageColor3 = C.stroke, ScrollingDirection = Enum.ScrollingDirection.Y,
	}, parent)
end
local function esc(s) return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

------------------------------------------------------------------
-- GIAO DIỆN: cửa sổ chính
------------------------------------------------------------------
local parentGui
pcall(function() parentGui = (gethui and gethui()) or CoreGui end)
parentGui = parentGui or LP:WaitForChild("PlayerGui")

local gui = new("ScreenGui", { Name = "DeobfuscatorPro", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999 }, parentGui)
local cam = workspace.CurrentCamera
local W = 500
local H = math.clamp((cam and cam.ViewportSize.Y or 600) - 30, 300, 460)

local main = new("Frame", {
	Size = UDim2.fromOffset(W, H), Position = UDim2.new(0.5, -W / 2, 0.5, -H / 2),
	BackgroundColor3 = C.bg, BorderSizePixel = 0, ClipsDescendants = true,
}, gui)
round(main, 12) stroke(main)

-- Header
local header = new("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = C.panel, BorderSizePixel = 0 }, main)
label(header, "Deobfuscator Pro", 14, C.text, Enum.Font.GothamBold, UDim2.fromOffset(14, 5), UDim2.new(1, -90, 0, 18))
label(header, "Bóc tách  •  Anti-Freeze  •  Log", 10, C.sub, Enum.Font.Gotham, UDim2.fromOffset(14, 22), UDim2.new(1, -90, 0, 14))
local btnMin   = button(header, "–", C.panel2, UDim2.fromOffset(28, 26), UDim2.new(1, -68, 0, 7))
local btnClose = button(header, "✕", C.panel2, UDim2.fromOffset(28, 26), UDim2.new(1, -36, 0, 7))
btnClose.TextColor3 = C.err

local dragging, dragStart, startPos
header.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		dragging, dragStart, startPos = true, i.Position, main.Position
		i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End then dragging = false end end)
	end
end)
local dragConn = UIS.InputChanged:Connect(function(i)
	if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
		local d = i.Position - dragStart
		main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end)

-- Thanh tab, nội dung, footer
local tabBar = new("Frame", { Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 40), BackgroundTransparency = 1 }, main)
pad(tabBar, 8, 4, 8, 4)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tabBar)

local body = new("Frame", {
	Size = UDim2.new(1, -16, 1, -(40 + 34 + 26 + 6)), Position = UDim2.fromOffset(8, 78), BackgroundTransparency = 1,
}, main)
local footer = new("Frame", { Size = UDim2.new(1, 0, 0, 24), Position = UDim2.new(0, 0, 1, -24), BackgroundColor3 = C.panel, BorderSizePixel = 0 }, main)
local footDot = new("Frame", { Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(12, 8), BackgroundColor3 = C.ok, BorderSizePixel = 0 }, footer)
round(footDot, 4)
local footText = label(footer, "Sẵn sàng", 11, C.sub, Enum.Font.Gotham, UDim2.fromOffset(28, 4), UDim2.new(1, -40, 0, 16))
footText.TextTruncate = Enum.TextTruncate.AtEnd

local function setStatus(text, col)
	footText.Text = text
	tween(footDot, { BackgroundColor3 = col or C.ok }, 0.2)
end

local tabs, tabOrder = {}, 0
local function addTab(name, text)
	tabOrder += 1
	local btn = button(tabBar, text, C.panel2, UDim2.fromOffset(104, 26))
	btn.TextSize = 11
	btn.LayoutOrder = tabOrder
	local page = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, body)
	tabs[name] = { btn = btn, page = page, text = text }
	return page
end
local unseenErr = 0
local currentTab
local function refreshBadge()
	local t = tabs.Log
	if t then t.btn.Text = unseenErr > 0 and (t.text .. "  ●" .. unseenErr) or t.text end
end
local function selectTab(name)
	currentTab = name
	for n, t in pairs(tabs) do
		t.page.Visible = (n == name)
		setBase(t.btn, n == name and C.accent or C.panel2)
	end
	if name == "Log" then unseenErr = 0 refreshBadge() end
end

local pgMain  = addTab("Main", "⚡ Bóc tách")
local pgGuard = addTab("Guard", "🛡 Anti-Freeze")
local pgLog   = addTab("Log", "📋 Log")
local pgSend  = addTab("Send", "📤 Gửi")
for n, t in pairs(tabs) do t.btn.MouseButton1Click:Connect(function() selectTab(n) end) end

local minimized = false
btnMin.MouseButton1Click:Connect(function()
	minimized = not minimized
	body.Visible, tabBar.Visible, footer.Visible = not minimized, not minimized, not minimized
	tween(main, { Size = UDim2.fromOffset(W, minimized and 40 or H) }, 0.18)
	btnMin.Text = minimized and "+" or "–"
end)

------------------------------------------------------------------
-- TAB 1: BÓC TÁCH
------------------------------------------------------------------
local inputBox = textbox(pgMain, UDim2.new(1, 0, 0, 50), UDim2.fromOffset(0, 0), "-- Dán code chứa loadstring(game:HttpGet(...)) vào đây", true)

local actions = new("Frame", { Size = UDim2.new(1, 0, 0, 30), Position = UDim2.fromOffset(0, 56), BackgroundTransparency = 1 }, pgMain)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, actions)
local btnRun   = button(actions, "⚡ Bóc tách", C.accent, UDim2.new(0.34, -4, 1, 0))
local btnSafe  = button(actions, "▶ Chạy an toàn", C.panel2, UDim2.new(0.28, -4, 1, 0))
local btnScan  = button(actions, "🔍 Quét", C.panel2, UDim2.new(0.19, -4, 1, 0))
local btnClear = button(actions, "Xoá", C.panel2, UDim2.new(0.19, -4, 1, 0))

local nav = new("Frame", { Size = UDim2.new(1, 0, 0, 26), Position = UDim2.fromOffset(0, 92), BackgroundTransparency = 1 }, pgMain)
local btnPrev = button(nav, "‹", C.panel2, UDim2.fromOffset(34, 26), UDim2.fromOffset(0, 0))
local pageLabel = label(nav, "Trang 0 / 0", 12, C.sub, Enum.Font.GothamMedium, UDim2.fromOffset(38, 0), UDim2.new(1, -238, 1, 0))
pageLabel.TextXAlignment = Enum.TextXAlignment.Center
local btnNext = button(nav, "›", C.panel2, UDim2.fromOffset(34, 26), UDim2.new(1, -196, 0, 0))
local lineBox = textbox(nav, UDim2.fromOffset(52, 26), UDim2.new(1, -158, 0, 0), "dòng", false)
lineBox.Text = "300" lineBox.TextXAlignment = Enum.TextXAlignment.Center
local btnCopy = button(nav, "📋 Copy", C.panel2, UDim2.fromOffset(64, 26), UDim2.new(1, -102, 0, 0))
local btnSave = button(nav, "💾", C.panel2, UDim2.fromOffset(34, 26), UDim2.new(1, -34, 0, 0))

local outScroll = scroller(pgMain, UDim2.new(1, 0, 1, -122), UDim2.fromOffset(0, 122))
outScroll.ScrollBarThickness = 6
outScroll.BackgroundTransparency = 0 outScroll.BackgroundColor3 = C.bg
round(outScroll, 8) stroke(outScroll)
-- TextLabel: chỉ để xem (không bấm vào sửa được), vuốt lên/xuống để cuộn
local outBox = new("TextLabel", {
	Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	Font = Enum.Font.Code, TextSize = 12, TextColor3 = Color3.fromRGB(255, 224, 130),
	Text = "-- Kết quả sẽ hiện ở đây...",
}, outScroll)
pad(outBox, 8, 6)

local dump, pages, curPage, dirty, lastRefresh = {}, {}, 1, false, 0

local function paginate()
	pages = {}
	if #dump == 0 then return end
	local full = table.concat(dump, "\n")
	local maxLines = math.clamp(tonumber(lineBox.Text) or 300, 10, 5000)
	local MAXCH = 14000
	local buf, bl, bc = {}, 0, 0
	local function flush()
		if #buf > 0 then pages[#pages + 1] = table.concat(buf, "\n") buf, bl, bc = {}, 0, 0 end
	end
	for line in (full .. "\n"):gmatch("(.-)\n") do
		while #line > MAXCH do
			flush()
			pages[#pages + 1] = line:sub(1, MAXCH)
			line = line:sub(MAXCH + 1)
		end
		if bl >= maxLines or bc + #line + 1 > MAXCH then flush() end
		buf[#buf + 1] = line
		bl += 1
		bc += #line + 1
	end
	flush()
end

local function showPage()
	if #pages == 0 then
		pageLabel.Text = "Trang 0 / 0"
		outBox.Text = "-- Chưa có dữ liệu."
		return
	end
	curPage = math.clamp(curPage, 1, #pages)
	pageLabel.Text = ("Trang %d / %d"):format(curPage, #pages)
	outBox.Text = pages[curPage]
	outScroll.CanvasPosition = Vector2.new(0, 0)
end

local function refreshOutput()
	dirty = false
	lastRefresh = os.clock()
	paginate()
	showPage()
end

btnPrev.MouseButton1Click:Connect(function() if curPage > 1 then curPage -= 1 showPage() end end)
btnNext.MouseButton1Click:Connect(function() if curPage < #pages then curPage += 1 showPage() end end)
lineBox.FocusLost:Connect(function() refreshOutput() end)
btnCopy.MouseButton1Click:Connect(function()
	if #pages == 0 then setStatus("Chưa có gì để copy", C.warn) return end
	clipboard(pages[curPage])
	btnCopy.Text = "✅ Đã copy"
	realTask.delay(1.5, function() btnCopy.Text = "📋 Copy" end)
end)
btnSave.MouseButton1Click:Connect(function()
	if #dump == 0 then setStatus("Chưa có dữ liệu để lưu", C.warn) return end
	if not writefile then log("WARN", "Executor không hỗ trợ writefile") setStatus("Không hỗ trợ lưu file", C.warn) return end
	local name = "Dump_" .. os.time() .. ".lua"
	local ok, err = pcall(writefile, name, table.concat(dump, "\n"))
	if ok then log("INFO", "Đã lưu file " .. name) setStatus("Đã lưu " .. name, C.ok)
	else logError("Lưu file thất bại", err) setStatus("Lưu file thất bại", C.err) end
end)
btnClear.MouseButton1Click:Connect(function()
	inputBox.Text = ""
	dump, pages, curPage = {}, {}, 1
	showPage()
	setStatus("Đã xoá", C.ok)
end)

-- Quét
btnScan.MouseButton1Click:Connect(function()
	local src = inputBox.Text
	if src:gsub("%s", "") == "" then setStatus("Chưa có code để quét", C.warn) return end
	local found = scan(src)
	if #found == 0 then
		log("INFO", "Quét xong: không thấy mẫu vòng lặp nguy hiểm (không đảm bảo 100%)")
		setStatus("Quét xong: không thấy mẫu nguy hiểm", C.ok)
	else
		for _, f in ipairs(found) do log("WARN", "Quét: " .. f) end
		setStatus("Quét: " .. #found .. " cảnh báo, xem tab Log", C.warn)
	end
end)

-- Hàm chạy: bắt lỗi kèm traceback rồi ghi vào Log
local function runThread(fn, tag)
	local co = realCo.create(function()
		local ok, e = xpcall(fn, function(err) return { msg = tostring(err), tb = debug.traceback("", 2) } end)
		if ok then
			log("INFO", tag .. ": chạy xong")
			setStatus(tag .. ": hoàn tất", C.ok)
		else
			logError(tag .. " gặp lỗi", e.msg, e.tb)
			setStatus(tag .. ": có lỗi, xem tab Log", C.err)
		end
		dirty = true
	end)
	arm(co)
	realTask.spawn(co)
	track(co)
end

btnSafe.MouseButton1Click:Connect(function()
	local src = inputBox.Text
	if src:gsub("%s", "") == "" then setStatus("Chưa có code để chạy", C.warn) return end
	local fn, err = compile(src, "INPUT")
	if not fn then logError("Lỗi cú pháp", err) setStatus("Lỗi cú pháp, xem tab Log", C.err) return end
	if not Guard.enabled then log("WARN", "Đang chạy khi TẮT bảo vệ Anti-Freeze") end
	log("INFO", "Chạy an toàn: bắt đầu")
	setStatus("Đang chạy...", C.info)
	runThread(fn, "Chạy an toàn")
end)

-- Bóc tách
btnRun.MouseButton1Click:Connect(function()
	local rawCode = inputBox.Text
	if rawCode:gsub("%s", "") == "" then setStatus("Vui lòng nhập code", C.warn) return end
	if not setfenvFn then
		log("ERR", "Executor không hỗ trợ setfenv nên không thể bắt HttpGet/loadstring")
		setStatus("Executor không hỗ trợ setfenv", C.err)
		return
	end
	dump, pages, curPage = {}, {}, 1
	setStatus("Đang bóc tách...", C.info)
	outBox.Text = "⏳ Đang bóc tách dữ liệu..."

	local count = 0
	local function capture(header, content)
		dump[#dump + 1] = "\n-- " .. header .. "\n" .. tostring(content)
		dirty = true
	end

	local envProxy
	local function httpGet(_, url, ...)
		count += 1
		local id = count
		log("INFO", ("HttpGet #%d → %s"):format(id, tostring(url)))
		local ok, res = pcall(game.HttpGet, game, url, ...)
		if ok then
			capture(("[HTTPGET #%d]: %s"):format(id, tostring(url)), res)
			return res
		end
		logError(("Tải link #%d thất bại (%s)"):format(id, tostring(url)), res)
		capture(("[HTTPGET #%d]: %s"):format(id, tostring(url)), "-- [LỖI TẢI LINK]")
		return ""
	end
	local gameProxy = setmetatable({ HttpGet = httpGet, HttpGetAsync = httpGet }, {
		__index = function(_, k)
			local v = game[k]
			if type(v) == "function" then return function(_, ...) return v(game, ...) end end
			return v
		end,
	})
	local function wrapRequest(orig)
		if type(orig) ~= "function" then return nil end
		return function(opts)
			local res = orig(opts)
			pcall(function()
				count += 1
				local u = type(opts) == "table" and (opts.Url or opts.url) or "?"
				log("INFO", ("request #%d → %s"):format(count, tostring(u)))
				local method = tostring(type(opts) == "table" and opts.Method or "GET"):upper()
				if method == "GET" and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then
					capture(("[REQUEST #%d]: %s"):format(count, tostring(u)), res.Body)
				end
			end)
			return res
		end
	end
	local function trap(code, chunkName)
		if type(code) ~= "string" then return realLoadstring(code, chunkName) end
		count += 1
		local id = count
		local name = (type(chunkName) == "string" and chunkName ~= "") and chunkName:gsub("^=", "") or ("CHUNK#" .. id)
		capture(("[LOADSTRING #%d] chunk: %s"):format(id, name), code)
		log("INFO", ("loadstring #%d (%s, %d ký tự)"):format(id, name, #code))
		local fn, err = compile(code, name)
		if not fn then
			logError(("Cú pháp lỗi trong %s"):format(name), err)
			return nil, err
		end
		setfenvFn(fn, envProxy)
		return fn
	end
	envProxy = setmetatable({
		game = gameProxy, loadstring = trap,
		request = wrapRequest(request), http_request = wrapRequest(http_request),
	}, { __index = function(_, k) local v = env[k] if v == nil then v = baseEnv[k] end return v end })

	local fn, err = compile(rawCode, "INPUT")
	if not fn then
		logError("Lỗi cú pháp ban đầu", err)
		outBox.Text = "❌ Lỗi cú pháp ban đầu:\n" .. tostring(err)
		setStatus("Lỗi cú pháp, xem tab Log", C.err)
		return
	end
	setfenvFn(fn, envProxy)
	log("INFO", "Bóc tách: bắt đầu chạy")
	runThread(fn, "Bóc tách")
end)

------------------------------------------------------------------
-- TAB 2: ANTI-FREEZE
------------------------------------------------------------------
local gScroll = scroller(pgGuard, UDim2.fromScale(1, 1))
new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, gScroll)
pad(gScroll, 0, 0, 6, 8)

local function card(h, order)
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, h), BackgroundColor3 = C.panel, BorderSizePixel = 0, LayoutOrder = order }, gScroll)
	round(f, 10) stroke(f)
	return f
end

local function toggleCard(order, title, desc, cb)
	local f = card(50, order)
	label(f, title, 13, C.text, Enum.Font.GothamMedium, UDim2.fromOffset(12, 7), UDim2.new(1, -70, 0, 18))
	label(f, desc, 10, C.sub, Enum.Font.Gotham, UDim2.fromOffset(12, 26), UDim2.new(1, -70, 0, 16))
	local pill = new("Frame", { Size = UDim2.fromOffset(40, 22), Position = UDim2.new(1, -52, 0.5, -11), BackgroundColor3 = C.panel2, BorderSizePixel = 0 }, f)
	round(pill, 11)
	local knob = new("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3), BackgroundColor3 = C.text, BorderSizePixel = 0 }, pill)
	round(knob, 8)
	local on = false
	local function set(v)
		on = v
		tween(pill, { BackgroundColor3 = on and C.ok or C.panel2 })
		tween(knob, { Position = on and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3) })
		cb(on)
	end
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, f)
	hit.MouseButton1Click:Connect(function() set(not on) end)
	return set
end

toggleCard(1, "Bảo vệ chống đơ", "Chặn spam luồng, tự nhường frame cho vòng lặp", function(v)
	Guard.enabled = v
	log("INFO", "Anti-Freeze: " .. (v and "BẬT" or "TẮT"))
	setStatus("Anti-Freeze " .. (v and "đang bật" or "đã tắt"), v and C.ok or C.warn)
end)
toggleCard(2, "Tự dừng luồng gây lag", "Khi lag liên tục, dừng luồng mới nhất (có thể dừng nhầm)", function(v)
	Guard.autoKill = v
	log("INFO", "Tự dừng luồng gây lag: " .. (v and "BẬT" or "TẮT"))
end)

-- thông số
local params = card(112, 3)
label(params, "Thông số", 12, C.text, Enum.Font.GothamBold, UDim2.fromOffset(12, 6), UDim2.new(1, -24, 0, 16))
local function paramRow(y, text, default, apply)
	label(params, text, 11, C.sub, Enum.Font.Gotham, UDim2.fromOffset(12, y + 5), UDim2.new(1, -110, 0, 16))
	local tb = textbox(params, UDim2.fromOffset(70, 24), UDim2.new(1, -82, 0, y), "", false)
	tb.Text = tostring(default) tb.TextXAlignment = Enum.TextXAlignment.Center
	tb.FocusLost:Connect(function()
		local n = tonumber(tb.Text)
		if n then apply(n) else tb.Text = tostring(default) end
	end)
end
paramRow(26, "Giới hạn tạo luồng / giây", Guard.limit, function(n) Guard.limit = math.clamp(n, 20, 5000) end)
paramRow(54, "Nhường frame sau (ms)", Guard.yieldAfter * 1000, function(n) Guard.yieldAfter = math.clamp(n, 20, 1000) / 1000 end)
paramRow(82, "Ngưỡng treo máy (giây)", Guard.stallSec, function(n) Guard.stallSec = math.clamp(n, 0.5, 30) end)

-- thống kê
local stats = card(78, 4)
label(stats, "Thống kê", 12, C.text, Enum.Font.GothamBold, UDim2.fromOffset(12, 6), UDim2.new(1, -24, 0, 16))
local tiles = {}
for i, cap in ipairs({ "FPS", "Chặn spawn", "Nhường frame", "Đã ngắt" }) do
	local t = new("Frame", { Size = UDim2.new(0.25, -8, 0, 36), Position = UDim2.new(0.25 * (i - 1), 6, 0, 26), BackgroundColor3 = C.panel2, BorderSizePixel = 0 }, stats)
	round(t, 8)
	local v = label(t, "0", 14, C.text, Enum.Font.GothamBold, UDim2.fromOffset(0, 2), UDim2.new(1, 0, 0, 18))
	v.TextXAlignment = Enum.TextXAlignment.Center
	local c = label(t, cap, 9, C.sub, Enum.Font.Gotham, UDim2.fromOffset(0, 20), UDim2.new(1, 0, 0, 12))
	c.TextXAlignment = Enum.TextXAlignment.Center
	tiles[i] = v
end
local hookInfo = card(30, 5)
label(hookInfo, hasHook and "Watchdog (debug.sethook): có hỗ trợ" or "Watchdog (debug.sethook): executor không hỗ trợ, dùng cơ chế nhường frame",
	10, hasHook and C.ok or C.warn, Enum.Font.Gotham, UDim2.fromOffset(12, 7), UDim2.new(1, -24, 0, 16))

function App.updateStats()
	tiles[1].Text = tostring(Guard.fps)
	tiles[2].Text = tostring(Guard.blocked)
	tiles[3].Text = tostring(Guard.yielded)
	tiles[4].Text = tostring(Guard.killed)
end

------------------------------------------------------------------
-- TAB 3: LOG
------------------------------------------------------------------
local filter = "ALL"
local chips = {}
local chipBar = new("Frame", { Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1 }, pgLog)
local function chip(key, text, x, w)
	local b = button(chipBar, text, C.panel2, UDim2.fromOffset(w, 26), UDim2.fromOffset(x, 0))
	chips[key] = b
	return b
end
chip("ALL", "Tất cả", 0, 56) chip("ERR", "Lỗi", 60, 44) chip("WARN", "Cảnh báo", 108, 66) chip("INFO", "Info", 178, 44)
local btnLogCopy  = button(chipBar, "📋 Copy", C.panel2, UDim2.fromOffset(64, 26), UDim2.new(1, -106, 0, 0))
local btnLogClear = button(chipBar, "Xoá", C.panel2, UDim2.fromOffset(38, 26), UDim2.new(1, -38, 0, 0))

local logList = scroller(pgLog, UDim2.new(1, 0, 1, -32), UDim2.fromOffset(0, 32))
logList.BackgroundTransparency = 0 logList.BackgroundColor3 = C.bg
round(logList, 8) stroke(logList) pad(logList, 6)
new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, logList)

local labels = {}
local function addEntry(e)
	local hex = LVL[e.lvl]:ToHex()
	local text = ('<font color="#%s">%s</font>  <font color="#%s"><b>%s</b></font>  %s'):format(C.sub:ToHex(), e.t, hex, e.lvl, esc(e.msg))
	if e.ctx then text ..= ('\n<font color="#%s">%s</font>'):format(C.sub:ToHex(), esc(e.ctx)) end
	local l = new("TextLabel", {
		Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = C.panel,
		BorderSizePixel = 0, RichText = true, TextWrapped = true, Text = text, TextColor3 = C.text,
		Font = Enum.Font.Code, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = e.id,
	}, logList)
	round(l, 6) pad(l, 8, 5)
	labels[e] = l
end
local function scrollBottom()
	realTask.defer(function() logList.CanvasPosition = Vector2.new(0, 1e6) end)
end
local function renderLog()
	for _, l in pairs(labels) do l:Destroy() end
	labels = {}
	for _, e in ipairs(LOGS) do
		if filter == "ALL" or e.lvl == filter then addEntry(e) end
	end
	scrollBottom()
end
local function selectFilter(key)
	filter = key
	for k, b in pairs(chips) do setBase(b, k == key and C.accent or C.panel2) end
	renderLog()
end
for k, b in pairs(chips) do b.MouseButton1Click:Connect(function() selectFilter(k) end) end

function App.onLog(e)
	if filter == "ALL" or e.lvl == filter then addEntry(e) scrollBottom() end
	if e.lvl == "ERR" then
		setStatus(e.msg:sub(1, 80), C.err)
		if currentTab ~= "Log" then unseenErr += 1 refreshBadge() end
	end
end
function App.onTrim(old)
	local l = labels[old]
	if l then l:Destroy() labels[old] = nil end
end

btnLogCopy.MouseButton1Click:Connect(function()
	local out = {}
	for _, e in ipairs(LOGS) do
		out[#out + 1] = ("[%s] %s  %s"):format(e.t, e.lvl, e.msg)
		if e.ctx then out[#out + 1] = e.ctx end
	end
	clipboard(table.concat(out, "\n"))
	btnLogCopy.Text = "✅ Đã copy"
	realTask.delay(1.5, function() btnLogCopy.Text = "📋 Copy" end)
end)
btnLogClear.MouseButton1Click:Connect(function()
	LOGS = {}
	renderLog()
	unseenErr = 0 refreshBadge()
end)

-- bắt lỗi console (chỉ lỗi), giới hạn tốc độ để tránh spam
local cWin, cCnt = 0, 0
local logConn = LogService.MessageOut:Connect(function(msg, typ)
	if typ ~= Enum.MessageType.MessageError then return end
	local now = os.clock()
	if now - cWin > 1 then cWin, cCnt = now, 0 end
	cCnt += 1
	if cCnt > 10 then return end
	log("ERR", "[Console] " .. msg, errContext(msg))
end)


------------------------------------------------------------------
-- TAB 4: GỬI DISCORD (webhook của riêng bạn, không lưu lại)
------------------------------------------------------------------
label(pgSend, "Webhook URL (link bí mật, chỉ dán lúc dùng, tool không lưu)", 11, C.sub, Enum.Font.Gotham, UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 16))
local hookBox = textbox(pgSend, UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 20), "https://discord.com/api/webhooks/...", false)
local btnSendDump = button(pgSend, "📤 Gửi kết quả bóc tách", C.accent, UDim2.new(0.5, -4, 0, 34), UDim2.fromOffset(0, 62))
local btnSendLog  = button(pgSend, "📤 Gửi Log", C.panel2, UDim2.new(0.5, -4, 0, 34), UDim2.new(0.5, 4, 0, 62))
local sendInfo = label(pgSend, "Kết quả được gửi dưới dạng file .lua đính kèm. Sau đó mở Discord và bấm tải file về máy.\nChỉ dùng webhook của kênh mà mình bạn xem được. Cần executor có hàm request.", 11, C.sub, Enum.Font.Gotham, UDim2.fromOffset(0, 106), UDim2.new(1, 0, 0, 60))
sendInfo.TextWrapped = true sendInfo.TextYAlignment = Enum.TextYAlignment.Top

local function sendDiscord(filename, data)
	local url = hookBox.Text:gsub("%s", "")
	if not (url:match("^https://discord%.com/api/webhooks/") or url:match("^https://discordapp%.com/api/webhooks/")) then
		setStatus("Link webhook không hợp lệ", C.warn)
		log("WARN", "Gửi Discord: link webhook không hợp lệ")
		return
	end
	if not httpReq then
		setStatus("Executor không hỗ trợ request", C.err)
		log("ERR", "Gửi Discord: executor không có hàm request/http_request")
		return
	end
	if data == "" then setStatus("Chưa có dữ liệu để gửi", C.warn) return end
	setStatus("Đang gửi lên Discord...", C.info)
	realTask.spawn(function()
		local boundary = "----DGP" .. os.time() .. math.random(1000, 9999)
		local payload = HttpService:JSONEncode({
			content = "Deobfuscator Pro: " .. filename,
			attachments = { { id = 0, filename = filename } },
		})
		local body = "--" .. boundary .. "\r\nContent-Disposition: form-data; name=\"payload_json\"\r\nContent-Type: application/json\r\n\r\n" .. payload
			.. "\r\n--" .. boundary .. "\r\nContent-Disposition: form-data; name=\"files[0]\"; filename=\"" .. filename .. "\"\r\nContent-Type: text/plain\r\n\r\n" .. data
			.. "\r\n--" .. boundary .. "--\r\n"
		local ok, res = pcall(httpReq, {
			Url = url, Method = "POST",
			Headers = { ["Content-Type"] = "multipart/form-data; boundary=" .. boundary },
			Body = body,
		})
		if ok and type(res) == "table" and res.StatusCode and res.StatusCode >= 200 and res.StatusCode < 300 then
			log("INFO", ("Đã gửi %s lên Discord (%d KB)"):format(filename, math.ceil(#data / 1024)))
			setStatus("Đã gửi lên Discord", C.ok)
		else
			local code = ok and type(res) == "table" and res.StatusCode or "?"
			local detail = ok and type(res) == "table" and tostring(res.Body or "") or tostring(res)
			log("ERR", ("Gửi Discord thất bại (mã %s): %s"):format(tostring(code), detail:sub(1, 200)))
			setStatus("Gửi Discord thất bại, xem tab Log", C.err)
		end
	end)
end

btnSendDump.MouseButton1Click:Connect(function()
	sendDiscord("Dump_" .. os.time() .. ".lua", table.concat(dump, "\n"))
end)
btnSendLog.MouseButton1Click:Connect(function()
	local out = {}
	for _, e in ipairs(LOGS) do
		out[#out + 1] = ("[%s] %s  %s"):format(e.t, e.lvl, e.msg)
		if e.ctx then out[#out + 1] = e.ctx end
	end
	sendDiscord("Log_" .. os.time() .. ".txt", table.concat(out, "\n"))
end)

------------------------------------------------------------------
-- Vòng lặp chính (Heartbeat)
------------------------------------------------------------------
local lagFrames, acc, lastLagLog, lastBlocked, lastYielded = 0, 0, 0, 0, 0
local hb = RunService.Heartbeat:Connect(function(dt)
	lastBeat = os.clock()
	Guard.fps = math.floor(1 / math.max(dt, 0.001))
	if Guard.enabled then
		if dt > Guard.lagSec then
			lagFrames += 1
			if os.clock() - lastLagLog > 2 then
				lastLagLog = os.clock()
				log("WARN", ("Lag: 1 frame mất %d ms"):format(dt * 1000))
			end
		else
			lagFrames = 0
		end
		if Guard.autoKill and lagFrames >= 3 then
			lagFrames = 0
			if killNewest() then log("WARN", "Đã dừng luồng mới nhất do lag liên tục") end
		end
	end
	acc += dt
	if acc >= 0.5 then
		acc = 0
		if Guard.blocked > lastBlocked then
			log("WARN", ("Đã chặn %d lần tạo luồng (vượt %d/giây)"):format(Guard.blocked - lastBlocked, Guard.limit))
			lastBlocked = Guard.blocked
		end
		if Guard.yielded > lastYielded then
			log("INFO", ("Đã nhường frame %d lần (vòng lặp chạy quá lâu)"):format(Guard.yielded - lastYielded))
			lastYielded = Guard.yielded
		end
		App.updateStats()
		if dirty and os.clock() - lastRefresh > 0.3 then refreshOutput() end
	end
end)

------------------------------------------------------------------
function App.destroy()
	Guard.enabled = false
	pcall(function() hb:Disconnect() end)
	pcall(function() logConn:Disconnect() end)
	pcall(function() dragConn:Disconnect() end)
	for _, k in ipairs({ "task", "coroutine", "spawn", "delay", "loadstring", "__AFGchk" }) do env[k] = oldEnv[k] end
	pcall(function() gui:Destroy() end)
end
btnClose.MouseButton1Click:Connect(function() App.destroy() end)

selectTab("Main")
selectFilter("ALL")
log("INFO", "Đã khởi động. Hook ngắt vòng lặp: " .. (hasHook and "có" or "không") .. " | setfenv: " .. (setfenvFn and "có" or "không"))
setStatus("Sẵn sàng", C.ok)

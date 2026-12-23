-- BF Explorer v2.3: a small Dex-style explorer for developing scripts.
--  Explorer : instance tree (game, nil instances, loaded modules, all scripts) + properties editor
--  Script   : view / copy / save the source of any Script, LocalScript or ModuleScript (decompile)
--  Remotes  : remote spy (FireServer / InvokeServer) + scan all remotes + replay
--  Logs     : output, warnings, errors, script errors + errors of this tool (copy / save)
--  Tools    : ESP (selected node / tap to pick, box or highlight), dump scripts to files, saveinstance, executor API check
-- Files are written to the executor workspace folder "BFExplorer/".
--[[ =====================================================================================================
BF Explorer v2.3 - NOTES FOR WHOEVER EDITS THIS FILE NEXT (the user, or any Claude account that has no memory of
earlier chats; read this block first, it replaces the chat history)

WHAT IT IS
  A Dex-style explorer for Roblox, run from a mobile executor (Roblox is in Vietnamese; the user writes Vietnamese,
  so reply to the user in Vietnamese). Tabs: Explorer / Script / Remotes / Logs / Tools. Floating round "EX" button
  shows or hides the window; "-" hides it; "X" asks "Close BF Explorer? Yes / No" before unloading.

HOUSE RULES (set by the user - keep following them)
  1. VERSION: bump X.version AND the version in this header on every edit. Small update = +0.1 (2.2 -> 2.3),
     big update = +1 (2.x -> 3.0). Add a line to the CHANGELOG below.
  2. KEEP ONE SINGLE FILE. The user sends this one file to Claude for review, so do not split it into several
     loadstring files.
  3. LUA LIMIT: at most 200 active `local` variables at the top level of the chunk (a script that exceeds it does
     not compile and nothing shows). Count was 181 after the ESP block was scoped (v2.2). So: wrap every NEW feature
     in `do ... end` (or a `setupX(X)` function), put its state in one table, and only keep a local at top level when
     other code needs it. If room runs out, refactor the tabs into setupExplorer / setupRemotes / setupLogs /
     setupTools functions that share the table X (still one file).
  4. Answer in Vietnamese, short and practical; the user tests on a phone and reports with screenshots.

DESIGN DECISIONS WORTH KNOWING
  - Explorer rows are NOT children of the ScrollingFrame. They live in `treeView` (non-scrolling, clipped) and are
    positioned at (idx-1)*ROW - scrollY. The transparent ScrollingFrame `treeList` on top only gives touch
    scrolling + scrollbar and detects taps (short press = select, drag = scroll). Reason: rows placed at huge canvas
    offsets stopped rendering far down long lists. Canvas = rows*ROW + one window of empty space (setCanvas) so the
    last rows are always reachable; ElasticBehavior = Never. The "Tree debug info" button in Tools writes the numbers
    (rows, canvas, scroll) to Logs in case rows are still missing.
  - Search / type filters (chips under the search box: All, Part, Model, NPC, Player, Folder, Script, LocalScript,
    ModuleScript, Remote, GUI, Value, Tool, Sound) scan game:GetDescendants() in a background task, cap 2000 results,
    and combine with the search text (`class:Remote` still works). Reveal / Goto resets the filter to All.
  - ESP (Tools tab, inside its own do-block): "ESP selected node" (the node selected in Explorer; a folder = its
    first 30 children), "ESP tap to pick" (tap a player / NPC / part in the map -> ESP + full path such as
    Workspace.Enemies.Goblin, tap again to remove; turning it off clears the picks), "ESP type" 1 = SelectionBox
    around the part (default), 2 = Highlight. Targets refresh every 0.3 s; all ESP objects live in a Folder
    "BFESP" under the gui host and are destroyed on unload.
  - Script source needs the executor's decompile (LocalScript / ModuleScript only; server Scripts have no client
    source). Tools tab has an executor-API check.
  - Everything connected goes through track(...) / onCleanup(...) so X.unload() removes it all; re-running the
    script unloads the previous copy first (genv.BFX).

UNTESTED: the author (Claude) cannot run Roblox/Luau; every change is written blind and tested by the user on
device, so keep edits small and ask for a screenshot when something looks wrong.

CHANGELOG
  v2.3  header notes / changelog only (no code change)
  v2.2  type filter chips in the Explorer tab (All, Part, Model, NPC, Player, Folder, Script, LocalScript, ModuleScript,
        Remote, GUI, Value, Tool, Sound); search cap 500 -> 2000
  v2.1  canvas padding = one window instead of 4 rows; "Tree debug info" button
  v2.0  ESP in Tools (selected node / tap to pick, box or highlight); canvas padding fix attempt for missing last rows
  v1.2  Explorer scroll rewritten (rows outside the ScrollingFrame, fixes rows vanishing far down the list);
        "X" button asks Yes / No before closing
  v1.1  and earlier: base explorer, properties, script viewer, remote spy, logs, tools
===================================================================================================== ]]

local genv = (getgenv and getgenv()) or _G
if genv.BFX and genv.BFX.unload then pcall(genv.BFX.unload) end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local LogService = game:GetService("LogService")
local ScriptContext = game:GetService("ScriptContext")
local CollectionService = game:GetService("CollectionService")
local LP = Players.LocalPlayer

local X = { version = "2.3" }
genv.BFX = X
local alive = true
local conns, cleanups = {}, {}
local function track(c) conns[#conns + 1] = c; return c end
local function onCleanup(f) cleanups[#cleanups + 1] = f end

-- ===================================================================================================
-- Logging (captures everything from the very start, so errors while building the UI are kept too)
-- ===================================================================================================
local logs, LOG_CAP = {}, 1500
local logsDirty = true
local function addLog(level, text, src)
	text = tostring(text)
	local now = os.clock()
	local last = logs[#logs]
	if last and last.text == text and last.level == level and now - last.t < 3 then
		last.rep = (last.rep or 1) + 1   -- identical spam: count it instead of adding a line
		last.t = now
		logsDirty = true
		return
	end
	logs[#logs + 1] = { t = now, level = level, text = text, src = src or "X" }
	if #logs > LOG_CAP + 100 then
		local keep = {}
		for i = #logs - LOG_CAP + 1, #logs do keep[#keep + 1] = logs[i] end
		logs = keep
	end
	logsDirty = true
end
X.log = addLog

-- run fn(...) and log (instead of losing) any error, with a traceback
local function guard(name, fn, ...)
	local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 2) end, ...)
	if not ok then addLog("ERROR", ("[%s] %s"):format(name, tostring(err)), "X") end
	return ok, err
end
X.guard = guard

local function msgLevel(t)
	if t == Enum.MessageType.MessageError then return "ERROR" end
	if t == Enum.MessageType.MessageWarning then return "WARN" end
	if t == Enum.MessageType.MessageInfo then return "INFO" end
	return "OUT"
end
pcall(function()
	for _, m in ipairs(LogService:GetLogHistory()) do addLog(msgLevel(m.messageType), m.message, "Output") end
end)
track(LogService.MessageOut:Connect(function(msg, t) addLog(msgLevel(t), msg, "Output") end))
track(ScriptContext.Error:Connect(function(msg, trace, scr)
	addLog("ERROR", "[trace] " .. tostring(msg) .. "\n" .. tostring(trace) .. (scr and ("\n  script: " .. scr:GetFullName()) or ""), "Script")
end))
addLog("INFO", "BF Explorer " .. X.version .. " starting", "X")

-- ===================================================================================================
-- Helpers: paths, value <-> string, serializer
-- ===================================================================================================
local KEYWORDS = {}
for w in ("and break do else elseif end false for function if in local nil not or repeat return then true until while continue"):gmatch("%a+") do KEYWORDS[w] = true end
local function ident(s) return type(s) == "string" and s:match("^[%a_][%w_]*$") ~= nil and not KEYWORDS[s] end

-- Lua expression that finds the instance again, e.g. workspace.Map["WaterBase-Plane"]
local function pathOf(inst)
	if typeof(inst) ~= "Instance" then return tostring(inst) end
	if inst == game then return "game" end
	local chain, cur = {}, inst
	while cur and cur ~= game do table.insert(chain, 1, cur); cur = cur.Parent end
	if cur ~= game then return ("nil --[[ not in game: %s ]]"):format(inst:GetFullName()) end
	local s
	for i, o in ipairs(chain) do
		if i == 1 then
			s = (o == workspace) and "workspace" or ("game:GetService(%q)"):format(o.ClassName)
		elseif i == 2 and o == LP and chain[1] == Players then
			s = s .. ".LocalPlayer"
		else
			s = s .. (ident(o.Name) and ("." .. o.Name) or ("[%q]"):format(o.Name))
		end
	end
	return s
end

local function fnum(n)
	if n ~= n then return "nan" end
	if math.abs(n) >= 1e9 then return tostring(n) end
	local s = ("%.3f"):format(n)
	s = s:gsub("0+$", ""):gsub("%.$", "")
	if s == "-0" or s == "" then s = "0" end
	return s
end

local function valStr(v)
	local t = typeof(v)
	if t == "number" then return fnum(v)
	elseif t == "Vector3" then return ("%s, %s, %s"):format(fnum(v.X), fnum(v.Y), fnum(v.Z))
	elseif t == "Vector2" then return ("%s, %s"):format(fnum(v.X), fnum(v.Y))
	elseif t == "Color3" then return ("%d, %d, %d"):format(math.floor(v.R * 255 + 0.5), math.floor(v.G * 255 + 0.5), math.floor(v.B * 255 + 0.5))
	elseif t == "CFrame" then local p = v.Position; return ("%s, %s, %s"):format(fnum(p.X), fnum(p.Y), fnum(p.Z))
	elseif t == "UDim2" then return ("%s, %s, %s, %s"):format(fnum(v.X.Scale), fnum(v.X.Offset), fnum(v.Y.Scale), fnum(v.Y.Offset))
	elseif t == "EnumItem" then return v.Name
	elseif t == "Instance" then return v.Name
	elseif t == "string" then return v
	elseif t == "nil" then return "nil"
	end
	return tostring(v)
end

local function nums(text)
	local t = {}
	for n in text:gmatch("-?%d*%.?%d+") do t[#t + 1] = tonumber(n) end
	return t
end

-- text -> value of the same type as `old`; nil when it cannot be parsed
local function parseVal(old, text)
	local t = typeof(old)
	if t == "number" then return tonumber(text)
	elseif t == "string" then return text
	elseif t == "Vector3" then local n = nums(text); if #n >= 3 then return Vector3.new(n[1], n[2], n[3]) end
	elseif t == "Vector2" then local n = nums(text); if #n >= 2 then return Vector2.new(n[1], n[2]) end
	elseif t == "Color3" then
		local n = nums(text)
		if #n >= 3 then
			if text:find("%.") then return Color3.new(n[1], n[2], n[3]) end
			return Color3.fromRGB(n[1], n[2], n[3])
		end
	elseif t == "UDim2" then local n = nums(text); if #n >= 4 then return UDim2.new(n[1], n[2], n[3], n[4]) end
	elseif t == "CFrame" then
		local n = nums(text)
		if #n >= 12 then return CFrame.new(unpack(n, 1, 12)) end
		if #n >= 3 then return CFrame.new(n[1], n[2], n[3]) * old.Rotation end   -- position only, keep the rotation
	elseif t == "EnumItem" then
		for _, it in ipairs(old.EnumType:GetEnumItems()) do
			if it.Name:lower() == text:lower() or tostring(it.Value) == text then return it end
		end
	end
	return nil
end
local EDITABLE = { number = true, string = true, Vector3 = true, Vector2 = true, Color3 = true, UDim2 = true, CFrame = true, EnumItem = true }

-- Lua-code serializer for remote arguments
local function ser(v, d)
	d = d or 0
	local t = typeof(v)
	if t == "string" then
		local s = v
		if #s > 300 then s = s:sub(1, 300) .. "..." end
		return ("%q"):format(s)
	elseif t == "number" or t == "boolean" then return tostring(v)
	elseif t == "nil" then return "nil"
	elseif t == "Instance" then return pathOf(v)
	elseif t == "Vector3" then return ("Vector3.new(%s, %s, %s)"):format(fnum(v.X), fnum(v.Y), fnum(v.Z))
	elseif t == "Vector2" then return ("Vector2.new(%s, %s)"):format(fnum(v.X), fnum(v.Y))
	elseif t == "CFrame" then
		local c = { v:GetComponents() }
		for i = 1, #c do c[i] = fnum(c[i]) end
		return "CFrame.new(" .. table.concat(c, ", ") .. ")"
	elseif t == "Color3" then return ("Color3.fromRGB(%d, %d, %d)"):format(math.floor(v.R * 255 + 0.5), math.floor(v.G * 255 + 0.5), math.floor(v.B * 255 + 0.5))
	elseif t == "EnumItem" then return tostring(v)
	elseif t == "table" then
		if d >= 3 then return "{...}" end
		local parts, n, len = {}, 0, #v
		for k, val in pairs(v) do
			n = n + 1
			if n > 25 then parts[#parts + 1] = "..."; break end
			if type(k) == "number" and k >= 1 and k <= len then parts[#parts + 1] = ser(val, d + 1)
			elseif type(k) == "string" and ident(k) then parts[#parts + 1] = k .. " = " .. ser(val, d + 1)
			else parts[#parts + 1] = "[" .. ser(k, d + 1) .. "] = " .. ser(val, d + 1) end
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return "nil --[[ " .. tostring(v) .. " ]]"
end

local function sanitize(s) return (tostring(s):gsub("[^%w%._%- ]", "_")) end
local function ensureFolder(p)
	pcall(function() if makefolder and isfolder and not isfolder(p) then makefolder(p) end end)
end

-- source of a script (decompile, else .Source); runs in its own thread with a timeout because decompile can hang
local function getSource(scr, timeout)
	local result, done = nil, false
	task.spawn(function()
		local src, how
		if decompile then
			local ok, s = pcall(decompile, scr)
			if ok and type(s) == "string" and s ~= "" then src, how = s, "decompile"
			elseif not ok then how = "decompile error: " .. tostring(s) end
		end
		if not src then
			local ok, s = pcall(function() return scr.Source end)
			if ok and type(s) == "string" and s ~= "" then src, how = s, "Source" end
		end
		result = { src = src, how = how or "no source available (executor has no decompile?)" }
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < (timeout or 20) do task.wait(0.1) end
	if not done then return nil, "timeout" end
	return result.src, result.how
end

-- ===================================================================================================
-- UI building blocks
-- ===================================================================================================
local C = {
	bg = Color3.fromRGB(34, 34, 37), side = Color3.fromRGB(42, 42, 46), panel = Color3.fromRGB(56, 56, 62),
	line = Color3.fromRGB(80, 80, 86), accent = Color3.fromRGB(214, 48, 60), text = Color3.fromRGB(238, 238, 240),
	dim = Color3.fromRGB(160, 160, 166), green = Color3.fromRGB(110, 225, 130), yellow = Color3.fromRGB(240, 190, 70),
}
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end
local function label(parent, text, props)
	local p = { Text = text, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text, BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left }
	for k, v in pairs(props or {}) do p[k] = v end
	return new("TextLabel", p, parent)
end
local function tbtn(parent, text, cb, color)
	local b = new("TextButton", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.text, BackgroundColor3 = color or C.panel,
		BorderSizePixel = 0, AutoButtonColor = true, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 24),
	}, parent)
	corner(b, 5)
	new("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, b)
	if cb then b.MouseButton1Click:Connect(function() guard("click " .. text, cb, b) end) end
	return b
end
local function hbar(parent, pos, size, scroll, right)
	local f
	if scroll then
		f = new("ScrollingFrame", {
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X,
			CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, Position = pos, Size = size,
		}, parent)
	else
		f = new("Frame", { BackgroundTransparency = 1, Position = pos, Size = size }, parent)
	end
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), VerticalAlignment = Enum.VerticalAlignment.Center,
		HorizontalAlignment = right and Enum.HorizontalAlignment.Right or Enum.HorizontalAlignment.Left, SortOrder = Enum.SortOrder.LayoutOrder,
	}, f)
	return f
end

-- scrolling text viewer: long text is split into several labels (one huge label can fail to render)
local function textView(parent, pos, size)
	local sf = new("ScrollingFrame", {
		BackgroundColor3 = C.side, BorderSizePixel = 0, Position = pos, Size = size, ScrollBarThickness = 5,
		ScrollingDirection = Enum.ScrollingDirection.XY, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.XY,
	}, parent)
	corner(sf, 6)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, sf)
	new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingTop = UDim.new(0, 4) }, sf)
	local view = { sf = sf, labels = {} }
	function view.set(text, rich, numbered)
		for _, l in ipairs(view.labels) do l:Destroy() end
		view.labels = {}
		local lines = {}
		for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
		local i, n, part = 1, #lines, 0
		while i <= n do
			local buf, cnt, chars = {}, 0, 0
			while i <= n and cnt < 80 and chars < 5000 do
				local ln = lines[i]
				if #ln > 1500 then ln = ln:sub(1, 1500) .. " ...[line cut, use Copy for the full text]" end
				if numbered then ln = ("%4d  %s"):format(i, ln) end
				buf[#buf + 1] = ln
				chars = chars + #ln + 1
				cnt = cnt + 1
				i = i + 1
			end
			part = part + 1
			view.labels[#view.labels + 1] = new("TextLabel", {
				Text = table.concat(buf, "\n"), RichText = rich and true or false, Font = Enum.Font.Code, TextSize = 12,
				TextColor3 = C.text, BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = false, AutomaticSize = Enum.AutomaticSize.XY,
				Size = UDim2.fromOffset(0, 0), LayoutOrder = part,
			}, sf)
		end
	end
	function view.toBottom()
		task.defer(function()
			if sf.Parent then sf.CanvasPosition = Vector2.new(0, math.max(0, sf.AbsoluteCanvasSize.Y - sf.AbsoluteSize.Y)) end
		end)
	end
	return view
end

-- ===================================================================================================
-- Window
-- ===================================================================================================
local host = (gethui and gethui()) or game:GetService("CoreGui")
local gui = new("ScreenGui", { Name = "BFExplorer", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 50 }, host)
onCleanup(function() gui:Destroy() end)

local W, H = 660, 380
local root = new("Frame", {
	Name = "Root", Size = UDim2.fromOffset(W, H), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
	BackgroundColor3 = C.bg, BorderSizePixel = 0, Active = true,
}, gui)
corner(root, 10)
local cam = workspace.CurrentCamera
local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
local uiscale = new("UIScale", { Scale = math.clamp(math.min(vp.X * 0.9 / W, vp.Y * 0.85 / H), 0.5, 1.2) }, root)

local header = new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1 }, root)
label(header, "BF Explorer", { Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = C.accent, Size = UDim2.new(1, -120, 1, 0), Position = UDim2.fromOffset(14, 0) })
local function hdrBtn(text, x)
	local b = new("TextButton", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.dim, AutoButtonColor = false,
		BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.fromOffset(26, 24), Position = UDim2.new(1, x, 0, 6),
	}, header)
	corner(b, 6)
	return b
end
local minBtn, closeBtn = hdrBtn("-", -66), hdrBtn("X", -34)

local dragging, ds, sp
track(header.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		dragging, ds, sp = true, i.Position, root.Position
	end
end))
track(UIS.InputChanged:Connect(function(i)
	if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
		local d = i.Position - ds
		root.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
	end
end))
track(UIS.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
end))

-- round floating button: tap to show / hide, drag to move
local EX_SIZE = 44
local fab = new("TextButton", {
	Name = "Toggle", Text = "EX", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.text, AutoButtonColor = false,
	BackgroundColor3 = C.bg, BorderSizePixel = 0, Size = UDim2.fromOffset(EX_SIZE, EX_SIZE), Position = UDim2.fromOffset(20, 180), ZIndex = 20,
}, gui)
corner(fab, EX_SIZE / 2)
new("UIStroke", { Color = C.accent, Thickness = 2.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, fab)
local fDrag, fStart, fOrigin, fMoved = false, nil, nil, false
track(fab.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		fDrag, fMoved = true, false
		fStart = Vector2.new(i.Position.X, i.Position.Y)
		fOrigin = Vector2.new(fab.Position.X.Offset, fab.Position.Y.Offset)
	end
end))
track(UIS.InputChanged:Connect(function(i)
	if fDrag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
		local d = Vector2.new(i.Position.X, i.Position.Y) - fStart
		if d.Magnitude > 6 then fMoved = true end
		if fMoved then
			local sz = gui.AbsoluteSize
			fab.Position = UDim2.fromOffset(math.clamp(fOrigin.X + d.X, 0, math.max(0, sz.X - EX_SIZE)), math.clamp(fOrigin.Y + d.Y, 0, math.max(0, sz.Y - EX_SIZE)))
		end
	end
end))
track(UIS.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		if fDrag and not fMoved then root.Visible = not root.Visible end
		fDrag = false
	end
end))
minBtn.MouseButton1Click:Connect(function() root.Visible = false end)
local confirm = new("Frame", { Name = "ConfirmClose", Visible = false, Active = true, BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), ZIndex = 200 }, root)
corner(confirm, 10)
local box = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(300, 120), BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 201 }, confirm)
corner(box, 8)
label(box, "Close BF Explorer?", { Font = Enum.Font.GothamBold, TextSize = 15, Size = UDim2.new(1, 0, 0, 40), Position = UDim2.fromOffset(0, 8), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 202 })
local function confirmBtn(text, x, color)
	local b = new("TextButton", { Text = text, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.text, AutoButtonColor = true, BackgroundColor3 = color, BorderSizePixel = 0, Size = UDim2.fromOffset(120, 34), Position = UDim2.new(0.5, x, 1, -46), ZIndex = 202 }, box)
	corner(b, 6)
	return b
end
local yesBtn, noBtn = confirmBtn("Yes", -130, C.accent), confirmBtn("No", 10, C.side)
closeBtn.MouseButton1Click:Connect(function() confirm.Visible = true end)
noBtn.MouseButton1Click:Connect(function() confirm.Visible = false end)
yesBtn.MouseButton1Click:Connect(function() X.unload() end)

-- toast notifications (also written to the Logs tab)
local toasts
local function notify(text, dur)
	addLog("INFO", text, "UI")
	if not toasts then
		toasts = new("Frame", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -10, 1, -10),
			Size = UDim2.fromOffset(270, 300), ZIndex = 100,
		}, gui)
		new("UIListLayout", { Padding = UDim.new(0, 5), VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Right }, toasts)
	end
	local t = new("TextLabel", {
		Text = "  " .. tostring(text) .. "  ", Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.text, TextWrapped = true,
		BackgroundColor3 = C.panel, BorderSizePixel = 0, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 28), ZIndex = 101,
	}, toasts)
	corner(t, 6)
	task.delay(dur or 3, function() if t and t.Parent then t:Destroy() end end)
end
local function copy(text, what)
	local fn = setclipboard or toclipboard
	if not fn then notify("This executor has no clipboard function"); return false end
	local ok = pcall(fn, text)
	notify(ok and ("Copied " .. (what or "")) or "Copy failed")
	return ok
end
local function save(file, text)
	if not writefile then notify("This executor has no writefile"); return false end
	ensureFolder("BFExplorer")
	local ok, e = pcall(writefile, file, text)
	notify(ok and ("Saved " .. file) or ("Save failed: " .. tostring(e)))
	return ok
end

-- tabs
local TAB_NAMES = { "Explorer", "Script", "Remotes", "Logs", "Tools" }
local tabBar = hbar(root, UDim2.fromOffset(8, 38), UDim2.new(1, -16, 0, 30))
local pages, tabBtns, curTab = {}, {}, nil
local function showTab(n)
	curTab = n
	for name, p in pairs(pages) do
		p.Visible = (name == n)
		tabBtns[name].BackgroundColor3 = (name == n) and C.accent or C.panel
	end
end
for _, n in ipairs(TAB_NAMES) do
	tabBtns[n] = tbtn(tabBar, n, function() showTab(n) end)
	pages[n] = new("Frame", { Name = n, BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 74), Size = UDim2.new(1, -16, 1, -82), Visible = false }, root)
end

-- forward declarations
local rebuild, render, selectObj, reveal, viewScript

-- ===================================================================================================
-- EXPLORER TAB: tree (left) + properties (right)
-- ===================================================================================================
local ROW = 24
local EXP = pages.Explorer
local left = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.5, -3, 1, 0) }, EXP)
local right = new("Frame", { BackgroundColor3 = C.side, BorderSizePixel = 0, Position = UDim2.new(0.5, 3, 0, 0), Size = UDim2.new(0.5, -3, 1, 0) }, EXP)
corner(right, 6)

local searchBox = new("TextBox", {
	PlaceholderText = "Search name  (class:Remote)", Text = "", ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 12,
	TextColor3 = C.text, PlaceholderColor3 = C.dim, BackgroundColor3 = C.panel, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
	Size = UDim2.new(1, -140, 0, 26),
}, left)
corner(searchBox, 6)
new("UIPadding", { PaddingLeft = UDim.new(0, 8) }, searchBox)
local topBtns = hbar(left, UDim2.new(1, 0, 0, 0), UDim2.fromOffset(136, 26), false, true)
topBtns.AnchorPoint = Vector2.new(1, 0)

local chipBar = new("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 30), Size = UDim2.new(1, 0, 0, 24),
	ScrollBarThickness = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollingDirection = Enum.ScrollingDirection.X,
}, left)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), VerticalAlignment = Enum.VerticalAlignment.Center }, chipBar)

-- Rows live in a NON-scrolling clipped frame and are positioned relative to the scroll offset. Putting them
-- inside the ScrollingFrame at (idx-1)*ROW broke rendering far down long lists (huge canvas offsets get clipped).
-- The transparent ScrollingFrame on top only provides touch scrolling + the scrollbar, and detects taps.
local treeView = new("Frame", {
	BackgroundColor3 = C.side, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 1, -92),
	ClipsDescendants = true,
}, left)
corner(treeView, 6)
local treeList = new("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 1, -92),
	ScrollBarThickness = 5, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, ZIndex = 5,
	ElasticBehavior = Enum.ElasticBehavior.Never,
}, left)
local actionBar = hbar(left, UDim2.new(0, 0, 1, -28), UDim2.new(1, 0, 0, 28), true)

-- tree data. Nodes are Instances or "virtual" tables { virtual = true, name = , get = function() -> {Instance} }
local expanded = setmetatable({}, { __mode = "k" })
local flat, selected = {}, nil
local searchMode, searchGen = false, 0
local pool = {}
local virtuals = {}
local function addVirtual(name, fn)
	if not fn then return end
	virtuals[#virtuals + 1] = {
		virtual = true, name = name, class = "(virtual)",
		get = function()
			local out = {}
			for _, o in ipairs(fn()) do if typeof(o) == "Instance" then out[#out + 1] = o end end
			return out
		end,
	}
end
-- shortcuts for the things on your own body
addVirtual("My Character", function() return LP.Character and LP.Character:GetChildren() or {} end)
addVirtual("My Backpack", function() local bp = LP:FindFirstChild("Backpack"); return bp and bp:GetChildren() or {} end)
addVirtual("Nil Instances", getnilinstances)
addVirtual("Loaded Modules", getloadedmodules)
addVirtual("Running Scripts", getrunningscripts)
addVirtual("All Scripts", getscripts)

local function childrenOf(o)
	if type(o) == "table" then
		local ok, r = pcall(o.get)
		return ok and r or {}
	end
	local ok, r = pcall(o.GetChildren, o)
	return ok and r or {}
end
local function nodeName(o)
	if type(o) == "table" then return o.name end
	local ok, n = pcall(function() return o.Name end)
	return ok and n or "?"
end
local function nodeClass(o)
	if type(o) == "table" then return o.class end
	local ok, n = pcall(function() return o.ClassName end)
	return ok and n or "?"
end
local kidCache = setmetatable({}, { __mode = "k" })
local function hasKids(o)
	if type(o) == "table" then return true end
	local c, now = kidCache[o], os.clock()
	if c and now - c.t < 3 then return c.v end
	local ok, r = pcall(o.GetChildren, o)
	local v = ok and #r > 0
	kidCache[o] = { v = v, t = now }
	return v
end
local function nameColor(o)
	local cls = nodeClass(o)
	if cls:find("Script") then return C.green end
	if cls:find("Remote") then return C.yellow end
	return C.text
end
local function getRoots()
	local r = {}
	local ok, kids = pcall(game.GetChildren, game)
	if ok then
		table.sort(kids, function(a, b)
			local an, bn = a == workspace and 0 or 1, b == workspace and 0 or 1
			if an ~= bn then return an < bn end
			return a.Name:lower() < b.Name:lower()
		end)
		for _, k in ipairs(kids) do r[#r + 1] = k end
	end
	for _, v in ipairs(virtuals) do r[#r + 1] = v end
	return r
end
-- canvas = all rows + one window of empty space, so the last rows can always be scrolled into view
-- whatever the number of rows (a fixed row count would not hold for games with a bigger tree)
local function setCanvas()
	local winH = treeList.AbsoluteSize.Y / math.max(uiscale.Scale, 0.1)
	treeList.CanvasSize = UDim2.new(0, 0, 0, #flat * ROW + math.max(winH - ROW, ROW * 4))
end

rebuild = function()
	if searchMode then return end
	local out = {}
	local function walk(o, depth)
		out[#out + 1] = { obj = o, depth = depth }
		if expanded[o] then
			for _, c in ipairs(childrenOf(o)) do walk(c, depth + 1) end
		end
	end
	for _, r in ipairs(getRoots()) do walk(r, 0) end
	flat = out
	setCanvas()
	render()
end

local function makeRow()
	local f = new("Frame", { BackgroundColor3 = C.accent, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, ROW) }, treeView)
	local item = { frame = f }
	item.arrow = new("TextLabel", { Text = "", Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.dim, BackgroundTransparency = 1, Size = UDim2.fromOffset(18, ROW), ZIndex = 2 }, f)
	item.name = label(f, "", { TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, -100, 1, 0), ZIndex = 2 })
	item.class = label(f, "", { TextSize = 10, TextColor3 = C.dim, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.fromOffset(86, ROW), Position = UDim2.new(1, -88, 0, 0), ZIndex = 2 })
	return item
end

-- tap detection on the scroll layer (a drag scrolls, a short press selects)
local tapInput, tapStart
track(treeList.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		tapInput, tapStart = i, Vector2.new(i.Position.X, i.Position.Y)
	end
end))
track(UIS.InputEnded:Connect(function(i)
	if i ~= tapInput then return end
	tapInput = nil
	local p = Vector2.new(i.Position.X, i.Position.Y)
	if (p - tapStart).Magnitude > 10 then return end
	guard("tree tap", function()
		local sc = uiscale.Scale
		local rel = (p - treeList.AbsolutePosition) / sc
		if rel.X < 0 or rel.Y < 0 or rel.X > treeList.AbsoluteSize.X / sc or rel.Y > treeList.AbsoluteSize.Y / sc then return end
		local idx = math.floor((rel.Y + treeList.CanvasPosition.Y) / ROW) + 1
		local e = flat[idx]
		if not e then return end
		local indent = math.min(e.depth, 14) * 12 + 2
		local onArrow = rel.X >= indent - 4 and rel.X <= indent + 24
		if not searchMode and hasKids(e.obj) and (onArrow or selected == e.obj) then
			expanded[e.obj] = not expanded[e.obj]   -- arrow, or tapping the selected row again, opens / closes it
			selected = e.obj
			rebuild()
			if onArrow then selectObj(e.obj) end
		else
			selectObj(e.obj)
		end
	end)
end))

render = function()
	if not alive then return end
	local ch = treeList.AbsoluteSize.Y
	if ch <= 0 then ch = 240 end
	local scrollY = treeList.CanvasPosition.Y
	local first = math.floor(scrollY / ROW) + 1
	local n = math.ceil(ch / ROW) + 2
	for i = 1, n do
		local item = pool[i]
		if not item then item = makeRow(); pool[i] = item end
		local idx = first + i - 1
		local e = flat[idx]
		if e then
			item.entry = e
			local o = e.obj
			local indent = math.min(e.depth, 14) * 12 + 2
			item.frame.Visible = true
			item.frame.Position = UDim2.fromOffset(0, (idx - 1) * ROW - scrollY)
			item.frame.BackgroundTransparency = (o == selected) and 0.45 or 1
			item.arrow.Position = UDim2.fromOffset(indent, 0)
			item.arrow.Text = (not searchMode and hasKids(o)) and (expanded[o] and "v" or ">") or ""
			item.name.Position = UDim2.fromOffset(indent + 18, 0)
			item.name.Size = UDim2.new(1, -(indent + 18 + 90), 1, 0)
			item.name.Text = nodeName(o)
			item.name.TextColor3 = nameColor(o)
			item.class.Text = nodeClass(o)
		else
			item.entry = nil
			item.frame.Visible = false
		end
	end
	for i = n + 1, #pool do pool[i].frame.Visible = false; pool[i].entry = nil end
end
track(treeList:GetPropertyChangedSignal("CanvasPosition"):Connect(function() guard("render", render) end))
track(treeList:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() guard("render", function() setCanvas(); render() end) end))

-- type filters (chips under the search box). Combined with the search text; with an empty search box the
-- filter lists every matching instance in the game.
local function isCharacter(o)
	return o:IsA("Model") and o:FindFirstChildOfClass("Humanoid") ~= nil
end
local CLASS_SETS = {
	Remote = { RemoteEvent = true, RemoteFunction = true, UnreliableRemoteEvent = true, BindableEvent = true, BindableFunction = true },
}
local FILTERS = {
	{ "All", nil },
	{ "Part", function(o) return o:IsA("BasePart") and not o:IsA("Terrain") end },
	{ "Model", function(o) return o:IsA("Model") end },
	{ "NPC", function(o) return isCharacter(o) and Players:GetPlayerFromCharacter(o) == nil end },
	{ "Player", function(o) return isCharacter(o) and Players:GetPlayerFromCharacter(o) ~= nil end },
	{ "Folder", function(o) return o:IsA("Folder") end },
	{ "Script", function(o) return o.ClassName == "Script" end },
	{ "LocalScript", function(o) return o.ClassName == "LocalScript" end },
	{ "ModuleScript", function(o) return o.ClassName == "ModuleScript" end },
	{ "Remote", function(o) return CLASS_SETS.Remote[o.ClassName] == true end },
	{ "GUI", function(o) return o:IsA("GuiObject") or o:IsA("LayerCollector") end },
	{ "Value", function(o) return o:IsA("ValueBase") end },
	{ "Tool", function(o) return o:IsA("Tool") end },
	{ "Sound", function(o) return o:IsA("Sound") end },
}
local activeFilter = 1
local chipBtns = {}
local function paintChips()
	for i, b in ipairs(chipBtns) do
		b.BackgroundColor3 = (i == activeFilter) and C.accent or C.panel
	end
end

local function runSearch(q)
	searchGen = searchGen + 1
	local gen = searchGen
	q = q:gsub("^%s+", ""):gsub("%s+$", "")
	local pred = FILTERS[activeFilter][2]
	if q == "" and not pred then
		searchMode = false
		rebuild()
		return
	end
	searchMode = true
	local ql = q:lower()
	local cq = ql:match("^class:%s*(.+)$")
	flat = {}
	setCanvas()
	render()
	notify("Searching...", 1.5)
	local LIMIT = 2000
	task.spawn(function()
		guard("search", function()
			local ok, all = pcall(game.GetDescendants, game)
			if not ok then return end
			local res = {}
			for i, o in ipairs(all) do
				if gen ~= searchGen or not alive then return end
				local hit = false
				pcall(function()
					if pred and not pred(o) then return end
					if q == "" then hit = true
					elseif cq then hit = o.ClassName:lower():find(cq, 1, true) ~= nil
					else hit = o.Name:lower():find(ql, 1, true) ~= nil end
				end)
				if hit then
					res[#res + 1] = { obj = o, depth = 0 }
					if #res >= LIMIT then break end
				end
				if i % 2500 == 0 then task.wait() end
			end
			if gen ~= searchGen then return end
			flat = res
			setCanvas()
			treeList.CanvasPosition = Vector2.new(0, 0)
			render()
			notify(("%d result(s)%s"):format(#res, #res >= LIMIT and (" (capped at " .. LIMIT .. ")") or ""), 2)
		end)
	end)
end
for i, f in ipairs(FILTERS) do
	local b = new("TextButton", {
		Text = f[1], Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text, AutoButtonColor = true, BackgroundColor3 = C.panel,
		BorderSizePixel = 0, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), LayoutOrder = i,
	}, chipBar)
	corner(b, 5)
	new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, b)
	b.MouseButton1Click:Connect(function()
		activeFilter = i
		paintChips()
		guard("filter", runSearch, searchBox.Text)
	end)
	chipBtns[i] = b
end
paintChips()
searchBox.FocusLost:Connect(function() guard("search box", function() runSearch(searchBox.Text) end) end)

-- ---------- properties panel ----------
local propHeader = label(right, "Nothing selected", { Font = Enum.Font.GothamBold, TextSize = 12, TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, -12, 0, 22), Position = UDim2.fromOffset(8, 2) })
local propList = new("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 1, -28),
	ScrollBarThickness = 4, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, right)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, propList)
local propRows = {}
local function clearProps()
	for _, r in ipairs(propRows) do pcall(function() r.frame:Destroy() end) end
	propRows = {}
end
local function addSection(text)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20) }, propList)
	label(f, text, { Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.accent, Size = UDim2.new(1, -6, 1, 0), Position = UDim2.fromOffset(8, 0) })
	propRows[#propRows + 1] = { frame = f }
end
-- one property row. getf() -> value; setf(v) -> sets it (nil = read-only)
local function addProp(name, getf, setf)
	local ok, v = pcall(getf)
	if not ok then return end
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22) }, propList)
	label(f, name, { TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(0.42, -6, 1, 0), Position = UDim2.fromOffset(8, 0) })
	local row = { frame = f }
	local tv = typeof(v)
	local function fail(err) addLog("ERROR", ("set %s failed: %s"):format(name, tostring(err)), "X") end
	if tv == "boolean" and setf then
		local b = new("TextButton", {
			Text = tostring(v), Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = v and C.green or C.accent, BackgroundColor3 = C.panel,
			BorderSizePixel = 0, Size = UDim2.new(0.58, -6, 1, -2), Position = UDim2.new(0.42, 0, 0, 1),
		}, f)
		corner(b, 4)
		b.MouseButton1Click:Connect(function()
			guard("toggle " .. name, function()
				local ok2, cur = pcall(getf)
				local ok3, err = pcall(setf, not (ok2 and cur))
				if not ok3 then fail(err) end
				local ok4, c2 = pcall(getf)
				if ok4 then b.Text = tostring(c2); b.TextColor3 = c2 and C.green or C.accent end
			end)
		end)
		row.refresh = function()
			local ok2, cur = pcall(getf)
			if ok2 then b.Text = tostring(cur); b.TextColor3 = cur and C.green or C.accent end
		end
	elseif tv == "Instance" then
		local b = new("TextButton", {
			Text = v.Name .. "  [" .. v.ClassName .. "]", Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.yellow, BackgroundColor3 = C.panel,
			BorderSizePixel = 0, TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(0.58, -6, 1, -2), Position = UDim2.new(0.42, 0, 0, 1),
		}, f)
		corner(b, 4)
		b.MouseButton1Click:Connect(function()
			guard("goto " .. name, function()
				local ok2, cur = pcall(getf)
				if ok2 and typeof(cur) == "Instance" then reveal(cur) end
			end)
		end)
		row.refresh = function()
			local ok2, cur = pcall(getf)
			if ok2 and typeof(cur) == "Instance" then b.Text = cur.Name .. "  [" .. cur.ClassName .. "]" end
		end
	else
		local editable = setf ~= nil and EDITABLE[tv] == true
		local box = new("TextBox", {
			Text = valStr(v), ClearTextOnFocus = false, TextEditable = editable, Font = Enum.Font.Code, TextSize = 11,
			TextColor3 = editable and C.text or C.dim, BackgroundColor3 = C.panel, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(0.58, -6, 1, -2), Position = UDim2.new(0.42, 0, 0, 1),
		}, f)
		corner(box, 4)
		new("UIPadding", { PaddingLeft = UDim.new(0, 5) }, box)
		box.FocusLost:Connect(function()
			guard("edit " .. name, function()
				if not editable then return end
				local ok2, cur = pcall(getf)
				local nv = parseVal(ok2 and cur or v, box.Text)
				if nv == nil then
					addLog("WARN", ("cannot parse %q for %s (%s)"):format(box.Text, name, tv), "X")
				else
					local ok3, err = pcall(setf, nv)
					if not ok3 then fail(err) end
				end
				local ok4, c2 = pcall(getf)
				if ok4 then box.Text = valStr(c2) end
			end)
		end)
		row.refresh = function()
			if box:IsFocused() then return end
			local ok2, cur = pcall(getf)
			if ok2 then box.Text = valStr(cur) end
		end
	end
	propRows[#propRows + 1] = row
end

-- common properties per class (reading an unknown one just fails and the row is skipped)
local PROPS = {
	{ "BasePart", { "Position", "Size", "CFrame", "Anchored", "CanCollide", "CanQuery", "CanTouch", "Transparency", "Color", "Material", "Massless", "CastShadow", "Reflectance", "Locked" } },
	{ "Model", { "PrimaryPart" } },
	{ "Humanoid", { "Health", "MaxHealth", "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight", "DisplayName", "PlatformStand", "Sit" } },
	{ "ValueBase", { "Value" } },
	{ "GuiObject", { "Visible", "Position", "Size", "AnchorPoint", "BackgroundColor3", "BackgroundTransparency", "ZIndex", "Active" } },
	{ "TextLabel", { "Text", "TextColor3", "TextSize", "Font" } },
	{ "TextButton", { "Text", "TextColor3", "TextSize", "Font" } },
	{ "TextBox", { "Text", "TextColor3", "TextSize", "Font" } },
	{ "ImageLabel", { "Image" } },
	{ "ImageButton", { "Image" } },
	{ "LuaSourceContainer", { "Disabled", "Enabled", "RunContext" } },
	{ "Tool", { "Enabled", "ToolTip", "CanBeDropped", "RequiresHandle" } },
	{ "Sound", { "SoundId", "Playing", "Volume", "Looped" } },
	{ "ProximityPrompt", { "ActionText", "ObjectText", "HoldDuration", "MaxActivationDistance", "Enabled", "RequiresLineOfSight" } },
	{ "ClickDetector", { "MaxActivationDistance" } },
	{ "Light", { "Brightness", "Color", "Enabled", "Range" } },
	{ "Decal", { "Texture", "Transparency", "Face" } },
	{ "Camera", { "CFrame", "FieldOfView", "CameraType" } },
	{ "Player", { "UserId", "DisplayName", "Team", "Character", "Neutral" } },
	{ "Lighting", { "ClockTime", "Brightness", "FogEnd", "Ambient" } },
	{ "Workspace", { "Gravity", "StreamingEnabled", "FallenPartsDestroyHeight" } },
}

local function buildProps(obj)
	clearProps()
	if obj == nil then propHeader.Text = "Nothing selected"; return end
	if type(obj) == "table" then
		propHeader.Text = obj.name .. "  [virtual]"
		addProp("Children", function() return #childrenOf(obj) end, nil)
		return
	end
	propHeader.Text = obj.Name .. "  [" .. obj.ClassName .. "]"
	local names, seen = { "Name", "ClassName", "Parent" }, { Name = true, ClassName = true, Parent = true }
	for _, g in ipairs(PROPS) do
		local okIs, is = pcall(obj.IsA, obj, g[1])
		if okIs and is then
			for _, n in ipairs(g[2]) do if not seen[n] then seen[n] = true; names[#names + 1] = n end end
		end
	end
	if getproperties then   -- some executors can list every property
		local okP, t = pcall(getproperties, obj)
		if okP and type(t) == "table" then
			local extra = {}
			for k, v in pairs(t) do
				local n = type(k) == "string" and k or (type(v) == "string" and v or nil)
				if n and not seen[n] then seen[n] = true; extra[#extra + 1] = n end
			end
			table.sort(extra)
			for _, n in ipairs(extra) do names[#names + 1] = n end
		end
	end
	addSection("PROPERTIES")
	for _, n in ipairs(names) do
		local setf = (n ~= "ClassName" and n ~= "Parent") and function(v) obj[n] = v end or nil
		addProp(n, function() return obj[n] end, setf)
	end
	addProp("Children", function() return #obj:GetChildren() end, nil)
	local okA, attrs = pcall(function() return obj:GetAttributes() end)
	if okA and next(attrs) then
		addSection("ATTRIBUTES")
		local keys = {}
		for k in pairs(attrs) do keys[#keys + 1] = k end
		table.sort(keys)
		for _, k in ipairs(keys) do
			addProp(k, function() return obj:GetAttribute(k) end, function(v) obj:SetAttribute(k, v) end)
		end
	end
	local okT, tags = pcall(CollectionService.GetTags, CollectionService, obj)
	if okT and #tags > 0 then
		addSection("TAGS")
		addProp("Tags", function() return table.concat(tags, ", ") end, nil)
	end
end

selectObj = function(obj)
	selected = obj
	guard("buildProps", buildProps, obj)
	propList.CanvasPosition = Vector2.new(0, 0)
	render()
end

reveal = function(obj)
	if typeof(obj) ~= "Instance" then return end
	if searchMode then searchBox.Text = ""; searchMode = false; searchGen = searchGen + 1; activeFilter = 1; paintChips() end
	local cur = obj.Parent
	local chain = {}
	while cur and cur ~= game do chain[#chain + 1] = cur; cur = cur.Parent end
	if cur ~= game then
		notify("Not inside the game tree (nil parent): showing its properties only")
		selectObj(obj)
		return
	end
	for _, a in ipairs(chain) do expanded[a] = true end
	rebuild()
	for i, e in ipairs(flat) do
		if e.obj == obj then
			treeList.CanvasPosition = Vector2.new(0, math.max(0, (i - 4) * ROW))
			break
		end
	end
	selectObj(obj)
	showTab("Explorer")
end

local function firstPart(obj)
	if typeof(obj) ~= "Instance" then return nil end
	if obj:IsA("BasePart") then return obj end
	return obj:FindFirstChildWhichIsA("BasePart", true)
end
local delArmed = 0
local function actionBtn(text, cb) return tbtn(actionBar, text, cb) end
actionBtn("Path", function()
	if selected and typeof(selected) == "Instance" then copy(pathOf(selected), "path") else notify("Select an instance first") end
end)
actionBtn("Name", function()
	if selected then copy(nodeName(selected), "name") end
end)
actionBtn("Script", function()
	if selected then viewScript(selected) else notify("Select a script first") end
end)
actionBtn("Goto", function()
	local part = firstPart(selected)
	local hrp = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
	if part and hrp then
		hrp.CFrame = CFrame.new(part.Position + Vector3.new(0, 6, 0))
		notify("Teleported to " .. part.Name)
	else
		notify("Needs a Part / Model and a character")
	end
end)
actionBtn("Up", function()
	if typeof(selected) == "Instance" and selected.Parent and selected.Parent ~= game then reveal(selected.Parent) end
end)
actionBtn("Reveal", function()
	if typeof(selected) == "Instance" then reveal(selected) end
end)
local delBtn
delBtn = actionBtn("Delete", function()
	if typeof(selected) ~= "Instance" then return end
	if os.clock() - delArmed < 3 then
		delArmed = 0
		delBtn.Text = "Delete"
		local name = selected.Name
		local ok, err = pcall(function() selected:Destroy() end)
		notify(ok and ("Deleted " .. name .. " (client side)") or ("Delete failed: " .. tostring(err)))
		selectObj(nil)
		rebuild()
	else
		delArmed = os.clock()
		delBtn.Text = "Sure?"
		task.delay(3, function() if delBtn and delBtn.Parent then delBtn.Text = "Delete" end end)
	end
end, C.accent)

tbtn(topBtns, "Refresh", function() rebuild() end)
tbtn(topBtns, "Fold", function()
	expanded = setmetatable({}, { __mode = "k" })
	rebuild()
end)

-- ===================================================================================================
-- SCRIPT TAB
-- ===================================================================================================
local SP = pages.Script
local curScript, curSrc, scriptGen = nil, "", 0
local sbar = hbar(SP, UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 28), true)
local scriptTitle = label(SP, "Select a Script / LocalScript / ModuleScript in the Explorer, then press Script", {
	TextSize = 11, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, 0, 0, 16), Position = UDim2.fromOffset(2, 30),
})
local scriptView = textView(SP, UDim2.fromOffset(0, 48), UDim2.new(1, 0, 1, -48))

viewScript = function(obj)
	local okIs, is = false, false
	if typeof(obj) == "Instance" then okIs, is = pcall(obj.IsA, obj, "LuaSourceContainer") end
	if not (okIs and is) then notify("That is not a Script / LocalScript / ModuleScript"); return end
	scriptGen = scriptGen + 1
	local gen = scriptGen
	curScript, curSrc = obj, ""
	scriptTitle.Text = "Loading source of " .. obj:GetFullName() .. " ..."
	scriptView.set("-- decompiling ...", false, false)
	showTab("Script")
	task.spawn(function()
		guard("viewScript", function()
			local src, how = getSource(obj, 25)
			if gen ~= scriptGen then return end
			if src then
				curSrc = src
				scriptTitle.Text = ("%s  [%s]  %d lines, %d chars  (%s)"):format(obj:GetFullName(), obj.ClassName, select(2, src:gsub("\n", "\n")) + 1, #src, how)
				scriptView.set(src, false, true)
			else
				scriptTitle.Text = obj:GetFullName() .. "  [" .. obj.ClassName .. "]"
				scriptView.set("-- could not read source: " .. tostring(how), false, false)
				addLog("WARN", "no source for " .. obj:GetFullName() .. ": " .. tostring(how), "X")
			end
		end)
	end)
end
tbtn(sbar, "Copy source", function()
	if curSrc ~= "" then copy(curSrc, "source") else notify("No source loaded") end
end)
tbtn(sbar, "Save file", function()
	if curScript and curSrc ~= "" then
		save("BFExplorer/" .. sanitize(curScript:GetFullName()):sub(-120) .. ".lua", "-- " .. curScript:GetFullName() .. " (" .. curScript.ClassName .. ")\n" .. curSrc)
	else
		notify("No source loaded")
	end
end)
tbtn(sbar, "Reload", function() if curScript then viewScript(curScript) end end)
tbtn(sbar, "Copy path", function() if curScript then copy(pathOf(curScript), "path") end end)
tbtn(sbar, "Show in tree", function() if curScript then reveal(curScript) end end)

-- ===================================================================================================
-- REMOTES TAB: remote spy
-- ===================================================================================================
local spy = genv.__BFX_SPY
if not spy then spy = { on = false, hooked = false, queue = {}, includeMine = false }; genv.__BFX_SPY = spy end
spy.on, spy.queue = false, {}
onCleanup(function() spy.on = false end)

local function installSpy()
	if spy.hooked then return true end
	if not (hookmetamethod and getnamecallmethod and newcclosure) then return false end
	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		if spy.on and (method == "FireServer" or method == "InvokeServer") then
			local mine = checkcaller and checkcaller()
			if spy.includeMine or not mine then
				local q = spy.queue
				if #q < 500 then q[#q + 1] = { inst = self, method = method, args = table.pack(...), t = os.clock() } end
			end
		end
		return old(self, ...)
	end))
	-- hook thêm trực tiếp FireServer/InvokeServer (bắt kiểu remote.FireServer(remote, ...) và hàm đã cache)
	local function record(self, method, ...)
		if not spy.on or typeof(self) ~= "Instance" then return end
		local c = self.ClassName
		if c ~= "RemoteEvent" and c ~= "RemoteFunction" and c ~= "UnreliableRemoteEvent" then return end
		if spy.includeMine or not (checkcaller and checkcaller()) then
			local q = spy.queue
			if #q < 500 then q[#q + 1] = { inst = self, method = method, args = table.pack(...), t = os.clock() } end
		end
	end
	if hookfunction then
		for _, cls in ipairs({ "RemoteEvent", "RemoteFunction", "UnreliableRemoteEvent" }) do
			pcall(function()
				local inst = Instance.new(cls)
				local m = cls == "RemoteFunction" and "InvokeServer" or "FireServer"
				local oldf
				oldf = hookfunction(inst[m], newcclosure(function(self, ...)
					record(self, m, ...)
					return oldf(self, ...)
				end))
				inst:Destroy()
			end)
		end
	end
	spy.hooked = true
	return true
end

local RP = pages.Remotes
local rlog, remSel, remFilter, remIgnore = {}, nil, "", {}
local REM_CAP = 300
local rbar = hbar(RP, UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 28), true)
local remList = new("ScrollingFrame", {
	BackgroundColor3 = C.side, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 32), Size = UDim2.new(0.45, -3, 1, -32),
	ScrollBarThickness = 5, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, RP)
corner(remList, 6)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, remList)
local remView = textView(RP, UDim2.new(0.45, 3, 0, 32), UDim2.new(0.55, -3, 1, -64))
local dbar = hbar(RP, UDim2.new(0.45, 3, 1, -28), UDim2.new(0.55, -3, 0, 28), true)

local function callCode(e)
	local a = {}
	for i = 1, e.args.n do a[i] = ser(e.args[i]) end
	return ("%s:%s(%s)"):format(pathOf(e.inst), e.method, table.concat(a, ", "))
end
local function selectRem(e)
	remSel = e
	local lines = { "Remote : " .. pathOf(e.inst), "Class  : " .. e.class, "Method : " .. e.method, ("Time   : %.1fs"):format(e.t) }
	if e.scan then
		lines[#lines + 1] = "(found by Scan: no call recorded yet)"
	else
		lines[#lines + 1] = ("Args   : %d"):format(e.args.n)
		for i = 1, e.args.n do lines[#lines + 1] = ("  [%d] %s  --%s"):format(i, ser(e.args[i]), typeof(e.args[i])) end
		lines[#lines + 1] = ""
		lines[#lines + 1] = "-- code:"
		lines[#lines + 1] = callCode(e)
	end
	remView.set(table.concat(lines, "\n"), false, false)
end
local function remMatches(e) return remFilter == "" or e.name:lower():find(remFilter, 1, true) ~= nil end
local function addRemRow(e)
	local b = new("TextButton", {
		Text = ("%s  %s%s"):format(e.scan and "[scan]" or (e.method == "InvokeServer" and "IS" or "FS"), e.name, e.scan and "" or ("  (" .. e.args.n .. ")")),
		Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = e.method == "InvokeServer" and C.yellow or C.text, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd, BackgroundColor3 = C.panel, BackgroundTransparency = 0.5, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 22), AutoButtonColor = true, LayoutOrder = e.id or 0,
	}, remList)
	new("UIPadding", { PaddingLeft = UDim.new(0, 6) }, b)
	e.row = b
	b.MouseButton1Click:Connect(function() guard("remote row", selectRem, e) end)
end
local function rebuildRemList()
	for _, c in ipairs(remList:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
	for _, e in ipairs(rlog) do if remMatches(e) then addRemRow(e) end end
end
local remCounter = 0
local function pushRemote(e)
	remCounter = remCounter + 1
	e.id = remCounter
	rlog[#rlog + 1] = e
	if #rlog > REM_CAP then
		local old = table.remove(rlog, 1)
		if old.row then old.row:Destroy() end
	end
	if remMatches(e) then addRemRow(e) end
end
local function processQueue()
	local q = spy.queue
	if #q == 0 then return end
	spy.queue = {}
	local added = false
	for _, e in ipairs(q) do
		local ok, cls = pcall(function()
			local c = e.inst.ClassName
			if c == "RemoteEvent" or c == "RemoteFunction" or c == "UnreliableRemoteEvent" then return c end
		end)
		if ok and cls then
			local name = e.inst.Name
			if not remIgnore[name] then
				e.class, e.name = cls, name
				pushRemote(e)
				added = true
			end
		end
	end
	if added then
		local atBottom = remList.CanvasPosition.Y >= remList.AbsoluteCanvasSize.Y - remList.AbsoluteSize.Y - 30
		if atBottom then task.defer(function() remList.CanvasPosition = Vector2.new(0, 1e6) end) end
	end
end

local spyBtn
spyBtn = tbtn(rbar, "Spy: OFF", function()
	if spy.on then
		spy.on = false
		spyBtn.Text, spyBtn.BackgroundColor3 = "Spy: OFF", C.panel
	else
		if not installSpy() then notify("Executor has no hookmetamethod / getnamecallmethod / newcclosure"); return end
		spy.on = true
		spyBtn.Text, spyBtn.BackgroundColor3 = "Spy: ON", C.accent
		notify("Remote spy ON: FireServer / InvokeServer calls from the game are listed")
	end
end)
local mineBtn
mineBtn = tbtn(rbar, "My calls: OFF", function()
	spy.includeMine = not spy.includeMine
	mineBtn.Text = spy.includeMine and "My calls: ON" or "My calls: OFF"
	mineBtn.BackgroundColor3 = spy.includeMine and C.accent or C.panel
end)
tbtn(rbar, "Scan", function()
	task.spawn(function()
		guard("scan remotes", function()
			local ok, all = pcall(game.GetDescendants, game)
			if not ok then return end
			local n = 0
			for i, o in ipairs(all) do
				local c = o.ClassName
				if c == "RemoteEvent" or c == "RemoteFunction" or c == "UnreliableRemoteEvent" then
					pushRemote({ inst = o, method = c == "RemoteFunction" and "InvokeServer" or "FireServer", args = { n = 0 }, t = os.clock(), class = c, name = o.Name, scan = true })
					n = n + 1
				end
				if i % 3000 == 0 then task.wait() end
			end
			notify(("Scan: %d remote(s) listed"):format(n))
		end)
	end)
end)
tbtn(rbar, "Clear", function()
	rlog, remSel = {}, nil
	rebuildRemList()
	remView.set("", false, false)
end)
tbtn(rbar, "Unignore all", function() remIgnore = {}; notify("Ignore list cleared") end)
local remFilterBox = new("TextBox", {
	PlaceholderText = "filter name", Text = "", ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text,
	PlaceholderColor3 = C.dim, BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.fromOffset(110, 24),
}, rbar)
corner(remFilterBox, 5)
remFilterBox.FocusLost:Connect(function()
	remFilter = remFilterBox.Text:lower()
	rebuildRemList()
end)

tbtn(dbar, "Copy code", function()
	if remSel and not remSel.scan then copy(callCode(remSel), "call") elseif remSel then copy(pathOf(remSel.inst), "path") else notify("Select a call first") end
end)
tbtn(dbar, "Replay", function()
	local e = remSel
	if not e then notify("Select a call first"); return end
	if e.scan then notify("Scan entries have no arguments, replay disabled"); return end
	task.spawn(function()
		guard("replay", function()
			local r = table.pack(pcall(function() return e.inst[e.method](e.inst, unpack(e.args, 1, e.args.n)) end))
			if r[1] then
				local outs = {}
				for i = 2, r.n do outs[#outs + 1] = ser(r[i]) end
				addLog("INFO", "replay ok -> " .. table.concat(outs, ", "), "X")
				notify("Replayed " .. e.name)
			else
				addLog("ERROR", "replay failed: " .. tostring(r[2]), "X")
				notify("Replay failed, see Logs")
			end
		end)
	end)
end)
tbtn(dbar, "Ignore name", function()
	if remSel then
		remIgnore[remSel.name] = true
		notify("Ignoring " .. remSel.name)
	end
end)
tbtn(dbar, "In tree", function() if remSel then reveal(remSel.inst) end end)

-- ===================================================================================================
-- LOGS TAB
-- ===================================================================================================
local LP_ = pages.Logs
local levelOn = { ERROR = true, WARN = true, INFO = true, OUT = true }
local logFilter, logFollow = "", true
local LEVEL_COLOR = { ERROR = "#ff6464", WARN = "#f0be46", INFO = "#78b4ff", OUT = "#dcdcdc" }
local lbar = hbar(LP_, UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 28), true)
local logView = textView(LP_, UDim2.fromOffset(0, 32), UDim2.new(1, 0, 1, -32))

local function filteredLogs()
	local out = {}
	for _, l in ipairs(logs) do
		if levelOn[l.level] and (logFilter == "" or l.text:lower():find(logFilter, 1, true)) then out[#out + 1] = l end
	end
	return out
end
local function esc(s) return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
local function refreshLogs()
	logsDirty = false
	local list = filteredLogs()
	local first = math.max(1, #list - 399)
	local rich = {}
	for i = first, #list do
		local l = list[i]
		local col = LEVEL_COLOR[l.level] or "#dcdcdc"
		local head = ("<font color=\"#8a8a92\">%7.1f</font> <font color=\"%s\">%-5s</font> "):format(l.t, col, l.level)
		local n = 0
		for line in (l.text .. "\n"):gmatch("(.-)\n") do
			n = n + 1
			local suffix = (n == 1 and (l.rep or 1) > 1) and (" <font color=\"#8a8a92\">(x" .. l.rep .. ")</font>") or ""
			rich[#rich + 1] = (n == 1 and head or "                ") .. "<font color=\"" .. col .. "\">" .. esc(line) .. "</font>" .. suffix
		end
	end
	logView.set(table.concat(rich, "\n"), true, false)
	if logFollow then logView.toBottom() end
end
local function logsPlain()
	local out = {}
	for _, l in ipairs(filteredLogs()) do
		out[#out + 1] = ("%.1f %s %s%s"):format(l.t, l.level, l.text, (l.rep or 1) > 1 and (" (x" .. l.rep .. ")") or "")
	end
	return table.concat(out, "\n")
end
for _, lv in ipairs({ "ERROR", "WARN", "INFO", "OUT" }) do
	local b
	b = tbtn(lbar, lv, function()
		levelOn[lv] = not levelOn[lv]
		b.BackgroundColor3 = levelOn[lv] and C.accent or C.panel
		refreshLogs()
	end, C.accent)
end
local logFilterBox = new("TextBox", {
	PlaceholderText = "filter text (e.g. [BF])", Text = "", ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text,
	PlaceholderColor3 = C.dim, BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.fromOffset(130, 24),
}, lbar)
corner(logFilterBox, 5)
logFilterBox.FocusLost:Connect(function() logFilter = logFilterBox.Text:lower(); refreshLogs() end)
local followBtn
followBtn = tbtn(lbar, "Follow: ON", function()
	logFollow = not logFollow
	followBtn.Text = logFollow and "Follow: ON" or "Follow: OFF"
	if logFollow then logView.toBottom() end
end)
tbtn(lbar, "Copy", function() copy(logsPlain(), "logs") end)
tbtn(lbar, "Save", function() save("BFExplorer/logs.txt", logsPlain()) end)
tbtn(lbar, "Errors", function()
	-- quick view: only errors
	for k in pairs(levelOn) do levelOn[k] = (k == "ERROR") end
	refreshLogs()
end)
tbtn(lbar, "All", function()
	for k in pairs(levelOn) do levelOn[k] = true end
	refreshLogs()
end)
tbtn(lbar, "Clear", function() logs = {}; refreshLogs() end)

-- ===================================================================================================
-- TOOLS TAB
-- ===================================================================================================
local TP = pages.Tools
local tools = new("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), ScrollBarThickness = 4,
	CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, TP)
new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, tools)
local function toolRow(title, desc, cb)
	local b = new("TextButton", { Text = "", AutoButtonColor = true, BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.new(1, -8, 0, 40) }, tools)
	corner(b, 6)
	label(b, title, { Font = Enum.Font.GothamBold, TextSize = 13, Size = UDim2.new(1, -16, 0, 18), Position = UDim2.fromOffset(10, 3) })
	label(b, desc, { TextSize = 11, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, -16, 0, 14), Position = UDim2.fromOffset(10, 21) })
	b.MouseButton1Click:Connect(function() guard("tool " .. title, cb) end)
	return b
end

do
-- ---------- ESP ----------
-- type 1 = box around the part / model (SelectionBox), type 2 = highlight the whole part (Highlight). Default 1.
local esp = { sel = false, pick = false, mode = 1 }
local picks, espObjs = {}, {}
local lastPick
local ESP_COL = Color3.fromRGB(255, 60, 60)
local espFolder = Instance.new("Folder")
espFolder.Name = "BFESP"
pcall(function() espFolder.Parent = host end)
if not espFolder.Parent then pcall(function() espFolder.Parent = game:GetService("CoreGui") end) end
onCleanup(function() espFolder:Destroy() end)

local function espValid(o)
	return typeof(o) == "Instance" and (o:IsA("BasePart") or o:IsA("Model")) and not o:IsA("Terrain") and o:IsDescendantOf(workspace)
end
local function espAnchor(o)
	if o:IsA("BasePart") then return o end
	return o.PrimaryPart or o:FindFirstChildWhichIsA("BasePart", true)
end
local function espPath(o)
	local ok, p = pcall(o.GetFullName, o)
	return ok and p or o.Name
end
local function espDestroy(t)
	local d = espObjs[t]
	if not d then return end
	pcall(function() d.adorn:Destroy() end)
	pcall(function() d.tag:Destroy() end)
	espObjs[t] = nil
end
local function espMake(t)
	local adorn
	if esp.mode == 1 then
		adorn = Instance.new("SelectionBox")
		adorn.Color3 = ESP_COL
		adorn.LineThickness = 0.05
		adorn.SurfaceTransparency = 1
	else
		adorn = Instance.new("Highlight")
		adorn.FillColor = ESP_COL
		adorn.OutlineColor = Color3.new(1, 1, 1)
		adorn.FillTransparency = 0.45
		adorn.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	end
	adorn.Adornee = t
	adorn.Parent = espFolder
	local tag
	local ap = espAnchor(t)
	if ap then
		tag = Instance.new("BillboardGui")
		tag.AlwaysOnTop = true
		tag.Size = UDim2.fromOffset(260, 34)
		tag.StudsOffset = Vector3.new(0, math.min(ap.Size.Y, 20) / 2 + 2, 0)
		tag.Adornee = ap
		tag.Parent = espFolder
		new("TextLabel", {
			Text = t.Name .. "\n" .. espPath(t), Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Color3.new(1, 1, 1),
			TextStrokeTransparency = 0.3, TextStrokeColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, tag)
	end
	espObjs[t] = { adorn = adorn, tag = tag, mode = esp.mode }
end
local function espWanted()
	local want = {}
	for i = #picks, 1, -1 do
		if espValid(picks[i]) then want[picks[i]] = true else table.remove(picks, i) end
	end
	if esp.sel and typeof(selected) == "Instance" then
		if espValid(selected) then
			want[selected] = true
		elseif selected ~= workspace and selected:IsDescendantOf(workspace) then
			local n = 0   -- a folder (Enemies, Map...) is selected: ESP its first children
			for _, c in ipairs(selected:GetChildren()) do
				if n >= 30 then break end
				if espValid(c) then want[c] = true; n = n + 1 end
			end
		end
	end
	return want
end
local function espRefresh()
	local want = espWanted()
	for t, d in pairs(espObjs) do
		if not want[t] or d.mode ~= esp.mode or not d.adorn.Parent then espDestroy(t) end
	end
	for t in pairs(want) do
		if not espObjs[t] then pcall(espMake, t) end
	end
end
local espAcc = 0
track(RunService.Heartbeat:Connect(function(dt)
	if not alive then return end
	espAcc = espAcc + dt
	if espAcc < 0.3 then return end
	espAcc = 0
	if esp.sel or esp.pick or #picks > 0 or next(espObjs) then guard("esp", espRefresh) end
end))

-- tap in the world (only while "tap to pick" is ON): player / NPC / part -> ESP + its path
local espTapIn, espTapPos
track(UIS.InputBegan:Connect(function(i, gp)
	if gp or not esp.pick then return end
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		espTapIn, espTapPos = i, Vector2.new(i.Position.X, i.Position.Y)
	end
end))
local function espPick(p)
	local cam = workspace.CurrentCamera
	if not cam then return end
	local ray = cam:ScreenPointToRay(p.X, p.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ign = {}
	if LP.Character then ign[1] = LP.Character end
	params.FilterDescendantsInstances = ign
	local hit
	for _ = 1, 12 do
		local r = workspace:Raycast(ray.Origin, ray.Direction * 3000, params)
		if not r then break end
		if r.Instance.Transparency >= 0.95 and not r.Instance:IsA("Terrain") then   -- skip invisible barriers / hitboxes
			ign[#ign + 1] = r.Instance
			params.FilterDescendantsInstances = ign
		else
			hit = r.Instance
			break
		end
	end
	if not hit then notify("ESP pick: nothing hit"); return end
	local target = hit
	local m = hit.Parent
	while m and m ~= workspace do      -- player / NPC: use the whole character model
		if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then target = m; break end
		m = m.Parent
	end
	if not espValid(target) then notify("ESP pick: cannot ESP " .. hit.ClassName); return end
	for i, t in ipairs(picks) do
		if t == target then
			table.remove(picks, i)
			notify("ESP removed: " .. espPath(target), 4)
			espRefresh()
			return
		end
	end
	picks[#picks + 1] = target
	if #picks > 20 then table.remove(picks, 1) end
	lastPick = target
	notify("ESP: " .. espPath(target) .. " (" .. target.ClassName .. ")", 6)
	espRefresh()
end
track(UIS.InputEnded:Connect(function(i)
	if i ~= espTapIn then return end
	espTapIn = nil
	local p = Vector2.new(i.Position.X, i.Position.Y)
	if (p - espTapPos).Magnitude > 12 then return end   -- it was a camera drag
	guard("esp pick", espPick, p)
end))

local function toggleRow(title, desc, getTxt, cb)
	local b
	b = toolRow(title, desc, function()
		cb()
		b:FindFirstChildOfClass("TextLabel").Text = getTxt()
	end)
	b:FindFirstChildOfClass("TextLabel").Text = getTxt()
	return b
end
toggleRow("ESP selected node: OFF", "ESP + path label for the node selected in the Explorer tab (a folder = its first 30 children)",
	function() return "ESP selected node: " .. (esp.sel and "ON" or "OFF") end,
	function() esp.sel = not esp.sel; espRefresh() end)
toggleRow("ESP tap to pick: OFF", "While ON, tap a player / NPC / part in the map: it gets ESP and its workspace path. Tap again to remove",
	function() return "ESP tap to pick: " .. (esp.pick and "ON" or "OFF") end,
	function()
		esp.pick = not esp.pick
		if not esp.pick then picks = {}; lastPick = nil end
		espRefresh()
	end)
toggleRow("ESP type: 1 (box)", "Tap to switch: 1 = box around the part, 2 = highlight the whole part",
	function() return esp.mode == 1 and "ESP type: 1 (box)" or "ESP type: 2 (highlight)" end,
	function() esp.mode = (esp.mode == 1) and 2 or 1; espRefresh() end)
toolRow("ESP: clear picks", "Remove every ESP made by tapping in the map", function()
	picks = {}; lastPick = nil
	espRefresh()
	notify("ESP picks cleared")
end)
toolRow("ESP: copy path of last pick", "Copies e.g. Workspace.Enemies.Goblin", function()
	if not lastPick then notify("Nothing picked yet"); return end
	copy(espPath(lastPick), "path")
end)
toolRow("ESP: reveal last pick in Explorer", "Opens the Explorer tab on the last tapped part", function()
	if not lastPick then notify("Nothing picked yet"); return end
	reveal(lastPick)
end)

toolRow("Tree debug info", "Writes row count / canvas / scroll numbers to Logs (send them if rows are still missing)", function()
	addLog("INFO", ("tree rows=%d ROW=%d canvasY=%.0f absCanvasY=%.0f windowY=%.0f scrollY=%.0f uiscale=%.2f"):format(
		#flat, ROW, treeList.CanvasSize.Y.Offset, treeList.AbsoluteCanvasSize.Y, treeList.AbsoluteWindowSize.Y, treeList.CanvasPosition.Y, uiscale.Scale), "X")
	notify("Tree debug info written to Logs")
end)
end

local function collectScripts(o, out)
	out = out or {}
	if type(o) == "table" then
		for _, c in ipairs(childrenOf(o)) do collectScripts(c, out) end
		return out
	end
	local function consider(x)
		local ok, is = pcall(x.IsA, x, "LuaSourceContainer")
		if ok and is then out[#out + 1] = x end
	end
	consider(o)
	local ok, d = pcall(o.GetDescendants, o)
	if ok then
		for i, x in ipairs(d) do
			consider(x)
			if i % 4000 == 0 then task.wait() end
		end
	end
	return out
end
local dumping = false
local function dumpScripts(list, label_)
	if not writefile then notify("This executor has no writefile"); return end
	if dumping then dumping = false; notify("Cancelling dump..."); return end
	if #list == 0 then notify("No scripts found"); return end
	dumping = true
	task.spawn(function()
		guard("dump", function()
			ensureFolder("BFExplorer")
			local folder = "BFExplorer/dump_" .. sanitize(label_):sub(1, 60)
			ensureFolder(folder)
			notify(("Dumping %d script(s) to %s (tap Dump again to cancel)"):format(#list, folder), 5)
			local okc, fail = 0, 0
			for i, s in ipairs(list) do
				if not dumping or not alive then break end
				local full = "?"
				pcall(function() full = s:GetFullName() end)
				local src, how = getSource(s, 15)
				if src then
					local wok, werr = pcall(writefile, ("%s/%04d_%s.lua"):format(folder, i, sanitize(full):sub(-100)), "-- " .. full .. " (" .. s.ClassName .. ")\n" .. src)
					if wok then okc = okc + 1 else fail = fail + 1; addLog("ERROR", "dump write failed " .. full .. ": " .. tostring(werr), "X") end
				else
					fail = fail + 1
					addLog("WARN", "dump skipped " .. full .. ": " .. tostring(how), "X")
				end
				if i % 25 == 0 then addLog("INFO", ("dump progress %d/%d"):format(i, #list), "X") end
			end
			dumping = false
			notify(("Dump finished: %d saved, %d failed, folder %s"):format(okc, fail, folder), 6)
		end)
	end)
end

toolRow("Dump scripts of selected node", "Save every script under the selected instance to BFExplorer/ (decompile)", function()
	if selected == nil then notify("Select a node in the Explorer first"); return end
	dumpScripts(collectScripts(selected), nodeName(selected))
end)
toolRow("Dump ALL scripts in the game", "LocalScripts + ModuleScripts (uses getscripts when available). Can take a while", function()
	local list
	if getscripts then
		local ok, r = pcall(getscripts)
		if ok and type(r) == "table" then
			list = {}
			for _, s in ipairs(r) do if typeof(s) == "Instance" then list[#list + 1] = s end end
		end
	end
	dumpScripts(list or collectScripts(game), "all_scripts")
end)
toolRow("saveinstance()", "Save the whole place with the executor (if supported)", function()
	if not saveinstance then notify("This executor has no saveinstance"); return end
	notify("saveinstance started, this can freeze the game for a while", 5)
	task.spawn(function() guard("saveinstance", saveinstance) end)
end)
toolRow("Save logs to file", "BFExplorer/logs.txt (all levels, ignores the filter buttons)", function()
	local out = {}
	for _, l in ipairs(logs) do out[#out + 1] = ("%.1f %s %s"):format(l.t, l.level, l.text) end
	save("BFExplorer/logs.txt", table.concat(out, "\n"))
end)
toolRow("Throw a test error", "Checks that the Logs tab really catches errors", function()
	task.spawn(function() error("BF Explorer test error (this is expected)") end)
	task.spawn(function() guard("test guard", function() local t = nil; return t.x end) end)
	notify("Test errors thrown, open Logs")
end)
toolRow("UI size +", "Make the window bigger", function() uiscale.Scale = math.min(1.6, uiscale.Scale + 0.1) end)
toolRow("UI size -", "Make the window smaller", function() uiscale.Scale = math.max(0.4, uiscale.Scale - 0.1) end)
local autoRefresh = true
local autoBtn
autoBtn = toolRow("Tree auto refresh: ON", "Re-read the expanded tree every 2 seconds (turn off if it lags)", function()
	autoRefresh = not autoRefresh
	autoBtn:FindFirstChildOfClass("TextLabel").Text = "Tree auto refresh: " .. (autoRefresh and "ON" or "OFF")
end)

do
	-- { function name, the function itself (nil = missing), what stops working without it }
	local apis = {
		{ "decompile", decompile, "Script tab / Dump cannot decompile LocalScripts and ModuleScripts (only .Source, usually empty)" },
		{ "getscriptbytecode", getscriptbytecode, "no bytecode fallback (not used yet, informational)" },
		{ "getnilinstances", getnilinstances, "Explorer node 'Nil Instances' is hidden" },
		{ "getscripts", getscripts, "Explorer node 'All Scripts' is hidden; 'Dump ALL' falls back to scanning game (misses nil scripts)" },
		{ "getloadedmodules", getloadedmodules, "Explorer node 'Loaded Modules' is hidden" },
		{ "getrunningscripts", getrunningscripts, "Explorer node 'Running Scripts' is hidden" },
		{ "hookmetamethod", hookmetamethod, "Remotes tab: Spy cannot be turned on" },
		{ "getnamecallmethod", getnamecallmethod, "Remotes tab: Spy cannot be turned on" },
		{ "newcclosure", newcclosure, "Remotes tab: Spy cannot be turned on" },
		{ "checkcaller", checkcaller, "Remotes tab: 'My calls' filter does not work (your own calls are always listed)" },
		{ "writefile", writefile, "Save file / Dump / Save logs do nothing" },
		{ "makefolder", makefolder, "BFExplorer/ folder is not created (files are written to the workspace root or fail)" },
		{ "setclipboard", setclipboard or toclipboard, "Every Copy button fails" },
		{ "saveinstance", saveinstance, "Tools > saveinstance does nothing" },
		{ "getproperties", getproperties, "Properties panel shows only the built-in list of common properties" },
		{ "gethui", gethui, "UI is placed in CoreGui instead of a hidden container (easier for the game to detect)" },
	}
	local yes, no = {}, {}
	for _, a in ipairs(apis) do
		if a[2] then yes[#yes + 1] = a[1] else no[#no + 1] = a[1] end
	end
	local exe = "unknown"
	pcall(function() exe = tostring((identifyexecutor and identifyexecutor()) or "unknown") end)
	local txt = ("Executor: %s\nAvailable: %s\nMissing: %s"):format(exe, table.concat(yes, ", "), #no > 0 and table.concat(no, ", ") or "none")
	addLog("INFO", ("Executor: %s | %d/%d functions available: %s"):format(exe, #yes, #apis, table.concat(yes, ", ")), "X")
	for _, a in ipairs(apis) do
		if not a[2] then addLog("WARN", ("MISSING function '%s': %s"):format(a[1], a[3]), "X") end
	end
	if workspace.StreamingEnabled then
		addLog("WARN", "StreamingEnabled is ON: parts / NPCs far from you are not loaded, so they are missing in the Explorer until you get close (use 'Goto' or fly nearby)", "X")
	end
	local box = new("Frame", { BackgroundColor3 = C.side, BorderSizePixel = 0, Size = UDim2.new(1, -8, 0, 96) }, tools)
	corner(box, 6)
	label(box, txt, { TextSize = 11, TextColor3 = C.dim, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, -16, 1, -12), Position = UDim2.fromOffset(8, 6) })
end

-- ===================================================================================================
-- Main loop
-- ===================================================================================================
local acc = { tree = 0, props = 0, logs = 0 }
local function tick(dt)
	processQueue()
	if not root.Visible then return end
	acc.tree, acc.props, acc.logs = acc.tree + dt, acc.props + dt, acc.logs + dt
	if curTab == "Explorer" then
		if acc.tree >= 2 then
			acc.tree = 0
			if autoRefresh and not searchMode then rebuild() end
		end
		if acc.props >= 1 then
			acc.props = 0
			for _, r in ipairs(propRows) do if r.refresh then r.refresh() end end
		end
	end
	if curTab == "Logs" and logsDirty and acc.logs >= 1 then
		acc.logs = 0
		refreshLogs()
	end
end
track(RunService.Heartbeat:Connect(function(dt) if alive then guard("tick", tick, dt) end end))

function X.unload()
	if not alive then return end
	alive = false
	spy.on = false
	for _, f in ipairs(cleanups) do pcall(f) end
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	addLog("INFO", "BF Explorer unloaded", "X")
end

showTab("Explorer")
task.defer(function()
	guard("first build", function()
		rebuild()
		refreshLogs()
		addLog("INFO", "BF Explorer ready", "X")
	end)
end)
return X

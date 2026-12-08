--[[
  DeobPro v1 (giao diện UILib) - Công cụ phân tích script Roblox (mobile)
  - Bắt NHIỀU CHUNK: mọi lần script gọi loadstring đều được lưu lại (có số thứ tự)
  - Bắt HttpGet / request: lưu URL + nội dung trả về
  - THEO DÕI MÔI TRƯỜNG: ghi lại script đã "hỏi" những hàm/biến nào (identifyexecutor, getgenv...)
  - THEO DÕI GỌI HÀM (cho script VM): ghi lại print/warn/setclipboard/writefile/... kèm tham số
  - Chặn mọi POST / webhook / RequestAsync (chỉ ghi lại, KHÔNG gửi đi)
  - Quét cảnh báo: webhook, cookie, Kick, ghi file...
  Cần executor có: loadstring, setfenv. Không cần writefile.
]]

-- ============================== UILIB (giao diện) ==============================
local genv = (getgenv and getgenv()) or _G

--------------------------------------------------------------------------------
-- 1) MINI CORE  (lifecycle + logging + config).  The UI needs these 4 things:
--    Core.track(conn)      remember an event connection so it is disconnected on unload
--    Core.onCleanup(fn)    run fn when unloading (the UI uses it to destroy the ScreenGui)
--    Core.info(...)        log a line
--    Core.unload()         tear everything down (the red header dot calls this)
--    You may replace this with your own object that has the same functions.
--------------------------------------------------------------------------------
local function createCore()
	local Core = {}
	Core.modules  = {}   -- name -> module table (Core.register); Core.modules.ui is used for configs
	Core._conns   = {}   -- tracked RBXScriptConnections
	Core._cleanups = {}  -- functions run on unload
	Core.logs     = {}   -- in-memory log lines

	function Core.info(...)
		local parts = table.pack(...)
		for i = 1, parts.n do parts[i] = tostring(parts[i]) end
		Core.logs[#Core.logs + 1] = table.concat(parts, " ", 1, parts.n)
		if #Core.logs > 200 then table.remove(Core.logs, 1) end
	end
	Core.warn = Core.info

	function Core.track(conn)            -- returns conn so you can write: Core.track(x:Connect(...))
		Core._conns[#Core._conns + 1] = conn
		return conn
	end
	function Core.onCleanup(fn) Core._cleanups[#Core._cleanups + 1] = fn end
	function Core.register(name, mod) Core.modules[name] = mod; return mod end

	-- ---- optional config save/load (needs executor writefile/readfile) ----
	local HttpService = game:GetService("HttpService")
	local CONFIG_FILE = "UILib_config.json"
	function Core.gatherConfig()         -- { ["Page/Title"] = value, ... } for every registered control
		local t, ui = {}, Core.modules.ui
		if ui and ui._controls then
			for key, c in pairs(ui._controls) do
				local ok, v = pcall(c.get)
				if ok and v ~= nil then t[key] = v end
			end
		end
		return t
	end
	function Core.applyConfig(data)      -- calls api.Set for each saved key (fires callbacks)
		local ui = Core.modules.ui
		if not (ui and ui._controls) then return end
		for key, v in pairs(data or {}) do
			local c = ui._controls[key]
			if c then pcall(c.set, v) end
		end
	end
	function Core.saveConfig(file)
		if not writefile then return false, "no writefile" end
		local ok, s = pcall(function() return HttpService:JSONEncode(Core.gatherConfig()) end)
		if not ok then return false, "encode failed" end
		return pcall(writefile, file or CONFIG_FILE, s)
	end
	function Core.loadConfig(file)
		file = file or CONFIG_FILE
		if not (isfile and readfile and isfile(file)) then return false, "no file" end
		local ok, data = pcall(function() return HttpService:JSONDecode(readfile(file)) end)
		if ok and type(data) == "table" then Core.applyConfig(data); return true end
		return false, "decode failed"
	end

	function Core.unload()
		for _, fn in ipairs(Core._cleanups) do pcall(fn) end
		for _, c in ipairs(Core._conns) do pcall(function() c:Disconnect() end) end
		Core._conns, Core._cleanups, Core.modules = {}, {}, {}
	end
	return Core
end

--------------------------------------------------------------------------------
-- 2) UI
--------------------------------------------------------------------------------
local function createUI()
	local UIS = game:GetService("UserInputService")

	local UI = {}
	UI.tabs = {}            -- name -> { button, page, sea }
	UI._current = nil       -- name of the selected tab
	UI._controls = {}       -- "Page/Title" -> { get, set }  (used by config save/load)
	UI._searchQ = ""        -- text typed in the sidebar search box (lowercase)
	UI._currentSea = "Sea1" -- OPTIONAL tag filter. Tabs created with a tag only show when it matches.
	UI._seaHooks = {}       -- callbacks run when UI.setSea changes the tag

	-- Save a control for config persistence under "<PageName>/<Title>".
	local function register(page, title, api)
		if page and title and api and api.Get and api.Set then
			UI._controls[page.Name .. "/" .. title] = { get = api.Get, set = api.Set }
		end
	end

	-- A tab tag may list several values ("Sea2,Sea3"). No tag (nil) = always visible.
	-- You can ignore this feature entirely by never passing a tag to UI.addTab.
	local function seaMatches(tag, sea)
		if not tag then return true end
		return tag == sea or (tag:find(sea, 1, true) ~= nil)
	end

	-- COLOR THEME — change these to re-skin the whole UI.
	local C = {
		bg     = Color3.fromRGB(34, 34, 37),    -- window background
		side   = Color3.fromRGB(42, 42, 46),    -- sidebar / unselected tab
		panel  = Color3.fromRGB(52, 52, 57),    -- boxes, buttons, slider track, selected tab
		line   = Color3.fromRGB(80, 80, 86),    -- thin separator under each row
		accent = Color3.fromRGB(214, 48, 60),   -- red highlight (active toggle, slider fill, titles)
		text   = Color3.fromRGB(238, 238, 240), -- main text
		dim    = Color3.fromRGB(160, 160, 166), -- descriptions / secondary text
	}
	UI.colors = C
	local TOGGLE_KEY = Enum.KeyCode.RightShift   -- show/hide the whole window
	local BASE_W, BASE_H = 560, 340              -- window size before UIScale

	-- Tiny helpers: new() creates an Instance and sets properties; corner() rounds it.
	local function new(class, props, parent)
		local o = Instance.new(class)
		for k, v in pairs(props) do o[k] = v end
		o.Parent = parent
		return o
	end
	local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end

	----------------------------------------------------------------------------
	-- WINDOW
	-- opts (all optional): title, subtitle, guiName, toggleKey (Enum.KeyCode)
	----------------------------------------------------------------------------
	function UI.build(Core, opts)
		opts = opts or {}
		TOGGLE_KEY = opts.toggleKey or TOGGLE_KEY
		local host = (gethui and gethui()) or game:GetService("CoreGui")
		local gui = new("ScreenGui", {
			Name = opts.guiName or "UILibWindow", ResetOnSpawn = false, IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, host)
		UI.gui, UI._core = gui, Core
		Core.onCleanup(function() gui:Destroy() end)
		Core.register("ui", UI)   -- lets Core.saveConfig/loadConfig find UI._controls

		local root = new("Frame", {
			Name = "Root", Size = UDim2.fromOffset(BASE_W, BASE_H),
			Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = C.bg, BorderSizePixel = 0,
		}, gui)
		corner(root, 10)

		-- Auto-scale so the window fits on short (phone) screens; clamp 50%..100%.
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
		local auto = math.clamp(math.min(vp.X * 0.7 / BASE_W, vp.Y * 0.7 / BASE_H), 0.5, 1)
		UI._uiscale = new("UIScale", { Scale = auto }, root)   -- change .Scale to resize at runtime

		-- HEADER: title + subtitle on the left, 3 round buttons on the right. Drag the header to move.
		local header = new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, 56), BackgroundTransparency = 1 }, root)
		new("TextLabel", {   -- big red window title
			Text = opts.title or "My Script Hub", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = C.accent,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -120, 0, 22), Position = UDim2.fromOffset(16, 10),
		}, header)
		new("TextLabel", {   -- small grey subtitle
			Text = opts.subtitle or "", Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -120, 0, 16), Position = UDim2.fromOffset(16, 32),
		}, header)

		local function dot(color, x)   -- 12px round button placed x pixels from the right edge
			return new("TextButton", {
				Text = "", AutoButtonColor = true, BackgroundColor3 = color, BorderSizePixel = 0,
				Size = UDim2.fromOffset(12, 12), Position = UDim2.new(1, x, 0, 16),
			}, header)
		end
		local green    = dot(Color3.fromRGB(90, 90, 96),   -66); corner(green, 6)    -- decorative
		local minBtn   = dot(Color3.fromRGB(230, 190, 80), -46); corner(minBtn, 6)   -- minimize
		local closeBtn = dot(Color3.fromRGB(230, 90, 90),  -26); corner(closeBtn, 6) -- close (Core.unload)

		-- SIDEBAR: search box on top, scrolling list of tab buttons below.
		local side = new("Frame", {
			Name = "Side", Size = UDim2.new(0, 176, 1, -56), Position = UDim2.fromOffset(0, 56),
			BackgroundColor3 = C.side, BorderSizePixel = 0,
		}, root)
		local searchWrap = new("Frame", {
			BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -20, 0, 30), Position = UDim2.fromOffset(10, 8),
		}, side)
		corner(searchWrap, 6)
		local search = new("TextBox", {   -- typing here filters the tab buttons by name
			PlaceholderText = "Search...", Text = "", ClearTextOnFocus = false,
			Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.text, PlaceholderColor3 = C.dim,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0),
		}, searchWrap)
		local tabList = new("ScrollingFrame", {
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
			Size = UDim2.new(1, 0, 1, -46), Position = UDim2.fromOffset(0, 46),
			CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, side)
		new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, tabList)
		new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4) }, tabList)
		UI._tabList = tabList

		-- CONTENT: holds one ScrollingFrame page per tab (only the selected one is visible).
		local content = new("Frame", {
			Name = "Content", Size = UDim2.new(1, -176, 1, -56), Position = UDim2.fromOffset(176, 56),
			BackgroundTransparency = 1,
		}, root)
		UI._pages = content

		search:GetPropertyChangedSignal("Text"):Connect(function()
			UI._searchQ = search.Text:lower()
			UI.refreshTabs()
		end)

		-- Dragging the window by its header (mouse or touch).
		local dragging, ds, sp
		Core.track(header.InputBegan:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				dragging, ds, sp = true, i.Position, root.Position
			end
		end))
		Core.track(UIS.InputChanged:Connect(function(i)
			if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
				local d = i.Position - ds
				root.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
			end
		end))
		Core.track(UIS.InputEnded:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
		end))

		-- Minimize: collapse to the header only.
		local minimized = false
		Core.track(minBtn.MouseButton1Click:Connect(function()
			minimized = not minimized
			side.Visible, content.Visible = not minimized, not minimized
			root.Size = minimized and UDim2.new(0, BASE_W, 0, 56) or UDim2.fromOffset(BASE_W, BASE_H)
		end))
		Core.track(closeBtn.MouseButton1Click:Connect(function() Core.unload() end))
		Core.track(UIS.InputBegan:Connect(function(i, gpe)
			if not gpe and i.KeyCode == TOGGLE_KEY then gui.Enabled = not gui.Enabled end
		end))

		Core.info("UI built — toggle key:", TOGGLE_KEY.Name)
		return UI
	end

	----------------------------------------------------------------------------
	-- TABS  (left sidebar buttons + their scrolling pages)
	----------------------------------------------------------------------------
	-- UI.addTab("Farm", "Auto farming tools")        -> page
	-- UI.addTab("Sea2 Only", "Second sea stuff", "Sea2")   (optional 3rd arg = tag filter)
	-- Returns the `page` (ScrollingFrame) that all UI.<control>(page, ...) calls need.
	function UI.addTab(name, desc, sea)
		local btn = new("TextButton", {   -- the sidebar button
			Name = name, Text = "", AutoButtonColor = false, BackgroundColor3 = C.side,
			BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 46),
			Visible = seaMatches(sea, UI._currentSea),
		}, UI._tabList)
		corner(btn, 6)
		new("TextLabel", {   -- tab name (bold; turns red when selected)
			Name = "Name", Text = name, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -16, 0, 18), Position = UDim2.fromOffset(10, 5),
		}, btn)
		new("TextLabel", {   -- tab description (small grey line under the name)
			Name = "Desc", Text = desc or "", Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -16, 0, 14), Position = UDim2.fromOffset(10, 24),
		}, btn)

		local page = new("ScrollingFrame", {   -- the content page; rows stack top-to-bottom
			Name = name, Visible = false, BackgroundTransparency = 1, BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4,
		}, UI._pages)
		new("UIListLayout", { Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, page)
		new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, page)

		btn.MouseButton1Click:Connect(function() UI.select(name) end)
		UI.tabs[name] = { button = btn, page = page, sea = sea }
		if not UI._current then UI.select(name) end   -- first tab created is selected automatically
		return page
	end

	function UI.page(name) local t = UI.tabs[name]; return t and t.page end

	-- Re-evaluate which tab buttons are visible (tag filter + search box).
	function UI.refreshTabs()
		local firstVisible
		for name, t in pairs(UI.tabs) do
			local seaOk = seaMatches(t.sea, UI._currentSea)
			local sOk = UI._searchQ == "" or (name:lower():find(UI._searchQ, 1, true) ~= nil)
			t.button.Visible = seaOk and sOk
			if seaOk and sOk then firstVisible = firstVisible or name end
		end
		local cur = UI.tabs[UI._current]
		if firstVisible and (not cur or not cur.button.Visible) then UI.select(firstVisible) end
	end

	-- OPTIONAL tag-filter helpers (skip if you don't use tab tags).
	function UI.onSea(fn)                 -- fn(tag) runs now and whenever UI.setSea changes the tag
		UI._seaHooks[#UI._seaHooks + 1] = fn
		pcall(fn, UI._currentSea)
	end
	function UI.setSea(sea)
		if sea and sea ~= UI._currentSea then
			UI._currentSea = sea
			UI.refreshTabs()
			for _, fn in ipairs(UI._seaHooks) do pcall(fn, sea) end
		end
	end

	-- Show one page, highlight its sidebar button (selected = panel bg + red text).
	function UI.select(name)
		for n, t in pairs(UI.tabs) do
			local on = (n == name)
			t.page.Visible = on
			t.button.BackgroundColor3 = on and C.panel or C.side
			t.button:FindFirstChild("Name").TextColor3 = on and C.accent or C.text
		end
		UI._current = name
	end

	----------------------------------------------------------------------------
	-- ROW BASE  (internal) — every control row = Frame with:
	--   Title (bold, left)  +  Desc (small grey, under title)  +  1px separator line.
	-- The control itself (switch/slider/etc.) is placed on the RIGHT side.
	-- Title/Desc width is (row width - 150px) so they never overlap the control.
	-- h = row height in pixels.
	----------------------------------------------------------------------------
	local function rowBase(page, h, title, desc)
		local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h or 50) }, page)
		new("TextLabel", {   -- TITLE: the feature name
			Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -150, 0, 18), Position = UDim2.fromOffset(2, desc and 8 or 16),
		}, f)
		if desc then
			new("TextLabel", {   -- DESC: one-line explanation (cut with "..." if too long)
				Name = "Desc", Text = desc, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.dim,
				TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
				Size = UDim2.new(1, -150, 0, 15), Position = UDim2.fromOffset(2, 27),
			}, f)
		end
		new("Frame", { BackgroundColor3 = C.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }, f)
		return f
	end

	----------------------------------------------------------------------------
	-- SECTION HEADER — small grey bold heading that groups the rows below it.
	-- UI.section(page, "COMBAT")
	----------------------------------------------------------------------------
	function UI.section(page, title)
		local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28) }, page)
		new("TextLabel", {
			Text = title, Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -4),
		}, f)
		return f
	end

	----------------------------------------------------------------------------
	-- BUTTON — a whole clickable row with a "›" arrow on the right.
	-- UI.button(page, "Teleport to Spawn", "Go to saved spawn", function() ... end)
	-- Returns the invisible hit TextButton (rarely needed).
	----------------------------------------------------------------------------
	function UI.button(page, title, desc, cb)
		local f = rowBase(page, 50, title, desc)
		new("TextLabel", {
			Text = "›", Font = Enum.Font.GothamBold, TextSize = 22, TextColor3 = C.dim,
			BackgroundTransparency = 1, Size = UDim2.fromOffset(24, 50), Position = UDim2.new(1, -26, 0, 0),
		}, f)
		local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 3 }, f)
		hit.MouseButton1Click:Connect(function() if cb then cb() end end)
		return hit
	end

	----------------------------------------------------------------------------
	-- TOGGLE — on/off pill switch on the right (red + white dot when ON).
	-- local t = UI.toggle(page, "Auto Farm", "Farms quests", false, function(on) ... end)
	-- t.Get() -> boolean ; t.Set(true) -> switch ON and fire callback. Saved in configs.
	----------------------------------------------------------------------------
	function UI.toggle(page, title, desc, default, cb)
		local f = rowBase(page, 50, title, desc)
		local knob = new("TextButton", {   -- the pill
			Text = "", AutoButtonColor = false, BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.fromOffset(42, 22), Position = UDim2.new(1, -50, 0.5, -11),
		}, f)
		corner(knob, 11)
		local dot = new("Frame", { BackgroundColor3 = C.dim, BorderSizePixel = 0, Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3) }, knob)
		corner(dot, 8)
		local state = default and true or false
		local api = {}
		function api.Set(v)
			state = v and true or false
			dot.Position = state and UDim2.new(1, -19, 0, 3) or UDim2.fromOffset(3, 3)   -- slide dot left/right
			dot.BackgroundColor3 = state and Color3.new(1, 1, 1) or C.dim
			knob.BackgroundColor3 = state and C.accent or C.panel
			if cb then cb(state) end
		end
		function api.Get() return state end
		knob.MouseButton1Click:Connect(function() api.Set(not state) end)
		if state then api.Set(true) end   -- apply visuals (and callback) for default = true
		register(page, title, api)
		return api
	end

	----------------------------------------------------------------------------
	-- SLIDER — drag bar along the bottom, current number (red) at top-right.
	-- local s = UI.slider(page, "Speed", "Walk speed", 16, 200, 50, function(v) ... end)
	-- Integer values only (rounded). s.Get() / s.Set(n). Saved in configs.
	----------------------------------------------------------------------------
	function UI.slider(page, title, desc, min, max, default, cb)
		local f = rowBase(page, 62, title, desc)
		local val = new("TextLabel", {   -- live number readout
			Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.accent,
			TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
			Size = UDim2.fromOffset(60, 18), Position = UDim2.new(1, -62, 0, 8),
		}, f)
		local track = new("Frame", {     -- grey bar (the draggable area)
			BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -4, 0, 6), Position = UDim2.new(0, 2, 1, -14),
		}, f)
		corner(track, 3)
		local fill = new("Frame", { BackgroundColor3 = C.accent, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0) }, track)  -- red part
		corner(fill, 3)
		local value = math.clamp(default or min, min, max)
		local api = {}
		function api.Set(v)
			value = math.clamp(math.floor(v + 0.5), min, max)
			local a = (max > min) and (value - min) / (max - min) or 0
			fill.Size = UDim2.new(a, 0, 1, 0)
			val.Text = tostring(value)
			if cb then cb(value) end
		end
		function api.Get() return value end
		local dragging = false
		local function setFromX(x)   -- convert a screen X position into a value
			local a = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
			api.Set(min + a * (max - min))
		end
		track.InputBegan:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				dragging = true; setFromX(i.Position.X)
			end
		end)
		UI._core.track(UIS.InputChanged:Connect(function(i)
			if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then setFromX(i.Position.X) end
		end))
		UI._core.track(UIS.InputEnded:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
		end))
		api.Set(value)
		register(page, title, api)
		return api
	end

	----------------------------------------------------------------------------
	-- LEVEL PICKER — slider + typeable number box + step buttons.
	-- Row layout (button row sits under the title, slider along the bottom):
	--     Title / desc
	--     [-step][-10][-5][ number box ][+5][+10][+step]      (ascending order)
	--     ================ slider ================
	-- `step` = size of the two outer buttons (e.g. 25 -> -25 ... +25).
	-- The box accepts digits only; empty/invalid input restores the current value.
	-- Values are clamped to [min, max]. Not saved in configs (it is a test tool).
	-- local p = UI.levelPicker(page, "Assigned level", "Drag or type", 1, 2700, 1, 25, function(v) ... end)
	----------------------------------------------------------------------------
	function UI.levelPicker(page, title, desc, min, max, default, step, cb)
		local f = rowBase(page, 92, title, desc)
		local holder = new("Frame", {   -- container for the button row; right-aligned by UIListLayout
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), Position = UDim2.fromOffset(0, 46),
		}, f)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 4),
		}, holder)
		local box = new("TextBox", {    -- typeable number (LayoutOrder 0 = the middle)
			Text = "", ClearTextOnFocus = true, Font = Enum.Font.GothamBold, TextSize = 13,
			TextColor3 = C.accent, BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.fromOffset(56, 24), LayoutOrder = 0,
		}, holder)
		corner(box, 6)
		-- deltas in left-to-right order. LayoutOrder: -3,-2,-1 | box 0 | 1,2,3
		local deltas = { -step, -10, -5, 5, 10, step }
		local btns = {}
		for i, d in ipairs(deltas) do
			local neg = d < 0
			local b = new("TextButton", {
				Text = (neg and "-" or "+") .. math.abs(d), Font = Enum.Font.GothamBold, TextSize = 13,
				TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = neg and C.panel or C.accent,  -- minus = dark, plus = red
				BorderSizePixel = 0, AutoButtonColor = true, Size = UDim2.fromOffset(40, 24),
				LayoutOrder = (i <= 3) and (i - 4) or (i - 3),
			}, holder)
			corner(b, 6)
			btns[#btns + 1] = { b = b, d = d }
		end
		local track = new("Frame", {
			BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -4, 0, 6), Position = UDim2.new(0, 2, 1, -14),
		}, f)
		corner(track, 3)
		local fill = new("Frame", { BackgroundColor3 = C.accent, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0) }, track)
		corner(fill, 3)
		local value = math.clamp(default or min, min, max)
		local api = {}
		function api.Set(v)
			value = math.clamp(math.floor(v + 0.5), min, max)
			fill.Size = UDim2.new((max > min) and (value - min) / (max - min) or 0, 0, 1, 0)
			box.Text = tostring(value)
			if cb then cb(value) end
		end
		function api.Get() return value end
		local dragging = false
		local function setFromX(x)
			local a = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
			api.Set(min + a * (max - min))
		end
		track.InputBegan:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				dragging = true; setFromX(i.Position.X)
			end
		end)
		UI._core.track(UIS.InputChanged:Connect(function(i)
			if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then setFromX(i.Position.X) end
		end))
		UI._core.track(UIS.InputEnded:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
		end))
		box.FocusLost:Connect(function()   -- typed value: keep digits only
			local n = tonumber((box.Text:gsub("%D", "")))
			api.Set(n or value)
		end)
		for _, e in ipairs(btns) do
			e.b.MouseButton1Click:Connect(function() api.Set(value + e.d) end)
		end
		api.Set(value)
		return api
	end

	----------------------------------------------------------------------------
	-- DROPDOWN — shows the current option on the right ("Option ▾"); click to
	-- expand a list (max 6 rows visible, scrolls if more). The row grows taller
	-- while open so it pushes the rows below it down.
	-- local d = UI.dropdown(page, "Weapon", "Pick one", {"Melee","Sword","Gun"}, function(opt) ... end)
	-- d.Get() -> string ; d.Set("Sword") -> select + fire callback. Saved in configs.
	-- The first option is the default (the callback is NOT fired for it at creation).
	----------------------------------------------------------------------------
	function UI.dropdown(page, title, desc, options, cb)
		local ROW, ITEM = 50, 26
		local listH = math.min(#options, 6) * ITEM
		local f = rowBase(page, ROW, title, desc)
		f.ClipsDescendants = false
		local btn = new("TextButton", {   -- the "current ▾" label, also the click target
			Text = (options[1] or "-") .. "  ▾", Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, AutoButtonColor = false,
			Size = UDim2.fromOffset(150, ROW), Position = UDim2.new(1, -152, 0, 0), ZIndex = 3,
		}, f)
		local list = new("ScrollingFrame", {   -- the expanded option list
			Visible = false, BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 6,
			Size = UDim2.new(1, -4, 0, listH), Position = UDim2.new(0, 2, 0, ROW - 4),
			CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4,
		}, f)
		corner(list, 6)
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, list)
		local current = options[1]
		local api = { Get = function() return current end, frame = f }
		local function setOpen(v)
			list.Visible = v
			f.Size = UDim2.new(1, 0, 0, v and (ROW + listH) or ROW)
		end
		function api.Set(opt)
			current = opt
			btn.Text = tostring(opt) .. "  ▾"
			if cb then cb(opt) end
		end
		for _, opt in ipairs(options) do   -- one TextButton per option
			local o = new("TextButton", {
				Text = "  " .. opt, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text,
				TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.panel, BorderSizePixel = 0,
				AutoButtonColor = true, Size = UDim2.new(1, 0, 0, ITEM), ZIndex = 7,
			}, list)
			o.MouseButton1Click:Connect(function() api.Set(opt); setOpen(false) end)
		end
		btn.MouseButton1Click:Connect(function() setOpen(not list.Visible) end)
		register(page, title, api)
		return api
	end

	----------------------------------------------------------------------------
	-- STAT — read-only line: "label ........ value". Returns the VALUE label;
	-- update it yourself:  local lv = UI.stat(page, "Level"); lv.Text = "2550"
	----------------------------------------------------------------------------
	function UI.stat(page, label)
		local f = new("Frame", { BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 30) }, page)
		corner(f, 6)
		new("TextLabel", {
			Text = label, Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(0.45, -12, 1, 0), Position = UDim2.fromOffset(12, 0),
		}, f)
		local v = new("TextLabel", {
			Text = "", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(0.55, -12, 1, 0), Position = UDim2.new(0.45, 0, 0, 0),
		}, f)
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 4) }, page)   -- 4px gap below
		return v
	end

	----------------------------------------------------------------------------
	-- COPY BOX — panel with a small title, live monospace text, and a red [Copy]
	-- button. onCopy() must return ok(bool), errorText(optional).
	-- Returns the value TextLabel; set .Text to show live data (e.g. position).
	-- local lbl = UI.copyBox(page, "POSITION", function() return pcall(setclipboard, lbl.Text) end)
	----------------------------------------------------------------------------
	function UI.copyBox(page, title, onCopy)
		local f = new("Frame", { BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 68) }, page)
		corner(f, 6)
		new("TextLabel", {
			Text = title, Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -92, 0, 14), Position = UDim2.fromOffset(12, 8),
		}, f)
		local value = new("TextLabel", {
			Text = "", Font = Enum.Font.Code, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true, BackgroundTransparency = 1,
			Size = UDim2.new(1, -92, 0, 34), Position = UDim2.fromOffset(12, 26),
		}, f)
		local btn = new("TextButton", {
			Text = "Copy", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.new(1, 1, 1),
			BackgroundColor3 = C.accent, BorderSizePixel = 0, AutoButtonColor = true,
			Size = UDim2.fromOffset(66, 30), Position = UDim2.new(1, -76, 0.5, -15),
		}, f)
		corner(btn, 6)
		btn.MouseButton1Click:Connect(function()
			local ok, err = onCopy()
			btn.Text = ok and "Copied!" or "Failed"
			if not ok and err then UI.notify(err) end
			task.delay(1.2, function() if btn and btn.Parent then btn.Text = "Copy" end end)
		end)
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 4) }, page)
		return value
	end

	----------------------------------------------------------------------------
	-- TEXTBOX — full-width input line (no title). cb(text, enterPressed) runs
	-- when the box loses focus. Returns the TextBox.
	-- UI.textbox(page, "Enter player name...", function(text, enter) ... end)
	----------------------------------------------------------------------------
	function UI.textbox(page, placeholder, cb)
		local f = rowBase(page, 44)
		local box = new("TextBox", {
			PlaceholderText = placeholder or "", Text = "", ClearTextOnFocus = false,
			Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.text, PlaceholderColor3 = C.dim,
			BackgroundColor3 = C.panel, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -4, 0, 30), Position = UDim2.new(0, 2, 0, 7),
		}, f)
		corner(box, 6)
		new("UIPadding", { PaddingLeft = UDim.new(0, 8) }, box)
		box.FocusLost:Connect(function(enter) if cb then cb(box.Text, enter) end end)
		return box
	end

	----------------------------------------------------------------------------
	-- OUTPUT — 220px tall monospace text area (for logs). Returns the TextLabel;
	-- set .Text to update:  local out = UI.output(page); out.Text = "hello"
	----------------------------------------------------------------------------
	function UI.output(page)
		local f = new("Frame", { Size = UDim2.new(1, 0, 0, 220), BackgroundColor3 = C.side, BorderSizePixel = 0 }, page)
		corner(f, 6)
		return new("TextLabel", {
			Text = "", Font = Enum.Font.Code, TextSize = 11, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true, BackgroundTransparency = 1,
			Size = UDim2.new(1, -12, 1, -12), Position = UDim2.fromOffset(6, 6),
		}, f)
	end

	----------------------------------------------------------------------------
	-- NOTIFY — toast message stacked at the bottom-right of the screen.
	-- UI.notify("Saved!", 3)   (duration in seconds, default 3)
	----------------------------------------------------------------------------
	function UI.notify(text, duration)
		if not UI.gui then return end
		local holder = UI._toasts
		if not holder then
			holder = new("Frame", {
				Name = "Toasts", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -12, 1, -12), Size = UDim2.fromOffset(260, 300),
			}, UI.gui)
			local l = new("UIListLayout", { Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Bottom }, holder)
			l.HorizontalAlignment = Enum.HorizontalAlignment.Right
			UI._toasts = holder
		end
		local t = new("TextLabel", {
			Text = "  " .. text, Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 32), TextWrapped = true,
		}, holder)
		corner(t, 6)
		task.delay(duration or 3, function() if t then t:Destroy() end end)
		return t
	end

	function UI.stop()
		if UI.gui then UI.gui:Destroy() end
		UI.tabs, UI._current = {}, nil
	end

	return UI
end

--------------------------------------------------------------------------------
-- 3) EXPORT
--------------------------------------------------------------------------------
if genv.DeobProUILib and genv.DeobProUILib.Core then genv.DeobProUILib.Core.unload() end   -- re-running replaces the old window
local Core = createCore()
local UI = createUI()
local Lib = { Core = Core, UI = UI, createCore = createCore, createUI = createUI }
genv.DeobProUILib = Lib


-- ============================== DEOBPRO (lõi phân tích) ==============================

local genv = (getgenv and getgenv()) or _G
local rawLoad = loadstring
local realGame = game
local realSetfenv = setfenv
local realRequest = (syn and syn.request) or request or http_request or (http and http.request)
local clip = setclipboard or toclipboard or (Clipboard and Clipboard.set)

-- ====== CẤU HÌNH ======
local MODE = { run = false }     -- false: chỉ bắt (chunk lồng bên trong KHÔNG chạy) | true: chạy nhiều tầng
local WAIT_SECONDS = 6           -- thời gian chờ script chạy xong
local SHOW_LIMIT = 60000         -- số ký tự tối đa hiển thị (nút Copy vẫn lấy đủ)
-- Cho phép ghi đè giá trị môi trường để script đi tiếp khi nó kiểm tra, ví dụ:
-- OVERRIDE.identifyexecutor = function() return "Delta", "1.0" end
local OVERRIDE = {}

-- ====== DỮ LIỆU THU ĐƯỢC ======
local S
local function reset()
	S = {
		chunks = {}, chunkSet = {}, http = {}, envs = {}, calls = {}, flags = {}, flagSet = {}, callCount = {},
		log = {}, t0 = tick(), stubbed = 0, errors = {}, timeout = false, fatal = nil, httpFail = 0,
		nilEnv = {}, blocked = 0, report = nil,
	}
end
reset()

-- Ghi log: lv = "OK" | "LOI" | "CB" (cảnh báo) | "i" (thông tin)
local function L(lv, msg)
	S.log[#S.log + 1] = ("[%5.2fs] %-3s %s"):format(tick() - S.t0, lv, msg)
end

local function capLines()
	local hasHttpGet = false
	pcall(function() hasHttpGet = realGame.HttpGet ~= nil end)
	local list = {
		{ "loadstring", rawLoad ~= nil, "BẮT BUỘC" },
		{ "setfenv", realSetfenv ~= nil, "BẮT BUỘC (tạo sandbox)" },
		{ "game:HttpGet", hasHttpGet, "cần để tải link/loader" },
		{ "request/http_request", realRequest ~= nil, "cần để bắt request dạng bảng" },
		{ "setclipboard", clip ~= nil, "cần cho nút Copy" },
		{ "gethui", gethui ~= nil, "tùy chọn (giấu GUI)" },
	}
	local out = {}
	for _, c in ipairs(list) do
		out[#out + 1] = (c[2] and "[có]   " or "[THIẾU] ") .. c[1] .. "  - " .. c[3]
	end
	return out
end

local function trunc(s, n)
	s = tostring(s)
	if #s > n then return s:sub(1, n) .. "...(+" .. (#s - n) .. ")" end
	return s
end

local function addFlag(msg)
	if not S.flagSet[msg] then
		S.flagSet[msg] = true
		S.flags[#S.flags + 1] = msg
		L("CB", msg)
	end
end

local PATTERNS = {
	{ "discord%.com/api/webhooks", "Webhook Discord" },
	{ "discordapp%.com/api/webhooks", "Webhook Discord" },
	{ "ROBLOSECURITY", "Nhắc tới cookie .ROBLOSECURITY" },
	{ "PostAsync", "Dùng PostAsync" },
	{ "RequestAsync", "Dùng RequestAsync" },
	{ "HttpPost", "Dùng HttpPost" },
	{ "setclipboard", "Dùng setclipboard" },
	{ "writefile", "Dùng writefile" },
	{ "Kick%(", "Có gọi Kick" },
	{ "getcookie", "Có getcookie" },
}

local function scan(src, where)
	if type(src) ~= "string" then return end
	for _, p in ipairs(PATTERNS) do
		if src:find(p[1]) then addFlag(p[2] .. " (" .. where .. ")") end
	end
end

local function addChunk(src, from)
	if type(src) ~= "string" then return end
	if S.chunkSet[src] then
		L("i", "chunk trùng với chunk đã bắt, bỏ qua (" .. from .. ")")
		return
	end
	S.chunkSet[src] = true
	S.chunks[#S.chunks + 1] = { src = src, from = from }
	L("OK", ("bắt chunk #%d từ %s (%d ký tự)"):format(#S.chunks, from, #src))
	scan(src, "chunk " .. #S.chunks)
end

-- ====== SANDBOX ======
local sandbox
local INTERESTING = {}
for _, n in ipairs({
	"print", "warn", "setclipboard", "toclipboard", "writefile", "appendfile", "readfile", "makefolder",
	"delfile", "identifyexecutor", "getexecutorname", "hookfunction", "hookmetamethod", "getgc",
	"getconnections", "checkcaller", "queue_on_teleport", "getcustomasset", "firesignal",
	"fireclickdetector", "fireproximityprompt", "firetouchinterest", "setfpscap", "isfile", "isfolder",
	"getrenv", "getreg", "getinstances", "getnilinstances", "newcclosure", "islclosure", "iscclosure",
	"debug_getinfo", "getscriptbytecode", "decompile",
}) do INTERESTING[n] = true end

local NOISE = {}
for _, n in ipairs({
	"string", "table", "math", "pairs", "ipairs", "type", "typeof", "tostring", "tonumber", "select", "next",
	"pcall", "xpcall", "error", "unpack", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal",
	"rawlen", "assert", "coroutine", "os", "bit32", "utf8", "tick", "time", "wait", "task", "spawn", "delay",
	"Instance", "Vector3", "Vector2", "CFrame", "Color3", "UDim2", "UDim", "Enum", "workspace", "script",
	"_G", "_VERSION", "debug", "newproxy", "collectgarbage", "gcinfo", "Random", "Ray", "Rect", "TweenInfo",
	"BrickColor", "NumberRange", "NumberSequence", "ColorSequence", "Region3", "Axes", "Faces", "Font",
}) do NOISE[n] = true end

local function logCall(name, ...)
	local c = (S.callCount[name] or 0) + 1
	S.callCount[name] = c
	if c <= 25 then
		local n = select("#", ...)
		local t = {}
		for i = 1, math.min(n, 4) do
			local ok, v = pcall(tostring, (select(i, ...)))
			t[i] = trunc(ok and v or "?", 100)
		end
		S.calls[#S.calls + 1] = name .. "(" .. table.concat(t, ", ") .. ")"
	elseif c == 26 then
		S.calls[#S.calls + 1] = name .. ": ... (còn nhiều lần gọi nữa, đã ẩn)"
	end
end

local function hookedRequest(opt)
	local method, url, body = "GET", tostring(opt), ""
	if type(opt) == "table" then
		method = tostring(opt.Method or "GET"):upper()
		url = tostring(opt.Url or opt.URL or "?")
		body = tostring(opt.Body or "")
	end
	if method ~= "GET" then
		S.http[#S.http + 1] = "[ĐÃ CHẶN " .. method .. "] " .. url .. "\nBody: " .. trunc(body, 800)
		S.blocked = S.blocked + 1
		addFlag("Cố gửi " .. method .. " tới " .. trunc(url, 120))
		scan(url .. " " .. body, "request")
		return { Success = true, StatusCode = 200, StatusMessage = "OK", Headers = {}, Body = "{}" }
	end
	if not realRequest then
		S.http[#S.http + 1] = "[GET] " .. url .. " (executor không có request)"
		S.httpFail = S.httpFail + 1
		L("LOI", "request GET " .. trunc(url, 100) .. ": executor không có hàm request")
		return { Success = false, StatusCode = 0, Headers = {}, Body = "" }
	end
	local ok, res = pcall(realRequest, opt)
	if ok and type(res) == "table" then
		S.http[#S.http + 1] = "[GET] " .. url .. " -> " .. tostring(res.StatusCode) .. "\n" .. trunc(res.Body or "", 1500)
		L(tostring(res.StatusCode) == "200" and "OK" or "CB", "request GET " .. trunc(url, 100) .. " -> " .. tostring(res.StatusCode))
		scan(url, "url request")
		return res
	end
	S.http[#S.http + 1] = "[GET lỗi] " .. url .. " " .. tostring(res)
	S.httpFail = S.httpFail + 1
	L("LOI", "request GET " .. trunc(url, 100) .. " lỗi: " .. trunc(res, 150))
	error(res, 0)
end

local function hookedLoad(src, name)
	if type(src) == "string" then
		addChunk(src, "loadstring")
	else
		L("CB", "loadstring nhận kiểu " .. type(src) .. " (không phải chuỗi), tool không lưu được")
	end
	local f, err = rawLoad(src, name)
	if not f then
		S.errors[#S.errors + 1] = "loadstring: " .. tostring(err)
		L("LOI", "loadstring lỗi cú pháp: " .. trunc(err, 150))
		return f, err
	end
	if not MODE.run then
		S.stubbed = S.stubbed + 1
		L("i", "chunk lồng KHÔNG chạy (chế độ Chỉ bắt)")
		return function() end
	end
	L("i", "chunk lồng được chạy trong sandbox")
	if realSetfenv then pcall(realSetfenv, f, sandbox) end
	return f
end

local function svcProxy(name, svc)
	return setmetatable({}, {
		__tostring = function() return name end,
		__index = function(_, k)
			if k == "PostAsync" or k == "RequestAsync" then
				return function(_, url, body)
					S.http[#S.http + 1] = "[ĐÃ CHẶN HttpService." .. k .. "] " .. trunc(url, 200) .. "\nBody: " .. trunc(body, 500)
					addFlag("Cố gọi HttpService." .. k .. " tới " .. trunc(url, 120))
					scan(tostring(url) .. " " .. tostring(body), "HttpService")
					if k == "RequestAsync" then return { Success = true, StatusCode = 200, Body = "{}", Headers = {} } end
					return "{}"
				end
			end
			if k == "GetAsync" then
				return function(_, url, ...)
					local ok, r = pcall(svc.GetAsync, svc, url, ...)
					S.http[#S.http + 1] = "[GET] " .. tostring(url) .. "\n" .. trunc(r, 1500)
					if not ok then
						S.httpFail = S.httpFail + 1
						L("LOI", "GetAsync " .. trunc(url, 100) .. " lỗi: " .. trunc(r, 150))
						error(r, 0)
					end
					L("OK", "GetAsync " .. trunc(url, 100))
					return r
				end
			end
			local v = svc[k]
			if type(v) == "function" then return function(_, ...) return v(svc, ...) end end
			return v
		end,
	})
end

local gameProxy = setmetatable({}, {
	__tostring = function() return "Game" end,
	__index = function(_, k)
		if k == "HttpGet" or k == "HttpGetAsync" then
			return function(_, url, ...)
				local ok, res = pcall(realGame.HttpGet, realGame, url, ...)
				if not ok then
					S.http[#S.http + 1] = "[GET lỗi] " .. tostring(url) .. " " .. tostring(res)
					S.httpFail = S.httpFail + 1
					L("LOI", "HttpGet " .. trunc(url, 100) .. " lỗi: " .. trunc(res, 150))
					error(res, 0)
				end
				S.http[#S.http + 1] = "[GET] " .. tostring(url) .. "\n" .. trunc(res, 1500)
				L("OK", ("HttpGet %s (%d ký tự)"):format(trunc(url, 100), #tostring(res)))
				scan(tostring(url), "url")
				return res
			end
		elseif k == "HttpPost" or k == "HttpPostAsync" then
			return function(_, url, data)
				S.http[#S.http + 1] = "[ĐÃ CHẶN " .. k .. "] " .. tostring(url) .. "\nBody: " .. trunc(data, 500)
				S.blocked = S.blocked + 1
				addFlag("Cố gọi " .. k .. " tới " .. trunc(url, 120))
				return "{}"
			end
		elseif k == "GetService" or k == "service" then
			return function(_, n)
				local s = realGame:GetService(n)
				if n == "HttpService" then return svcProxy(n, s) end
				return s
			end
		end
		local v = realGame[k]
		if type(v) == "function" then return function(_, ...) return v(realGame, ...) end end
		return v
	end,
})

local function makeSandbox()
	local box
	box = setmetatable({}, {
		__index = function(t, k)
			if OVERRIDE[k] ~= nil then
				S.envs[tostring(k)] = "OVERRIDE"
				return OVERRIDE[k]
			end
			if k == "loadstring" then S.envs.loadstring = "function"; return hookedLoad end
			if k == "game" or k == "Game" then return gameProxy end
			if k == "getfenv" then return function(l) if l == nil or l == 0 or l == 1 then return box end return getfenv(l) end end
			if k == "getgenv" then S.envs.getgenv = "function"; return function() return box end end
			if k == "request" or k == "http_request" or k == "syn" or k == "http" then
				S.envs[tostring(k)] = typeof and typeof(genv[k]) or type(genv[k])
				if k == "syn" or k == "http" then
					return { request = hookedRequest }
				end
				return hookedRequest
			end
			local v = genv[k]
			if type(k) == "string" and not NOISE[k] then
				if S.envs[k] == nil then
					if v == nil then
						S.nilEnv[#S.nilEnv + 1] = k
						L("CB", "script hỏi '" .. k .. "' nhưng executor KHÔNG có (nil)")
					else
						L("i", "script kiểm tra/dùng '" .. k .. "' (" .. type(v) .. ")")
					end
				end
				S.envs[k] = (v == nil) and "nil (không có)" or type(v)
			end
			if type(v) == "function" and INTERESTING[k] then
				local wrapped = function(...)
					logCall(k, ...)
					return v(...)
				end
				rawset(t, k, wrapped)
				return wrapped
			end
			return v
		end,
		__newindex = function(t, k, v)
			S.envs["[ghi] " .. tostring(k)] = type(v)
			rawset(t, k, v)
		end,
	})
	return box
end

-- ====== CHẠY PHÂN TÍCH ======
local function analyze(src)
	sandbox = makeSandbox()
	for _, l in ipairs(capLines()) do L("i", "khả năng executor: " .. l) end
	L("i", "chế độ: " .. (MODE.run and "Chạy nhiều tầng" or "Chỉ bắt") .. " | script gốc " .. #src .. " ký tự")
	addChunk(src, "script gốc")
	if not realSetfenv then
		S.fatal = "Executor không có setfenv"
		L("LOI", "không có setfenv -> không chạy được (để an toàn). Chỉ lưu script gốc.")
		return
	end
	local f, err = rawLoad(src, "=analyzed")
	if not f then
		S.fatal = "Script gốc lỗi cú pháp: " .. tostring(err)
		L("LOI", "script gốc lỗi cú pháp: " .. trunc(err, 200))
		return
	end
	L("OK", "biên dịch script gốc thành công")
	realSetfenv(f, sandbox)
	local done = false
	task.spawn(function()
		local ok, e = xpcall(f, function(m)
			local tb = ""
			if debug and debug.traceback then tb = debug.traceback("", 2) end
			return tostring(m) .. "\n" .. tb
		end)
		if ok then
			L("OK", "script gốc chạy xong, không lỗi")
		else
			S.errors[#S.errors + 1] = tostring(e)
			L("LOI", "script gốc lỗi khi chạy: " .. trunc(e, 500))
		end
		done = true
	end)
	local t0 = tick()
	while not done and tick() - t0 < WAIT_SECONDS do task.wait(0.2) end
	if not done then
		S.timeout = true
		L("CB", "script vẫn chạy sau " .. WAIT_SECONDS .. "s (vòng lặp/UI/đang chờ), dừng chờ")
	end
end

-- ====== KẾT LUẬN / CHẨN ĐOÁN ======
local function looksObf(src)
	local hex = select(2, src:gsub("0x%x+", ""))
	local lines = select(2, src:gsub("\n", "")) + 1
	if #src / lines > 400 or hex > 150 then return true end
	if src:find("XHD:", 1, true) or src:find("Luraph", 1, true) or src:find("This file was protected", 1, true) then return true end
	return false
end

local function buildReport()
	local n = #S.chunks
	local V, FIX = {}, {}
	local function fix(t) FIX[#FIX + 1] = "- " .. t end

	local status
	if S.fatal then
		status = "THẤT BẠI: " .. S.fatal
	elseif #S.errors > 0 and n <= 1 and #S.http == 0 then
		status = "THẤT BẠI: script lỗi trước khi lộ được gì"
	elseif n >= 2 or #S.http > 0 then
		local last = S.chunks[n].src
		if n >= 2 and looksObf(last) then
			status = "MỘT PHẦN: đã bóc " .. (n - 1) .. " lớp nhưng chunk cuối vẫn còn dấu hiệu obfuscate"
		else
			status = "THÀNH CÔNG: bắt được " .. n .. " chunk, " .. #S.http .. " request"
		end
	else
		status = "CHƯA LỘ GÌ: script chạy nhưng không gọi loadstring/HttpGet"
	end

	-- Phát hiện thiếu/sai
	if not realSetfenv then fix("THIẾU setfenv: dùng executor có setfenv (hoặc nâng cấp tool dùng hookmetamethod/getgenv thay sandbox).") end
	if S.fatal and S.fatal:find("cú pháp", 1, true) then
		fix("Lỗi cú pháp: thường do dán bị cắt/thiếu ký tự (ô dán dài), hoặc là bytecode/Luau lạ. Thử dán link thay vì nội dung.")
	end
	for _, e in ipairs(S.errors) do
		local m = e:lower()
		if m:find("attempt to call a nil value", 1, true) then
			fix("Script gọi hàm mà môi trường không có -> xem tab Môi trường mục 'nil'. Cách sửa: thêm OVERRIDE.tên_hàm, hoặc tool cần hỗ trợ thêm hàm đó.")
		elseif m:find("attempt to index nil", 1, true) or m:find("attempt to index a nil", 1, true) then
			fix("Lỗi 'index nil': có thể do sandbox/proxy `game` thiếu thứ script cần. Nâng cấp: thay proxy bằng hookmetamethod(__namecall).")
		elseif m:find("not a valid member", 1, true) or m:find("is not a valid", 1, true) then
			fix("Script đụng tới Instance không có trong game này (sai game/PlaceId). Chạy trong đúng game Blox Fruits rồi thử lại.")
		elseif m:find("http", 1, true) then
			fix("Lỗi liên quan HTTP: xem tab HTTP; server có thể chặn hoặc cần key.")
		end
	end
	if S.httpFail > 0 then
		fix(S.httpFail .. " request lỗi: link có thể chỉ trả cho executor/cần key/bị chặn mạng. Xem tab HTTP & Log để biết link nào.")
	end
	if S.stubbed > 0 then
		fix(S.stubbed .. " chunk lồng CHƯA chạy vì đang chế độ Chỉ bắt. Bật 'Chạy nhiều tầng' nếu cần các tầng sau (chú ý: script sẽ chạy thật).")
	end
	if #S.nilEnv > 0 and (#S.errors > 0 or n <= 1) then
		local t = {}
		for i = 1, math.min(#S.nilEnv, 8) do t[i] = S.nilEnv[i] end
		fix("Script kiểm tra những tên executor KHÔNG có: " .. table.concat(t, ", ") .. " -> có thể là lý do nó dừng sớm. Thử OVERRIDE các tên này.")
	end
	if S.timeout then
		fix("Script chạy quá " .. WAIT_SECONDS .. "s: có thể là hub/UI chạy bình thường. Nếu chưa ra chunk nào thì tăng WAIT_SECONDS.")
	end
	if n <= 1 and #S.http == 0 and #S.errors == 0 and not S.fatal then
		fix("Chạy xong mà không lộ gì: (a) VM chạy trực tiếp không qua loadstring -> xem tab Gọi hàm; tool CHƯA có tracer cho bảng hàm (Instance.new, task.spawn, string.char...). (b) Script kiểm môi trường rồi thoát sớm -> xem tab Môi trường.")
	end
	if n >= 2 and looksObf(S.chunks[n].src) then
		fix("Chunk cuối còn obfuscate: copy chunk cuối dán vào phân tích lại (tool CHƯA tự lặp nhiều vòng).")
	end
	if S.blocked > 0 then
		V[#V + 1] = "Đã CHẶN " .. S.blocked .. " lệnh gửi dữ liệu ra ngoài (POST/webhook) - xem tab HTTP/Cảnh báo."
	end

	local out = {}
	out[#out + 1] = "KẾT QUẢ: " .. status
	out[#out + 1] = ("Thống kê: %d chunk | %d request | %d tên môi trường | %d lệnh gọi | %d cảnh báo | %d lỗi | %.1fs")
		:format(n, #S.http, (function() local c = 0 for _ in pairs(S.envs) do c = c + 1 end return c end)(), #S.calls, #S.flags, #S.errors, tick() - S.t0)
	for _, v in ipairs(V) do out[#out + 1] = v end
	out[#out + 1] = ""
	if #FIX > 0 then
		out[#out + 1] = "THIẾU / SAI / CẦN NÂNG CẤP:"
		for _, x in ipairs(FIX) do out[#out + 1] = x end
	else
		out[#out + 1] = "Không phát hiện vấn đề cần sửa."
	end
	out[#out + 1] = ""
	out[#out + 1] = "KHẢ NĂNG EXECUTOR:"
	for _, l in ipairs(capLines()) do out[#out + 1] = l end
	out[#out + 1] = ""
	out[#out + 1] = "===== LOG TỪNG BƯỚC ====="
	for _, l in ipairs(S.log) do out[#out + 1] = l end
	return table.concat(out, "\n")
end

-- ====== GỘP & LÀM SẠCH CODE ======
-- Làm sạch = format lại (xuống dòng, thụt lề) + giải mã chuỗi (\104, \x68, \u{..}, string.char(...)) + đổi số hex.
-- KHÔNG giải mã được logic của script bị VM obfuscate (Luraph, Moonsec...): chỉ format lại.
local CLEAN = { on = true }
local KW = {}
for _, k in ipairs({ "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in",
	"local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while" }) do KW[k] = true end
local OPS3 = { ["..."] = true, ["..="] = true }
local OPS2 = {}
for _, o in ipairs({ "==", "~=", "<=", ">=", "..", "::", "//", "+=", "-=", "*=", "/=", "%=", "^=", "->" }) do OPS2[o] = true end

local function tokenize(src)
	local toks, i, n, cnt = {}, 1, #src, 0
	local sub, find, match = string.sub, string.find, string.match
	while i <= n do
		cnt = cnt + 1
		if cnt % 4000 == 0 then task.wait() end
		local c = sub(src, i, i)
		if find(c, "^%s") then
			i = i + 1
		elseif c == "-" and sub(src, i + 1, i + 1) == "-" then
			local lb = match(src, "^%[(=*)%[", i + 2)
			if lb then
				local _, e = find(src, "]" .. lb .. "]", i + 4 + #lb, true)
				e = e or n
				toks[#toks + 1] = { t = "com", v = sub(src, i, e) }
				i = e + 1
			else
				local e = find(src, "\n", i, true) or (n + 1)
				toks[#toks + 1] = { t = "com", v = sub(src, i, e - 1) }
				i = e
			end
		elseif c == '"' or c == "'" then
			local j = i + 1
			while j <= n do
				local ch = sub(src, j, j)
				if ch == "\\" then j = j + 2
				elseif ch == c or ch == "\n" then break
				else j = j + 1 end
			end
			toks[#toks + 1] = { t = "str", v = sub(src, i, j) }
			i = j + 1
		elseif c == "[" and match(src, "^%[=*%[", i) then
			local lb = match(src, "^%[(=*)%[", i)
			local _, e = find(src, "]" .. lb .. "]", i + 2 + #lb, true)
			e = e or n
			toks[#toks + 1] = { t = "lstr", v = sub(src, i, e) }
			i = e + 1
		elseif find(c, "^%d") or (c == "." and find(sub(src, i + 1, i + 1), "^%d")) then
			local s = match(src, "^0[xX][%x_]+", i) or match(src, "^0[bB][01_]+", i)
				or match(src, "^[%d_]*%.?[%d_]*[eE][%+%-]?%d+", i) or match(src, "^[%d_]*%.?[%d_]*", i)
			if #s > 1 and sub(s, -1) == "." and sub(src, i + #s, i + #s) == "." then s = sub(s, 1, -2) end
			toks[#toks + 1] = { t = "num", v = s }
			i = i + #s
		elseif find(c, "^[%a_]") then
			local s = match(src, "^[%a_][%w_]*", i)
			toks[#toks + 1] = { t = KW[s] and "kw" or "name", v = s }
			i = i + #s
		else
			local s3, s2 = sub(src, i, i + 2), sub(src, i, i + 1)
			local s = (OPS3[s3] and s3) or (OPS2[s2] and s2) or c
			toks[#toks + 1] = { t = "op", v = s }
			i = i + #s
		end
	end
	return toks
end

local function encodeStr(s)
	local okU = utf8 and utf8.len and utf8.len(s)
	local pat = okU and '[%c\\"]' or '[%c\\"\128-\255]'
	local body = s:gsub(pat, function(ch)
		if ch == "\n" then return "\\n" elseif ch == "\t" then return "\\t" elseif ch == "\r" then return "\\r"
		elseif ch == "\\" then return "\\\\" elseif ch == '"' then return '\\"' end
		return ("\\%03d"):format(ch:byte())
	end)
	return '"' .. body .. '"'
end

local ESC = { n = "\n", t = "\t", r = "\r", a = "\a", b = "\b", f = "\f", v = "\v",
	["\\"] = "\\", ['"'] = '"', ["'"] = "'", ["\n"] = "\n" }
local function decodeStr(raw)
	local q = raw:sub(1, 1)
	if #raw < 2 or raw:sub(-1) ~= q or not raw:find("\\", 1, true) then return raw end
	local body, out, j = raw:sub(2, -2), {}, 1
	local m = #body
	while j <= m do
		local ch = body:sub(j, j)
		if ch ~= "\\" then
			out[#out + 1] = ch; j = j + 1
		else
			local nx = body:sub(j + 1, j + 1)
			if ESC[nx] then
				out[#out + 1] = ESC[nx]; j = j + 2
			elseif nx == "x" then
				local h = body:match("^%x%x", j + 2)
				if not h then return raw end
				out[#out + 1] = string.char(tonumber(h, 16)); j = j + 4
			elseif nx:match("%d") then
				local d = body:match("^%d%d?%d?", j + 1)
				local v = tonumber(d)
				if v > 255 then return raw end
				out[#out + 1] = string.char(v); j = j + 1 + #d
			elseif nx == "z" then
				local _, e = body:find("^%s*", j + 2)
				j = e + 1
			elseif nx == "u" then
				local h = body:match("^{(%x+)}", j + 2)
				local ok, u = pcall(function() return utf8.char(tonumber(h, 16)) end)
				if not (h and ok) then return raw end
				out[#out + 1] = u; j = j + 4 + #h
			else
				return raw
			end
		end
	end
	return encodeStr(table.concat(out))
end

-- string.char(104, 105) -> "hi"
local function foldChar(toks)
	local out, k, n = {}, 1, #toks
	while k <= n do
		local a, b, c, d = toks[k], toks[k + 1], toks[k + 2], toks[k + 3]
		local p = out[#out]
		local folded = false
		if a.t == "name" and a.v == "string" and b and b.v == "." and c and c.v == "char" and d and d.v == "("
			and not (p and (p.v == "." or p.v == ":")) then
			local bytes, j = {}, k + 4
			while true do
				local t = toks[j]
				if not t or t.t ~= "num" then break end
				local v = tonumber(t.v)
				if not v or v < 0 or v > 255 or v % 1 ~= 0 then break end
				bytes[#bytes + 1] = string.char(v)
				local sep = toks[j + 1]
				if sep and sep.v == "," then
					j = j + 2
				elseif sep and sep.v == ")" then
					out[#out + 1] = { t = "str", v = encodeStr(table.concat(bytes)) }
					k = j + 2; folded = true
					break
				else
					break
				end
			end
		end
		if not folded then out[#out + 1] = a; k = k + 1 end
	end
	return out
end

local function isExprEnd(t)
	if not t then return false end
	if t.t == "name" or t.t == "num" or t.t == "str" or t.t == "lstr" then return true end
	if t.t == "kw" then return t.v == "end" or t.v == "true" or t.v == "false" or t.v == "nil" end
	if t.t == "op" then return t.v == ")" or t.v == "]" or t.v == "}" or t.v == "..." end
	return false
end
local STMT_KW = { ["local"] = true, ["if"] = true, ["for"] = true, ["while"] = true, ["repeat"] = true,
	["return"] = true, ["break"] = true, ["goto"] = true }
local NOSP_BEFORE = { [")"] = true, ["]"] = true, [","] = true, [";"] = true, ["."] = true, [":"] = true }
local NOSP_AFTER = { ["("] = true, ["["] = true, ["."] = true, [":"] = true, ["#"] = true }

local function needSpace(prev, tok, lastUnary)
	if not prev then return false end
	if tok.v == "-" and prev.v == "-" then return true end        -- tránh tạo ra "--"
	if tok.t == "lstr" and prev.v == "[" then return true end      -- tránh "[[["
	if tok.t == "op" and NOSP_BEFORE[tok.v] then return false end
	if prev.t == "op" and NOSP_AFTER[prev.v] then return false end
	if lastUnary then return false end
	if tok.t == "op" and (tok.v == "(" or tok.v == "[") and isExprEnd(prev) then return false end
	if tok.v == "(" and prev.v == "function" then return false end
	return true
end

local function formatToks(toks)
	local lines, cur, indent = {}, {}, 0
	local prev, lastUnary, inHeader = nil, false, false
	local depth, fstack = 0, {}
	local function nl()
		if #cur > 0 then
			lines[#lines + 1] = string.rep("\t", indent) .. table.concat(cur)
			cur = {}
		end
	end
	for k, tok in ipairs(toks) do
		if k % 4000 == 0 then task.wait() end
		local v, t = tok.v, tok.t
		-- xuống dòng TRƯỚC token
		if t == "kw" and (v == "end" or v == "else" or v == "elseif" or v == "until") then
			nl(); indent = math.max(0, indent - 1)
		elseif t == "kw" and STMT_KW[v] then
			nl()
		elseif t == "kw" and (v == "function" or (v == "do" and not inHeader)) and isExprEnd(prev) then
			nl()
		elseif t == "name" and isExprEnd(prev) and not (prev.t == "name" and (prev.v == "type" or prev.v == "export")) then
			nl()
		elseif t == "com" then
			nl()
		end
		if #cur > 0 and needSpace(prev, tok, lastUnary) then cur[#cur + 1] = " " end
		cur[#cur + 1] = v
		if t ~= "com" then lastUnary = (t == "op" and v == "-" and not isExprEnd(prev)) end
		-- xuống dòng SAU token
		if t == "kw" and (v == "for" or v == "while") then
			inHeader = true
		elseif t == "kw" and (v == "then" or v == "do" or v == "else" or v == "repeat") then
			if v == "do" then inHeader = false end
			nl(); indent = indent + 1
		elseif t == "kw" and v == "function" then
			fstack[#fstack + 1] = depth
		elseif t == "op" and v == "(" then
			depth = depth + 1
		elseif t == "op" and v == ")" then
			depth = depth - 1
			if fstack[#fstack] == depth then
				fstack[#fstack] = nil
				nl(); indent = indent + 1
			end
		elseif (t == "op" and v == ";") or t == "com" then
			nl()
		end
		if t ~= "com" then prev = tok end
	end
	nl()
	return table.concat(lines, "\n")
end

local function cleanCode(src)
	local toks = foldChar(tokenize(src))
	for _, tk in ipairs(toks) do
		if tk.t == "str" then
			tk.v = decodeStr(tk.v)
		elseif tk.t == "num" and tk.v:match("^0[xX]%x+$") then
			local n = tonumber(tk.v)
			if n and n < 2 ^ 31 then tk.v = ("%d"):format(n) end
		end
	end
	return formatToks(toks)
end

local function buildMerged()
	local n = #S.chunks
	local parts = {
		("-- DeobPro: gộp %d chunk | làm sạch: %s"):format(n, CLEAN.on and "bật" or "tắt"),
		"-- Làm sạch = format lại + giải mã chuỗi (\\104, \\x68, string.char) + đổi số hex.",
		"-- Code bị VM obfuscate (Luraph, Moonsec...) chỉ được format lại, KHÔNG giải mã được logic bên trong.",
	}
	for i, c in ipairs(S.chunks) do
		local code, note = c.src, "bản gốc"
		if CLEAN.on then
			local ok, res = pcall(cleanCode, c.src)
			if ok then
				if rawLoad(res, "=clean") or not rawLoad(c.src, "=raw") then
					code, note = res, "đã làm sạch"
				else
					note = "làm sạch bị lỗi cú pháp -> giữ bản gốc"
				end
			else
				note = "lỗi khi làm sạch -> giữ bản gốc"
			end
		end
		parts[#parts + 1] = ""
		parts[#parts + 1] = ("-- ==================== CHUNK %d/%d | %s | %d ký tự | %s%s ===================="):format(
			i, n, c.from, #c.src, note, looksObf(c.src) and " | còn obfuscate" or "")
		parts[#parts + 1] = code
	end
	return table.concat(parts, "\n")
end

-- ====== GIAO DIỆN (UILib) ======
UI.build(Core, { title = "DeobPro", subtitle = "Phân tích script Roblox • v1", guiName = "DeobPro" })
local C = UI.colors

local function mkI(cls, props, par)
	local o = Instance.new(cls)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = par
	return o
end

-- Ô văn bản nhiều dòng. fixedH = chiều cao cố định (ô nhập); không có = tự giãn theo nội dung (ô kết quả).
local function textArea(page, opts)
	local f = mkI("Frame", {
		BackgroundColor3 = C.side, BorderSizePixel = 0, ClipsDescendants = true,
		Size = UDim2.new(1, 0, 0, opts.fixedH or 0),
		AutomaticSize = opts.fixedH and Enum.AutomaticSize.None or Enum.AutomaticSize.Y,
	}, page)
	mkI("UICorner", { CornerRadius = UDim.new(0, 6) }, f)
	mkI("UIPadding", {
		PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
	}, f)
	local box = mkI("TextBox", {
		Text = "", PlaceholderText = opts.placeholder or "", PlaceholderColor3 = C.dim,
		TextColor3 = opts.color or C.text, Font = Enum.Font.Code, TextSize = 11,
		MultiLine = true, ClearTextOnFocus = false, TextEditable = opts.editable ~= false, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = opts.fixedH and UDim2.new(1, 0, 1, 0) or UDim2.new(1, 0, 0, 40),
		AutomaticSize = opts.fixedH and Enum.AutomaticSize.None or Enum.AutomaticSize.Y,
	}, f)
	mkI("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 8) }, page)
	return box
end

local function copyText(t)
	if not clip then UI.notify("Executor không có setclipboard", 3); return end
	if not t or t == "" then UI.notify("Không có gì để copy", 2); return end
	clip(t)
	UI.notify(("Đã copy %d ký tự"):format(#t), 2)
end

local function limit(s)
	if #s > SHOW_LIMIT then
		return s:sub(1, SHOW_LIMIT) .. "\n...(đã cắt bớt khi hiển thị, nút Copy lấy đủ)"
	end
	return s
end

-- ---------- TAB 1: PHÂN TÍCH ----------
local pMain = UI.addTab("Phân tích", "Dán script hoặc link")
UI.section(pMain, "ĐẦU VÀO")
local inBox = textArea(pMain, { fixedH = 110, placeholder = "Dán script hoặc link (https://...) vào đây" })

UI.section(pMain, "TÙY CHỌN")
UI.toggle(pMain, "Chạy nhiều tầng", "Bật = chunk lồng chạy THẬT", MODE.run, function(on)
	MODE.run = on
	if on then UI.notify("Chú ý: script sẽ chạy thật trong sandbox", 3) end
end)
UI.slider(pMain, "Thời gian chờ (giây)", "Chờ script chạy xong", 3, 30, WAIT_SECONDS, function(v)
	WAIT_SECONDS = v
end)

UI.section(pMain, "TRẠNG THÁI")
local stStatus = UI.stat(pMain, "Kết quả")
local stCount = UI.stat(pMain, "Chunk / Request")
local stWarn = UI.stat(pMain, "Cảnh báo / Lỗi")

UI.section(pMain, "THAO TÁC")
-- ---------- CÁC TAB KẾT QUẢ ----------
local views = {}
local chunkI = 1
local stChunk

local function viewTab(name, desc, getText, extra)
	local page = UI.addTab(name, desc)
	local v = { getText = getText, full = "" }
	UI.section(page, name:upper())
	if extra then extra(page) end
	UI.button(page, "Copy", "Copy toàn bộ nội dung tab này", function() copyText(v.full) end)
	v.box = textArea(page, { editable = false, color = Color3.fromRGB(190, 240, 190) })
	views[#views + 1] = v
	return v
end

viewTab("Kết luận", "Kết quả + log từng bước", function()
	if S.report then return S.report end
	local t = "Chưa phân tích.\n\nKHẢ NĂNG EXECUTOR:\n" .. table.concat(capLines(), "\n")
	return t
end)

local render
viewTab("Chunk", "Các chunk loadstring bắt được", function()
	local c = S.chunks[chunkI]
	if not c then return "", "Chưa có chunk nào." end
	local head = ("[Chunk %d/%d | %s | %d ký tự]\n\n"):format(chunkI, #S.chunks, c.from, #c.src)
	return c.src, head .. limit(c.src)
end, function(page)
	stChunk = UI.stat(page, "Đang xem")
	UI.button(page, "‹ Chunk trước", "Lùi 1 chunk", function()
		chunkI = math.max(1, chunkI - 1); render()
	end)
	UI.button(page, "Chunk sau ›", "Tới 1 chunk", function()
		chunkI = math.min(math.max(#S.chunks, 1), chunkI + 1); render()
	end)
end)

viewTab("Toàn bộ", "Gộp mọi chunk + code sạch", function()
	if not S.merged then return "", "Chưa có. Phân tích script trước." end
	return S.merged, limit(S.merged)
end, function(page)
	UI.toggle(page, "Làm sạch code", "Format + giải mã chuỗi, số hex", CLEAN.on, function(on)
		CLEAN.on = on
		if #S.chunks > 0 and render then
			task.spawn(function()
				UI.notify("Đang gộp lại...", 2)
				local ok, m = pcall(buildMerged)
				S.merged = ok and m or ("Lỗi khi gộp: " .. tostring(m))
				render()
			end)
		end
	end)
	UI.button(page, "Lưu file", "Ghi ra DeobPro_full.lua (thư mục workspace)", function()
		if not writefile then UI.notify("Executor không có writefile", 3); return end
		if not S.merged then UI.notify("Chưa có gì để lưu", 2); return end
		local ok, e = pcall(writefile, "DeobPro_full.lua", S.merged)
		UI.notify(ok and "Đã lưu DeobPro_full.lua" or ("Lưu lỗi: " .. tostring(e)), 3)
	end)
end)

viewTab("HTTP", "Request đã bắt / chặn", function()
	local t = table.concat(S.http, "\n\n")
	return t, (#S.http > 0) and limit(t) or "Chưa có request nào."
end)

viewTab("Môi trường", "Tên script đã truy cập", function()
	local keys = {}
	for k in pairs(S.envs) do keys[#keys + 1] = k end
	table.sort(keys)
	local lines = {}
	for _, k in ipairs(keys) do lines[#lines + 1] = k .. " : " .. S.envs[k] end
	local t = table.concat(lines, "\n")
	return t, (#keys > 0) and ("Script đã truy cập các tên sau (dấu hiệu kiểm tra môi trường):\n\n" .. limit(t)) or "Chưa ghi nhận."
end)

viewTab("Gọi hàm", "print, setclipboard, writefile...", function()
	local t = table.concat(S.calls, "\n")
	return t, (#S.calls > 0) and limit(t) or "Chưa ghi nhận lệnh gọi nào."
end)

viewTab("Cảnh báo", "Webhook, cookie, Kick...", function()
	local t = table.concat(S.flags, "\n")
	return t, (#S.flags > 0) and t or "Không có cảnh báo."
end)

viewTab("Log", "Nhật ký từng bước", function()
	local t = table.concat(S.log, "\n")
	return t, (#S.log > 0) and limit(t) or "Chưa có log."
end)

render = function()
	for _, v in ipairs(views) do
		local ok, full, shown = pcall(v.getText)
		if ok then
			v.full = full or ""
			v.box.Text = shown or limit(v.full)
		else
			v.full = ""
			v.box.Text = "Lỗi hiển thị: " .. tostring(full)
		end
	end
	if stChunk then stChunk.Text = (#S.chunks > 0) and (chunkI .. " / " .. #S.chunks) or "-" end
	stCount.Text = #S.chunks .. " / " .. #S.http
	stWarn.Text = #S.flags .. " / " .. #S.errors
	if not S.report then
		stStatus.Text = "Chưa phân tích"
	else
		stStatus.Text = (S.report:match("^KẾT QUẢ: ([^\n]+)") or "Xong")
	end
end

-- ---------- NÚT THAO TÁC (tab Phân tích) ----------
local busy = false
UI.button(pMain, "Phân tích", "Bắt chunk, request, môi trường", function()
	if busy then UI.notify("Đang phân tích, đợi chút...", 2); return end
	local src = inBox.Text
	if src == "" then UI.notify("Hãy dán script hoặc link trước", 2); return end
	busy = true
	reset()
	stStatus.Text = "Đang phân tích..."
	task.spawn(function()
		local code = src
		local fetched = true
		if src:match("^%s*https?://") then
			local url = src:gsub("%s+", "")
			local ok, res = pcall(realGame.HttpGet, realGame, url)
			if ok then
				L("OK", ("tải link thành công (%d ký tự): %s"):format(#tostring(res), trunc(url, 100)))
				code = res
			else
				fetched = false
				S.fatal = "Không tải được link"
				S.httpFail = S.httpFail + 1
				S.http[#S.http + 1] = "[GET lỗi] " .. url .. " " .. tostring(res)
				L("LOI", "không tải được link " .. trunc(url, 100) .. ": " .. trunc(res, 200))
			end
		end
		if fetched then
			local ok, e = pcall(analyze, code)
			if not ok then
				S.fatal = "Lỗi công cụ: " .. tostring(e)
				L("LOI", "LỖI CÔNG CỤ (lỗi trong DeobPro, hãy gửi log này): " .. trunc(e, 400))
			end
		end
		local okR, rep = pcall(buildReport)
		S.report = okR and rep or ("Không tạo được báo cáo: " .. tostring(rep) .. "\n\n" .. table.concat(S.log, "\n"))
		stStatus.Text = "Đang gộp & làm sạch..."
		local okM, m = pcall(buildMerged)
		S.merged = okM and m or ("Lỗi khi gộp: " .. tostring(m))
		chunkI = math.max(#S.chunks, 1)
		render()
		busy = false
		UI.select("Kết luận")
		UI.notify("Phân tích xong", 2)
	end)
end)
UI.button(pMain, "Xóa", "Xóa đầu vào và kết quả", function()
	if busy then return end
	reset(); chunkI = 1; inBox.Text = ""; render()
	UI.select("Phân tích")
end)

UI.select("Phân tích")
render()

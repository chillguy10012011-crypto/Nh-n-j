--[[
================================================================================
 UILib.lua  —  Reusable dark/red Roblox executor UI library (extracted from the
 "Blox Fruits Script" hub).  Thư viện UI dùng lại được cho các dự án khác.
================================================================================

 NOTE FOR OTHER AIs / GHI CHÚ CHO CÁC AI KHÁC
 -------------------------------------------------------------------------------
 This file builds a draggable window with a LEFT sidebar of TABS and a RIGHT
 content area. Each tab is a scrolling PAGE; you add controls (rows) to a page
 by calling UI.<control>(page, ...). Everything is created with Instance.new —
 no external dependencies. Runs in Roblox executors (uses gethui/CoreGui,
 writefile/readfile are optional).

 WINDOW LAYOUT (560x340 base size, auto-scaled to fit small screens)
   +--------------------------------------------------------------+
   | Header: [TITLE]  [subtitle]                      (o) (o) (o) |  <- drag here
   +----------------+---------------------------------------------+
   | [Search...]    |  SECTION TITLE (small grey caps)            |
   | TAB BUTTON 1   |  Row: Title + description ........ [ctrl]   |
   | TAB BUTTON 2   |  Row: Title + description ........ [ctrl]   |
   | TAB BUTTON 3   |  ...                                        |
   +----------------+---------------------------------------------+
   Header dots (right to left): red = close/unload, yellow = minimize,
   grey = decorative. Toggle window visibility with RightShift (TOGGLE_KEY).

 QUICK START (the minimum you need)
   local Lib  = loadstring(game:HttpGet("<raw url of this file>"))()
   local Core, UI = Lib.Core, Lib.UI
   UI.build(Core, { title = "My Hub", subtitle = "v1.0" })   -- 1. make window
   local page = UI.addTab("Main", "Basic features")          -- 2. make a tab
   UI.section(page, "COMBAT")                                -- 3. add controls
   UI.toggle(page, "Auto Attack", "Hits nearby enemies", false, function(on) print(on) end)

 CONTROL API REFERENCE  (page = the value returned by UI.addTab / UI.page)
   UI.build(Core, opts)                       create the window (call once, first)
   UI.addTab(name, desc, tag)  -> page        sidebar button + scrolling page
   UI.page(name)               -> page        get an existing tab's page
   UI.select(name)                            switch to a tab programmatically
   UI.section(page, title)                    small grey heading between rows
   UI.button(page, title, desc, cb)           clickable row, cb() on click
   UI.toggle(page, title, desc, default, cb)  on/off switch, cb(bool)
   UI.slider(page, title, desc, min, max, default, cb)   drag slider, cb(int)
   UI.levelPicker(page, title, desc, min, max, default, step, cb)
                                              slider + typeable box +
                                              [-step -10 -5][box][+5 +10 +step]
   UI.dropdown(page, title, desc, {options}, cb)         pick one, cb(string)
   UI.textbox(page, placeholder, cb)          input line, cb(text, enterPressed)
   UI.stat(page, label)        -> TextLabel   "label ....... value" readout row
   UI.copyBox(page, title, onCopy) -> TextLabel  live text + [Copy] button
   UI.output(page)             -> TextLabel   big monospace log area
   UI.notify(text, seconds)                   toast popup (bottom-right)
   UI.stop()                                  destroy the window

 RETURN VALUES
   toggle / slider / levelPicker / dropdown return an `api` table:
       api.Get()      -> current value
       api.Set(value) -> change value AND fire the callback
   These controls are also auto-registered in UI._controls under the key
   "<PageName>/<Title>" so Core.saveConfig / loadConfig can persist them.
   (levelPicker and button/textbox/stat/copyBox/output are NOT saved.)

 FULL EXAMPLE: see the bottom of this file (runs when getgenv().UILIB_DEMO = true).
================================================================================
]]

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
if genv.UILib and genv.UILib.Core then genv.UILib.Core.unload() end   -- re-running replaces the old window
local Core = createCore()
local UI = createUI()
local Lib = { Core = Core, UI = UI, createCore = createCore, createUI = createUI }
genv.UILib = Lib

--------------------------------------------------------------------------------
-- 4) DEMO / FULL EXAMPLE
--    Run with:  getgenv().UILIB_DEMO = true  before loading this file.
--    Shows every control type. Copy any part into your own project.
--------------------------------------------------------------------------------
if genv.UILIB_DEMO then
	UI.build(Core, { title = "Demo Hub", subtitle = "UILib example" })

	-- TAB 1: basic controls --------------------------------------------------
	local main = UI.addTab("Main", "Basic controls")          -- first tab = selected by default
	UI.section(main, "TOGGLES & BUTTONS")
	UI.toggle(main, "Auto Farm", "Turns farming on/off", false, function(on)
		print("Auto Farm:", on)
	end)
	UI.button(main, "Say Hello", "Shows a notification", function()
		UI.notify("Hello!", 2)
	end)

	UI.section(main, "SLIDER & DROPDOWN")
	local speed = UI.slider(main, "Speed", "Range 16 - 200", 16, 200, 50, function(v)
		print("Speed =", v)
	end)
	UI.dropdown(main, "Weapon", "Pick a weapon type", { "Melee", "Sword", "Gun", "Fruit" }, function(opt)
		print("Weapon =", opt)
	end)

	-- TAB 2: level picker + readouts ----------------------------------------
	local test = UI.addTab("Test Level", "Level picker & stats")
	UI.section(test, "TEST LEVEL")
	-- Buttons -25 -10 -5 [box] +5 +10 +25 ; value clamped to 1..2700
	local picker = UI.levelPicker(test, "Assigned level", "Drag, type, or use buttons", 1, 2700, 1, 25, function(v)
		print("Level =", v)
	end)
	UI.section(test, "READOUTS")
	local lvLabel = UI.stat(test, "Current level")            -- returns value label
	lvLabel.Text = tostring(picker.Get())
	local posLabel
	posLabel = UI.copyBox(test, "POSITION", function()        -- Copy button callback
		if not setclipboard then return false, "no setclipboard" end
		setclipboard(posLabel.Text)
		return true
	end)
	posLabel.Text = "Vector3.new(0, 0, 0)"

	-- TAB 3: text input + log ------------------------------------------------
	local misc = UI.addTab("Misc", "Textbox, output, config")
	UI.section(misc, "TEXT INPUT")
	UI.textbox(misc, "Type something and press Enter...", function(text, enter)
		if enter then UI.notify("You typed: " .. text) end
	end)
	local out = UI.output(misc)
	out.Text = "Log output goes here."
	UI.section(misc, "CONFIG")
	UI.button(misc, "Save config", "Saves toggles/sliders/dropdowns", function()
		local ok = Core.saveConfig()
		UI.notify(ok and "Config saved" or "Save failed")
	end)
	UI.button(misc, "Load config", "Restores saved values", function()
		local ok = Core.loadConfig()
		UI.notify(ok and "Config loaded" or "No config found")
	end)
end

return Lib

-- BF v1.9.53 - Combined script: Core, UI, Teleport, Combat, Farm, Info, Coords, Extras, Port (CuongHub features), Main
--
-- ===== GHI CHU CHO NGUOI / AI SUA CODE: QUY TAC TANG PHIEN BAN =====
-- Dinh dang: v A.B.CC  (vi du v1.9.14)
--   * Moi lan sua file BAT BUOC tang phien ban them 0.0.01 (v1.9.14 -> v1.9.15), du sua nho hay lon,
--     de ten file ngan va de nho. Ten file theo dang BF-v1.9.14.lua.txt.
--   * CC chay tu 00 den 99; qua 99 thi CC ve 00 va B tang 1 (v1.9.99 -> v1.10.00).
--   * Cac so A, B con lai chi doi khi chu script quyet dinh (thay doi rat lon).
--   * Khi tang, phai cap nhat DONG 1 (comment nay) VA bien M.VERSION (tim "M.VERSION") cho khop nhau.
-- ====================================================================
-- v4: added Shop, Utility, ESP, Misc tabs + travel / player tools ported from CuongHub
local genv = (getgenv and getgenv()) or _G
if genv.BF then genv.BF.unload() end

local function createCore()
	-- Core: config, in-memory logs, and lifecycle (connections/threads/modules) cleaned up on unload.
	local Core = {}
	Core.config = {}
	Core.logs = {}
	Core._conns = {}
	Core._threads = {}
	Core._cleanups = {}
	Core.modules = {}

	local LOG_CAP = 2000
	local spawn = (task and task.spawn) or function(f, ...) return coroutine.wrap(f)(...) end
	local cancel = task and task.cancel

	Core.config = {
		prefix = "[BF]",
		verbose = true,
		logToFile = false,
	}
	function Core.configure(overrides)
		for k, v in pairs(overrides or {}) do Core.config[k] = v end
		return Core.config
	end

	function Core.log(level, ...)
		local n = select("#", ...)
		local parts = table.create and table.create(n) or {}
		for i = 1, n do parts[i] = tostring((select(i, ...))) end
		local msg = table.concat(parts, " ")
		local now = (os.clock and os.clock()) or 0
		Core.logs[#Core.logs + 1] = { t = now, level = level, msg = msg }
		if #Core.logs > LOG_CAP then table.remove(Core.logs, 1) end
		if Core.config.verbose then print(("%s %s: %s"):format(Core.config.prefix, level, msg)) end
		if Core.config.logToFile and writefile and appendfile then
			pcall(appendfile, "bf_script.log", ("%.2f %s %s\n"):format(now, level, msg))
		end
		return msg
	end
	function Core.info(...) return Core.log("INFO", ...) end
	function Core.warn(...) return Core.log("WARN", ...) end
	function Core.dumpLogs()
		local out = {}
		for i, e in ipairs(Core.logs) do out[i] = ("%.2f %s %s"):format(e.t, e.level, e.msg) end
		return table.concat(out, "\n")
	end

	function Core.track(conn)
		Core._conns[#Core._conns + 1] = conn
		return conn
	end
	function Core.spawn(fn, ...)
		local th = spawn(fn, ...)
		Core._threads[#Core._threads + 1] = th
		return th
	end
	function Core.onCleanup(fn)
		Core._cleanups[#Core._cleanups + 1] = fn
	end
	function Core.register(name, mod)
		Core.modules[name] = mod
		return mod
	end

	local HttpService = game:GetService("HttpService")
	local CONFIG_FILE = "BF_config.json"
	function Core.gatherConfig()
		local t = {}
		local ui = Core.modules.ui
		if ui and ui._controls then
			for key, c in pairs(ui._controls) do
				local ok, v = pcall(c.get)
				if ok and v ~= nil then t[key] = v end
			end
		end
		return t
	end
	function Core.applyConfig(data)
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
		local wok = pcall(writefile, file or CONFIG_FILE, s)
		return wok
	end
	function Core.loadConfig(file)
		file = file or CONFIG_FILE
		if not (isfile and readfile) then return false, "no readfile" end
		local ok = pcall(isfile, file)
		if not (ok and isfile(file)) then return false, "no file" end
		local rok, data = pcall(function() return HttpService:JSONDecode(readfile(file)) end)
		if rok and type(data) == "table" then Core.applyConfig(data); return true end
		return false, "decode failed"
	end

	local LAST_FILE = "BF_lastcfg.txt"
	local function cfgFile(name) return "BF_cfg_" .. name .. ".json" end
	function Core.listConfigs()
		local names = {}
		if not listfiles then return names end
		local ok, files = pcall(listfiles, "")
		if not ok or not files then ok, files = pcall(listfiles, ".") end
		if files then
			for _, f in ipairs(files) do
				local n = tostring(f):match("BF_cfg_(.+)%.json$")
				if n then names[#names + 1] = n end
			end
		end
		return names
	end
	function Core.saveNamedConfig(name)
		if not writefile or not name or name == "" then return false end
		local ok, s = pcall(function() return HttpService:JSONEncode(Core.gatherConfig()) end)
		if not ok then return false end
		local wok = pcall(writefile, cfgFile(name), s)
		if wok then pcall(writefile, LAST_FILE, name) end
		return wok
	end
	function Core.loadNamedConfig(name)
		if not name or name == "" or not (isfile and readfile) then return false end
		local f = cfgFile(name)
		if not (pcall(isfile, f) and isfile(f)) then return false end
		local rok, data = pcall(function() return HttpService:JSONDecode(readfile(f)) end)
		if rok and type(data) == "table" then
			Core.applyConfig(data)
			if writefile then pcall(writefile, LAST_FILE, name) end
			return true
		end
		return false
	end
	function Core.loadLastConfig()
		if not (isfile and readfile) then return false end
		if not (pcall(isfile, LAST_FILE) and isfile(LAST_FILE)) then return false end
		local ok, name = pcall(readfile, LAST_FILE)
		if ok and name and name ~= "" then return Core.loadNamedConfig(name) end
		return false
	end

	function Core.unload()
		for _, m in pairs(Core.modules) do
			if type(m) == "table" and type(m.stop) == "function" then pcall(m.stop) end
		end
		for _, fn in ipairs(Core._cleanups) do pcall(fn) end
		for _, c in ipairs(Core._conns) do pcall(function() c:Disconnect() end) end
		for _, th in ipairs(Core._threads) do if cancel then pcall(cancel, th) end end
		Core._conns, Core._threads, Core._cleanups, Core.modules = {}, {}, {}, {}
		Core.info("unloaded")
	end

	function Core.selfTest()
		Core.configure({ verbose = false })
		assert(Core.config.verbose == false, "configure override")
		Core.info("hello", 42)
		assert(Core.logs[#Core.logs].msg == "hello 42", "log join")
		local closed = 0
		Core.track({ Disconnect = function() closed = closed + 1 end })
		Core.onCleanup(function() closed = closed + 1 end)
		local ran = false
		Core.register("t", { stop = function() ran = true end })
		Core.unload()
		assert(ran, "module.stop called")
		assert(closed == 2, "conn + cleanup fired")
		assert(next(Core.modules) == nil and #Core._conns == 0, "state cleared")
		Core.configure({ verbose = true })
		print("core.selfTest OK")
		return true
	end

	return Core
end

local function createUI()
	-- UI: Dark/Red "Blox Fruits Script" window, tabs, toggles/sliders/dropdowns, config registry.
	-- Tabs/sections carry a sea tag so Sea-2/Sea-3-only features stay hidden in other seas.
	local UIS = game:GetService("UserInputService")

	local UI = {}
	UI.tabs = {}
	UI._current = nil
	UI._controls = {}
	UI._searchQ = ""
	UI._currentSea = "Sea1"
	UI._seaHooks = {}

	local function register(page, title, api)
		if page and title and api and api.Get and api.Set then
			UI._controls[page.Name .. "/" .. title] = { get = api.Get, set = api.Set }
		end
	end

	-- tag can list several seas ("Sea2,Sea3"); no tag = shown in every sea.
	local function seaMatches(tag, sea)
		if not tag then return true end
		return tag == sea or (tag:find(sea, 1, true) ~= nil)
	end

	local C = {
		bg     = Color3.fromRGB(34, 34, 37),
		side   = Color3.fromRGB(42, 42, 46),
		panel  = Color3.fromRGB(52, 52, 57),
		line   = Color3.fromRGB(80, 80, 86),
		accent = Color3.fromRGB(214, 48, 60),
		text   = Color3.fromRGB(238, 238, 240),
		dim    = Color3.fromRGB(160, 160, 166),
	}
	local TOGGLE_KEY = Enum.KeyCode.RightShift

	local function new(class, props, parent)
		local o = Instance.new(class)
		for k, v in pairs(props) do o[k] = v end
		o.Parent = parent
		return o
	end
	local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end

	-- ===== Own scrolling =====
	-- The engine's touch scrolling jumps back to the top on some mobile executors (Delta), so it is turned
	-- off and CanvasPosition is moved by us: it stays exactly where the finger leaves it (no inertia/bounce).
	local scrollers = {}
	UI._moved = false   -- true after a drag, so lifting the finger does not also click a button

	local function onClick(btn, fn)
		btn.MouseButton1Click:Connect(function() if not UI._moved then fn() end end)
	end

	local function scrollerAt(p)
		local best, bestDepth
		for _, sf in ipairs(scrollers) do
			local o, depth, shown = sf, 0, true
			while o and o ~= UI.gui do
				if o:IsA("GuiObject") and not o.Visible then shown = false; break end
				o, depth = o.Parent, depth + 1
			end
			local a, size = sf.AbsolutePosition, sf.AbsoluteSize
			if shown and o and p.X >= a.X and p.X <= a.X + size.X and p.Y >= a.Y and p.Y <= a.Y + size.Y
				and (not best or depth > bestDepth) then
				best, bestDepth = sf, depth   -- deepest wins: an open dropdown list before its page
			end
		end
		return best
	end

	local function scrollTo(sf, y)
		local max = math.max(0, sf.AbsoluteCanvasSize.Y - sf.AbsoluteWindowSize.Y)
		sf.CanvasPosition = Vector2.new(0, math.clamp(y, 0, max))
		return max
	end

	local function initScroll(Core)
		local active, sf, start, from
		Core.track(UIS.InputBegan:Connect(function(i)
			local t = i.UserInputType
			if t ~= Enum.UserInputType.Touch and t ~= Enum.UserInputType.MouseButton1 then return end
			if active and active.UserInputState ~= Enum.UserInputState.End then return end   -- a second finger
			UI._moved = false
			sf = scrollerAt(i.Position)
			if sf then active, start, from = i, i.Position, sf.CanvasPosition.Y end
		end))
		Core.track(UIS.InputChanged:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseWheel then
				local w = scrollerAt(i.Position)
				if w then scrollTo(w, w.CanvasPosition.Y - i.Position.Z * 40) end
				return
			end
			if not active then return end
			local mouse = active.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseMovement
			if not (i == active or mouse) then return end
			local d = i.Position - start
			-- mostly vertical and past a small dead zone: taps and horizontal slider drags are left alone
			if not UI._moved and math.abs(d.Y) > 8 and math.abs(d.Y) > math.abs(d.X) then UI._moved = true end
			if UI._moved then scrollTo(sf, from - d.Y) end
		end))
		Core.track(UIS.InputEnded:Connect(function(i)
			if not active or i.UserInputType ~= active.UserInputType then return end
			if i.UserInputType == Enum.UserInputType.Touch and i ~= active then return end
			if UI._moved then
				local max = math.max(0, sf.AbsoluteCanvasSize.Y - sf.AbsoluteWindowSize.Y)
				Core.info(("scroll %s: y=%d max=%d"):format(sf.Name, sf.CanvasPosition.Y, max))
			end
			active = nil
		end))
	end

	-- AutomaticCanvasSize computes a wrong canvas under a UIScale (window shrunk on phones), so the list
	-- snaps back to the top after a drag. Size the canvas ourselves from the layout instead.
	-- AbsoluteContentSize is in screen pixels (already scaled) -> divide by the scale to get offsets.
	local function fitCanvas(sf, extra)
		local layout = sf:FindFirstChildOfClass("UIListLayout")
		sf.ScrollingEnabled = false
		-- engine scrolling is off, so the frame no longer sinks the drag: without Active the touch also
		-- reaches the default camera script and rotates the character view while scrolling
		sf.Active = true
		scrollers[#scrollers + 1] = sf
		local function update()
			local scale = UI._uiscale and UI._uiscale.Scale or 1
			sf.CanvasSize = UDim2.fromOffset(0, math.ceil(layout.AbsoluteContentSize.Y / scale) + extra)
		end
		layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(update)
		if UI._uiscale then UI._uiscale:GetPropertyChangedSignal("Scale"):Connect(update) end
		update()
	end

	-- ===== Black / white theme =====
	local DARK, LIGHT = {}, {
		bg = Color3.fromRGB(250, 250, 250), side = Color3.fromRGB(236, 236, 238), panel = Color3.fromRGB(218, 218, 222),
		line = Color3.fromRGB(190, 190, 196), text = Color3.fromRGB(20, 20, 22), dim = Color3.fromRGB(95, 95, 102),
	}
	for k in pairs(LIGHT) do DARK[k] = C[k] end
	function UI.setLight(on)
		local target, map = on and LIGHT or DARK, {}
		for k, v in pairs(target) do map[#map + 1] = { C[k], v }; C[k] = v end
		if not UI.gui then return end
		for _, o in ipairs(UI.gui:GetDescendants()) do
			for _, prop in ipairs({ "BackgroundColor3", "TextColor3", "PlaceholderColor3", "ScrollBarImageColor3", "Color" }) do
				pcall(function()
					local cur = o[prop]
					for _, m in ipairs(map) do if cur == m[1] then o[prop] = m[2]; break end end
				end)
			end
		end
	end

	function UI.build(Core)
		local host = (gethui and gethui()) or game:GetService("CoreGui")
		local gui = new("ScreenGui", {
			Name = "BloxFruitsScript", ResetOnSpawn = false, IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, host)
		UI.gui, UI._core = gui, Core
		Core.onCleanup(function() gui:Destroy() end)
		initScroll(Core)

		local root = new("Frame", {
			Name = "Root", Size = UDim2.fromOffset(500, 320),
			Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = C.bg, BorderSizePixel = 0, Active = true,   -- Active: swallow touches so they never rotate the camera
		}, gui)
		corner(root, 10)
		-- Fit the window to the screen (phones are short): auto scale, adjustable in Config > UI size.
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
		local auto = math.clamp(math.min(vp.X * 0.8 / 500, vp.Y * 0.85 / 320), 0.5, 1)
		UI._uiscale = new("UIScale", { Scale = auto }, root)
		UI._autoScale = math.floor(auto * 100 + 0.5)

		local header = new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1 }, root)
		new("TextLabel", {
			Text = "Blox Fruits Script", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.accent,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -90, 1, 0), Position = UDim2.fromOffset(12, 0),
		}, header)
		local function hdrBtn(text, size, x)
			local b = new("TextButton", {
				Text = text, Font = Enum.Font.GothamBold, TextSize = size, TextColor3 = C.dim,
				AutoButtonColor = false, BackgroundColor3 = C.panel, BorderSizePixel = 0,
				Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, x, 0, 7),
			}, header)
			corner(b, 6)
			return b
		end
		local minBtn = hdrBtn("-", 20, -64)     -- hide UI (reopen with the BF button)
		local closeBtn = hdrBtn("X", 13, -34)   -- delete UI (asks for confirmation)
		closeBtn.MouseEnter:Connect(function() closeBtn.BackgroundColor3 = C.accent; closeBtn.TextColor3 = C.text end)
		closeBtn.MouseLeave:Connect(function() closeBtn.BackgroundColor3 = C.panel; closeBtn.TextColor3 = C.dim end)
		minBtn.MouseEnter:Connect(function() minBtn.BackgroundColor3 = C.line; minBtn.TextColor3 = C.text end)
		minBtn.MouseLeave:Connect(function() minBtn.BackgroundColor3 = C.panel; minBtn.TextColor3 = C.dim end)

		local side = new("Frame", {
			Name = "Side", Size = UDim2.new(0, 128, 1, -40), Position = UDim2.fromOffset(0, 40),
			BackgroundColor3 = C.side, BorderSizePixel = 0,
		}, root)
		local searchWrap = new("Frame", {
			BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -12, 0, 28), Position = UDim2.fromOffset(6, 6),
		}, side)
		corner(searchWrap, 6)
		local search = new("TextBox", {
			PlaceholderText = "Search...", Text = "", ClearTextOnFocus = false,
			Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text, PlaceholderColor3 = C.dim,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0),
		}, searchWrap)
		local tabList = new("ScrollingFrame", {
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
			Size = UDim2.new(1, 0, 1, -40), Position = UDim2.fromOffset(0, 40),
			CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
		}, side)
		new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, tabList)
		new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingTop = UDim.new(0, 2) }, tabList)
		fitCanvas(tabList, 12)
		UI._tabList = tabList

		local content = new("Frame", {
			Name = "Content", Size = UDim2.new(1, -128, 1, -40), Position = UDim2.fromOffset(128, 40),
			BackgroundTransparency = 1,
		}, root)
		UI._pages = content

		search:GetPropertyChangedSignal("Text"):Connect(function()
			UI._searchQ = search.Text:lower()
			UI.refreshTabs()
		end)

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

		-- ===== Open / hide state, BF floating button, delete confirmation =====
		local function setOpen(v)
			if v then
				root.Position = UDim2.fromScale(0.5, 0.5)   -- always reopen in the middle of the screen
			end
			root.Visible = v
			dragging = false
		end
		UI.setOpen = setOpen

		-- BF round button (red ring): draggable, tap to show/hide the UI
		local BF_SIZE = 44
		local bf = new("TextButton", {
			Name = "BFToggle", Text = "BF", Font = Enum.Font.GothamBold, TextSize = 16,
			TextColor3 = C.text, AutoButtonColor = false, BackgroundColor3 = C.bg, BorderSizePixel = 0,
			Size = UDim2.fromOffset(BF_SIZE, BF_SIZE), Position = UDim2.fromOffset(20, 120), ZIndex = 20,
		}, gui)
		corner(bf, BF_SIZE / 2)
		new("UIStroke", { Color = C.accent, Thickness = 2.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, bf)

		local bfDrag, bfStart, bfOrigin, bfMoved = false, nil, nil, false
		Core.track(bf.InputBegan:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				bfDrag, bfMoved = true, false
				bfStart = Vector2.new(i.Position.X, i.Position.Y)
				bfOrigin = Vector2.new(bf.Position.X.Offset, bf.Position.Y.Offset)
			end
		end))
		Core.track(UIS.InputChanged:Connect(function(i)
			if bfDrag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
				local d = Vector2.new(i.Position.X, i.Position.Y) - bfStart
				if d.Magnitude > 6 then bfMoved = true end
				if bfMoved then
					local sz = gui.AbsoluteSize
					local x = math.clamp(bfOrigin.X + d.X, 0, math.max(0, sz.X - BF_SIZE))
					local y = math.clamp(bfOrigin.Y + d.Y, 0, math.max(0, sz.Y - BF_SIZE))
					bf.Position = UDim2.fromOffset(x, y)
				end
			end
		end))
		Core.track(UIS.InputEnded:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				if bfDrag and not bfMoved then setOpen(not root.Visible) end   -- a tap, not a drag
				bfDrag = false
			end
		end))

		-- Delete-UI confirmation
		local confirm = new("TextButton", {
			Name = "ConfirmDelete", Text = "", AutoButtonColor = false, Visible = false, Active = true,
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 1, 0), ZIndex = 50,
		}, gui)
		local box = new("Frame", {
			Size = UDim2.fromOffset(280, 140), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = C.side, BorderSizePixel = 0, ZIndex = 51,
		}, confirm)
		corner(box, 10)
		new("UIStroke", { Color = C.accent, Thickness = 1.5 }, box)
		new("TextLabel", {
			Text = "Delete UI?", Font = Enum.Font.GothamBold, TextSize = 17, TextColor3 = C.text,
			BackgroundTransparency = 1, Size = UDim2.new(1, -20, 0, 24), Position = UDim2.fromOffset(10, 14), ZIndex = 52,
		}, box)
		new("TextLabel", {
			Text = "The UI will be removed and all features turned off.", Font = Enum.Font.Gotham, TextSize = 12,
			TextColor3 = C.dim, TextWrapped = true, BackgroundTransparency = 1,
			Size = UDim2.new(1, -30, 0, 32), Position = UDim2.fromOffset(15, 42), ZIndex = 52,
		}, box)
		local function choice(text, color, x)
			local b = new("TextButton", {
				Text = text, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.text,
				BackgroundColor3 = color, BorderSizePixel = 0, AutoButtonColor = true,
				Size = UDim2.fromOffset(110, 32), Position = UDim2.new(0.5, x, 1, -46), ZIndex = 52,
			}, box)
			corner(b, 6)
			return b
		end
		local yesBtn = choice("Yes", C.accent, -120)
		local noBtn = choice("No", C.panel, 10)

		Core.track(minBtn.MouseButton1Click:Connect(function() setOpen(false) end))
		Core.track(closeBtn.MouseButton1Click:Connect(function() confirm.Visible = true end))
		Core.track(noBtn.MouseButton1Click:Connect(function() confirm.Visible = false end))
		Core.track(yesBtn.MouseButton1Click:Connect(function() Core.unload() end))
		Core.track(UIS.InputBegan:Connect(function(i, gpe)
			if not gpe and i.KeyCode == TOGGLE_KEY then setOpen(not root.Visible) end
		end))

		Core.info("UI built — toggle:", TOGGLE_KEY.Name)
		return UI
	end

	function UI.addTab(name, desc, sea)
		local btn = new("TextButton", {
			Name = name, Text = "", AutoButtonColor = false, BackgroundColor3 = C.side,
			BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 32),
			Visible = seaMatches(sea, UI._currentSea),
		}, UI._tabList)
		corner(btn, 6)
		new("TextLabel", {
			Name = "Name", Text = name, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(8, 0), TextTruncate = Enum.TextTruncate.AtEnd,
		}, btn)
		local page = new("ScrollingFrame", {
			Name = name, Visible = false, BackgroundTransparency = 1, BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(),
			ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 4,
		}, UI._pages)
		new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, page)
		new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, page)
		fitCanvas(page, 16)

		onClick(btn, function() UI.select(name) end)
		UI.tabs[name] = { button = btn, page = page, sea = sea }
		if not UI._current then UI.select(name) end
		return page
	end

	-- old page name -> { new tab, header (nil = always open), order, open at start, sea }
	local SECTIONS = {
		["Movement"]   = { "Player", "Movement", 1, true },
		["Teleport"]   = { "Player", "Teleport & travel", 2 },
		["Haki"]       = { "Player", "Haki & race", 3 },
		["PVP"]        = { "Player", "PvP", 4 },
		["Skill"]      = { "Player", "Auto skills", 5 },
		["ESP"]        = { "Player", "ESP", 6 },
		["Farm 1"]     = { "Farm", nil, 1, true, "Sea1" },
		["Farm 2"]     = { "Farm", nil, 2, true, "Sea2" },
		["Farm 3"]     = { "Farm", nil, 3, true, "Sea3" },
		["Fruit"]      = { "Farm", "Fruit", 4 },
		["Collect"]    = { "Farm", "Chest", 5 },
		["Shop"]       = { "Shop", nil, 1, true },
		["Sea"]        = { "Event", "Second / Third Sea", 1, true, "Sea1,Sea2" },
		["Saber"]      = { "Event", "Saber", 2, true, "Sea1" },
		["Katakuri"]   = { "Event", "Katakuri", 3, true, "Sea3" },
		["Bounty"]     = { "Event", "Auto bounty", 4 },
		["Raid"]       = { "Event", "Auto raid", 0, true, "Sea2,Sea3" },
		["Gift"]       = { "Event", "Gift box candy", 5, true },
		["Config"]     = { "Config & Logs", "Config", 1, true },
		["Safety"]     = { "Config & Logs", "Safety", 2 },
		["Effects"]    = { "Config & Logs", "Effects", 3 },
		["Misc"]       = { "Config & Logs", "Account, server, graphics", 4 },
		["Coords"]     = { "Config & Logs", "Coords & test tools", 5 },
		["Logs"]       = { "Config & Logs", "Logs", 6 },
	}
	local bodies = {}

	local function makeSection(name, def)
		local tab = UI.tabs[def[1]]
		if not tab then return nil end
		local title, order, open, sea = def[2], def[3], def[4] == true, def[5]
		local head
		if title then
			head = new("TextButton", {
				Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.accent,
				Text = (open and "▾  " or "▸  ") .. title, TextXAlignment = Enum.TextXAlignment.Left,
				BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
				Size = UDim2.new(1, 0, 0, 24), LayoutOrder = order * 2,
			}, tab.page)
			corner(head, 6)
			new("UIPadding", { PaddingLeft = UDim.new(0, 2) }, head)
		end
		local body = new("Frame", {
			Name = name, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order * 2 + 1,
		}, tab.page)
		new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, body)
		local function refresh()
			local ok = seaMatches(sea, UI._currentSea)
			if head then
				head.Visible = ok
				head.Text = (open and "▾  " or "▸  ") .. title
			end
			body.Visible = ok and open
		end
		if head then onClick(head, function() open = not open; refresh() end) end
		if sea then UI.onSea(refresh) else refresh() end
		return body
	end

	function UI.page(name)
		local def = SECTIONS[name]
		if def then
			local body = bodies[name]
			if not (body and body.Parent) then
				body = makeSection(name, def)
				bodies[name] = body
			end
			return body
		end
		local t = UI.tabs[name]; return t and t.page
	end

	function UI.refreshTabs()
		local firstVisible
		for name, t in pairs(UI.tabs) do
			local seaOk = seaMatches(t.sea, UI._currentSea)
			local sOk = UI._searchQ == "" or (name:lower():find(UI._searchQ, 1, true) ~= nil)
			if not sOk then   -- tìm cả tên chức năng bên trong tab
				for _, d in ipairs(t.page:GetDescendants()) do
					if d.Name == "Title" and d:IsA("TextLabel") and d.Text:lower():find(UI._searchQ, 1, true) then sOk = true; break end
				end
			end
			t.button.Visible = seaOk and sOk
			if seaOk and sOk then firstVisible = firstVisible or name end
		end
		local cur = UI.tabs[UI._current]
		if firstVisible and (not cur or not cur.button.Visible) then UI.select(firstVisible) end
	end

	function UI.onSea(fn)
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
	function UI.select(name)
		for n, t in pairs(UI.tabs) do
			local on = (n == name)
			t.page.Visible = on
			t.button.BackgroundColor3 = on and C.panel or C.side
			t.button:FindFirstChild("Name").TextColor3 = on and C.accent or C.text
		end
		UI._current = name
	end

	local subPages = setmetatable({}, { __mode = "k" })   -- bodies of collapsible groups

	-- mỗi chức năng là một thẻ bo góc: cao 40, thanh trượt cao hơn để có chỗ kéo
	local function rowBase(page, h, title, desc, reserve)
		reserve = reserve or 150   -- cho cho nut/gia tri ben phai
		local sub = subPages[page]
		local f = new("Frame", { BackgroundColor3 = C.side, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, h or 40) }, page)
		corner(f, 6)
		new("TextLabel", {
			Name = "Title", Text = title or "", Font = sub and Enum.Font.Gotham or Enum.Font.GothamBold, TextSize = sub and 12 or 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -reserve - 10, 0, 16), Position = UDim2.fromOffset(10, desc and 5 or 12),
		}, f)
		if desc then
			new("TextLabel", {
				Name = "Desc", Text = desc, Font = Enum.Font.Gotham, TextSize = sub and 10 or 11, TextColor3 = C.dim,
				TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
				Size = UDim2.new(1, -reserve - 10, 0, 13), Position = UDim2.fromOffset(10, 22),
			}, f)
		end
		return f
	end

	function UI.section(page, title)
		local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22) }, page)
		new("TextLabel", {
			Text = title, Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -4),
		}, f)
		return f
	end

	-- Collapsible list of sub options under a main toggle. Returns the body: pass it as "page".
	function UI.group(page, title)
		local head = new("TextButton", {
			Text = "▸  " .. title, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.side, BorderSizePixel = 0,
			AutoButtonColor = false, Size = UDim2.new(1, 0, 0, 24),
		}, page)
		corner(head, 6)
		new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, head)
		local body = new("Frame", {
			Name = page.Name .. "/" .. title, Visible = false, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		}, page)
		new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, body)
		new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, body)
		subPages[body] = true
		onClick(head, function()
			body.Visible = not body.Visible
			head.Text = (body.Visible and "▾  " or "▸  ") .. title
		end)
				return body
	end

	-- small gap between a main toggle and its sub option list
	function UI.gap(page)
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 2) }, page)
	end

	function UI.button(page, title, desc, cb)
		local f = rowBase(page, 40, title, desc, 30)
		new("TextLabel", {
			Text = "›", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = C.dim,
			BackgroundTransparency = 1, Size = UDim2.fromOffset(20, 40), Position = UDim2.new(1, -24, 0, 0),
		}, f)
		local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 3 }, f)
		onClick(hit, function() if cb then cb() end end)
		return hit
	end

	function UI.toggle(page, title, desc, default, cb)
		local f = rowBase(page, 40, title, desc, 54)
		local knob = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.fromOffset(36, 20), Position = UDim2.new(1, -44, 0.5, -10),
		}, f)
		corner(knob, 10)
		local dot = new("Frame", { BackgroundColor3 = C.dim, BorderSizePixel = 0, Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(3, 3) }, knob)
		corner(dot, 7)
		local state = default and true or false
		local api = { frame = f }
		function api.Set(v)
			state = v and true or false
			dot.Position = state and UDim2.new(1, -17, 0, 3) or UDim2.fromOffset(3, 3)
			dot.BackgroundColor3 = state and Color3.new(1, 1, 1) or C.dim
			knob.BackgroundColor3 = state and C.accent or C.panel
			if cb then cb(state) end
		end
		function api.Get() return state end
		local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 3 }, f)
		onClick(hit, function() api.Set(not state) end)
		if state then api.Set(true) end
		register(page, title, api)
		return api
	end

	function UI.slider(page, title, desc, min, max, default, cb)
		local f = rowBase(page, desc and 54 or 46, title, desc, 60)
		local val = new("TextLabel", {
			Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.accent,
			TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
			Size = UDim2.fromOffset(50, 16), Position = UDim2.new(1, -60, 0, desc and 5 or 12),
		}, f)
		local track = new("Frame", {
			BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -20, 0, 4), Position = UDim2.new(0, 10, 1, -10),
		}, f)
		corner(track, 2)
		local fill = new("Frame", { BackgroundColor3 = C.accent, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0) }, track)
		corner(fill, 2)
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
		local function setFromX(x)
			local a = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
			api.Set(min + a * (max - min))
		end
		-- vùng chạm cao 26px quanh thanh 6px. Chạm rồi nhả = chọn điểm đó, kéo ngang = kéo;
		-- vuốt dọc (để cuộn trang) thì giá trị giữ nguyên.
		local hit = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 1, -22), ZIndex = 3,
		}, f)
		local press, from
		hit.InputBegan:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				press, from, dragging = i, i.Position, false
			end
		end)
		UI._core.track(UIS.InputChanged:Connect(function(i)
			if not press then return end
			if i.UserInputType ~= Enum.UserInputType.MouseMovement and i ~= press then return end
			local d = i.Position - from
			if not dragging and not UI._moved and math.abs(d.X) > 6 and math.abs(d.X) > math.abs(d.Y) then dragging = true end
			if dragging then setFromX(i.Position.X) end
		end))
		UI._core.track(UIS.InputEnded:Connect(function(i)
			if not press or i.UserInputType ~= press.UserInputType then return end
			if i.UserInputType == Enum.UserInputType.Touch and i ~= press then return end
			if not dragging and not UI._moved then setFromX(i.Position.X) end
			press, dragging = nil, false
		end))
		api.Set(value)
		register(page, title, api)
		return api
	end

	function UI.dropdown(page, title, desc, options, cb)
		local ROW, ITEM = 40, 24
		local listH = math.min(#options, 6) * ITEM
		local f = rowBase(page, ROW, title, desc, 146)
		f.ClipsDescendants = false
		local btn = new("TextButton", {
			Text = (options[1] or "-") .. "  ▾", Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, AutoButtonColor = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.fromOffset(136, ROW), Position = UDim2.new(1, -144, 0, 0), ZIndex = 3,
		}, f)
		local list = new("ScrollingFrame", {
			Visible = false, BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 6,
			Size = UDim2.new(1, -4, 0, listH), Position = UDim2.new(0, 2, 0, ROW - 4),
			CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 4,
		}, f)
		corner(list, 6)
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, list)
		fitCanvas(list, 0)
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
		local function build(opts)
			for _, ch in ipairs(list:GetChildren()) do
				if ch:IsA("TextButton") then ch:Destroy() end
			end
			listH = math.min(#opts, 6) * ITEM
			list.Size = UDim2.new(1, -4, 0, listH)
			for _, opt in ipairs(opts) do
				local o = new("TextButton", {
					Text = "  " .. opt, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text,
					TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.panel, BorderSizePixel = 0,
					AutoButtonColor = true, Size = UDim2.new(1, 0, 0, ITEM), ZIndex = 7,
				}, list)
				onClick(o, function() api.Set(opt); setOpen(false) end)
			end
			if list.Visible then f.Size = UDim2.new(1, 0, 0, ROW + listH) end
		end
		build(options)
		-- Replace the option list at runtime (e.g. the players in the server). The selection is kept if it
		-- is still in the new list, otherwise the first option is shown (cb is not called).
		function api.SetOptions(opts)
			build(opts)
			for _, o in ipairs(opts) do if o == current then return end end
			current = opts[1]
			btn.Text = tostring(opts[1] or "-") .. "  ▾"
		end
		onClick(btn, function() setOpen(not list.Visible) end)
		register(page, title, api)
		return api
	end

	function UI.stat(page, label)
		local f = new("Frame", { BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 26) }, page)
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
		return v
	end

	-- Slider + typeable number box + -step/-10/-5/+5/+10/+step buttons. A test tool, so it is not saved in configs.
	function UI.levelPicker(page, title, desc, min, max, default, step, cb)
		local f = rowBase(page, 92, title, desc, 10)
		-- button row: -step -10 -5 [box] +5 +10 +step (left to right, ascending)
		local holder = new("Frame", {
			BackgroundTransparency = 1, Size = UDim2.new(1, -20, 0, 26), Position = UDim2.fromOffset(10, 46),
		}, f)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 4),
		}, holder)
		local box = new("TextBox", {
			Text = "", ClearTextOnFocus = true, Font = Enum.Font.GothamBold, TextSize = 13,
			TextColor3 = C.accent, BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.fromOffset(56, 24), LayoutOrder = 0,
		}, holder)
		corner(box, 6)
		local deltas = { -step, -10, -5, 5, 10, step }
		local btns = {}
		for i, d in ipairs(deltas) do
			local neg = d < 0
			local b = new("TextButton", {
				Text = (neg and "-" or "+") .. math.abs(d), Font = Enum.Font.GothamBold, TextSize = 13,
				TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = neg and C.panel or C.accent,
				BorderSizePixel = 0, AutoButtonColor = true, Size = UDim2.fromOffset(40, 24),
				LayoutOrder = (i <= 3) and (i - 4) or (i - 3),   -- -3,-2,-1 | box 0 | 1,2,3
			}, holder)
			corner(b, 6)
			btns[#btns + 1] = { b = b, d = d }
		end
		local track = new("Frame", {
			BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -20, 0, 4), Position = UDim2.new(0, 10, 1, -10),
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
		-- typed value: digits only; empty / invalid input restores the current level
		box.FocusLost:Connect(function()
			local n = tonumber((box.Text:gsub("%D", "")))
			api.Set(n or value)
		end)
		for _, e in ipairs(btns) do onClick(e.b, function() api.Set(value + e.d) end) end
		api.Set(value)
		return api
	end

	-- Live text readout with a Copy button. onCopy returns ok, errorText. Returns the value label.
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
		onClick(btn, function()
			local ok, err = onCopy()
			btn.Text = ok and "Copied!" or "Failed"
			if not ok and err then UI.notify(err) end
			task.delay(1.2, function() if btn and btn.Parent then btn.Text = "Copy" end end)
		end)
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 4) }, page)
		return value
	end

	function UI.textbox(page, placeholder, cb)
		local f = rowBase(page, 36)
		local box = new("TextBox", {
			PlaceholderText = placeholder or "", Text = "", ClearTextOnFocus = false,
			Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.text, PlaceholderColor3 = C.dim,
			BackgroundColor3 = C.panel, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -8, 0, 28), Position = UDim2.new(0, 4, 0, 4),
		}, f)
		corner(box, 6)
		new("UIPadding", { PaddingLeft = UDim.new(0, 8) }, box)
		box.FocusLost:Connect(function(enter) if cb then cb(box.Text, enter) end end)
		return box
	end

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

local function createTeleport()
	-- Teleport: CFrame-tween fly, island/boss lists per sea, waypoints, auto sea travel.
	local Players = game:GetService("Players")
	local TweenService = game:GetService("TweenService")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = { speed = 200, farDist = 5000, farPct = 85 }   -- studs/s; farDist/farPct: a flight longer than farDist goes at farPct % speed (the server pulls you back when far flights are too fast); 200 suits the huge Sea 3 map. Drop to ~100 if anti-cheat kicks/loopbacks.
	M._tween = nil
	M.waypoints = {}

	M.islands = {
		{ name = "Middle Town",        pos = Vector3.new(-1193.9, 12, -549.8) },
		{ name = "Pirate Starter",     pos = Vector3.new(1038, 15, 1550) },
		{ name = "Marine Starter",     pos = Vector3.new(-2674.5, 32.1, 2187.0) },
		{ name = "Jungle",             pos = Vector3.new(-1866.3, 29.9, 21.6) },
		{ name = "Buggy Island",       pos = Vector3.new(-981.0, 30.4, 3966.8) },
		{ name = "Desert Island",      pos = Vector3.new(999.9, 7.6, 4490.3) },
		{ name = "Snow Island",        pos = Vector3.new(1519.5, 78.0, -1510.9) },
		{ name = "Marineford",         pos = Vector3.new(-4763.7, 13.4, 4288.8) },
		{ name = "Sky Islands",        pos = Vector3.new(-4973.7, 280.7, -1119.4) },
		{ name = "Mob Island (Saber)", pos = Vector3.new(-1527.2, 34.1, -33.2) },
		{ name = "Impel Down",         pos = Vector3.new(5278.6, 7.1, 391.6) },
		{ name = "Colosseum",          pos = Vector3.new(-1973.1, 9.0, -2744.9) },
		{ name = "Volcano",            pos = Vector3.new(-5623.8, 17.0, 8314.1) },
		{ name = "Fishman Island",     pos = Vector3.new(3894.3, 4.0, -1915.2) },
		{ name = "Upper Sky Islands",  pos = Vector3.new(-6040.2, 5468.0, 1734.2) },
		{ name = "Water 7",            pos = Vector3.new(5430.4, 78.0, 3953.6) },
	}
	M.islands2 = {
		{ name = "Kingdom of Rose",  pos = Vector3.new(-195.1, 155.3, 279.9) },
		{ name = "Café",             pos = Vector3.new(-380.4, 72.8, 303.2) },
		{ name = "Mansion",          pos = Vector3.new(-393.3, 367.3, 687.5) },
		{ name = "Colosseum",        pos = Vector3.new(-1836.4, 72.8, 1360.2) },
		{ name = "Swan's Room",      pos = Vector3.new(2293.7, 12.5, 663.1) },
		{ name = "Factory",          pos = Vector3.new(431.0, 238.4, -433.2) },
		{ name = "Green Zone",       pos = Vector3.new(-2340.8, 155.3, -3396.3) },
		{ name = "Dark Arena",       pos = Vector3.new(3807.1, 11.8, -3452.2) },
		{ name = "Graveyard Island", pos = Vector3.new(-5577.9, 87.6, -782.2) },
		{ name = "Snow Mountain",    pos = Vector3.new(856.2, 50.3, -5278.3) },
		{ name = "Hot and Cold",     pos = Vector3.new(-5734.3, 49.4, -5146.4) },
		{ name = "Cursed Ship",      pos = Vector3.new(900.9, 144.0, 33072.6) },
		{ name = "Ice Castle",       pos = Vector3.new(6062.3, 155.3, -6880.9) },
		{ name = "Forgotten Island", pos = Vector3.new(-3194.2, 155.3, -10795.3) },
	}
	M.bosses2 = {
		{ name = "Diamond", pos = Vector3.new(-1711.4, 206.0, -97.1) },
		{ name = "Jeremy", pos = Vector3.new(2338.0, 451.4, 700.1) },
		{ name = "Smoke Admiral", pos = Vector3.new(-4857.4, 233.7, -5583.2) },
		{ name = "Awakened Ice Admiral", pos = Vector3.new(6551.8, 325.3, -6989.9) },
		{ name = "rip_indra", pos = Vector3.new(-26952.3, 21.5, 329.4) },
	}
	M.islands3 = {
		{ name = "Port Town",              pos = Vector3.new(-610.4, 57.8, 6436.3) },
		{ name = "Dragon Dojo",            pos = Vector3.new(5704.4, 1168.1, 937.0) },
		{ name = "Castle on the Sea",      pos = Vector3.new(-5436.6, 815.6, -2701.7) },
		{ name = "Floating Turtle",        pos = Vector3.new(-12164.6, -548.9, -8454.9) },
		{ name = "Friendly Arena",         pos = Vector3.new(5012.8, 72.8, -1570.6) },
		{ name = "Great Tree",             pos = Vector3.new(3036.3, 815.6, -7149.9) },
		{ name = "Haunted Castle",         pos = Vector3.new(-9530.6, -132.9, 5763.1) },
		{ name = "Beautiful Pirate Domain",pos = Vector3.new(5366.6, 71.2, -225.9) },
		{ name = "Mansion",                pos = Vector3.new(-12547.7, 290.1, -7487.1) },
		{ name = "North Pole",             pos = Vector3.new(-1141.1, 57.8, -14480.7) },
		{ name = "Sea of Treats",          pos = Vector3.new(-1505.3, 57.8, -10724.1) },
		{ name = "Secret Temple",          pos = Vector3.new(5226.2, 63.5, 858.8) },
		{ name = "Tiki Outpost",           pos = Vector3.new(-16641.5, 213.3, 435.4) },
		{ name = "Heavenly Dimension",     pos = Vector3.new(-22709.6, 5259.0, 3886.6) },
		{ name = "Hell Dimension",         pos = Vector3.new(-22737.6, 5120.0, 2234.6) },
	}
	M.bosses3 = {
		{ name = "Kilo Admiral", pos = Vector3.new(2998.3, 508.8, -7344.3) },
		{ name = "Captain Elephant", pos = Vector3.new(-13365.5, 321.2, -8485.0) },
		{ name = "Longma", pos = Vector3.new(-10156.2, 337.8, -9445.9) },
		{ name = "Cake Queen", pos = Vector3.new(-678.5, 381.9, -11114.3) },
		{ name = "Cake Prince", pos = Vector3.new(-2089.9, 4536.9, -14800.0) },
	}
	M.bosses = {
		{ name = "Chef", pos = Vector3.new(-1120.5, 54.7, 4121.2) },
		{ name = "Yeti", pos = Vector3.new(1181.7, 104.0, -1616.9) },
		{ name = "Mob Boss", pos = Vector3.new(-2880.7, 6.7, 5430.9) },
		{ name = "Saber Expert", pos = Vector3.new(-1527.2, 34.1, -33.2) },
		{ name = "Warden", pos = Vector3.new(5623.2, 1.4, 733.8) },
		{ name = "Magma General", pos = Vector3.new(-5625.7, 55.4, 8623.0) },
		{ name = "Fishman Lord", pos = Vector3.new(61352.9, 67.2, 1029.1) },
		{ name = "Sky Warlord", pos = Vector3.new(-6271.6, 5472.8, 1887.8) },
		{ name = "Cyborg", pos = Vector3.new(6252.4, 9.3, 4941.4) },
		{ name = "Ice Admiral", pos = Vector3.new(1212.4, 20.4, -1429.6) },
	}

	function M.hrp() local ch = LP and LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
	function M.cancel() if M._tween then pcall(function() M._tween:Cancel() end); M._tween = nil end; M._goal = nil end

	-- Cancelling on purpose (farm turned off, Stop button) must also abort a multi-step trip such as the Fishman one.
	function M.abort() M._abortGen = (M._abortGen or 0) + 1; M.cancel() end

	-- ===== Portal routes =====
	-- Crossing to/from a far place always goes through the game's own portal (no 30k+ stud flights):
	-- CommF_:InvokeServer("requestEntrance", <destination>) teleports you, and the server only honours it
	-- while you stand at the matching portal, so go() flies to the portal first.
	--   Fishman Island (Sea 1): in at Sea 1's gate, out at the island-side portal.
	--   Cursed Ship    (Sea 2): in at workspace.Map.GhostShip.Teleport, out at workspace.Map.GhostShipInterior.Teleport.
	local FISHMAN_ENTRANCE = Vector3.new(61163.8515625, 11.6796875, 1819.7841796875)
	local FISHMAN_GATE = Vector3.new(3894.3, 4.0, -1915.2)
	local ISLAND_PORTAL = Vector3.new(61126.5, 9.5, 1871.8)   -- measured standing spot next to the island-side portal
	local SURFACE_DEST = Vector3.new(3864.6884765625, 6.736950397491455, -1926.214111328125)
	local SHIP_ENTRANCE = Vector3.new(923, 126, 32852)         -- requestEntrance destination (same as the Port tab's "Cursed Ship")
	local SHIP_GATE = Vector3.new(-6496.9, 89.0, -116.5)           -- workspace.Map.GhostShip.Teleport (fallback if the part is not loaded)
	local SHIP_EXIT = Vector3.new(920.5, 154.9, 32839.0)           -- workspace.Map.GhostShipInterior.Teleport (fallback)
	local SHIP_EXIT_DEST = Vector3.new(-6508.558, 89.035, -132.840)   -- requestEntrance destination for the exit: lands next to the Sea 2 gate
	M._skip = {}

	local function onFishman(p) return (p - FISHMAN_ENTRANCE).Magnitude < 6000 end
	local function onShip(p) return p.Z > 25000 and math.abs(p.X) < 8000 end
	-- true for spots that are only reachable through a portal (Fishman Island, Cursed Ship): go() takes it by itself.
	function M.portalZone(p) return onFishman(p) or onShip(p) end

	local ROUTES = {
		{ id = "fishman_in", sea = "Sea1", label = "Fishman Island",
			from = function(p) return not onFishman(p) end, to = onFishman,
			stand = function() return FISHMAN_GATE + Vector3.new(0, 6, 0) end,
			dest = FISHMAN_ENTRANCE,
			arrived = function(p) return (p - FISHMAN_ENTRANCE).Magnitude < 2500 end },
		{ id = "fishman_out", sea = "Sea1", label = "Fishman Island (exit)",
			from = onFishman, to = function(p) return not onFishman(p) end,
			stand = function() return ISLAND_PORTAL end,   -- used exactly as measured
			dest = SURFACE_DEST,
			arrived = function(p) return (p - FISHMAN_ENTRANCE).Magnitude > 8000 end },
		{ id = "ship_in", sea = "Sea2", label = "Cursed Ship",
			from = function(p) return not onShip(p) end, to = onShip,
			stand = function()
				local map = workspace:FindFirstChild("Map")
				local gs = map and map:FindFirstChild("GhostShip")
				local tp = gs and gs:FindFirstChild("Teleport")
				return (tp and tp:IsA("BasePart") and tp.Position) or SHIP_GATE
			end,
			dest = SHIP_ENTRANCE,
			arrived = onShip },
		{ id = "ship_out", sea = "Sea2", label = "Cursed Ship (exit)",
			from = onShip, to = function(p) return not onShip(p) end,
			stand = function()
				local map = workspace:FindFirstChild("Map")
				local gi = map and map:FindFirstChild("GhostShipInterior")
				local tp = gi and gi:FindFirstChild("Teleport")
				return (tp and tp:IsA("BasePart") and tp.Position) or SHIP_EXIT
			end,
			dest = SHIP_EXIT_DEST,
			arrived = function(p) return not onShip(p) end },
	}

	-- The route to use when going from `from` to `to`, or nil when both are on the same side.
	local function portalRoute(from, to)
		local info = M._core and M._core.modules.info
		local sea = info and info.sea
		for _, r in ipairs(ROUTES) do
			if (not sea or sea == r.sea) and os.clock() >= (M._skip[r.id] or 0) and r.from(from) and r.to(to) then
				return r
			end
		end
		return nil
	end

	-- true: the portal worked. false: it failed (fly there directly). nil: aborted, do nothing.
	local function runPortal(r)
		local rem = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
		local c = rem and rem:FindFirstChild("CommF_")
		if not c then M._skip[r.id] = os.clock() + 120; return false end
		local gen = M._abortGen or 0
		for attempt = 1, 3 do
			local h = M.hrp()
			if not h then return nil end
			local standAt = r.stand()
			-- 1) fly to the portal and wait until the flight ends (a cancel also ends it)
			if (h.Position - standAt).Magnitude > 15 then
				local tw = M.go(standAt)
				if not tw then return nil end
				while M._tween == tw do task.wait(0.2) end
				h = M.hrp()
				if (M._abortGen or 0) ~= gen or not h or (h.Position - standAt).Magnitude > 15 then return nil end
			end
			-- 2) ask the game to take us through
			M.cancel()
			local ok, res = pcall(function() return c:InvokeServer("requestEntrance", r.dest) end)
			if M._core then M._core.info("portal", r.label, "try " .. attempt, "ok=" .. tostring(ok), tostring(res)) end
			for _ = 1, 24 do   -- wait (up to ~6 s) for the portal to move us
				task.wait(0.25)
				if (M._abortGen or 0) ~= gen then return nil end
				local h3 = M.hrp()
				if h3 and r.arrived(h3.Position) then return true end
			end
		end
		M._skip[r.id] = os.clock() + 120   -- stop trying for a while, so the flight is not cancelled again and again
		if M._core then
			M._core.warn("portal (" .. r.label .. ") failed 3x, flying directly instead")
		end
		return false
	end

	local function usePortal(r)
		M.busy = true   -- the farm watchdog must not restart the loop during this (multi-second) trip
		local ok, res = pcall(runPortal, r)
		M.busy = false
		if not ok then
			if M._core then M._core.warn("portal error:", tostring(res)) end
			M._skip[r.id] = os.clock() + 120
			return false
		end
		return res
	end

	function M.go(pos)
		local hrp = M.hrp()
		if not hrp then return end
		-- already flying to (almost) this spot: keep that tween. Restarting it every farm tick made the flight stutter.
		if M._tween and M._goal and (pos - M._goal).Magnitude < 15 then return M._tween end
		local route = portalRoute(hrp.Position, pos)
		if route then
			local gen = M._abortGen or 0
			if usePortal(route) == nil or (M._abortGen or 0) ~= gen then return end
			hrp = M.hrp()
			if not hrp then return end
		end
		local dist = (hrp.Position - pos).Magnitude
		local spd = M.config.speed
		if dist > (M.config.farDist or 5000) then spd = spd * (M.config.farPct or 85) / 100 end   -- long flight: a bit slower
		local t = math.clamp(dist / math.max(spd, 1), 0.05, 900)   -- no 90 s cap: it made long trips far faster than "speed"
		M.cancel()
		M._goal = pos
		local tw = TweenService:Create(hrp, TweenInfo.new(t, Enum.EasingStyle.Linear), { CFrame = CFrame.new(pos) })
		M._tween = tw
		tw.Completed:Connect(function() if M._tween == tw then M._tween = nil; M._goal = nil end end)
		tw:Play()
		if M._core then M._core.info("fly ->", pos) end
		return tw
	end

	-- Fly to another player with the normal tween (M.go). The target keeps moving, so the flight is re-aimed
	-- every 0.15 s (M.go keeps the running tween while the goal moved < 15 studs) until we are next to it.
	-- Starting a new flight, or M.stopFlyPlayer(), ends the previous one. Returns true, or false + reason.
	function M.flyToPlayer(who)
		local p = (typeof(who) == "Instance") and who or Players:FindFirstChild(tostring(who))
		if not (p and p:IsA("Player") and p ~= LP and p.Parent == Players) then return false, "Player is not in this server" end
		if not M.hrp() then return false, "No character" end
		if not M._core then return false, "Not ready" end
		M._plrGen = (M._plrGen or 0) + 1
		local gen = M._plrGen
		local function say(t) if M._ui then M._ui.notify(t) end end
		M._core.spawn(function()
			local t0 = os.clock()
			say("Flying to " .. p.Name)
			while M._plrGen == gen do
				if p.Parent ~= Players then say(p.Name .. " left the server"); break end
				local hrp = M.hrp()
				if not hrp then say("Flight stopped: no character"); break end
				if os.clock() - t0 > 300 then say("Flight stopped: took too long"); break end
				local th = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if th then   -- nil while the target respawns: just wait
					if (hrp.Position - th.Position).Magnitude <= 10 then say("Arrived at " .. p.Name); break end
					M.go(th.Position + Vector3.new(0, 3, 0))
				end
				task.wait(0.15)
			end
		end)
		return true
	end

	function M.stopFlyPlayer() M._plrGen = (M._plrGen or 0) + 1; M.abort() end

	M.secondSea = { captain = Vector3.new(-1130.2, 9.2, 1714.9), level = 700 }

	local function commF()
		local r = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
		return r and r:FindFirstChild("CommF_")
	end
	local function playerLevel()
		local ok, lv = pcall(function() return LP.Data.Level.Value end)
		return (ok and lv) or 0
	end

	function M.setAutoSecondSea(on)
		M._seaOn = on
		if not (on and M._core) then return end
		M._core.spawn(function()
			local function finish(msg)
				if msg and M._ui then M._ui.notify(msg) end
				M._seaOn = false
				if M._seaToggle and M._seaToggle.Get() then M._seaToggle.Set(false) end
			end
			local lv = playerLevel()
			if lv < M.secondSea.level then
				finish(("Auto Second Sea: requires level %d (you are %d)"):format(M.secondSea.level, lv))
				return
			end
			M.go(M.secondSea.captain + Vector3.new(0, 4, 0))
			for _ = 1, 80 do
				if not M._seaOn then return end
				local h = M.hrp()
				if h and (h.Position - M.secondSea.captain).Magnitude < 25 then break end
				task.wait(0.25)
			end
			local c = commF()
			if c then
				local ok, res = pcall(function() return c:InvokeServer("TravelDressrosa") end)
				if M._core then M._core.info("Auto Second Sea", "TravelDressrosa", "ok=" .. tostring(ok), tostring(res)) end
				finish("Traveling to the Second Sea...")
			else
				finish("Auto Second Sea: remote missing")
			end
		end)
	end

	M.thirdSea = { level = 1500 }
	-- ===== Auto Sea 3: tự làm chuỗi nhiệm vụ từ đầu tới lúc sang Sea 3 =====
	-- Mỗi vòng hỏi server đang ở bước nào rồi làm bước đó, nên chết hay chạy lại giữa chừng vẫn tiếp tục đúng.
	-- Không tự đưa trái cho Trevor (mất trái đắt): auto bay tới NPC, bạn bấm đưa trái.
	local COLOSSEUM = Vector3.new(-1926.3, 12.8, 1738.3)   -- King Red Head

	local function s3log(...) if M._core then M._core.info("[sea3]", ...) end end
	local function s3call(...)
		local c = commF()
		if not c then return false end
		local args = table.pack(...)
		local ok, res = pcall(function() return c:InvokeServer(table.unpack(args, 1, args.n)) end)
		return ok, res
	end

	local function s3alive(gen) return M._sea3On and M._sea3Gen == gen end

	local function s3fly(pos, gen)
		local h = M.hrp()
		if not h then return false end
		if (h.Position - pos).Magnitude > 15 then
			local tw = M.go(pos)
			while tw and M._tween == tw and s3alive(gen) do task.wait(0.2) end
		end
		h = M.hrp()
		return s3alive(gen) and h ~= nil and (h.Position - pos).Magnitude < 40
	end

	-- đánh một quái / boss theo tên cho tới khi done() trả true
	local function s3kill(name, pos, gen, done)
		local farm, combat = M._core.modules.farm, M._core.modules.combat
		if combat.setupHitId then combat.setupHitId() end
		local nextCheck, waitingSaid = 0, false
		while s3alive(gen) do
			if os.clock() > nextCheck then
				nextCheck = os.clock() + 3
				if done() then return end
			end
			local h = M.hrp()
			local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			if not (h and hum and hum.Health > 0) then return end   -- chết: vòng ngoài làm lại
			local e = farm.nearestMob(name)
			if not e then
				if not waitingSaid then waitingSaid = true; s3log("chờ " .. name .. " xuất hiện") ; if M._ui then M._ui.notify("Chờ " .. name .. " hồi sinh...") end end
				local wait_ = pos + Vector3.new(0, 30, 0)
				if s3fly(wait_, gen) then
					-- giữ nguyên vị trí từng frame trong lúc chờ, nếu không nhân vật rơi xuống rồi lại bay lên
					local till = os.clock() + 1
					while os.clock() < till and s3alive(gen) do
						local hr = M.hrp()
						if not hr then break end
						hr.AssemblyLinearVelocity = Vector3.zero
						hr.CFrame = CFrame.new(wait_)
						game:GetService("RunService").Heartbeat:Wait()
					end
				else
					task.wait(1)
				end
			else
				waitingSaid = false
				local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
				local low = hum.Health / hum.MaxHealth < 0.35
				local spot = part.Position + Vector3.new(0, low and 150 or 30, 0)
				if (h.Position - spot).Magnitude > 60 then
					s3fly(spot, gen)
				else
					h.AssemblyLinearVelocity = Vector3.zero
					-- bay vòng trên đầu boss để né chiêu (bán kính 25, khoảng 2.5 giây một vòng)
					local a = os.clock() * 2.5
					h.CFrame = CFrame.new(spot + Vector3.new(math.cos(a) * 25, 0, math.sin(a) * 25))
					if not low then
						if os.clock() - (M._s3Hit or 0) >= 0.05 then   -- giữ nhịp đánh như cũ
							M._s3Hit = os.clock()
							farm.equipWeapon("Melee")
							combat.fire({ e })
						end
					end
					game:GetService("RunService").Heartbeat:Wait()
				end
			end
		end
	end

	-- trả về false khi cần dừng hẳn (đã nói lý do trong msg)
	local function s3step(gen)
		local farm = M._core.modules.farm
		local ok, bar = s3call("BartiloQuestProgress", "Bartilo")
		if not ok or type(bar) ~= "number" then s3log("BartiloQuestProgress ->", tostring(bar)); return false, "Không đọc được tiến độ Bartilo (xem log)" end
		s3log("Bartilo =", bar)

		if bar == 0 then   -- 50 Swan Pirate: dùng auto farm nhiệm vụ có sẵn
			local quest
			for _, q in ipairs(farm.currentList()) do if q.id == "BartiloQuest" then quest = q end end
			if not quest then return false, "Không thấy nhiệm vụ Bartilo, hãy đứng ở Sea 2" end
			M._sea3Old, M._sea3Farm = farm.selected, true
			farm.selected = quest
			farm.setFarm(true)
			while s3alive(gen) and farm._farmOn do
				task.wait(4)
				local ok2, b = s3call("BartiloQuestProgress", "Bartilo")
				if ok2 and b ~= 0 then break end
			end
			local stopped = s3alive(gen) and not farm._farmOn
			if farm._farmOn then farm.setFarm(false) end
			farm.selected, M._sea3Farm = M._sea3Old, false
			if stopped then return false, "Auto farm bị tắt nên dừng Auto Sea 3" end
			return true
		elseif bar == 1 then
			s3kill("Jeremy", Vector3.new(2338.0, 451.4, 700.1), gen, function()
				local o, b = s3call("BartiloQuestProgress", "Bartilo"); return o and b ~= 1
			end)
			return true
		elseif bar == 2 then   -- giải đố đấu trường: đạp lần lượt 8 tấm
			if not s3fly(COLOSSEUM, gen) then return true end
			local map = workspace:FindFirstChild("Map")
			local town = map and map:FindFirstChild("Dressrosa")
			local plates = town and town:FindFirstChild("BartiloPlates")
			if not plates then return false, "Không thấy các tấm đá (BartiloPlates), hãy tự giải đố này" end
			for i = 1, 8 do
				local p = plates:FindFirstChild("Plate" .. i)
				local h = M.hrp()
				if not (s3alive(gen) and p and h) then break end
				h.CFrame = p.CFrame + Vector3.new(0, 3, 0)
				if firetouchinterest then pcall(firetouchinterest, h, p, 0); pcall(firetouchinterest, h, p, 1) end
				task.wait(0.8)
			end
			task.wait(2)
			local o, b = s3call("BartiloQuestProgress", "Bartilo")
			if o and b == 2 then return false, "Giải đố chưa được, hãy tự đạp các tấm đá rồi bật lại" end
			return true
		end

		local okU, unlocks = s3call("GetUnlockables")
		if not okU or type(unlocks) ~= "table" then return false, "Không đọc được GetUnlockables" end
		if not unlocks.FlamingoAccess then
			-- bay tới Trevor rồi đứng chờ bạn tự đưa trái; đưa xong auto làm tiếp
			local npc
			for _, root in ipairs({ workspace, game:GetService("ReplicatedStorage") }) do
				local folder = root:FindFirstChild("NPCs")
				npc = folder and folder:FindFirstChild("Trevor")
				if npc then break end
			end
			if not npc then return false, "Không tìm thấy Trevor, hãy tự tới Mansion đưa trái rồi bật lại" end
			if not s3fly(npc:GetPivot().Position + Vector3.new(0, 3, 0), gen) then s3log("chưa tới được Trevor"); return true end
			s3log("đã tới Trevor, chờ đưa trái")
			if M._ui then M._ui.notify("Đưa Trevor 1 trái từ 1.000.000 Beli, auto sẽ làm tiếp", 10) end
			while s3alive(gen) do
				task.wait(3)
				local o, u = s3call("GetUnlockables")
				if o and type(u) == "table" and u.FlamingoAccess then break end
			end
			return true
		end

		local okZ, z = s3call("ZQuestProgress", "Check")
		s3log("ZQuestProgress =", tostring(z))
		if not okZ then return false, "Không đọc được ZQuestProgress" end
		if z == 1 then
			local o, res = s3call("TravelZou")
			s3log("TravelZou", tostring(o), tostring(res))
			return false, "Đã xong nhiệm vụ, đang sang Sea 3"
		elseif z == 0 then   -- đã hạ Don Swan: gặp King Red Head rồi đánh rip_indra
			if not farm.nearestMob("rip_indra") then
				if not s3fly(COLOSSEUM, gen) then return true end
				local o, res = s3call("ZQuestProgress", "Begin")
				s3log("ZQuestProgress Begin", tostring(o), tostring(res))
				task.wait(5)
			end
			s3kill("rip_indra", Vector3.new(-26952.3, 21.5, 329.4), gen, function()
				local o, v = s3call("ZQuestProgress", "Check"); return o and v == 1
			end)
		else
			s3kill("Don Swan", Vector3.new(2293.7, 12.5, 663.1), gen, function()
				local o, v = s3call("ZQuestProgress", "Check"); return o and (v == 0 or v == 1)
			end)
		end
		return true
	end

	function M.setAutoThirdSea(on)
		M._sea3On = on and true or false
		M._sea3Gen = (M._sea3Gen or 0) + 1
		if not M._core then return end
		if not on then
			local farm = M._core.modules.farm
			if M._sea3Farm and farm then farm.setFarm(false); farm.selected, M._sea3Farm = M._sea3Old, false end
			M.abort()
			return
		end
		local gen = M._sea3Gen
		M._core.spawn(function()
			local function finish(msg)
				if M._sea3Gen ~= gen then return end
				if msg then s3log(msg); if M._ui then M._ui.notify(msg, 8) end end
				M._sea3On = false
				if M._sea3Toggle and M._sea3Toggle.Get() then M._sea3Toggle.Set(false) end
			end
			local lv = playerLevel()
			if lv < M.thirdSea.level then
				finish(("Auto Sea 3: cần level %d (bạn đang %d)"):format(M.thirdSea.level, lv))
				return
			end
			local farm = M._core.modules.farm
			local info = M._core.modules.info
			if info and info.sea and info.sea ~= "Sea2" then finish("Auto Sea 3: hãy đứng ở Sea 2"); return end
			if farm._nearestOn then farm.setNearestFarm(false) end
			if farm._bossOn then farm.setBossFarm(false) end
			while s3alive(gen) do
				local ok, go, msg = pcall(s3step, gen)
				if not ok then s3log("lỗi:", tostring(go)); task.wait(3)
				elseif not go then finish(msg); return end
				task.wait(2)
			end
		end)
	end

	function M.stop() M._plrGen = (M._plrGen or 0) + 1; M._destGen = (M._destGen or 0) + 1; M._destOwner = nil; M.abort(); M._seaOn, M._sea3On = false, false end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI

		-- During a tween: zero velocity + noclip. Never Anchor the char — BF then rejects every hit.
		Core.track(RunService.Heartbeat:Connect(function()
			if M._tween then
				local ch = LP.Character
				local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
				if hrp then hrp.AssemblyLinearVelocity = Vector3.zero end
				if ch then
					for _, part in ipairs(ch:GetDescendants()) do
						if part:IsA("BasePart") and part.CanCollide then part.CanCollide = false end
					end
				end
			end
		end))

		-- ===== Walk on water (always on) =====
		-- Our own invisible platform under the character; the game's parts are left untouched.
		local SEA_TOP = 0 -- height of the platform's top; raise if you sink, lower if you float
		local pad
		local last -- position on the previous frame
		local function dropPad() if pad then pad:Destroy(); pad = nil end end
		Core.track(RunService.Heartbeat:Connect(function()
			local hrp = M.hrp()
			if not hrp then return end
			local pos = hrp.Position
			-- crossed the surface from above since the last frame (a skill dash): put the character back on top.
			-- Not during our own fly, and not for long jumps such as portals.
			if last and not M._tween and last.Y >= SEA_TOP and pos.Y < SEA_TOP
				and Vector3.new(pos.X - last.X, 0, pos.Z - last.Z).Magnitude < 300 then
				hrp.CFrame = hrp.CFrame + Vector3.new(0, SEA_TOP + 4 - pos.Y, 0)
				local v = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(v.X, 0, v.Z)
				pos = hrp.Position
			end
			last = pos
			-- removed only well below the sea (underwater areas), so a small dip does not lose it
			if pos.Y < SEA_TOP - 10 then dropPad(); return end
			if not (pad and pad.Parent) then
				pad = Instance.new("Part")
				pad.Name = "BF_WaterWalk"
				pad.Anchored, pad.CanCollide, pad.CanTouch, pad.CanQuery = true, true, false, false
				pad.Transparency, pad.CastShadow = 1, false
				pad.Size = Vector3.new(2048, 2, 2048) -- largest a part can be
				pad.CFrame = CFrame.new(pos.X, SEA_TOP - 1, pos.Z)
				pad.Parent = workspace
			end
			-- re-centre only after moving far, so dashes and lag cannot outrun it
			if math.abs(pos.X - pad.Position.X) > 500 or math.abs(pos.Z - pad.Position.Z) > 500 then
				pad.CFrame = CFrame.new(pos.X, SEA_TOP - 1, pos.Z)
			end
		end))
		Core.onCleanup(dropPad)

		local page = UI.page("Teleport")
		UI.slider(page, "Far flight speed %", "Flights over 5000 studs go at this % of the speed (lower = fewer pull-backs)", 50, 100, M.config.farPct, function(v) M.config.farPct = v end)
		UI.slider(page, "Far flight from (studs)", "Distance from which the slower speed applies", 2000, 15000, M.config.farDist, function(v) M.config.farDist = v end)

		UI.button(UI.page("Info"), "Notify current position", "Show and log your coordinates", function()
			local hrp = M.hrp()
			if not hrp then UI.notify("No character"); return end
			local p = hrp.Position
			UI.notify(("X %.1f   Y %.1f   Z %.1f"):format(p.X, p.Y, p.Z))
			Core.info("pos", ("%.1f, %.1f, %.1f"):format(p.X, p.Y, p.Z))
		end)

		UI.button(page, "Set Spawn Here", "Set your respawn point to this location", function()
			local c = commF()
			if not c then UI.notify("Remote missing"); return end
			local ok, res = pcall(function() return c:InvokeServer("SetSpawnPoint") end)
			local done = ok and res ~= 0 and res ~= nil
			UI.notify(done and "Spawn point set here" or "Set spawn failed (too far from a spawn?)")
			Core.info("SetSpawnPoint", "ok=" .. tostring(ok), tostring(res))
		end)

		-- ===== Fly to a player (tween) =====
		UI.section(page, "PLAYERS")
		local function playerNames()
			local list = {}
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= LP and p.Parent == Players then list[#list + 1] = p.Name end
			end
			table.sort(list, function(a, b) return a:lower() < b:lower() end)
			return list
		end
		local playerDD = UI.dropdown(page, "Target player", "Player to fly to (list updates when people join / leave)", playerNames(), function(_) end)
		UI._controls["Teleport/Target player"] = nil   -- a player name is never restored from a saved config
		local function refreshPlayers() playerDD.SetOptions(playerNames()) end
		Core.track(Players.PlayerAdded:Connect(function() task.delay(0.3, refreshPlayers) end))
		Core.track(Players.PlayerRemoving:Connect(function() task.delay(0.3, refreshPlayers) end))
		UI.button(page, "Refresh player list", "Reload the players currently in this server", function()
			refreshPlayers()
			UI.notify(#playerNames() .. " other player(s) in the server")
		end)
		UI.button(page, "Fly to player", "Tween-fly to the selected player; re-aims while they move (speed = Teleport speed)", function()
			local name = playerDD.Get()
			if not name then UI.notify("No player selected"); return end
			local ok, msg = M.flyToPlayer(name)
			if not ok then UI.notify(msg) end
		end)
		UI.button(page, "Stop flying", "Cancel the current flight", function() M.stopFlyPlayer() end)

		-- ===== Fly-to switches =====
		-- ON starts the flight, OFF cancels it; the switch turns itself off on arrival. Only one is ON at a time.
		-- The destination always comes from the coordinate lists at the top of this module (M.islands, M.bosses, ...).
		M._destGen = 0
		local destToggles = {}
		local function destToggle(pg, title, desc, getTarget)
			local tg
			tg = UI.toggle(pg, title, desc, false, function(on)
				if not tg then return end
				if not on then
					if M._destOwner == tg then M._destOwner = nil; M._destGen = M._destGen + 1; M.abort() end
					return
				end
				M._destOwner = tg
				for _, o in ipairs(destToggles) do if o ~= tg and o.Get() then o.Set(false) end end
				M._destGen = M._destGen + 1
				local gen = M._destGen
				local target = getTarget()
				if not target then
					M._destOwner = nil
					UI.notify("Nothing selected")
					task.defer(function() tg.Set(false) end)
					return
				end
				M.stopFlyPlayer()   -- also ends a running player-follow flight
				M._destOwner = tg
				Core.spawn(function()
					local t0, reason = os.clock(), nil
					while M._destGen == gen do
						local h = M.hrp()
						if h then
							if (h.Position - target).Magnitude < 15 then reason = "Arrived"; break end
							M.go(target)
						end
						if os.clock() - t0 > 1200 then reason = "Flight stopped: took too long"; break end
						task.wait(0.25)
					end
					if M._destGen == gen then
						M._destOwner = nil
						M.cancel()
						if reason then UI.notify(reason) end
						tg.Set(false)
					end
				end)
			end)
			UI._controls[pg.Name .. "/" .. title] = nil   -- a flight is never restored from a saved config
			destToggles[#destToggles + 1] = tg
			return tg
		end

		local groups = {}
		local function goList(sea, section, label, hint, list)
			local g = groups[sea]; if not g then g = {}; groups[sea] = g end
			g[#g + 1] = UI.section(page, section)
			local names = {}
			for _, e in ipairs(list) do names[#names + 1] = e.name end
			local dd = UI.dropdown(page, label, hint, names, function(_) end)
			g[#g + 1] = dd.frame
			local tg = destToggle(page, "Fly to " .. label:lower(), hint .. " - switch off to cancel", function()
				for _, e in ipairs(list) do
					if e.name == dd.Get() then return e.pos + Vector3.new(0, 5, 0) end
				end
			end)
			g[#g + 1] = tg.frame
		end
		goList("Sea1", "ISLANDS", "Island", "Fly to an island", M.islands)
		goList("Sea1", "BOSSES", "Boss", "Fly to a boss", M.bosses)
		goList("Sea2", "ISLANDS", "Island 2", "Fly to an island", M.islands2)
		goList("Sea2", "BOSSES", "Boss 2", "Fly to a boss", M.bosses2)
		goList("Sea3", "ISLANDS", "Island 3", "Fly to an island", M.islands3)
		goList("Sea3", "BOSSES", "Boss 3", "Fly to a boss", M.bosses3)

		UI.onSea(function(sea)
			for s, g in pairs(groups) do
				for _, fr in ipairs(g) do fr.Visible = (s == sea) end
			end
		end)

		UI.section(page, "WAYPOINTS")
		local function addBtn(w) destToggle(page, "Go: " .. w.name, "Saved waypoint - switch off to cancel", function() return w.pos end) end
		for _, w in ipairs(M.waypoints) do addBtn(w) end
		local nameBox = UI.textbox(page, "New waypoint name...")
		UI.button(page, "Save current position", "Store your position as a waypoint", function()
			local hrp = M.hrp()
			if not hrp then UI.notify("No character"); return end
			local name = (nameBox.Text ~= "" and nameBox.Text) or ("WP " .. (#M.waypoints + 1))
			local w = { name = name, pos = hrp.Position }
			M.waypoints[#M.waypoints + 1] = w
			addBtn(w); nameBox.Text = ""
			UI.notify("Saved: " .. name)
		end)

		local seaPage = UI.page("Sea")
		if seaPage then
			UI.section(seaPage, "SECOND SEA")
			M._seaToggle = UI.toggle(seaPage, "Auto Second Sea",
				"Fly to the Experienced Captain and sail to Sea 2 (requires Lv 700)", false,
				function(s) M.setAutoSecondSea(s) end)
			destToggle(seaPage, "Fly to Experienced Captain", "Fly to the Sea 2 ferry NPC - switch off to cancel", function()
				return M.secondSea.captain + Vector3.new(0, 4, 0)
			end)
			UI.section(seaPage, "THIRD SEA")
			M._sea3Toggle = UI.toggle(seaPage, "Auto Third Sea",
				"Tự làm chuỗi nhiệm vụ rồi sang Sea 3 (Lv 1500)", false,
				function(s) M.setAutoThirdSea(s) end)
			UI.button(seaPage, "Copy Sea 3 log", "Gửi log khi bị kẹt", function()
				local out = {}
				for _, e in ipairs(Core.logs) do
					if e.msg:find("[sea3]", 1, true) then out[#out + 1] = ("%.1f %s"):format(e.t, e.msg) end
				end
				if setclipboard then setclipboard(table.concat(out, "\n")); UI.notify("Đã copy " .. #out .. " dòng")
				else UI.notify("Executor không có setclipboard") end
			end)
		end

		Core.register("teleport", M)
		return M
	end

	return M
end

local function createCombat()
	-- Combat: auto-attack, kill aura, aimbot, bounty hunt.
	-- Hits = RegisterAttack + RegisterHit, both need a server-validated hitId (see installCapture).
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local VIM = game:GetService("VirtualInputManager")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = {
		range = 300, delay = 0.02,
		targetPlayers = false, playerRange = 60,
		fast = true,
		auraRange = 60, losCheck = true,
		aimSmooth = 0.15,
		clickInterval = 0.25,
		keys = { Z = true, X = true, C = false, V = false, F = false },
		followDist = 6, attack1v1 = false,
		spectate = false, aim = false,
	}
	M.lastHitId = nil
	M._combo, M._hooked = 0, false
	M._mobAuto, M._playerAuto, M._aura, M._autoClick, M._follow = false, false, false, false, false
	M._wasSpectate = false

	M.bounty = {
		noFriends = true, noCup = true,
		safePct = 20,
		invisKen = false,
		chatKill = false, chatMsg = "gg",
		maxTime = 20,
		team = "Both",
		method = "Nearest",
	}
	M._bountyOn, M._noStunOn = false, false
	M._bountySkip = {}

	local function net()
		local mods = RS:FindFirstChild("Modules")
		local n = mods and mods:FindFirstChild("Net")
		if not n then return end
		return n:FindFirstChild("RE/RegisterAttack"), n:FindFirstChild("RE/RegisterHit")
	end
	local function effDelay() return 0.02 end

	function M.hrp() local ch = LP and LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end

	local function isFishingRod(t)
		if not t then return false end
		local tip = t.ToolTip
		return (tip and (tostring(tip):find("Fishing") or tostring(tip):find("Rod"))) or t.Name:find("Rod") ~= nil
	end
	-- A fishing rod hijacks the RegisterAttack hook, so hits never land: unequip it before attacking.
	local function ensureNotRod()
		local ch = LP.Character
		local eq = ch and ch:FindFirstChildOfClass("Tool")
		if eq and isFishingRod(eq) then
			local hum = ch:FindFirstChildOfClass("Humanoid")
			if hum then pcall(function() hum:UnequipTools() end) end
		end
	end

	local function losClear(fromPos, part, ignore)
		local p = RaycastParams.new()
		p.FilterType = Enum.RaycastFilterType.Exclude
		p.FilterDescendantsInstances = { LP.Character, ignore }
		return workspace:Raycast(fromPos, part.Position - fromPos, p) == nil
	end

	-- Steal a valid hitId from the game's own RegisterHit call. A forged id is rejected on fresh
	-- accounts, so we hook __namecall and read the real one the client sends.
	function M.installCapture()
		if M._hooked then return end
		if not (hookmetamethod and getnamecallmethod and checkcaller and newcclosure) then
			if M._core then M._core.warn("no hook API: hitId capture unavailable") end
			return
		end
		local _, RegisterHit = net()
		M._capturing = true
		local old
		old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
			if M._capturing and not checkcaller() and getnamecallmethod() == "FireServer" and self == RegisterHit then
				local a = table.pack(...)
				if a[4] ~= nil then M.lastHitId = a[4]
				elseif a.n == 1 and type(a[1]) == "string" then M.lastHitId = a[1] end
			end
			return old(self, ...)
		end))
		M._hooked = true
	end

	local function isRaidChip(t) return t.Name:find("Microchip") ~= nil end
	local function reequipWeapon()
		local ch = LP.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		local tool = ch:FindFirstChildOfClass("Tool")
		if tool and (isFishingRod(tool) or isRaidChip(tool)) then tool = nil end
		if not tool then
			local bp = LP:FindFirstChild("Backpack")
			if bp then for _, t in ipairs(bp:GetChildren()) do
				if t:IsA("Tool") and not isFishingRod(t) and not isRaidChip(t) then tool = t; break end
			end end
		end
		if tool then
			pcall(function() hum:UnequipTools() end)
			task.wait(0.15)
			pcall(function() hum:EquipTool(tool) end)
		end
	end
	function M.setupHitId()
		M.installCapture()
		task.spawn(function()
			ensureNotRod()
			reequipWeapon()
			task.wait(0.5)
			if M.lastHitId then
				if M._core then M._core.info("hitId captured", tostring(M.lastHitId)) end
				return
			end
			local _, RegisterHit = net()
			if RegisterHit then
				local id = tostring(LP.UserId):sub(2, 4) .. tostring(coroutine.running()):sub(11, 15)
				pcall(function() RegisterHit:FireServer(id) end)
				M.lastHitId = id
				if M._core then M._core.warn("hitId fallback generated", tostring(id)) end
			end
		end)
	end

	function M.nearest(range)
		local hrp, folder = M.hrp(), workspace:FindFirstChild("Enemies")
		if not hrp or not folder then return end
		local best, bestD
		for _, e in ipairs(folder:GetChildren()) do
			local hum = e:FindFirstChildOfClass("Humanoid")
			local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
			if hum and hum.Health > 0 and part then
				local d = (part.Position - hrp.Position).Magnitude
				if d <= range and (not bestD or d < bestD) then best, bestD = e, d end
			end
		end
		return best
	end

	function M.nearestAny(range)
		local h = M.hrp(); if not h then return end
		local best, bestD
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("Humanoid") and d.Health > 0 then
				local model = d.Parent
				if model and model ~= LP.Character and not Players:GetPlayerFromCharacter(model) then
					local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
					if part then
						local dd = (part.Position - h.Position).Magnitude
						if dd <= (range or 1e9) and (not bestD or dd < bestD) then best, bestD = model, dd end
					end
				end
			end
		end
		return best
	end

	function M.nearestPlayer(range)
		local h = M.hrp()
		if not h then return end
		local best, bestD
		for _, p in ipairs(Players:GetPlayers()) do
			local ch = p ~= LP and p.Character
			local ph = ch and ch:FindFirstChild("HumanoidRootPart")
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if ph and hum and hum.Health > 0 then
				local d = (ph.Position - h.Position).Magnitude
				if (not range or d <= range) and (not bestD or d < bestD) then best, bestD = ch, d end
			end
		end
		return best
	end
	function M.attackOnce(enemy)
		ensureNotRod()
		local RegisterAttack, RegisterHit = net()
		if not (RegisterAttack and RegisterHit and enemy) then return end
		local part = enemy:FindFirstChild("HumanoidRootPart") or enemy.PrimaryPart
			or enemy:FindFirstChildWhichIsA("BasePart")
		if not part then return end
		M._combo = (M._combo % 4) + 1
		RegisterAttack:FireServer(0.4, M._combo)
		RegisterHit:FireServer(part, {}, nil, M.lastHitId)   -- 4th arg = captured hitId; without it the hit is ignored
	end

	function M.attackMany(list)
		ensureNotRod()
		local RegisterAttack, RegisterHit = net()
		if not (RegisterAttack and RegisterHit) or #list == 0 then return end
		M._combo = (M._combo % 4) + 1
		RegisterAttack:FireServer(0.4, M._combo)
		for _, e in ipairs(list) do
			local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
			if part then RegisterHit:FireServer(part, {}, nil, M.lastHitId) end
		end
	end

	-- ===== vòng đánh riêng =====
	-- Farm / boss chỉ quyết định ĐÁNH AI (M.fire(group, solo)); vòng này gửi đòn theo nhịp riêng (Heartbeat),
	-- không phụ thuộc tốc độ vòng bay / gom quái. Danh sách quá 0.5 s không được làm mới thì vòng tự dừng.
	local FIRE_DELAY = 0.01   -- seconds between rounds of ONE lane (a lane sends at most one round per frame)
	-- one independent loop per signal; remove entries here if the game kicks you
	local FIRE_LANES = { "Heartbeat", "Stepped", "RenderStepped" }
	M._fire, M._fireN, M._lastFireErr = nil, 0, 0
	local function liveList(list)
		if not list then return nil end
		local out = {}
		for _, e in ipairs(list) do
			local hum = e.Parent and e:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then out[#out + 1] = e end
		end
		return out
	end
	local function fireNow(group, solo)
		M._fireN = M._fireN + 1
		local g, sl = liveList(group), liveList(solo)
		if sl and #sl > 0 and M._fireN % 3 == 0 then
			M.attackOnce(sl[(math.floor(M._fireN / 3) % #sl) + 1])
		elseif g and #g > 0 then
			M.attackMany(g)
		end
	end
	function M.clearFire() M._fire = nil end
	local function laneStep(lane)
		local f = M._fire
		local now = os.clock()
		if not f or now - f.at > f.ttl or now < (lane.nextAt or 0) then return end
		lane.nextAt = now + FIRE_DELAY
		local ok, err = pcall(fireNow, f.group, f.solo)
		if not ok and now - M._lastFireErr > 5 then
			M._lastFireErr = now
			M._core.warn("attack loop", tostring(err))
		end
	end
	function M.fire(group, solo, ttl)
		fireNow(group, solo)   -- the farm tick hits once ...
		if not M._core then return end
		M._fire = { group = group, solo = solo, at = os.clock(), ttl = ttl or 0.5 }
		if M._fastConns then return end
		-- ... and the lanes keep hitting the same targets between ticks
		M._fastConns = {}
		for i, signal in ipairs(FIRE_LANES) do
			local lane = {}
			M._fastConns[i] = M._core.track(RunService[signal]:Connect(function() laneStep(lane) end))
		end
	end

	function M.playersInRange(range)
		local h, list = M.hrp(), {}
		if not h then return list end
		for _, p in ipairs(Players:GetPlayers()) do
			local ch = p ~= LP and p.Character
			local ph = ch and ch:FindFirstChild("HumanoidRootPart")
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if ph and hum and hum.Health > 0 and (ph.Position - h.Position).Magnitude <= range then
				list[#list + 1] = ch
			end
		end
		return list
	end
	function M.attackPlayersInRange(range)
		for _, ch in ipairs(M.playersInRange(range)) do M.attackOnce(ch) end
	end

	function M.setMobAuto(on)
		M._mobAuto = on and true or false
		M._mobGen = (M._mobGen or 0) + 1   -- every on/off supersedes older loops (no double attack loops)
		local gen = M._mobGen
		if M._mobAuto and M._core then
			M._core.spawn(function()
				while M._mobAuto and M._mobGen == gen do
					M.attackOnce(M.nearest(M.config.range))
					task.wait(effDelay())
				end
			end)
		end
	end

	function M.setPlayerAuto(on)
		M._playerAuto = on and true or false
		if M._playerAuto and M._core then
			M._core.spawn(function()
				while M._playerAuto do
					M.attackPlayersInRange(M.config.playerRange)
					task.wait(effDelay())
				end
			end)
		end
	end

	function M.setAura(on)
		M._aura = on and true or false
		if M._aura and M._core then
			M._core.spawn(function()
				while M._aura do
					local h, folder = M.hrp(), workspace:FindFirstChild("Enemies")
					if h and folder then
						local list = {}
						for _, e in ipairs(folder:GetChildren()) do
							local hum = e:FindFirstChildOfClass("Humanoid")
							local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
							if hum and hum.Health > 0 and part and (part.Position - h.Position).Magnitude <= M.config.auraRange then
								if not M.config.losCheck or losClear(h.Position, part, e) then list[#list + 1] = e end
							end
						end
						M.attackMany(list)
					end
					if M.config.targetPlayers then M.attackPlayersInRange(M.config.auraRange) end
					task.wait(effDelay())
				end
			end)
		end
	end

	function M.pressKey(name)
		local kc = Enum.KeyCode[name]
		if not kc then return end
		pcall(function()
			VIM:SendKeyEvent(true, kc, false, game)
			task.wait(0.03)
			VIM:SendKeyEvent(false, kc, false, game)
		end)
	end
	function M.setAutoClick(on)
		M._autoClick = on and true or false
		if M._autoClick and M._core then
			M._core.spawn(function()
				while M._autoClick do
					for k, enabled in pairs(M.config.keys) do
						if not M._autoClick then break end
						if enabled then M.pressKey(k) end
					end
					task.wait(M.config.clickInterval)
				end
			end)
		end
	end

	function M.setFollow(on)
		M._follow = on and true or false
		if M._follow and M._core then
			M._core.spawn(function()
				while M._follow do
					local tp = M._core.modules.teleport
					local ch = M.nearestPlayer()
					local ph = ch and ch:FindFirstChild("HumanoidRootPart")
					if tp and ph then tp.go(ph.Position + ph.CFrame.LookVector * -M.config.followDist) end
					if M.config.attack1v1 and ch then M.attackOnce(ch) end
					task.wait(0.3)
				end
			end)
		end
	end
	local function myHealthPct()
		local ch = LP.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and hum.MaxHealth > 0 then return hum.Health / hum.MaxHealth * 100 end
		return 100
	end
	local function holdingCup(ch)
		for _, t in ipairs(ch:GetChildren()) do if t:IsA("Tool") and t.Name == "Cup" then return true end end
		return false
	end
	local function bountyValid(p)
		if p == LP then return false end
		local ch = p.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local ph = ch and ch:FindFirstChild("HumanoidRootPart")
		if not (hum and ph and hum.Health > 0) then return false end
		if M.bounty.noFriends then
			local ok, f = pcall(function() return LP:IsFriendsWith(p.UserId) end)
			if ok and f then return false end
		end
		if M.bounty.noCup and holdingCup(ch) then return false end
		if M.bounty.team ~= "Both" and p.Team and p.Team.Name:lower():find(M.bounty.team:lower()) == nil then return false end
		local sk = M._bountySkip[p.UserId]
		if sk and sk > os.clock() then return false end
		return true
	end
	local function pickBounty()
		local h = M.hrp(); if not h then return end
		local best, bestScore
		for _, p in ipairs(Players:GetPlayers()) do
			if bountyValid(p) then
				local ch = p.Character
				local ph, hum = ch:FindFirstChild("HumanoidRootPart"), ch:FindFirstChildOfClass("Humanoid")
				local score = (M.bounty.method == "Lowest HP") and hum.Health or (ph.Position - h.Position).Magnitude
				if not bestScore or score < bestScore then best, bestScore = p, score end
			end
		end
		return best
	end
	function M.chat(msg)
		pcall(function()
			local TCS = game:GetService("TextChatService")
			if TCS.ChatVersion == Enum.ChatVersion.TextChatService then
				TCS.TextChannels.RBXGeneral:SendAsync(msg)
			else
				RS.DefaultChatSystemChatEvents.SayMessageRequest:FireServer(msg, "All")
			end
		end)
	end
	function M.setNoStun(on)
		M._noStunOn = on and true or false
		if M._noStunOn and M._core then
			M._core.spawn(function()
				while M._noStunOn do
					local ch = LP.Character
					local hum = ch and ch:FindFirstChildOfClass("Humanoid")
					if ch and hum then
						if hum.PlatformStand then hum.PlatformStand = false end
						for _, a in ipairs({ "Stun", "Stunned" }) do
							if ch:GetAttribute(a) then ch:SetAttribute(a, false) end
						end
					end
					task.wait(0.1)
				end
			end)
		end
	end
	function M.setBounty(on)
		M._bountyOn = on and true or false
		if not (M._bountyOn and M._core) then return end
		M._core.spawn(function()
			local tp = M._core.modules.teleport
			while M._bountyOn do
				if myHealthPct() < M.bounty.safePct then
					local h = M.hrp()
					if tp and h then tp.go(h.Position + Vector3.new(0, 220, 0)) end
					if M._ui then M._ui.notify("Safe zone: low HP, retreating") end
					task.wait(1.2)
				else
					local target = pickBounty()
					if not target then task.wait(0.5) else
						local start = os.clock()
						while M._bountyOn and (os.clock() - start) < M.bounty.maxTime do
							if myHealthPct() < M.bounty.safePct then break end
							local ch = target.Character
							local hum = ch and ch:FindFirstChildOfClass("Humanoid")
							local ph = ch and ch:FindFirstChild("HumanoidRootPart")
							if not (ch and hum and ph and hum.Health > 0) then
								if M.bounty.chatKill then M.chat(M.bounty.chatMsg) end
								break
							end
							local off = M.config.followDist
							local dest = ph.Position + ph.CFrame.LookVector * -off + Vector3.new(0, M.bounty.invisKen and 4 or 0, 0)
							if tp then tp.go(dest) end
							M.attackOnce(ch)
							task.wait(effDelay())
						end
						if os.clock() - start >= M.bounty.maxTime then M._bountySkip[target.UserId] = os.clock() + 8 end
					end
				end
			end
		end)
	end

	function M.stop()
		M._mobAuto, M._playerAuto, M._aura, M._autoClick, M._follow, M._capturing = false, false, false, false, false, false
		M._bountyOn, M._noStunOn = false, false
		M.config.aim, M.config.spectate = false, false
		local cam = workspace.CurrentCamera
		local myHum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
		if cam and myHum then cam.CameraSubject = myHum end
	end

	function M.init(Core, UI)
		M._core = Core
		M.installCapture()

		Core.track(RunService.RenderStepped:Connect(function()
			local cam = workspace.CurrentCamera
			if not cam then return end
			if M.config.aim then
				local ch = M.nearestPlayer()
				local ph = ch and ch:FindFirstChild("HumanoidRootPart")
				if ph then
					cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, ph.Position), M.config.aimSmooth)
				end
			end
			if M.config.spectate then
				local ch = M.nearestPlayer()
				local hum = ch and ch:FindFirstChildOfClass("Humanoid")
				if hum then cam.CameraSubject = hum; M._wasSpectate = true end
			elseif M._wasSpectate then
				local myHum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
				if myHum then cam.CameraSubject = myHum end
				M._wasSpectate = false
			end
		end))

		local page = UI.page("PVP")
		UI.toggle(page, "Auto attack players", "Attack the nearby players", false, function(s) M.setPlayerAuto(s) end)
		UI.slider(page, "Player range", "Player detection radius", 10, 200, M.config.playerRange, function(v) M.config.playerRange = v end)
		UI.toggle(page, "Attack players while farming", "Hit nearby players during auto-farm too", M.config.targetPlayers, function(s) M.config.targetPlayers = s end)


		UI.section(page, "KILL AURA")
		UI.toggle(page, "Kill aura", "Hit everything in range (mobs + players)", false, function(s) M.setAura(s) end)
		UI.slider(page, "Aura range", "Radius", 10, 200, M.config.auraRange, function(v) M.config.auraRange = v end)
		UI.toggle(page, "Line of sight", "Only hit visible targets", M.config.losCheck, function(s) M.config.losCheck = s end)


		UI.section(page, "AIMBOT")
		UI.toggle(page, "Aimbot", "Lock camera on the nearest player", false, function(s) M.config.aim = s end)
		UI.slider(page, "Smoothness", "Lower = smoother", 3, 100, math.floor(M.config.aimSmooth * 100), function(v) M.config.aimSmooth = v / 100 end)

		local page = UI.page("Skill")
		UI.section(page, "AUTO SKILLS")
		UI.toggle(page, "Auto skills", "Auto-press the skill keys", false, function(s) M.setAutoClick(s) end)
		for _, k in ipairs({ "Z", "X", "C", "V", "F" }) do
			UI.toggle(page, "Key " .. k, "Include " .. k .. " in the rotation", M.config.keys[k], function(s) M.config.keys[k] = s end)
		end
		UI.slider(page, "Skill interval (ms)", "Delay between key series", 100, 1000, math.floor(M.config.clickInterval * 1000), function(v) M.config.clickInterval = v / 1000 end)

		local page = UI.page("PVP")
		UI.section(page, "PLAYERS")
		UI.toggle(page, "Follow nearest", "Teleport onto the nearest player", false, function(s) M.setFollow(s) end)
		UI.toggle(page, "1v1 (attack target)", "Attack the followed player", false, function(s) M.config.attack1v1 = s end)
		UI.toggle(page, "Spectate nearest", "Camera on the nearest player", false, function(s) M.config.spectate = s end)
		UI.button(page, "Show captured hit id", "hitId from your last real M1", function()
			UI.notify(M.lastHitId and ("hitId: " .. tostring(M.lastHitId)) or "No hitId yet — do one real M1")
		end)

		local page = UI.page("Bounty")
		UI.section(page, "AUTO BOUNTY V4")
		UI.toggle(page, "Auto Bounty", "Hunt players (fly to target, attack, guards)", false, function(s) M.setBounty(s) end)
		UI.dropdown(page, "Target team", "Which team to hunt", { "Both", "Pirates", "Marines" }, function(s) M.bounty.team = s end)
		UI.dropdown(page, "Farm method", "How to pick the target", { "Nearest", "Lowest HP" }, function(s) M.bounty.method = s end)
		UI.toggle(page, "Don't attack friends", "Skip your Roblox friends", M.bounty.noFriends, function(s) M.bounty.noFriends = s end)
		UI.toggle(page, "Don't attack Cup holders", "Skip players holding a Cup (truce)", M.bounty.noCup, function(s) M.bounty.noCup = s end)
		UI.toggle(page, "No stun", "Counter stun (PlatformStand / stun attributes)", false, function(s) M.setNoStun(s) end)
		UI.toggle(page, "Invisible from Ken", "Best-effort: strike from behind/above", M.bounty.invisKen, function(s) M.bounty.invisKen = s end)
		UI.toggle(page, "Chat after kill", "Send a message when a target dies", M.bounty.chatKill, function(s) M.bounty.chatKill = s end)
		UI.textbox(page, "Kill message (default: gg)", function(t) M.bounty.chatMsg = (t ~= "" and t) or "gg" end)
		UI.slider(page, "Safe zone HP %", "Retreat below this health", 0, 100, M.bounty.safePct, function(v) M.bounty.safePct = v end)
		UI.slider(page, "Max time on target (s)", "Switch after this many seconds", 5, 60, M.bounty.maxTime, function(v) M.bounty.maxTime = v end)

		Core.register("combat", M)
		return M
	end

	return M
end
local function createFarm()
	-- Farm: level auto-farm. Flies to the quest mob's spawn (not just the nearest enemy) and
	-- attacks through Combat. Mob/quest lists are per-sea (currentList picks by the detected sea).
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = {
		questInterval = 5, attackInterval = 0.02, heightOffset = 40,
		hoverRange = 300,
		bring = true, bringRange = 300,   -- bringRange: only mobs within this many studs of the anchor get pulled/hit
		equip = true, equipType = "Melee",
		simRadius = true,    -- raise SimulationRadius so nearby mobs are simulated by our client (server then sees where we put them)
		ownOnly = true,      -- bring/hit only mobs we are the network owner of (needs isnetworkowner)
		freezeMobs = true,   -- pulled mobs: WalkSpeed 0 + zero spin, so they cannot walk off between two pulls
		anchorCenter = true, -- bring anchor = centre of the farm spot (M.spawns), not the nearest mob
		waitHeight = 40,     -- studs above the spawn centre where we hover while waiting for the next wave (idle)
		centerRange = 300,   -- with a centre anchor: only mobs within this many studs of the centre get pulled/hit
		stat = "Melee", statAmount = 1,
	}
	M._mobName = nil
	M._anchor, M._collecting = nil, false
	M._fruitSkip = setmetatable({}, { __mode = "k" })
	M._fruitTries = setmetatable({}, { __mode = "k" })
	M._decollided = setmetatable({}, { __mode = "k" })

	-- ===== Network ownership / sync =====
	-- The server only sees a mob where we put it if our client simulates it (we are its network owner).
	M._pulledAt = setmetatable({}, { __mode = "k" })   -- mob -> os.clock() when it was first pulled to the anchor
	M._own, M._oth = 0, 0                               -- mobs near the anchor we own / do not own (updated every frame)
	M._noOwnSince, M._fallbackLogged, M._simAt, M._syncLogAt = nil, false, 0, 0

	function M.boostSim()
		if not M.config.simRadius then return end
		local now = os.clock()
		if now - M._simAt < 1.5 then return end   -- the server may reset it, so re-apply periodically
		M._simAt = now
		if sethiddenproperty then
			pcall(sethiddenproperty, LP, "SimulationRadius", 1e9)
			pcall(sethiddenproperty, LP, "MaximumSimulationRadius", 1e9)
		end
		if setsimulationradius then pcall(setsimulationradius, 1e9, 1e9) end
	end

	-- true / false when the executor can tell us, nil when it cannot (no isnetworkowner)
	function M.owns(part)
		if not (isnetworkowner and part) then return nil end
		local ok, r = pcall(isnetworkowner, part)
		if ok then return r and true or false end
		return nil
	end

	-- ===== Spawn-centre anchor =====
	M._anchorCenter, M._centerSkip, M._centerFlyAt, M._streamAt = nil, 0, nil, 0
	M._hold = nil   -- Vector3: while set (idle at an empty spawn) the character is pinned there every frame
	-- pull radius currently in force: small around the spawn centre, the normal Bring range otherwise
	function M.pullRange()
		if M.config.anchorCenter and M._anchor and M._anchorCenter and M._anchor == M._anchorCenter then
			return M.config.centerRange
		end
		return M.config.bringRange
	end
	-- ask the engine to load the map around a spot before we get there (no-op when streaming is off)
	function M.streamAround(pos)
		if not workspace.StreamingEnabled then return end
		if os.clock() - M._streamAt < 3 then return end
		M._streamAt = os.clock()
		task.spawn(function() pcall(function() LP:RequestStreamAroundAsync(pos) end) end)
	end

	M.stats = { "Melee", "Defense", "Sword", "Gun", "Blox Fruit" }

	M.sea1 = {
		{ id = "BanditQuest1",  tier = 1, level = 1,   mob = "Bandit",              label = "Bandit (Lv 1)" },
		{ id = "JungleQuest",   tier = 1, level = 10,  mob = "Monkey",              label = "Monkey (Lv 10)" },
		{ id = "JungleQuest",   tier = 2, level = 15,  mob = "Gorilla",             label = "Gorilla (Lv 15)" },
		{ id = "BuggyQuest1",   tier = 1, level = 30,  mob = "Pirate",              label = "Pirate (Lv 30)" },
		{ id = "BuggyQuest1",   tier = 2, level = 40,  mob = "Brute",               label = "Brute (Lv 40)" },
		{ id = "DesertQuest",   tier = 1, level = 60,  mob = "Desert Bandit",       label = "Desert Bandit (Lv 60)" },
		{ id = "DesertQuest",   tier = 2, level = 75,  mob = "Desert Officer",      label = "Desert Officer (Lv 75)" },
		{ id = "SnowQuest",     tier = 1, level = 90,  mob = "Snow Bandit",         label = "Snow Bandit (Lv 90)" },
		{ id = "SnowQuest",     tier = 2, level = 100, mob = "Snowman",             label = "Snowman (Lv 100)" },
		{ id = "MarineQuest2",  tier = 1, level = 120, mob = "Chief Petty Officer", label = "Chief Petty Officer (Lv 120)" },
		{ id = "MarineQuest2",  tier = 2, level = 130, mob = "Vice Admiral",        label = "Vice Admiral (Lv 130)" },
		{ id = "SkyQuest",      tier = 1, level = 150, mob = "Sky Bandit",          label = "Sky Bandit (Lv 150)" },
		{ id = "SkyQuest",      tier = 2, level = 175, mob = "Dark Master",         label = "Dark Master (Lv 175)" },
		{ id = "PrisonerQuest", tier = 1, level = 190, mob = "Prisoner",            label = "Prisoner (Lv 190)" },
		{ id = "PrisonerQuest", tier = 2, level = 210, mob = "Dangerous Prisoner",  label = "Dangerous Prisoner (Lv 210)" },
		{ id = "ColosseumQuest",tier = 1, level = 250, mob = "Toga Warrior",        label = "Toga Warrior (Lv 250)" },
		{ id = "ColosseumQuest",tier = 2, level = 275, mob = "Gladiator",           label = "Gladiator (Lv 275)" },
		{ id = "MagmaQuest",    tier = 1, level = 300, mob = "Military Soldier",    label = "Military Soldier (Lv 300)" },
		{ id = "MagmaQuest",    tier = 2, level = 325, mob = "Military Spy",        label = "Military Spy (Lv 325)" },
		{ id = "FishmanQuest",  tier = 1, level = 375, mob = "Fishman Warrior",     label = "Fishman Warrior (Lv 375)" },
		{ id = "FishmanQuest",  tier = 2, level = 400, mob = "Fishman Commando",    label = "Fishman Commando (Lv 400)" },
		{ id = "SkyExp1Quest",  tier = 1, level = 450, mob = "God's Guard",         label = "God's Guard (Lv 450)" },
		{ id = "SkyExp1Quest",  tier = 2, level = 475, mob = "Shanda",             label = "Shanda (Lv 475)" },
		{ id = "SkyExp2Quest",  tier = 1, level = 525, mob = "Royal Squad",        label = "Royal Squad (Lv 525)" },
		{ id = "SkyExp2Quest",  tier = 2, level = 550, mob = "Royal Soldier",      label = "Royal Soldier (Lv 550)" },
		{ id = "FountainQuest", tier = 1, level = 625, mob = "Galley Pirate",      label = "Galley Pirate (Lv 625)" },
		{ id = "FountainQuest", tier = 2, level = 650, mob = "Galley Captain",     label = "Galley Captain (Lv 650)" },
	}
	M.sea2 = {
		{ id = "Area1Quest",       tier = 1, level = 700,  mob = "Raider",             label = "Raider (Lv 700)" },
		{ id = "Area1Quest",       tier = 2, level = 725,  mob = "Mercenary",          label = "Mercenary (Lv 725)" },
		{ id = "Area2Quest",       tier = 1, level = 775,  mob = "Swan Pirate",        label = "Swan Pirate (Lv 775)" },
		{ id = "Area2Quest",       tier = 2, level = 800,  mob = "Factory Staff",      label = "Factory Staff (Lv 800)" },
		{ id = "MarineQuest3",     tier = 1, level = 875,  mob = "Marine Lieutenant",  label = "Marine Lieutenant (Lv 875)" },
		{ id = "MarineQuest3",     tier = 2, level = 900,  mob = "Marine Captain",     label = "Marine Captain (Lv 900)" },
		{ id = "ZombieQuest",      tier = 1, level = 950,  mob = "Zombie",             label = "Zombie (Lv 950)" },
		{ id = "ZombieQuest",      tier = 2, level = 975,  mob = "Vampire",            label = "Vampire (Lv 975)" },
		{ id = "SnowMountainQuest",tier = 1, level = 1000, mob = "Snow Trooper",       label = "Snow Trooper (Lv 1000)" },
		{ id = "SnowMountainQuest",tier = 2, level = 1050, mob = "Winter Warrior",     label = "Winter Warrior (Lv 1050)" },
		{ id = "IceSideQuest",     tier = 1, level = 1100, mob = "Lab Subordinate",    label = "Lab Subordinate (Lv 1100)" },
		{ id = "IceSideQuest",     tier = 2, level = 1125, mob = "Horned Warrior",     label = "Horned Warrior (Lv 1125)" },
		{ id = "FireSideQuest",    tier = 1, level = 1175, mob = "Magma Ninja",        label = "Magma Ninja (Lv 1175)" },
		{ id = "FireSideQuest",    tier = 2, level = 1200, mob = "Lava Pirate",        label = "Lava Pirate (Lv 1200)" },
		{ id = "ShipQuest1",       tier = 1, level = 1250, mob = "Ship Deckhand",      label = "Ship Deckhand (Lv 1250)" },
		{ id = "ShipQuest1",       tier = 2, level = 1275, mob = "Ship Engineer",      label = "Ship Engineer (Lv 1275)" },
		{ id = "ShipQuest2",       tier = 1, level = 1300, mob = "Ship Steward",       label = "Ship Steward (Lv 1300)" },
		{ id = "ShipQuest2",       tier = 2, level = 1325, mob = "Ship Officer",       label = "Ship Officer (Lv 1325)" },
		{ id = "FrostQuest",       tier = 1, level = 1350, mob = "Arctic Warrior",     label = "Arctic Warrior (Lv 1350)" },
		{ id = "FrostQuest",       tier = 2, level = 1375, mob = "Snow Lurker",        label = "Snow Lurker (Lv 1375)" },
		{ id = "ForgottenQuest",   tier = 1, level = 1425, mob = "Sea Soldier",        label = "Sea Soldier (Lv 1425)" },
		{ id = "ForgottenQuest",   tier = 2, level = 1450, mob = "Water Fighter",      label = "Water Fighter (Lv 1450)" },
		{ id = "BartiloQuest",     tier = 1, level = 775,  mob = "Swan Pirate",        kills = 50, label = "Bartilo Quest (50 Swan Pirates)" },
	}
	M.sea3 = {
		{ id = "PiratePortQuest",    tier = 1, level = 1500, mob = "Pirate Millionaire",    label = "Pirate Millionaire (Lv 1500)" },
		{ id = "PiratePortQuest",    tier = 2, level = 1525, mob = "Pistol Billionaire",    label = "Pistol Billionaire (Lv 1525)" },
		{ id = "DragonCrewQuest",    tier = 1, level = 1575, mob = "Dragon Crew Warrior",   label = "Dragon Crew Warrior (Lv 1575)" },
		{ id = "VenomCrewQuest",     tier = 4, level = 1700, mob = "Marine Commodore",      label = "Marine Commodore (Lv 1700)" },
		{ id = "VenomCrewQuest",     tier = 5, level = 1725, mob = "Marine Rear Admiral",   label = "Marine Rear Admiral (Lv 1725)" },
		{ id = "VenomCrewQuest",     tier = 7, level = 1775, mob = "Fishman Raider",        label = "Fishman Raider (Lv 1775)" },
		{ id = "VenomCrewQuest",     tier = 8, level = 1800, mob = "Fishman Captain",       label = "Fishman Captain (Lv 1800)" },
		{ id = "VenomCrewQuest",     tier = 9, level = 1825, mob = "Forest Pirate",         label = "Forest Pirate (Lv 1825)" },
		{ id = "VenomCrewQuest",     tier = 10, level = 1850, mob = "Mythological Pirate",  label = "Mythological Pirate (Lv 1850)" },
		{ id = "VenomCrewQuest",     tier = 12, level = 1900, mob = "Jungle Pirate",        label = "Jungle Pirate (Lv 1900)" },
		{ id = "VenomCrewQuest",     tier = 13, level = 1925, mob = "Musketeer Pirate",     label = "Musketeer Pirate (Lv 1925)" },
		{ id = "HauntedQuest1",      tier = 1, level = 1975, mob = "Reborn Skeleton",       label = "Reborn Skeleton (Lv 1975)" },
		{ id = "HauntedQuest1",      tier = 2, level = 2000, mob = "Living Zombie",         label = "Living Zombie (Lv 2000)" },
		{ id = "HauntedQuest2",      tier = 2, level = 2050, mob = "Posessed Mummy",        label = "Posessed Mummy (Lv 2050)" },
		{ id = "NutsIslandQuest",    tier = 1, level = 2075, mob = "Peanut Scout",          label = "Peanut Scout (Lv 2075)" },
		{ id = "NutsIslandQuest",    tier = 2, level = 2100, mob = "Peanut President",      label = "Peanut President (Lv 2100)" },
		{ id = "IceCreamIslandQuest",tier = 1, level = 2125, mob = "Ice Cream Chef",        label = "Ice Cream Chef (Lv 2125)" },
		{ id = "IceCreamIslandQuest",tier = 2, level = 2150, mob = "Ice Cream Commander",   label = "Ice Cream Commander (Lv 2150)" },
		{ id = "CakeQuest2",         tier = 1, level = 2250, mob = "Baking Staff",          label = "Baking Staff (Lv 2250)" },
		{ id = "CakeQuest2",         tier = 2, level = 2275, mob = "Head Baker",            label = "Head Baker (Lv 2275)" },
		{ id = "ChocQuest1",         tier = 1, level = 2300, mob = "Cocoa Warrior",         label = "Cocoa Warrior (Lv 2300)" },
		{ id = "ChocQuest1",         tier = 2, level = 2325, mob = "Chocolate Bar Battler", label = "Chocolate Bar Battler (Lv 2325)" },
		{ id = "ChocQuest2",         tier = 1, level = 2350, mob = "Sweet Thief",           label = "Sweet Thief (Lv 2350)" },
		{ id = "ChocQuest2",         tier = 2, level = 2375, mob = "Candy Rebel",           label = "Candy Rebel (Lv 2375)" },
		{ id = "CandyQuest1",        tier = 1, level = 2400, mob = "Candy Pirate",          label = "Candy Pirate (Lv 2400)" },
		{ id = "CandyQuest1",        tier = 2, level = 2425, mob = "Snow Demon",            label = "Snow Demon (Lv 2425)" },
		{ id = "TikiQuest1",         tier = 1, level = 2450, mob = "Isle Outlaw",           label = "Isle Outlaw (Lv 2450)" },
		{ id = "TikiQuest1",         tier = 2, level = 2475, mob = "Island Boy",            label = "Island Boy (Lv 2475)" },
		{ id = "TikiQuest2",         tier = 1, level = 2500, mob = "Sun-kissed Warrior",    label = "Sun-kissed Warrior (Lv 2500)" },
		{ id = "TikiQuest2",         tier = 2, level = 2525, mob = "Isle Champion",         label = "Isle Champion (Lv 2525)" },
		{ id = "TikiQuest3",         tier = 1, level = 2550, mob = "Serpent Hunter",        label = "Serpent Hunter (Lv 2550)" },
		{ id = "TikiQuest3",         tier = 2, level = 2575, mob = "Skull Slayer",          label = "Skull Slayer (Lv 2575)" },
		{ id = "SubmergedQuest1",    tier = 1, level = 2600, mob = "Reef Bandit",           label = "Reef Bandit (Lv 2600)" },
		{ id = "SubmergedQuest1",    tier = 2, level = 2625, mob = "Coral Pirate",          label = "Coral Pirate (Lv 2625)" },
		{ id = "SubmergedQuest2",    tier = 1, level = 2650, mob = "Sea Chanter",           label = "Sea Chanter (Lv 2650)" },
		{ id = "SubmergedQuest2",    tier = 2, level = 2675, mob = "Ocean Prophet",         label = "Ocean Prophet (Lv 2675)" },
		{ id = "SubmergedQuest3",    tier = 2, level = 2700, mob = "Grand Devotee",         label = "Grand Devotee (Lv 2700)" },
	}
	-- ===== Auto camp detection (no hard-coded mob coordinates) =====
	local CAMP_RADIUS = 300
	M._spotIdx = {}   -- per mob: which camp the farm is currently on
	M._camps = {}     -- per mob: list of camp centres built from the game's spawn points
	M._home = setmetatable({}, { __mode = "k" })   -- mob -> where it was first seen (before any pulling)

	function M.base(name) return (name:gsub("%s*%[.-%]", "")) end

	local function cluster(points)
		local camps = {}
		while #points > 0 do
			local group = {}
			for _, a in ipairs(points) do
				local near = {}
				for _, b in ipairs(points) do
					if (a - b).Magnitude <= CAMP_RADIUS then near[#near + 1] = b end
				end
				if #near > #group then group = near end
			end
			local lo, hi = group[1], group[1]
			for _, p in ipairs(group) do lo, hi = lo:Min(p), hi:Max(p) end
			camps[#camps + 1] = (lo + hi) / 2
			for i = #points, 1, -1 do
				if table.find(group, points[i]) then table.remove(points, i) end
			end
		end
		return camps
	end

	function M.homeOf(e)
		local p = M._home[e]
		if not p then
			local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
			p = part and part.Position
			M._home[e] = p
		end
		return p
	end

	M.kills = {
		Bandit = 5, Monkey = 6, Gorilla = 8, Pirate = 8, Brute = 8,
		["Desert Bandit"] = 8, ["Desert Officer"] = 6, ["Snow Bandit"] = 7, Snowman = 8,
		["Chief Petty Officer"] = 8, ["Vice Admiral"] = 1, ["Sky Bandit"] = 7, ["Dark Master"] = 8,
		Prisoner = 8, ["Dangerous Prisoner"] = 8, ["Toga Warrior"] = 7, Gladiator = 8,
		["Military Soldier"] = 7, ["Military Spy"] = 8, ["Fishman Warrior"] = 8, ["Fishman Commando"] = 7,
		Shanda = 9, ["Royal Squad"] = 8, ["Royal Soldier"] = 8, ["Galley Pirate"] = 8, ["Galley Captain"] = 9,
		Raider = 8, Mercenary = 8, ["Swan Pirate"] = 8, ["Factory Staff"] = 8,
		["Marine Lieutenant"] = 8, ["Marine Captain"] = 9, Zombie = 8, Vampire = 8,
		["Snow Trooper"] = 8, ["Winter Warrior"] = 9, ["Lab Subordinate"] = 8, ["Horned Warrior"] = 9,
		["Magma Ninja"] = 8, ["Lava Pirate"] = 8, ["Ship Deckhand"] = 8, ["Ship Engineer"] = 8,
		["Ship Steward"] = 8, ["Ship Officer"] = 8, ["Arctic Warrior"] = 8, ["Snow Lurker"] = 8,
		["Sea Soldier"] = 8, ["Water Fighter"] = 8,
		["Pirate Millionaire"] = 8, ["Pistol Billionaire"] = 8, ["Dragon Crew Warrior"] = 8,
		["Marine Commodore"] = 8, ["Marine Rear Admiral"] = 8, ["Fishman Raider"] = 8, ["Fishman Captain"] = 8,
		["Forest Pirate"] = 8, ["Mythological Pirate"] = 8, ["Jungle Pirate"] = 8, ["Musketeer Pirate"] = 8,
		["Reborn Skeleton"] = 8, ["Living Zombie"] = 8, ["Posessed Mummy"] = 8, ["Peanut Scout"] = 8,
		["Peanut President"] = 8, ["Ice Cream Chef"] = 8, ["Ice Cream Commander"] = 8, ["Baking Staff"] = 8,
		["Head Baker"] = 8, ["Cocoa Warrior"] = 8, ["Chocolate Bar Battler"] = 8, ["Sweet Thief"] = 8,
		["Candy Rebel"] = 8, ["Candy Pirate"] = 8, ["Snow Demon"] = 8, ["Isle Outlaw"] = 8, ["Island Boy"] = 8,
		["Sun-kissed Warrior"] = 8, ["Isle Champion"] = 8, ["Serpent Hunter"] = 8, ["Skull Slayer"] = 8,
		["Reef Bandit"] = 8, ["Coral Pirate"] = 8, ["Sea Chanter"] = 8, ["Ocean Prophet"] = 8, ["Grand Devotee"] = 8,
	}

	M.bosses = {
		{ name = "The Gorilla King", alt = "Gorilla King", level = 25 },
		{ name = "The Saw", alt = "Saw", level = 100 },
		{ name = "Vice Admiral", level = 130 },
		{ name = "Chief Warden", level = 200 },
		{ name = "Swan", level = 240 },
		{ name = "Chef", level = 55, pos = Vector3.new(-1120.5, 54.7, 4121.2) },
		{ name = "Yeti", level = 110, pos = Vector3.new(1181.7, 104.0, -1616.9) },
		{ name = "Mob Boss", alt = "Mob Leader", level = 120, pos = Vector3.new(-2880.7, 6.7, 5430.9) },
		{ name = "Saber Expert", level = 200, pos = Vector3.new(-1527.2, 34.1, -33.2) },
		{ name = "Warden", level = 230, pos = Vector3.new(5623.2, 1.4, 733.8) },
		{ name = "Magma General", alt = "Magma Admiral", level = 350, pos = Vector3.new(-5625.7, 55.4, 8623.0) },
		{ name = "Fishman Lord", level = 425, pos = Vector3.new(61352.9, 67.2, 1029.1) },
		{ name = "Sky Warlord", alt = "Wysper", level = 500, pos = Vector3.new(-6271.6, 5472.8, 1887.8) },
		{ name = "Lightning God", alt = "Thunder God", level = 575 },
		{ name = "Greybeard", level = 750 },
		{ name = "Cyborg", level = 675, pos = Vector3.new(6252.4, 9.3, 4941.4) },
		{ name = "Ice Admiral", level = 700, pos = Vector3.new(1212.4, 20.4, -1429.6) },
	}
	M.bosses2 = {
		{ name = "Darkbeard", level = 1000 },
		{ name = "Order", level = 1250 },
		{ name = "Cursed Captain", level = 1325 },
		{ name = "Core", level = 0 },
		{ name = "Diamond", level = 750, pos = Vector3.new(-1711.4, 206.0, -97.1) },
		{ name = "Jeremy", level = 850, pos = Vector3.new(2338.0, 451.4, 700.1) },
		{ name = "Orbitus", alt = "Fajita", level = 925 },
		{ name = "Don Swan", level = 1000, pos = Vector3.new(2293.7, 12.5, 663.1) },
		{ name = "Tide Keeper", level = 1475 },
		{ name = "Smoke Admiral", level = 1150, pos = Vector3.new(-4857.4, 233.7, -5583.2) },
		{ name = "Awakened Ice Admiral", level = 1400, pos = Vector3.new(6551.8, 325.3, -6989.9) },
		{ name = "rip_indra", level = 1500, pos = Vector3.new(-26952.3, 21.5, 329.4) },
	}
	M.bosses3 = {
		{ name = "Hydra Leader", level = 0 },
		{ name = "Cursed Skeleton Boss", level = 0 },
		{ name = "Heaven's Guardian", level = 0 },
		{ name = "Hell's Messenger", level = 0 },
		{ name = "Soul Reaper", level = 0 },
		{ name = "Dough King", level = 0 },
		{ name = "Tyrant of the Skies", level = 0 },
		{ name = "rip_indra True Form", level = 5000 },
		{ name = "Stone", level = 1550 },
		{ name = "Beautiful Pirate", level = 1950 },
		{ name = "Kilo Admiral", level = 1750, pos = Vector3.new(2998.3, 508.8, -7344.3) },
		{ name = "Captain Elephant", level = 1875, pos = Vector3.new(-13365.5, 321.2, -8485.0) },
		{ name = "Longma", level = 2000, pos = Vector3.new(-10156.2, 337.8, -9445.9) },
		{ name = "Cake Queen", level = 2175, pos = Vector3.new(-678.5, 381.9, -11114.3) },
		{ name = "Cake Prince", level = 2200 },
	}
	M.sea3materials = {
		{ mat = "Fish Tail",       mob = "Fishman Raider" },
		{ mat = "Mystic Droplet",  mob = "Ocean Prophet" },
		{ mat = "Ectoplasm",       mob = "Reborn Skeleton" },
		{ mat = "Dragon Scale",    mob = "Dragon Crew Warrior" },
		{ mat = "Gunpowder",       mob = "Pirate Millionaire" },
	}
	M.sea2materials = {
		{ mat = "Scrap Metal",    mob = "Factory Staff" },
		{ mat = "Vampire Fang",   mob = "Vampire" },
		{ mat = "Magma Ore",      mob = "Magma Ninja" },
		{ mat = "Conjured Cocoa", mob = "Ship Deckhand" },
		{ mat = "Mystic Droplet", mob = "Water Fighter" },
	}
	M.selectedBoss = nil
	M.selected = nil
	M._statAuto, M._farmOn, M._bossOn, M._nearestOn, M._warn = false, false, false, false, 0
	M._curKey, M._target = nil, nil
	M._killCount, M._killReq, M._prevAlive = 0, 8, nil

	local function commF() local r = RS:FindFirstChild("Remotes"); return r and r:FindFirstChild("CommF_") end
	local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end

	function M.playerLevel()
		if M.levelOverride then return M.levelOverride end   -- set by the Coords tab (nil = real level)
		local ok, lv = pcall(function() return LP.Data.Level.Value end)
		return (ok and lv) or 1
	end

	function M.currentList()
		local info = M._core and M._core.modules.info
		local sea = info and info.sea
		if sea == "Sea3" then return M.sea3 end
		if sea == "Sea2" then return M.sea2 end
		return M.sea1
	end

	function M.bestForLevel()
		local list = M.currentList()
		local lv, best = M.playerLevel(), list[1]
		for _, q in ipairs(list) do if not q.kills and q.level <= lv then best = q end end
		return best
	end

	M._rest = setmetatable({}, { __mode = "k" })   -- mob -> os.clock() until which it is left alone (never for good)
	function M.isIgnored(e)
		local t = M._rest[e]
		return t ~= nil and t > os.clock()
	end

	function M.aliveMobs(name)
		local folder, list = workspace:FindFirstChild("Enemies"), {}
		if folder then
			for _, e in ipairs(folder:GetChildren()) do
				if M.base(e.Name):lower() == name:lower() then
					local hum = e:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 and not M.isIgnored(e) then list[#list + 1] = e end
				end
			end
		end
		return list
	end

	function M.nearestMob(name)
		local h, folder = hrp(), workspace:FindFirstChild("Enemies")
		if not h or not folder then return end
		local best, bestD
		for _, e in ipairs(folder:GetChildren()) do
			if M.base(e.Name):lower() == name:lower() then
				local hum = e:FindFirstChildOfClass("Humanoid")
				local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
				if hum and hum.Health > 0 and part and not M.isIgnored(e) then
					local d = (part.Position - h.Position).Magnitude
					if not bestD or d < bestD then best, bestD = e, d end
				end
			end
		end
		return best
	end

	-- Camp centres of a mob. Re-read from the map, so a game update needs no manual edit.
	function M.spawnPoints(mob)
		local origin = workspace:FindFirstChild("_WorldOrigin")
		local folder = origin and origin:FindFirstChild("EnemySpawns")
		local want, points = mob:lower(), {}
		if folder then
			for _, p in ipairs(folder:GetChildren()) do
				if p:IsA("BasePart") and M.base(p.Name):lower() == want then points[#points + 1] = p.Position end
			end
		end
		if #points == 0 then   -- no spawn markers loaded: use the living mobs
			local enemies = workspace:FindFirstChild("Enemies")
			if enemies then
				for _, e in ipairs(enemies:GetChildren()) do
					local hum = e:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 and (want == "*" or M.base(e.Name):lower() == want) then points[#points + 1] = M.homeOf(e) end
				end
			end
		end
		local camps = M._camps[want] or {}
		M._camps[want] = camps
		local new = {}
		for _, p in ipairs(points) do
			local known = false
			for _, c in ipairs(camps) do
				if (c - p).Magnitude <= CAMP_RADIUS then known = true break end
			end
			if not known then new[#new + 1] = p end
		end
		if #new > 0 then
			for _, c in ipairs(cluster(new)) do camps[#camps + 1] = c end
			if M._core then M._core.info("camps", mob, #camps) end
		end
		return camps
	end

	function M.warnEnemies(want)
		if os.clock() - M._warn < 4 then return end
		M._warn = os.clock()
		local folder, seen, list = workspace:FindFirstChild("Enemies"), {}, {}
		if folder then for _, e in ipairs(folder:GetChildren()) do if not seen[e.Name] then seen[e.Name] = true; list[#list + 1] = e.Name end end end
		if M._core then M._core.warn("no '" .. want .. "' nearby; enemies:", table.concat(list, ", ")) end
	end

	local function isKind(t, kind)
		if kind == "Fruit" or kind == "Blox Fruit" then
			local o = t:GetAttribute("OriginalName")
			return (o and tostring(o):find("-") ~= nil) or t.ToolTip == "Blox Fruit"
		end
		return t.ToolTip == kind
	end
	function M.equipWeapon(kind)
		local ch = LP.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not (ch and hum) then return end
		local eq = ch:FindFirstChildOfClass("Tool")
		if eq and isKind(eq, kind) then return end
		for _, pool in ipairs({ ch, LP:FindFirstChild("Backpack") }) do
			if pool then
				for _, t in ipairs(pool:GetChildren()) do
					if t:IsA("Tool") and isKind(t, kind) then hum:EquipTool(t); return end
				end
			end
		end
	end

	local function shown(o, root)
		while o and o ~= root do
			if o:IsA("GuiObject") and not o.Visible then return false end
			if o:IsA("ScreenGui") and not o.Enabled then return false end
			o = o.Parent
		end
		return true
	end
	-- nil = quest GUI never found; otherwise returns: active, matchesMob, text
	local PROGRESS = "%(%s*%d+%s*/%s*%d+%s*%)"
	function M.questState(mob)
		local pg = LP:FindFirstChild("PlayerGui")
		if not pg then return nil end
		local function judge(raw)
			local text = raw:lower()
			if text:find(mob:lower(), 1, true) then return true, true, raw end
			for _, q in ipairs(M.currentList()) do
				if text:find(q.mob:lower(), 1, true) then return true, false, raw end
			end
			return true, true, raw
		end
		local function questLabel(o)
			local low = o.Text:lower()
			for _, q in ipairs(M.currentList()) do
				if low:find(q.mob:lower(), 1, true) then return true end
			end
			local a = o
			while a and a ~= pg do
				if a.Name:find("Quest") then return true end
				a = a.Parent
			end
			return false
		end
		local p = M._progress
		if not (p and p:IsDescendantOf(pg) and shown(p, pg) and p.Text:find(PROGRESS)) then
			p = nil
			if os.clock() - (M._progressScan or 0) > 0.5 then
				M._progressScan = os.clock()
				for _, o in ipairs(pg:GetDescendants()) do
					if o:IsA("TextLabel") and o.Text:find(PROGRESS) and shown(o, pg) and questLabel(o) then p = o break end
				end
				M._progress = p
			end
		end
		if p then M._seenProgress = true; return judge(p.Text) end
		if M._progress == nil and M._seenProgress then return false, false, "" end
		local box = M._questBox
		if not (box and box:IsDescendantOf(pg) and shown(box, pg)) and os.clock() - (M._questScan or 0) > 1 then
			M._questScan = os.clock()
			for _, o in ipairs(pg:GetDescendants()) do
				if o.Name == "QuestTitle" then
					box = o
					M._questBox = o
					if shown(o, pg) then break end
				end
			end
		end
		if not (box and box:IsDescendantOf(pg)) then return nil end
		if not shown(box, pg) then return false, false, "" end
		local title = box:FindFirstChild("Title")
		local lbl = (title and title:IsA("TextLabel")) and title or box:FindFirstChildWhichIsA("TextLabel", true)
		if not lbl or lbl.Text == "" then return true, true, "?" end
		local text = lbl.Text:lower()
		if text:find(mob:lower(), 1, true) then return true, true, lbl.Text end
		-- wrong quest only if it names another known mob; translated text is left alone
		for _, q in ipairs(M.currentList()) do
			if text:find(q.mob:lower(), 1, true) then return true, false, lbl.Text end
		end
		return true, true, lbl.Text
	end

	function M.startQuest(abandonFirst)
		local c = commF()
		if not c then return end
		if os.clock() - (M._lastQuest or 0) < 3 then return end   -- don't spam the remote
		M._lastQuest = os.clock()
		local q = M.selected or M.bestForLevel()
		if abandonFirst then pcall(function() return c:InvokeServer("AbandonQuest") end) end
		pcall(function() return c:InvokeServer("StartQuest", q.id, q.tier) end)
		if M._core then M._core.info("StartQuest", q.id, q.tier, q.label) end
	end

	function M.addPoint(stat, amount)
		local c = commF()
		if not c then return end
		stat, amount = stat or M.config.stat, amount or M.config.statAmount
		-- only spend points we actually have (otherwise the game spams "no stat points" on screen)
		local ok, pts = pcall(function() return LP.Data.Points.Value end)
		if ok and type(pts) == "number" then
			if pts <= 0 then return end
			amount = math.min(amount, pts)
		end
		pcall(function() return c:InvokeServer("AddPoint", stat, amount) end)
		if M._core then M._core.info("AddPoint", stat, amount) end
	end

	local function loop(flag, fn, interval)
		if not M._core then return end
		M._core.spawn(function() while M[flag] do fn(); task.wait(interval) end end)
	end

	function M.setStatAuto(on) M._statAuto = on; if on then loop("_statAuto", function() M.addPoint() end, 1) end end

	-- =====================================================================================
	-- Layer 1 picks the mob (level / material / nearest). Layer 2 (campStep) works ONE camp:
	-- fly there -> claim far mobs and drag them to the centre -> wait for sync -> attack ->
	-- next camp. Layer 3 (Heartbeat in init) is the only code that moves character and mobs.
	-- =====================================================================================
	local REACH = 300        -- attack range and bring radius (studs)
	local KEEP = 30          -- a mob this close to the centre needs no claiming
	local SYNC = 0.4         -- seconds after a move before the mob is hit
	local CLAIM_HOLD = 0.4   -- seconds above a mob so the server hands it to us
	local CLAIM_MAX = 4      -- give up one claim attempt after this long
	local CLAIM_RETRY = 8    -- then try that mob again after this long
	local STALL_SOLO = 1.5   -- no damage from group swings: also hit it alone
	local STALL_RECLAIM = 6  -- still no damage: claim it again
	local LAST_MOB_MAX = 12  -- last mob of a camp takes no damage: rest it and move on
	local REST = 8

	local function weak() return setmetatable({}, { __mode = "k" }) end
	M._carry, M._campSet, M._claimAt, M._track = weak(), weak(), weak(), weak()

	local function flat(v) return (v * Vector3.new(1, 0, 1)).Magnitude end
	local function partOf(e) return e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart end

	-- forget everything about the current camp (mode switch, camp switch, quest wait)
	function M.resetCamp()
		M._anchor, M._hold, M._circle, M._target = nil, nil, false, nil
		M._claim, M._emptyAt, M._soloSince = nil, nil, nil
		M._nearAnchor, M._nearHurt = nil, nil
		M._carry, M._campSet = weak(), weak()
	end

	-- fly towards a spot; true once we are there
	local function goTo(pos, teleport)
		local h = hrp()
		if not h then return false end
		if flat(h.Position - pos) > 60 or math.abs(h.Position.Y - pos.Y) > 80 then
			M._hold = nil
			teleport.go(pos)
			M.streamAround(pos)
			return false
		end
		teleport.cancel()
		return true
	end

	function M.campMobs(mob, camps, idx)
		local folder, want, list = workspace:FindFirstChild("Enemies"), mob:lower(), {}   -- want "*" = every type
		local center = camps[idx]
		if not (folder and center) then return list end
		for _, e in ipairs(folder:GetChildren()) do
			local hum = e:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 and not M.isIgnored(e) and (want == "*" or M.base(e.Name):lower() == want) then
				local home, part, best = M.homeOf(e), partOf(e), 1
				if home and part then
					for i, c in ipairs(camps) do
						if (c - home).Magnitude < (camps[best] - home).Magnitude then best = i end
					end
					if best == idx and ((home - center).Magnitude <= REACH or (part.Position - center).Magnitude <= REACH) then
						list[#list + 1] = e
					end
				end
			end
		end
		return list
	end

	local function needsClaim(e, center)
		if M._carry[e] or os.clock() < (M._claimAt[e] or 0) then return false end
		local p = partOf(e)
		if not p then return false end
		local owned, d = M.owns(p), (p.Position - center).Magnitude
		if owned == false then return d > KEEP end
		if owned == nil then return d > 60 and not M._pulledAt[e] end
		return false
	end

	-- true only while some farm that uses this hunting code is really on: nothing is attacked after it is switched off
	local function live()
		local g = M._core and M._core.modules.gift
		return (M._farmOn or M._nearestOn or M._bossOn or (g and g.isOn and g.isOn())) and true or false
	end

	-- Visit far mobs one after another; claimed ones follow under the character.
	local function claimStep(list, center, combat, teleport)
		if not live() then return false end
		local c = M._claim
		if c and not (table.find(list, c.e) and partOf(c.e)) then c, M._claim = nil, nil end
		if not c then
			local h, bestD = hrp(), nil
			for _, e in ipairs(list) do
				if needsClaim(e, center) then
					local d = (partOf(e).Position - h.Position).Magnitude
					if not bestD or d < bestD then c, bestD = { e = e }, d end
				end
			end
			if not c then return false end
			M._claim = c
		end
		M._anchor = nil
		local part = partOf(c.e)
		c.from = c.from or os.clock()
		local above = part.Position + Vector3.new(0, M.config.heightOffset, 0)
		local there = goTo(above, teleport)
		if there then
			M._hold, M._circle = above, false
			c.at = c.at or os.clock()
			combat.fire({ c.e })
		end
		local held = c.at and os.clock() - c.at >= CLAIM_HOLD
		if held and M.owns(part) ~= false then
			M._carry[c.e] = true
			M._claimAt[c.e] = os.clock() + CLAIM_RETRY
			M._claim = nil
		elseif os.clock() - c.from > CLAIM_MAX + (there and 0 or 20) then
			M._claimAt[c.e] = os.clock() + CLAIM_RETRY
			M._claim = nil
		end
		return true
	end
	M.huntClaim = claimStep   -- also used by the gift box farm

	-- hit only synced mobs inside REACH; a mob that takes no damage gets single swings, then a new claim
	local function strike(list, combat)
		if not live() then return end
		local h, now = hrp(), os.clock()
		local group, solo = {}, {}
		for _, e in ipairs(list) do
			local p, hum = partOf(e), e:FindFirstChildOfClass("Humanoid")
			local t0 = M._pulledAt[e]
			if p and hum and (p.Position - h.Position).Magnitude <= REACH and (not t0 or now - t0 >= SYNC) then
				local r = M._track[e]
				if not r or hum.Health < r.hp - 0.01 or now - r.seen > 2 then
					r = { hp = hum.Health, t = now }
					M._track[e] = r
				end
				r.seen = now
				group[#group + 1] = e
				local stall = now - r.t
				if stall > STALL_SOLO then solo[#solo + 1] = e end
				if stall > STALL_RECLAIM then
					M._claimAt[e], M._pulledAt[e], M._carry[e], M._track[e] = 0, nil, nil, nil
				end
			end
		end
		combat.fire(group, solo)   -- the separate attack loop (combat) sends the hits
		if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
	end
	M.huntStrike = strike   -- also used by the gift box farm

	-- One tick. stay = true: report "empty" instead of moving to another camp (nearest farm).
	function M.campStep(mob, combat, teleport, weapon, stay)
		if not (M._farmOn or M._nearestOn) then return "wait" end
		M._mobName = mob
		M.equipWeapon(weapon)
		if not (M._farmOn or M._nearestOn) then return "wait" end   -- switched off while equipping
		local h = hrp()
		if not (h and combat and teleport) then return "wait" end
		local camps = M.spawnPoints(mob)
		if #camps == 0 then
			M.resetCamp()
			M.warnEnemies(mob)
			task.wait(0.5)
			return "empty"
		end
		local idx = M._spotIdx[mob]
		if not idx or idx > #camps then
			idx = 1
			for i, c in ipairs(camps) do
				if (c - h.Position).Magnitude < (camps[idx] - h.Position).Magnitude then idx = i end
			end
			M._spotIdx[mob] = idx
		end
		local center = camps[idx]
		local top = center + Vector3.new(0, M.config.heightOffset, 0)
		local list = M.campMobs(mob, camps, idx)
		M._campSet = weak()
		for _, e in ipairs(list) do M._campSet[e] = true end
		for e in pairs(M._carry) do if not M._campSet[e] then M._carry[e] = nil end end

		-- travelling to the camp for the first time
		if not M._claim and not next(M._carry) and flat(h.Position - center) > REACH then
			M._anchor = nil
			goTo(top, teleport)
			return "travel"
		end

		if #list == 0 then
			M._anchor, M._claim, M._soloSince = nil, nil, nil
			if not goTo(top, teleport) then return "travel" end
			M._hold, M._circle = center + Vector3.new(0, M.config.waitHeight, 0), false
			if stay then return "empty" end
			M._emptyAt = M._emptyAt or os.clock()
			local waited, nextIdx = os.clock() - M._emptyAt, nil
			if waited > 0.2 then
				for step = 1, #camps - 1 do
					local k = (idx - 1 + step) % #camps + 1
					if #M.campMobs(mob, camps, k) > 0 then nextIdx = k break end
				end
			end
			if not nextIdx and #camps > 1 and waited > 4 then nextIdx = idx % #camps + 1 end
			if nextIdx then
				M.resetCamp()
				M._spotIdx[mob] = nextIdx
				if M._core then M._core.info("camp", mob, nextIdx .. "/" .. #camps) end
			end
			return "empty"
		end
		M._emptyAt = nil

		-- exactly one mob left (for 1 s, so late spawns are not mistaken for it): finish it where it stands
		if #list == 1 and not next(M._carry) then
			M._soloSince = M._soloSince or os.clock()
		else
			M._soloSince = nil
		end
		if M._soloSince and os.clock() - M._soloSince > 1 then
			local e = list[1]
			local p, hum = partOf(e), e:FindFirstChildOfClass("Humanoid")
			M._anchor, M._claim = nil, nil
			local above = p.Position + Vector3.new(0, M.config.heightOffset, 0)
			if not goTo(above, teleport) then M._lastHurt = os.clock(); return "travel" end
			M._hold, M._circle = above, true
			if M._lastMob ~= e or hum.Health < M._lastHp then
				M._lastMob, M._lastHp, M._lastHurt = e, hum.Health, os.clock()
			end
			combat.fire({ e })
			if os.clock() - M._lastHurt > LAST_MOB_MAX then
				M._rest[e], M._lastMob = os.clock() + REST, nil
				if M._core then M._core.warn("mob rested", e.Name) end
			end
			return "attack"
		end

		if claimStep(list, center, combat, teleport) then return "claim" end

		if not goTo(top, teleport) then M._anchor = nil; return "return" end
		for e in pairs(M._carry) do M._carry[e] = nil; M._pulledAt[e] = os.clock() end
		M._anchor, M._hold, M._circle = center, top, true
		strike(list, combat)
		return "attack"
	end

	-- ===== Layer 1: target pickers =====
	local function collectFruit(teleport)
		local fr = M._core.modules.fruits
		local ffruit, fpart = nil, nil
		if fr and fr._collect then ffruit, fpart = fr.nearestGroundFruit(M._fruitSkip) end
		if not (ffruit and fpart and teleport) then M._collecting = false; return false end
		M._collecting = true
		M.resetCamp()
		teleport.go(fpart.Position)
		M._fruitTries[ffruit] = (M._fruitTries[ffruit] or 0) + 1
		if M._fruitTries[ffruit] > 5 then M._fruitSkip[ffruit] = true end
		task.wait(0.5)
		return true
	end

	-- level: quest first, then the camp
	function M._levelStep(combat, teleport)
		if collectFruit(teleport) then return end
		local q = M.selected or M.bestForLevel()
		local key = q.id .. "#" .. q.tier
		local curr = {}
		for _, e in ipairs(M.aliveMobs(q.mob)) do curr[e] = true end
		if M._prevAlive then
			for e in pairs(M._prevAlive) do if not curr[e] and not M.isIgnored(e) then M._killCount = M._killCount + 1 end end
		end
		M._prevAlive = curr
		local active, matches = M.questState(q.mob)
		if key ~= M._curKey then
			M._curKey = key
			M.resetCamp()
			M._killCount, M._killReq, M._prevAlive = 0, (q.kills or M.kills[q.mob] or 8), nil
			M._questFix, M._lastQuest, M._tries, M._skipUntil = 0, 0, 0, 0
			if active == nil then M.startQuest() end
		end
		if active ~= nil then
			if active then M._tries = 0 end
			if not active and os.clock() >= (M._skipUntil or 0) then
				-- stop attacking and hold still until the server confirms the quest
				local h = hrp()
				local hold = M._hold or (h and h.Position)
				M.resetCamp()
				M._hold, M._questFix = hold, 0
				if teleport then teleport.cancel() end
				if os.clock() - (M._lastQuest or 0) >= 3 then
					if (M._tries or 0) >= 3 then
						M._tries, M._skipUntil, M._hold = 0, os.clock() + 20, nil
						if M._core then M._core.warn("quest not confirmed", q.label) end
					else
						M._tries = (M._tries or 0) + 1
						M.startQuest()
						M._progressScan, M._questScan = 0, 0
					end
				end
				task.wait(0.15)
				return
			elseif active and not matches and (M._questFix or 0) < 2 and os.clock() - (M._lastQuest or 0) >= 3 then
				M._questFix = (M._questFix or 0) + 1
				M.startQuest(true)
			end
		elseif M._killCount >= M._killReq then
			M._killCount = 0
			M.startQuest()
		end
		M.campStep(q.mob, combat, teleport, M.config.equipType)
	end

	-- material: just the source mob, no quest, no level requirement
	function M._materialStep(combat, teleport)
		if collectFruit(teleport) then return end
		M.campStep(M._matActive, combat, teleport, M.config.equipType)
	end

	-- nearest: stand over the closest mob, bring everything around it onto it and hit them all at once.
	--  * Mobs we do not own (the server has not handed them to us) are visited one by one first and then ride
	--    along under the character - the same claim step the level farm uses (before: they were never pulled).
	--  * Owned mobs in the outer ring (REACH..NEAR_GATHER) are carried in too, so far-away stragglers join the stack.
	--  * When nothing alive is loaded we never stand and wait for respawns: we fly to the next camp we have seen.
	M.NEAR_GATHER = 450   -- studs around the anchor whose mobs are claimed / carried in (hit radius stays REACH)
	M._nearCamps = {}
	function M._rememberCamp(pos)
		for _, c in ipairs(M._nearCamps) do
			if (c - pos).Magnitude < 120 then return end
		end
		M._nearCamps[#M._nearCamps + 1] = pos
		if #M._nearCamps > 40 then table.remove(M._nearCamps, 1) end
	end

	function M._nearStep(combat, teleport)
		if not (M._nearestOn and combat and teleport) then return end
		M.equipWeapon(M.config.nearWeapon)
		local h, folder = hrp(), workspace:FindFirstChild("Enemies")
		if not (M._nearestOn and h and folder) then return end
		local alive, best, bestD = {}, nil, nil
		for _, e in ipairs(folder:GetChildren()) do
			local hum, part = e:FindFirstChildOfClass("Humanoid"), partOf(e)
			if hum and hum.Health > 0 and part and not M.isIgnored(e) then
				alive[#alive + 1] = e
				local d = (part.Position - h.Position).Magnitude
				if not bestD or d < bestD then best, bestD = e, d end
			end
		end
		local function around(anchor, radius)
			local list = {}
			for _, e in ipairs(alive) do
				if M.config.nearAll or M.base(e.Name) == M._nearMob then
					if (partOf(e).Position - anchor).Magnitude <= radius or M._carry[e] then list[#list + 1] = e end
				end
			end
			return list
		end

		-- nothing alive is loaded: keep moving to the next known camp instead of waiting (loads the map / respawns)
		local function idleStep()
			local target, td
			for _, c in ipairs(M._nearCamps) do
				local d = flat(h.Position - c)
				if d > 80 and (not td or d < td) then target, td = c, d end
			end
			if target then
				M._hold = nil
				goTo(target + Vector3.new(0, M.config.heightOffset, 0), teleport)
			else
				M._hold, M._circle = h.Position, false   -- single camp: hover and re-check quickly
			end
			task.wait(0.2)
		end

		local list = M._nearAnchor and around(M._nearAnchor, REACH) or {}
		if #list == 0 and not M._claim and not next(M._carry) then
			M.resetCamp()
			if not best then idleStep(); return end
			M._nearMob, M._nearAnchor = M.base(best.Name), partOf(best).Position
			M._rememberCamp(M._nearAnchor)
		end
		local anchor = M._nearAnchor
		local pool = around(anchor, M.NEAR_GATHER)
		list = around(anchor, REACH)
		M._mobName = M.config.nearAll and "*" or M._nearMob
		M._campSet = weak()
		for _, e in ipairs(pool) do M._campSet[e] = true end
		for e in pairs(M._carry) do if not M._campSet[e] then M._carry[e] = nil end end
		local top = anchor + Vector3.new(0, M.config.heightOffset, 0)

		-- travelling to the target area for the first time
		if not M._claim and not next(M._carry) and flat(h.Position - anchor) > REACH then
			M._anchor, M._nearHurt = nil, nil
			goTo(top, teleport)
			return
		end

		-- owned mobs in the outer ring ride along with us (unowned ones are claimed below)
		for _, e in ipairs(pool) do
			local p = partOf(e)
			if (p.Position - anchor).Magnitude > REACH and not M._carry[e] and M.owns(p) ~= false then
				M._carry[e] = true
			end
		end
		if claimStep(pool, anchor, combat, teleport) then M._nearHurt = nil; return end

		if not goTo(top, teleport) then M._anchor, M._nearHurt = nil, nil; return end
		for e in pairs(M._carry) do M._carry[e] = nil; M._pulledAt[e] = os.clock() end
		M._anchor, M._hold, M._circle = anchor, top, true
		list = around(anchor, REACH)
		strike(list, combat)

		-- no health dropping: we probably do not own these mobs, so move the stack onto another one
		local total = 0
		for _, e in ipairs(list) do total = total + e:FindFirstChildOfClass("Humanoid").Health end
		local now = os.clock()
		if not M._nearHurt or total < (M._nearTotal or 0) - 0.01 then
			M._nearHurt, M._nearMoved, M._nearTries = now, now, 0
		elseif now - M._nearMoved > 4 then
			M._nearTries, M._nearMoved = (M._nearTries or 0) + 1, now
			if M._nearTries > 3 or #list == 0 then
				for _, e in ipairs(list) do M._rest[e] = now + REST end
				M._nearAnchor = nil
			else
				M._nearAnchor = partOf(list[M._nearTries % #list + 1]).Position
			end
		end
		M._nearTotal = total
	end

	-- one loop for all three modes; _farmGen makes stale loops exit
	function M._runFarmLoop()
		local gen = M._farmGen
		M._core.spawn(function()
			local combat, teleport = M._core.modules.combat, M._core.modules.teleport
			if combat and combat.setupHitId then combat.setupHitId() end
			while (M._farmOn or M._nearestOn) and M._farmGen == gen do
				M._lastTick = os.clock()
				local step = M._nearestOn and M._nearStep or (M._matActive and M._materialStep or M._levelStep)
				local ok, err = pcall(step, combat, teleport)
				if not ok and M._core then M._core.warn("farm step:", tostring(err)); task.wait(0.3) end
				task.wait(M.config.attackInterval)
			end
		end)
	end

	function M.startWatchdog()
		if M._watchdogOn then return end
		M._watchdogOn = true
		M._core.spawn(function()
			while M._farmOn or M._nearestOn do
				local tp0 = M._core.modules.teleport
				if M._lastTick and (os.clock() - M._lastTick) > 4 and not (tp0 and tp0.busy) then
					if M._core then M._core.warn("farm watchdog: restarting loop") end
					M._farmGen = (M._farmGen or 0) + 1
					M._lastTick = os.clock()
					M._runFarmLoop()
				end
				task.wait(2)
			end
			M._watchdogOn = false
		end)
	end

	-- Turning a farm off (or switching mode) must also stop the flight in progress: the tween keeps playing
	-- on its own and would carry the character all the way to the farm spot otherwise.
	function M.stopFlight()
		local tp = M._core and M._core.modules.teleport
		if tp then (tp.abort or tp.cancel)() end
		M.resetCamp()
		local cb = M._core and M._core.modules.combat
		if cb and cb.clearFire then cb.clearFire() end
		local h = hrp()
		if h then h.AssemblyLinearVelocity = Vector3.zero end
	end

	local function start()
		M._farmGen = (M._farmGen or 0) + 1   -- ends any older loop
		M._lastTick = os.clock()
		M._runFarmLoop()
		M.startWatchdog()
	end

	-- turn off Kill aura / auto attack toggles (the UI switches follow)
	function M.stopAttacks()
		local controls = M._ui and M._ui._controls
		if not controls then return end
		for _, key in ipairs({ "PVP/Auto attack players", "PVP/Kill aura", "PVP/Attack players while farming" }) do
			local c = controls[key]
			if c and c.get() then c.set(false) end
		end
	end

	function M.setFarm(on, material)
		if M._farmOn and not on then M.stopAttacks() end
		M._farmOn = on
		M._matActive = on and material or nil
		if on then M._bossOn, M._nearestOn = false, false end
		M.stopFlight()
		if not M._core then return end
		M._curKey, M._collecting, M._mobName = nil, false, nil
		M._killCount, M._killReq, M._prevAlive = 0, 8, nil
		M._fruitSkip, M._fruitTries = weak(), weak()
		M._decollided, M._pulledAt = weak(), weak()
		if on then
			if M._ui then M._ui.notify(material and ("Material farm: " .. material) or ("Auto quest: " .. (M.selected or M.bestForLevel()).label)) end
			start()
		end
		M._core.info("farm", on and (material and "material" or "level") or "OFF")
	end

	function M.setNearestFarm(on)
		if M._nearestOn and not on then M.stopAttacks() end
		M._nearestOn = on
		if on then M._farmOn, M._bossOn, M._matActive = false, false, nil end
		M.stopFlight()
		if not M._core then return end
		M._nearMob, M._mobName, M._collecting = nil, nil, false
		M._decollided, M._pulledAt = weak(), weak()
		if on then start() end
		M._core.info("nearest farm", on and "ON" or "OFF")
	end

	-- boss đang có trong game: mốc spawn, quái đã tải, và model server để sẵn trong ReplicatedStorage
	local function bossPlaces()
		local list = {}
		local origin = workspace:FindFirstChild("_WorldOrigin")
		for _, folder in ipairs({ origin and origin:FindFirstChild("EnemySpawns"), workspace:FindFirstChild("Enemies"), RS }) do
			for _, o in ipairs(folder and folder:GetChildren() or {}) do
				if o:IsA("BasePart") or o:IsA("Model") then list[#list + 1] = o end
			end
		end
		return list
	end

	function M.scanBosses()
		local found = {}
		for _, o in ipairs(bossPlaces()) do
			if o.Name:find("Boss%]") then   -- "Tên [Lv. 1475] [Boss]" hoặc [Raid Boss]
				local name = M.base(o.Name)
				found[name] = tonumber(o.Name:match("Lv%.?%s*(%d+)")) or found[name] or 0
			end
		end
		return found
	end

	-- nơi boss đang đứng / sẽ hiện: điểm spawn dò được, rồi model trong ReplicatedStorage, cuối cùng mới tới toạ độ ghi sẵn
	function M.bossSpot(b)
		if b.name == "Cake Prince" or b.name == "Dough King" then return nil end   -- only reachable through the mirror
		local points = M.spawnPoints(b.name)
		if points[1] then return points[1] end
		if b.alt then
			points = M.spawnPoints(b.alt)
			if points[1] then return points[1] end
		end
		for _, o in ipairs(RS:GetChildren()) do
			if o:IsA("Model") and (M.base(o.Name):lower() == b.name:lower() or (b.alt and M.base(o.Name):lower() == b.alt:lower())) then
				local part = o:FindFirstChild("HumanoidRootPart") or o.PrimaryPart
				if part then return part.Position end
			end
		end
		return b.pos
	end

	function M.setBossFarm(on)
		if on and not M.selectedBoss and M._ui then M._ui.notify("Hãy chọn boss trong Boss farm options") end
		M._bossOn = on
		M._bossGen = (M._bossGen or 0) + 1   -- every on/off ends the older loop (no double loops, no late hits)
		local gen = M._bossGen
		if on then M._farmOn, M._nearestOn = false, false end
		M.stopFlight()
		if not (on and M._core) then return end
		M._target, M._anchor = nil, nil
		local function running() return M._bossOn and M._bossGen == gen end
		M._core.spawn(function()
			local combat, teleport = M._core.modules.combat, M._core.modules.teleport
			if combat and combat.setupHitId then combat.setupHitId() end
			while running() do
				local b = M.selectedBoss
				if not b then task.wait(1) else
					local target = M.nearestMob(b.name) or (b.alt and M.nearestMob(b.alt))
					if target then
						M._target = target
						local part = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
						local h = hrp()
						if part and h and teleport and (part.Position - h.Position).Magnitude > M.config.hoverRange then
							teleport.go(part.Position + Vector3.new(0, M.config.heightOffset, 0))
						end
						if M.config.equip then M.equipWeapon(M.config.equipType) end
						if not running() then break end
						if combat then
							combat.fire({ target }, nil, (M.config.attackInterval or 0.1) + 0.4)
							if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
						end
						task.wait(M.config.attackInterval)
					else
						M._target = nil
						local spot = M.bossSpot(b)
						if not running() then break end
						if teleport and spot then teleport.go(spot + Vector3.new(0, M.config.heightOffset, 0))
						elseif M._core then M._core.info("boss farm: chưa dò được chỗ của", b.name) end
						task.wait(2)
					end
				end
			end
		end)
		M._core.info("boss farm", on and ("ON " .. (M.selectedBoss and M.selectedBoss.name or "")) or "OFF")
	end

	function M.setMaterialFarm(on)
		if not on then
			if M._matActive then M.setFarm(false) end
			return
		end
		local src = M._matMob
		local found = false
		for _, q in ipairs(M.currentList()) do if q.mob == src then found = true break end end
		if not found then if M._ui then M._ui.notify("Pick a material of this sea first") end return end
		M.setFarm(true, src)
	end

	function M.setAutoNextIsland(on)
		if on then M.selected, M._curKey = nil, nil end
		M.setFarm(on)
	end

	function M.setBuso(on)
		M._busoOn = on and true or false
		M._busoGen = (M._busoGen or 0) + 1
		local gen = M._busoGen
		if not (M._busoOn and M._core) then return end
		M._core.spawn(function()
			while M._busoOn and M._busoGen == gen do
				local ch = LP.Character
				-- "HasBuso" exists on the character while Armament Haki is active; "Buso" toggles it
				if ch and ch:FindFirstChildOfClass("Humanoid") and not ch:FindFirstChild("HasBuso") then
					local c = commF()
					if c then pcall(function() return c:InvokeServer("Buso") end) end
				end
				task.wait(2)
			end
		end)
		M._core.info("auto buso haki ON")
	end

	-- ESP: highlights the mobs of the quest you currently have, within M.config.espRange studs.
	M.config.espRange = 300
	M._espOn = false
	M._espObjs = {}   -- [model] = { hl = Highlight, bb = BillboardGui, txt = TextLabel }

	-- mob name of the quest on screen (matched against this sea's quest list); nil = no active quest
	function M.espMobName()
		local active, _, txt = M.questState("")
		if active == false then return nil end
		if active and type(txt) == "string" and txt ~= "" and txt ~= "?" then
			local low, best = txt:lower(), nil
			for _, q in ipairs(M.currentList()) do
				if low:find(q.mob:lower(), 1, true) and (not best or #q.mob > #best) then best = q.mob end
			end
			if best then return best end
		end
		local q = M.selected or M.bestForLevel()   -- quest GUI missing / unreadable: use the farm's quest
		return q and q.mob
	end

	local function espClear(e)
		local o = M._espObjs[e]
		if not o then return end
		pcall(function() o.hl:Destroy() end)
		pcall(function() o.bb:Destroy() end)
		M._espObjs[e] = nil
	end
	function M.espClearAll()
		for e in pairs(M._espObjs) do espClear(e) end
	end

	local function espMake(e, part)
		local host = (gethui and gethui()) or game:GetService("CoreGui")
		local hl = Instance.new("Highlight")
		hl.Adornee = e
		hl.FillColor, hl.OutlineColor = Color3.fromRGB(214, 48, 60), Color3.fromRGB(255, 255, 255)
		hl.FillTransparency, hl.OutlineTransparency = 0.6, 0
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Parent = host
		local bb = Instance.new("BillboardGui")
		bb.Adornee = part
		bb.Size = UDim2.fromOffset(140, 30)
		bb.StudsOffset = Vector3.new(0, 4, 0)
		bb.AlwaysOnTop = true
		bb.Parent = host
		local txt = Instance.new("TextLabel")
		txt.Size = UDim2.fromScale(1, 1)
		txt.BackgroundTransparency = 1
		txt.TextColor3 = Color3.fromRGB(255, 255, 255)
		txt.TextStrokeTransparency = 0.3
		txt.Font = Enum.Font.GothamBold
		txt.TextSize = 13
		txt.Parent = bb
		M._espObjs[e] = { hl = hl, bb = bb, txt = txt }
		return M._espObjs[e]
	end

	function M.espStep()
		local h, folder = hrp(), workspace:FindFirstChild("Enemies")
		local mob = M.espMobName()
		if not (h and folder and mob) then M.espClearAll(); return end
		local want, range, cands = mob:lower(), M.config.espRange, {}
		for _, e in ipairs(folder:GetChildren()) do
			if M.base(e.Name):lower() == want then
				local hum = e:FindFirstChildOfClass("Humanoid")
				local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
				if hum and part and hum.Health > 0 then
					local d = (part.Position - h.Position).Magnitude
					if d <= range then cands[#cands + 1] = { e = e, part = part, hum = hum, d = d } end
				end
			end
		end
		table.sort(cands, function(a, b) return a.d < b.d end)
		local keep = {}
		for i = 1, math.min(#cands, 30) do   -- Roblox allows ~31 Highlights at once
			local c = cands[i]
			keep[c.e] = true
			local o = M._espObjs[c.e]
			if o and o.bb.Adornee ~= c.part then espClear(c.e); o = nil end
			o = o or espMake(c.e, c.part)
			o.txt.Text = ("%s [%d]\n%d/%d HP"):format(c.e.Name, math.floor(c.d + 0.5), math.floor(c.hum.Health), math.floor(c.hum.MaxHealth))
		end
		for e in pairs(M._espObjs) do if not keep[e] then espClear(e) end end
	end

	function M.setEsp(on)
		M._espOn = on and true or false
		if not M._espOn then M.espClearAll(); return end
		if not M._core then return end
		M._core.spawn(function()
			while M._espOn do
				pcall(M.espStep)
				task.wait(0.25)
			end
			M.espClearAll()
		end)
	end

	function M.stop()
		M._espOn = false
		M.espClearAll()
		M._statAuto, M._farmOn, M._bossOn, M._nearestOn = false, false, false, false
		M._busoOn = false
		M._target, M._anchor = nil, nil
		local h = hrp()
		if h and h.Anchored then h.Anchored = false end
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI

		-- circle above the fight to dodge mob skills
		local ORBIT_RADIUS, ORBIT_SPEED = 20, 1.5   -- studs, radians per second
		local function orbit()
			local a = os.clock() * ORBIT_SPEED
			return Vector3.new(math.cos(a) * ORBIT_RADIUS, 0, math.sin(a) * ORBIT_RADIUS)
		end

		local function place(e, pos)
			local ep = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
			local hum = e:FindFirstChildOfClass("Humanoid")
			if not (ep and hum and hum.Health > 0) then return end
			if M.config.ownOnly and M.owns(ep) == false then M._pulledAt[e] = nil return end
			if not M._decollided[e] then
				for _, bp in ipairs(e:GetDescendants()) do
					if bp:IsA("BasePart") then bp.CanCollide = false end
				end
				M._decollided[e] = true
			end
			if M.config.freezeMobs and hum.WalkSpeed ~= 0 then hum.WalkSpeed = 0 end
			ep.CFrame = CFrame.new(pos)
			ep.AssemblyLinearVelocity = Vector3.zero
			ep.AssemblyAngularVelocity = Vector3.zero
			return true
		end

		-- one pull pass: claimed mobs ride under the character, camp mobs are stacked on the anchor
		local function pullMobs(h)
			for e in pairs(M._carry) do
				place(e, h.Position - Vector3.new(0, M.config.heightOffset, 0))
			end
			if M.config.bring and M._anchor then
				for e in pairs(M._campSet) do
					local ep = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
					if ep and (ep.Position - M._anchor).Magnitude <= M.config.bringRange and place(e, M._anchor) then
						M._pulledAt[e] = M._pulledAt[e] or os.clock()
					end
				end
			end
		end

		Core.track(RunService.RenderStepped:Connect(function()
			if not (M._farmOn or M._bossOn or M._nearestOn) then return end
			M.boostSim()
			local h = hrp()
			if not h then return end
			if h.Anchored then h.Anchored = false end
			h.AssemblyLinearVelocity = Vector3.zero
			if M._collecting then return end

			if M._bossOn then
				local t = M._target
				local thum = t and t.Parent and t:FindFirstChildOfClass("Humanoid")
				local part = thum and thum.Health > 0 and (t:FindFirstChild("HumanoidRootPart") or t.PrimaryPart) or nil
				if not part then M._target = nil end
				if part and (part.Position - h.Position).Magnitude < M.config.hoverRange then
					-- same treatment as the level farm's mobs: no collision, WalkSpeed 0, no spin (only if we own it)
					if M.config.freezeMobs and not (M.config.ownOnly and M.owns(part) == false) then
						if not M._decollided[t] then
							for _, bp in ipairs(t:GetDescendants()) do
								if bp:IsA("BasePart") then bp.CanCollide = false end
							end
							M._decollided[t] = true
						end
						if thum.WalkSpeed ~= 0 then thum.WalkSpeed = 0 end
						part.AssemblyLinearVelocity = Vector3.zero
						part.AssemblyAngularVelocity = Vector3.zero
					end
					h.CFrame = CFrame.new(part.Position + Vector3.new(0, M.config.heightOffset, 0) + orbit())
				end
				return
			end

			if M._hold then h.CFrame = CFrame.new(M._circle and M._hold + orbit() or M._hold) end
			pullMobs(h)
		end))

		M.pullMobs = pullMobs   -- also used by the gift box farm

		-- second pull right before the frame is replicated: physics runs after RenderStepped, so a mob can
		-- walk off between our pull and the network send, and the server then sees it outside the stack
		Core.track(RunService.Heartbeat:Connect(function()
			if M._bossOn or M._collecting or not (M._farmOn or M._nearestOn) then return end
			local h = hrp()
			if h then pullMobs(h) end
		end))

		local combat = Core.modules.combat
		M.config.nearHeight = M.config.nearHeight or M.config.heightOffset
		M.config.nearDelay = M.config.nearDelay or M.config.attackInterval
		M.config.nearWeapon = M.config.nearWeapon or "Melee"
		if M.config.nearEquip == nil then M.config.nearEquip = true end
		if M.config.nearAll == nil then M.config.nearAll = true end

			Core.info("StreamingEnabled=" .. tostring(workspace.StreamingEnabled))
			Core.info("sync apis: simRadius=" .. tostring(sethiddenproperty ~= nil or setsimulationradius ~= nil)
				.. " isnetworkowner=" .. tostring(isnetworkowner ~= nil))
			if not isnetworkowner then Core.warn("no isnetworkowner: cannot verify mob ownership, using sync wait only") end

		local function buildFarm(page, mobs, bosses, saber, materials)
			local function farmWith(s, fn) fn(s) end
			local weapons = { "Melee", "Sword", "Blox Fruit", "Gun" }
			local function weaponPicker(group)
				UI.dropdown(group, "Weapon", "Weapon held while farming", weapons, function(s)
					M.config.equipType, M.config.nearWeapon = s, s
				end)
			end
			UI.section(page, "FARM")
			UI.toggle(page, "Auto level farm", "Quest + camp centre + bring 300 + attack", false, function(s)
				if s then M.selected, M._curKey = nil, nil end
				M.setFarm(s)
			end)
			UI.gap(page)
			weaponPicker(UI.group(page, "Level farm options"))
			UI.toggle(page, "ESP quest mobs", "Highlight the mobs of your current quest", false, function(s) M.setEsp(s) end)

			UI.toggle(page, "Farm Nearest", "Farm the nearest camp (any type, no quest)", false, function(s) M.setNearestFarm(s) end)
			UI.gap(page)
			local ng = UI.group(page, "Nearest farm options")
			weaponPicker(ng)
			UI.toggle(ng, "Group all mob types", "Pull and hit every mob around the target, not only its own type (raids)", M.config.nearAll,
				function(s) M.config.nearAll = s and true or false; M.resetCamp(); M._nearMob = nil end)

			local sea = bosses == M.bosses and "Sea1" or bosses == M.bosses2 and "Sea2" or "Sea3"
			local byLabel = {}
			local function bossLabels()
				local all, have = {}, {}
				for _, b in ipairs(bosses) do
					all[#all + 1] = b; have[b.name:lower()] = true
					if b.alt then have[b.alt:lower()] = true end
				end
				local info = M._core.modules.info
				if info and info.sea == sea then
					for name, level in pairs(M.scanBosses()) do
						if not have[name:lower()] then all[#all + 1] = { name = name, level = level } end
					end
				end
				table.sort(all, function(x, y)   -- level 0 = không rõ, xếp cuối
					local a, b = x.level > 0 and x.level or 1e9, y.level > 0 and y.level or 1e9
					if a ~= b then return a < b end
					return x.name < y.name
				end)
				local labels = {}
				byLabel = {}
				for _, b in ipairs(all) do
					local text = b.level > 0 and ("%s (Lv %d)"):format(b.name, b.level) or b.name
					labels[#labels + 1] = text; byLabel[text] = b
				end
				return labels
			end
			local bl = bossLabels()
			UI.toggle(page, "Farm Boss", "Go to the boss and kill it on respawn", false, function(s) M.setBossFarm(s) end)
			UI.gap(page)
			local bg = UI.group(page, "Boss farm options")
			weaponPicker(bg)
			local bossList = UI.dropdown(bg, "Boss", "Boss to farm (long respawn)", bl, function(sel)
				M.selectedBoss = byLabel[sel] or M.selectedBoss
			end)
			UI.button(bg, "Quét lại boss", "Thêm boss mà game đang có vào danh sách", function()
				bossList.SetOptions(bossLabels())
				UI.notify("Đã cập nhật danh sách boss")
			end)
			M._core.spawn(function() task.wait(8); bossList.SetOptions(bossLabels()) end)
			if saber then
				UI.toggle(UI.page("Saber"), "Auto Saber", "Farm the Saber Expert to unlock the Saber", false, function(s)
					if s then for _, b in ipairs(bosses) do if b.name == "Saber Expert" then M.selectedBoss = b; break end end end
					M.setBossFarm(s)
				end)
			end

			if materials then
				local mlabels = {}
				for _, m in ipairs(materials) do mlabels[#mlabels + 1] = m.mat .. "  (" .. m.mob .. ")" end
				UI.toggle(page, "Material Farm", "Farm the source mob of the selected material", false, function(s) farmWith(s, M.setMaterialFarm) end)
				UI.gap(page)
				local mg = UI.group(page, "Material farm options")
				weaponPicker(mg)
				UI.dropdown(mg, "Material", "Material to farm (its source mob)", mlabels, function(sel)
					for _, m in ipairs(materials) do if (m.mat .. "  (" .. m.mob .. ")") == sel then M._matMob = m.mob; break end end
				end)
			end

			UI.section(page, "STATS")
			UI.dropdown(page, "Stat", "Stat to level up", M.stats, function(s) M.config.stat = s end)
			UI.slider(page, "Amount", "Points per add", 1, 100, M.config.statAmount, function(v) M.config.statAmount = v end)
			UI.toggle(page, "Auto add points", "Spend points continuously", false, function(s) M.setStatAuto(s) end)
		end

		buildFarm(UI.page("Farm 1"), M.sea1, M.bosses, true, nil)
		buildFarm(UI.page("Farm 2"), M.sea2, M.bosses2, false, M.sea2materials)
		buildFarm(UI.page("Farm 3"), M.sea3, M.bosses3, false, M.sea3materials)
		M.setBuso(true)   -- always on, no button

		Core.register("farm", M)
		return M
	end

	return M
end

local function createInfo()
	-- Info: status tab (executor, sea, player, logs).
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local LP = Players.LocalPlayer

	local M = {}
	M.VERSION = "v1.9.53"
	M._start = os.clock()
	M.sea = "Sea1"

	local function dataVal(name)
		local ok, v = pcall(function() return LP.Data[name].Value end)
		return ok and v or nil
	end

	local function equipped(tip)
		for _, pool in ipairs({ LP.Character, LP:FindFirstChild("Backpack") }) do
			if pool then
				for _, t in ipairs(pool:GetChildren()) do
					if t:IsA("Tool") and t.ToolTip == tip then return t.Name end
				end
			end
		end
		return "-"
	end

	local function comma(n)
		if type(n) ~= "number" then return tostring(n) end
		local s = tostring(math.floor(n))
		local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
		return (out:gsub("^,", ""))
	end

	local function uptime()
		local s = math.floor(os.clock() - M._start)
		return ("%02d:%02d:%02d"):format(math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60)
	end

	local function executorName()
		local ok, name, ver = pcall(function() return identifyexecutor() end)
		if ok and name then return (ver and ver ~= "") and (tostring(name) .. " " .. tostring(ver)) or tostring(name) end
		local ok2, n2 = pcall(function() return getexecutorname() end)
		if ok2 and n2 then return tostring(n2) end
		return "Unknown"
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI
		local page = UI.page("Info")
		local v = {}

		UI.section(page, "SCRIPT")
		v.sea = UI.stat(page, "Sea")
		v.version = UI.stat(page, "Version")
		v.executor = UI.stat(page, "Executor")
		v.uptime = UI.stat(page, "Uptime")

		UI.section(page, "PLAYER")
		v.level = UI.stat(page, "Level")
		v.beli = UI.stat(page, "Beli")
		v.frag = UI.stat(page, "Fragments")
		v.race = UI.stat(page, "Race")

		UI.section(page, "LOADOUT")
		v.fruit = UI.stat(page, "Fruit")
		v.sword = UI.stat(page, "Sword")
		v.gun = UI.stat(page, "Gun")
		v.melee = UI.stat(page, "Melee")

		v.version.Text = M.VERSION
		v.executor.Text = executorName()

		Core.spawn(function()
			while true do
				local ok, sea = pcall(function() return require(RS.Util.Realm).getCurrentSeaAsync() end)
				if ok and sea then M.sea = sea; UI.setSea(sea) end
				v.sea.Text = M.sea
				v.uptime.Text = uptime()
				v.level.Text = tostring(dataVal("Level") or "?")
				v.beli.Text = comma(dataVal("Beli") or 0)
				v.frag.Text = comma(dataVal("Fragments") or 0)
				v.race.Text = tostring(dataVal("Race") or "?")
				v.fruit.Text = tostring(dataVal("DevilFruit") or "None")
				v.sword.Text = equipped("Sword")
				v.gun.Text = equipped("Gun")
				v.melee.Text = equipped("Melee")
				task.wait(2)
			end
		end)

		Core.register("info", M)
		return M
	end

	return M
end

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

local function createExtras()
	-- Extras: auto chest, auto fruit, auto Katakuri (Cake Prince), server age, theme.
	local Players = game:GetService("Players")
	local CollectionService = game:GetService("CollectionService")
	local LP = Players.LocalPlayer
	local OLD_SERVER = 4 * 3600

	local M = {}
	M._visited = setmetatable({}, { __mode = "k" })

	local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
	local function farming()
		local f = M._core.modules.farm
		local g = M._core.modules.gift
		return (g and g.isOn()) or (f and (f._farmOn or f._bossOn or f._nearestOn))
	end
	local function serverAge() return workspace.DistributedGameTime end

	-- fly to a part and touch it; true when we arrived
	-- retarget(part) -> true: a better target appeared, stop (returns false, true).
	local function reach(part, alive, retarget)
		local tp = M._core.modules.teleport
		local deadline = os.clock() + 90
		local spins = 0
		while alive() and part.Parent and part.CanTouch and not part:GetAttribute("IsDisabled") and os.clock() < deadline do
			local h = hrp()
			if not h then return false end
			if (h.Position - part.Position).Magnitude < 8 then
				local loadT = os.clock() + 5
				while part.Parent and not part:IsDescendantOf(workspace) and os.clock() < loadT do task.wait(0.1) end
				if not part:IsDescendantOf(workspace) then return false end
				if firetouchinterest then
					pcall(function() firetouchinterest(h, part, 0); firetouchinterest(h, part, 1) end)
				end
				h.CFrame = part.CFrame
				local untilT = os.clock() + 0.5
				while part.Parent and part.CanTouch and not part:GetAttribute("IsDisabled") and os.clock() < untilT do task.wait(0.05) end
				return not (part.Parent and part.CanTouch and not part:GetAttribute("IsDisabled"))
			end
			spins = spins + 1
			if retarget and spins % 3 == 0 and retarget(part) then return false, true end
			tp.go(part.Position)
			task.wait(0.15)
		end
		return false
	end

	local function nearest(list)
		local h, best, bestDist = hrp(), nil, math.huge
		if not h then return nil end
		for _, e in ipairs(list) do
			local d = (e.part.Position - h.Position).Magnitude
			if d < bestDist then best, bestDist = e, d end
		end
		return best
	end

	-- ===== Chests =====
	-- The client keeps far chests too (tagged, parked under ReplicatedStorage.Unloaded), so the
	-- tag list is enough: no island tour. Places further than MAX_RANGE are skipped, except the portal zones
	-- (Fishman Island, Cursed Ship): Teleport.go takes the portal there by itself.
	local MAX_RANGE = 15000
	function M.nearestChest()
		local list = {}
		local tp = M._core and M._core.modules.teleport
		for _, o in ipairs(CollectionService:GetTagged("_ChestTagged")) do
			local part = o:IsA("BasePart") and o or o:FindFirstChildWhichIsA("BasePart")
			if part and part.CanTouch and not (o:GetAttribute("IsDisabled") or part:GetAttribute("IsDisabled"))
				and (part.Position.Magnitude < MAX_RANGE or (tp and tp.portalZone(part.Position))) and (M._visited[part] or 0) < os.clock() then
				list[#list + 1] = { part = part }
			end
		end
		local e = nearest(list)
		return e and e.part
	end

	-- a chest that spawned (or loaded) clearly closer than the one we are flying to takes over
	local function nearer(cur)
		local h = hrp()
		local c = M.nearestChest()
		if not (h and c) or c == cur then return false end
		return (c.Position - h.Position).Magnitude + 40 < (cur.Position - h.Position).Magnitude
	end

	function M.collectChests(alive, limit)
		local n = 0
		while alive() and n < (limit or math.huge) do
			local part = M.nearestChest()
			if not part then break end
			local h0 = hrp()
			if h0 then M._core.info(("chest -> %d studs"):format((part.Position - h0.Position).Magnitude)) end
			local got, switched = reach(part, alive, nearer)
			if got then n = n + 1 end
			-- skip for 30s only (not forever), and not at all if we were interrupted or switched to a nearer chest
			if alive() and not switched then M._visited[part] = os.clock() + 30 end
		end
		M._core.modules.teleport.cancel()
		return n
	end

	function M.setChest(on)
		M._chestOn = on
		M._chestGen = (M._chestGen or 0) + 1
		local gen = M._chestGen
		if not on then if M._core then M._core.modules.teleport.abort() end return end
		M._core.spawn(function()
			local function alive() return M._chestOn and gen == M._chestGen and not farming() end
			while M._chestOn and gen == M._chestGen do
				if alive() then M.collectChests(alive) end
				task.wait(1)
			end
		end)
	end

	-- ===== Fruits (also feeds the existing hook inside the level farm) =====
	function M.nearestGroundFruit(skip)
		local list = {}
		for _, o in ipairs(workspace:GetChildren()) do
			if (o:IsA("Tool") or o:IsA("Model")) and o.Name:find("Fruit") and not (skip and skip[o]) then
				local part = o:FindFirstChild("Handle") or o:FindFirstChildWhichIsA("BasePart")
				if part then list[#list + 1] = { obj = o, part = part } end
			end
		end
		local e = nearest(list)
		if e then return e.obj, e.part end
	end

	function M.setFruit(on)
		M._collect = on
		M._fruitGen = (M._fruitGen or 0) + 1
		local gen = M._fruitGen
		if not on then
			if M._core and not farming() then M._core.modules.teleport.abort() end
			return
		end
		M._core.spawn(function()
			local skip = setmetatable({}, { __mode = "k" })
			local function alive() return M._collect and gen == M._fruitGen and not farming() end
			while M._collect and gen == M._fruitGen do
				if alive() then
					local fruit, part = M.nearestGroundFruit(skip)
					if fruit then
						M._ui.notify("Fruit: " .. fruit.Name)
						reach(part, alive)
						skip[fruit] = true
					end
				end
				task.wait(2)
			end
		end)
	end

	-- ===== Random / store / drop =====
	local function commF(...)
		local args = table.pack(...)
		local ok, res = pcall(function()
			return game:GetService("ReplicatedStorage").Remotes.CommF_:InvokeServer(table.unpack(args, 1, args.n))
		end)
		if ok then return res end
	end

	-- fruit items only (a fruit already eaten has no " Fruit" in its tool name)
	local function heldFruits()
		local list = {}
		for _, pool in ipairs({ LP.Character, LP:FindFirstChild("Backpack") }) do
			if pool then
				for _, t in ipairs(pool:GetChildren()) do
					if t:IsA("Tool") and t.Name:find("Fruit") then list[#list + 1] = t end
				end
			end
		end
		return list
	end

	local function every(key, on, interval, fn)
		M[key] = on
		local gk = key .. "Gen"
		M[gk] = (M[gk] or 0) + 1
		local gen = M[gk]
		if not on then return end
		M._core.spawn(function()
			while M[key] and M[gk] == gen do
				pcall(fn)
				task.wait(interval)
			end
		end)
	end

	-- The gacha has a 2 h cooldown kept by the server. The last roll is saved to a file so the countdown
	-- survives a rejoin; a roll made by hand at the NPC is not seen until the next attempt.
	local ROLL_CD = 2 * 3600
	local ROLL_FILE = "BF_random_" .. tostring(LP.UserId) .. ".txt"
	M._rollReady = nil   -- os.time() when the next roll is allowed; nil = never recorded
	M._rollNote = nil    -- server answer of the last failed roll
	pcall(function() M._rollReady = tonumber(readfile(ROLL_FILE)) end)

	local function saveReady(t)
		M._rollReady, M._rollNote = t, nil
		pcall(writefile, ROLL_FILE, tostring(t))
	end

	-- "1h 20m", "1 hour, 20 minutes" or "01:20:00" -> seconds (nil when the text has no time)
	local function waitFrom(text)
		local h, m, sec = text:match("(%d+):(%d%d):(%d%d)")
		if not h then
			local low = text:lower()
			h, m, sec = low:match("(%d+)%s*h"), low:match("(%d+)%s*m"), low:match("(%d+)%s*s")
		end
		local total = (tonumber(h) or 0) * 3600 + (tonumber(m) or 0) * 60 + (tonumber(sec) or 0)
		if total > 0 and total <= ROLL_CD then return total end
	end

	local function fruitSet()
		local set = {}
		for _, t in ipairs(heldFruits()) do set[t] = true end
		return set
	end

	local function roll()
		local before = fruitSet()
		local res = commF("Cousin", "Buy")
		local got = res == 1 or res == true
		for _ = 1, 10 do
			for _, t in ipairs(heldFruits()) do if not before[t] then got = true end end
			if got then break end
			task.wait(0.3)
		end
		M._core.info("random fruit:", tostring(res), got and "OK" or "failed")
		if got then saveReady(os.time() + ROLL_CD) return end
		local wait = type(res) == "string" and waitFrom(res)
		if wait then saveReady(os.time() + wait)
		else M._rollNote = res ~= nil and tostring(res) or "không có phản hồi" end
	end

	function M.rollStatus()
		local left = M._rollReady and (M._rollReady - os.time()) or 0
		if left > 0 then
			return ("Còn %dh %02dm %02ds"):format(math.floor(left / 3600), math.floor(left % 3600 / 60), left % 60)
		end
		if M._rollNote then return "Chưa được: " .. M._rollNote end
		return M._rollReady and "Sẵn sàng" or "Sẵn sàng (chưa ghi nhận)"
	end

	function M.setRandom(on)
		local tried = -math.huge
		every("_random", on, 1, function()
			if (M._rollReady or 0) > os.time() or os.clock() - tried < 60 then return end
			tried = os.clock()
			roll()
		end)
	end

	function M.setStore(on)
		local failed = setmetatable({}, { __mode = "k" })
		every("_store", on, 3, function()
			for _, t in ipairs(heldFruits()) do
				local name = t:GetAttribute("OriginalName")
				if name and (failed[t] or 0) < os.clock() then
					local res = commF("StoreFruit", name, t)
					if res ~= true then failed[t] = os.clock() + 60 end   -- storage full / already owned
				end
			end
		end)
	end

	function M.setDrop(on)
		every("_drop", on, 2, function()
			local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			local t = heldFruits()[1]
			local eat = t and t:FindFirstChild("EatRemote")
			if not (hum and eat) then return end
			hum:EquipTool(t)
			task.wait(0.3)
			eat:InvokeServer("Drop")
			M._core.info("dropped", t.Name)
		end)
	end

	-- ===== Katakuri / Cake Prince (Sea 3) =====
	local CAKE_MOBS = { "Cookie Crafter", "Cake Guard", "Baking Staff", "Head Baker" }

	-- the raid boss only exists inside the Dimensional Shift (very high up); it is never flown to blindly
	local function findPrince(farm)
		for _, folder in ipairs({ workspace:FindFirstChild("Enemies"), game:GetService("ReplicatedStorage") }) do
			for _, o in ipairs(folder and folder:GetChildren() or {}) do
				local name = o:IsA("Model") and farm.base(o.Name)
				if name == "Cake Prince" or name == "Dough King" then
					local hum = o:FindFirstChildOfClass("Humanoid")
					if not hum or hum.Health > 0 then return o, name end
				end
			end
		end
	end

	local function openMirror()
		local map = workspace:FindFirstChild("Map")
		local cake = map and map:FindFirstChild("CakeLoaf")
		local mirror = cake and cake:FindFirstChild("BigMirror")
		local part = mirror and mirror:FindFirstChild("Other")
		if part and part:IsA("BasePart") and part.Transparency == 0 then return part end
	end

	function M.setKatakuri(on, label)
		local farm = M._core.modules.farm
		M._kataOn = on
		M._kataGen = (M._kataGen or 0) + 1
		local gen = M._kataGen
		local function alive() return M._kataOn and gen == M._kataGen end
		local mode
		local function switch(to, mob)
			if mode == to then return end
			if mode == "boss" then farm.setBossFarm(false) end
			if mode == "mobs" then farm.setFarm(false) end
			mode = to
			if to == "boss" then
				farm.selectedBoss = { name = "Cake Prince", alt = "Dough King", level = 2200 }
				farm.setBossFarm(true)
			elseif to == "mobs" then
				farm.setFarm(true, mob)
			end
		end
		if not on then
			if not M._kataRan then return end   -- restoring a config must not stop another farm
			M._kataRan = false
			farm.setBossFarm(false)
			farm.setFarm(false)
			M._core.modules.teleport.abort()
			label.Text = "Off"
			return
		end
		M._kataRan = true
		M._core.spawn(function()
			local idx, emptyAt, askAt, last = 1, nil, 0, nil
			while alive() do
				local prince, name = findPrince(farm)
				local h = hrp()
				local part = prince and (prince:FindFirstChild("HumanoidRootPart") or prince.PrimaryPart)
				if part and h and (part.Position - h.Position).Magnitude < 3000 then
					last = prince
					switch("boss")
					label.Text = "Đang đánh " .. name
				elseif prince or openMirror() then
					switch("portal")
					local mirror = openMirror()
					if mirror then
						label.Text = "Bay vào gương"
						reach(mirror, function() return alive() and openMirror() ~= nil end)
					else
						label.Text = "Boss đã ra: hãy vào gương thủ công"
					end
				else
					local hum = last and last:FindFirstChildOfClass("Humanoid")
					if last and (not hum or hum.Health <= 0) and serverAge() > OLD_SERVER then
						switch("chest")
						label.Text = "Server > 4h: nhặt rương"
						M.collectChests(function() return alive() and not farming() end)
					end
					last = nil
					if os.clock() - askAt > 10 then
						askAt = os.clock()
						local res = commF("CakePrinceSpawner")
						if type(res) == "string" then M._kataInfo = res end
					end
					if mode ~= "mobs" then
						switch("mobs", CAKE_MOBS[idx])
						emptyAt = nil
					elseif #farm.aliveMobs(CAKE_MOBS[idx]) == 0 then
						emptyAt = emptyAt or os.clock()
						if os.clock() - emptyAt > 6 then
							idx = idx % #CAKE_MOBS + 1
							emptyAt, mode = nil, nil
							switch("mobs", CAKE_MOBS[idx])
						end
					else
						emptyAt = nil
					end
					label.Text = M._kataInfo or ("Đang farm " .. CAKE_MOBS[idx])
				end
				task.wait(1)
			end
		end)
	end

	function M.stop()
		M._chestOn, M._collect, M._kataOn = false, false, false
		M._random, M._store, M._drop = false, false, false
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI

		local tpPage = UI.page("Collect")
		UI.toggle(tpPage, "Auto chest", "Fly to chests (pauses while farming)", false, function(s) M.setChest(s) end)

		local fp = UI.page("Fruit")
		local tPick, tDrop
		UI.toggle(fp, "Auto random trái", "Mua trái ngẫu nhiên khi hết hồi (tốn Beli)", false, function(s) M.setRandom(s) end)
		local rollStat = UI.stat(fp, "Random")
		Core.spawn(function()
			while true do
				rollStat.Text = M.rollStatus()
				task.wait(1)
			end
		end)
		tPick = UI.toggle(fp, "Auto nhặt trái", "Nhặt trái rơi trên map", false, function(s)
			if s and tDrop and tDrop.Get() then tDrop.Set(false) end
			M.setFruit(s)
		end)
		UI.toggle(fp, "Auto cất trái", "Cất trái vào kho", false, function(s)
			if s and tDrop and tDrop.Get() then tDrop.Set(false) end
			M.setStore(s)
		end)
		tDrop = UI.toggle(fp, "Auto thả trái", "THẢ mọi trái đang cầm trong túi", false, function(s)
			if s then
				if tPick.Get() then tPick.Set(false) end
				local st = UI._controls["Fruit/Auto cất trái"]
				if st and st.get() then st.set(false) end
			end
			M.setDrop(s)
		end)
		UI._controls["Fruit/Auto thả trái"] = nil       -- never restored from a saved config
		UI._controls["Fruit/Auto random trái"] = nil

		local page = UI.page("Katakuri")
		UI.section(page, "KATAKURI")
		local label = UI.stat(page, "Katakuri")
		label.Text = "Off"
		UI.toggle(page, "Auto Katakuri", "Kill Cake Prince; chests after, if server > 4h", false, function(s) M.setKatakuri(s, label) end)

		local info = UI.page("Info")
		UI.section(info, "SERVER")
		local age = UI.stat(info, "Server age")
		Core.spawn(function()
			while true do
				local s = math.floor(serverAge())
				age.Text = ("%dh %02dm"):format(math.floor(s / 3600), math.floor(s % 3600 / 60))
				task.wait(10)
			end
		end)

		UI.toggle(UI.page("Config"), "White theme", "Switch between black and white", false, function(s) UI.setLight(s) end)

		Core.register("fruits", M)
		return M
	end

	return M
end

local function createPort()
	-- Port: features carried over from CuongHub that BF-v3 did not have.
	-- Shop, Utility (fly / no clip / speed / jump / anti AFK / auto haki + race), ESP, Misc (codes, server hop,
	-- teams, graphics), Travel (world travel, portals, NPCs), player teleport / spectate.
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local Lighting = game:GetService("Lighting")
	local TeleportService = game:GetService("TeleportService")
	local HttpService = game:GetService("HttpService")
	local CollectionService = game:GetService("CollectionService")
	local StarterGui = game:GetService("StarterGui")
	local UIS = game:GetService("UserInputService")
	local LP = Players.LocalPlayer

	local M = { _gen = {}, _on = {}, flySpeed = 50, speedValue = 50, jumpValue = 100 }

	local PID = game.PlaceId
	local SEA = ((PID == 2753915549 or PID == 85211729168715) and 1)
		or ((PID == 4442272183 or PID == 79091703265657) and 2)
		or ((PID == 7449423635 or PID == 100117331123089) and 3) or 0

	local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
	local function humanoid() local ch = LP.Character; return ch and ch:FindFirstChildOfClass("Humanoid") end
	local function remote(name)
		local r = RS:FindFirstChild("Remotes")
		return r and r:FindFirstChild(name)
	end
	local function commF(...)
		local r = remote("CommF_")
		if not r then return nil end
		local args = table.pack(...)
		local ok, res = pcall(function() return r:InvokeServer(table.unpack(args, 1, args.n)) end)
		if ok then return res end
	end
	local function commE(...)
		local r = remote("CommE")
		if not r then return end
		local args = table.pack(...)
		pcall(function() r:FireServer(table.unpack(args, 1, args.n)) end)
	end

	-- one background loop per key; turning it off (or on again) retires the older loop
	local function setLoop(key, on, interval, fn)
		M._gen[key] = (M._gen[key] or 0) + 1
		M._on[key] = on and true or false
		if not on then return end
		local gen = M._gen[key]
		M._core.spawn(function()
			while M._on[key] and M._gen[key] == gen do
				pcall(fn)
				task.wait(interval)
			end
		end)
	end

	local function notify(t) if M._ui then M._ui.notify(t) end end

	-- ===================== SHOP =====================
	-- { label, remote args... } : every entry fires CommF_:InvokeServer(args)
	local SHOP = {
		{ "ABILITIES", {
			{ "Buso", "BuyHaki", "Buso" }, { "Geppo", "BuyHaki", "Geppo" },
			{ "Soru", "BuyHaki", "Soru" }, { "Ken", "KenTalk", "Buy" },
		} },
		{ "VÕ V1", {
			{ "Black Leg", "BuyBlackLeg" }, { "Electro", "BuyElectro" }, { "Fishman Karate", "BuyFishmanKarate" },
			{ "Dragon Claw", "BlackbeardReward", "DragonClaw", "2" },
		} },
		{ "VÕ V2", {
			{ "Death Step", "BuyDeathStep" }, { "Sharkman Karate", "BuySharkmanKarate" },
			{ "Electric Claw", "BuyElectricClaw" }, { "Dragon Talon", "BuyDragonTalon" },
		} },
		{ "VÕ ĐẶC BIỆT", {
			{ "Superhuman", "BuySuperhuman" }, { "Godhuman", "BuyGodhuman" }, { "Sanguine Art", "BuySanguineArt" },
		} },
		{ "SWORDS", {
			{ "Cutlass", "BuyItem", "Cutlass" }, { "Katana", "BuyItem", "Katana" }, { "Iron Mace", "BuyItem", "Iron Mace" },
			{ "Duel Katana", "BuyItem", "Duel Katana" }, { "Triple Katana", "BuyItem", "Triple Katana" },
			{ "Pipe", "BuyItem", "Pipe" }, { "Dual-Headed Blade", "BuyItem", "Dual-Headed Blade" },
			{ "Bisento", "BuyItem", "Bisento" }, { "Soul Cane", "BuyItem", "Soul Cane" },
		} },
		{ "GUNS", {
			{ "Slingshot", "BuyItem", "Slingshot" }, { "Musket", "BuyItem", "Musket" },
			{ "Flintlock", "BuyItem", "Flintlock" }, { "Dual Flintlock", "BuyItem", "Dual Flintlock" },
			{ "Refined Flintlock", "BuyItem", "Refined Flintlock" }, { "Cannon", "BuyItem", "Cannon" },
			{ "Kabucha", "BlackbeardReward", "Slingshot", "2" }, { "Bizarre Rifle", "Ectoplasm", "Buy", 1 },
		} },
		{ "ACCESSORIES", {
			{ "Tomoe Ring", "BuyItem", "Tomoe Ring" }, { "Black Cape", "BuyItem", "Black Cape" },
			{ "Swordsman Hat", "BuyItem", "Swordsman Hat" }, { "Ghoul Mask", "Ectoplasm", "Buy", 2 },
		} },
		{ "STATS / RACE", {
			{ "Refund Stats", "BlackbeardReward", "Refund", "2" }, { "Reroll Race", "BlackbeardReward", "Reroll", "2" },
			{ "Ghoul Race", "Ectoplasm", "Change", 4 }, { "Cyborg Race (2.5k fragments)", "CyborgTrainer", "Buy" },
		} },
		{ "SWORD DEALERS", {
			{ "True Triple Katana", "MysteriousMan", "2" }, { "Buso colors", "ColorsDealer", "2" },
		} },
	}

	local function comma(n)
		local t = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
		return (t:gsub("^,", ""))
	end

	local function openFruitShop()
		commF("GetFruits")
		local pg = LP:FindFirstChild("PlayerGui")
		local main = pg and pg:FindFirstChild("Main")
		local win = main and (main:FindFirstChild("FruitShopAndDealer", true) or main:FindFirstChild("FruitShop", true))
		if not win then notify("Không tìm thấy khung shop trái của game") return end
		if win:IsA("ScreenGui") then win.Enabled = true else win.Visible = true end
	end

	local function buildFruitStock(UI, page)
		UI.section(page, "SHOP TRÁI")
		UI.button(page, "Mở khung shop bán trái", "Hiện cửa hàng trái của game", openFruitShop)
		local timer = UI.stat(page, "Làm mới sau")
		local out = UI.output(page)
		out.Text = "Đang tải..."
		local busy = false
		local function refresh()
			if busy then return end
			busy = true
			task.spawn(function()
				local list = commF("GetFruits")
				if type(list) == "table" then
					local sale = {}
					for _, f in pairs(list) do
						if type(f) == "table" and f.OnSale then sale[#sale + 1] = f end
					end
					table.sort(sale, function(a, b) return (a.Price or 0) < (b.Price or 0) end)
					local lines = {}
					for _, f in ipairs(sale) do
						lines[#lines + 1] = ("%s  -  $%s"):format(tostring(f.Name), comma(f.Price or 0))
					end
					out.Text = #lines > 0 and table.concat(lines, "\n") or "Không có trái nào đang bán"
				else
					out.Text = "Không đọc được kho trái"
				end
				busy = false
			end)
		end
		UI.button(page, "Tải lại danh sách", "Đọc lại các trái đang bán", refresh)
		M._core.spawn(function()
			local last
			while true do
				local now = os.time()   -- UTC epoch: the dealer restocks at 00/04/08/12/16/20 UTC
				local slot = math.floor(now / 14400)
				local left = 14400 - now % 14400
				timer.Text = ("%dh %02dm %02ds"):format(math.floor(left / 3600), math.floor(left % 3600 / 60), left % 60)
				if slot ~= last and (not last or now % 14400 >= 5) then last = slot; refresh() end
				task.wait(1)
			end
		end)
	end

	local function buildShop(UI, page)
		buildFruitStock(UI, page)
		for _, group in ipairs(SHOP) do
			UI.section(page, group[1])
			for _, item in ipairs(group[2]) do
				local args = {}
				for i = 2, #item do args[#args + 1] = item[i] end
				UI.button(page, "Buy " .. item[1], "Sends the shop request (costs in-game currency)", function()
					local res = commF(table.unpack(args))
					notify(("Buy %s: %s"):format(item[1], res ~= nil and tostring(res) or "sent"))
				end)
			end
		end
		UI.section(page, "LEGENDARY SWORD DEALER")
		UI.button(page, "Buy Legendary Sword", "Tries the three dealer slots", function()
			for _, n in ipairs({ "1", "2", "3" }) do commF("LegendarySwordDealer", n) end
			notify("Legendary Sword dealer: sent")
		end)
	end

	-- ===================== TRAVEL =====================
	local PORTALS = {
		["Sky"] = Vector3.new(-7894, 5547, -380),
		["UnderWater"] = Vector3.new(61163, 11, 1819),
		["SwanRoom"] = Vector3.new(2285, 15, 905),
		["Cursed Ship"] = Vector3.new(923, 126, 32852),
		["Castle On The Sea"] = Vector3.new(-5097.93164, 316.447021, -3142.66602),
		["Mansion Cafe"] = Vector3.new(-12471.1699, 374.94024, -7551.6777),
		["Hydra Teleport"] = Vector3.new(5643.4526, 1013.0859, -340.51025),
		["Canvendish Room"] = Vector3.new(5314.5464, 22.56222, -127.06755),
		["Temple of Time"] = Vector3.new(28310.0234, 14895.1123, 109.456741),
	}
	local PORTAL_BY_SEA = {
		[1] = { "Sky", "UnderWater" },
		[2] = { "SwanRoom", "Cursed Ship" },
		[3] = { "Castle On The Sea", "Mansion Cafe", "Hydra Teleport", "Canvendish Room", "Temple of Time" },
	}

	local function npcFolder()
		local f = workspace:FindFirstChild("NPCs")
		if f and #f:GetChildren() > 0 then return f end
		return RS:FindFirstChild("NPCs")
	end
	local function npcNames()
		local names, f = {}, npcFolder()
		if f then for _, n in ipairs(f:GetChildren()) do names[#names + 1] = n.Name end end
		table.sort(names)
		if #names == 0 then names = { "(none)" } end
		return names
	end
	local function npcPos(name)
		local f = npcFolder()
		local n = f and f:FindFirstChild(name)
		if not n then return nil end
		local ok, cf = pcall(function() return n:GetPivot() end)
		return ok and cf.Position or nil
	end

	local function buildTravel(UI, page)
		local tp = M._core.modules.teleport
		UI.section(page, "WORLD TRAVEL")
		UI.button(page, "Travel East Blue (Sea 1)", "TravelMain", function() commF("TravelMain") end)
		UI.button(page, "Travel Dressrosa (Sea 2)", "TravelDressrosa", function() commF("TravelDressrosa") end)
		UI.button(page, "Travel Zou (Sea 3)", "TravelZou", function() commF("TravelZou") end)

		UI.section(page, "PORTALS")
		local plist = PORTAL_BY_SEA[SEA]
		if not plist then
			plist = {}
			for k in pairs(PORTALS) do plist[#plist + 1] = k end
			table.sort(plist)
		end
		local pdd = UI.dropdown(page, "Portal", "Entrance to use (this sea)", plist, function(_) end)
		UI.button(page, "Use portal", "requestEntrance to the selected portal", function()
			local p = PORTALS[pdd.Get()]
			if p then commF("requestEntrance", p) end
		end)

		UI.section(page, "NPCS")
		local ndd = UI.dropdown(page, "NPC", "NPC to fly to", npcNames(), function(_) end)
		M._npcToggle = UI.toggle(page, "Fly to NPC", "Fly to the selected NPC and stop there", false, function(on)
			setLoop("npc", on, 0.6, function()
				local p = npcPos(ndd.Get())
				local h = hrp()
				if not (p and h) then return end
				if (h.Position - p).Magnitude > 12 then
					tp.go(p + Vector3.new(0, 3, 0))
				else
					tp.cancel()
					M._on.npc = false
					task.defer(function() if M._npcToggle then M._npcToggle.Set(false) end end)
				end
			end)
		end)
	end

	-- ===================== PLAYERS (teleport / spectate by name) =====================
	local function findPlayer(txt)
		txt = (txt or ""):lower()
		if txt == "" then return nil end
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LP and (p.Name:lower():sub(1, #txt) == txt or p.DisplayName:lower():sub(1, #txt) == txt) then return p end
		end
	end

	local function buildPlayers(UI, page)
		UI.section(page, "SELECTED PLAYER")
		local box = UI.textbox(page, "Player name (start of name)...")
		UI.button(page, "Fly to player", "Fly to the player typed above", function()
			local p = findPlayer(box.Text)
			local hr = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			if hr then M._core.modules.teleport.go(hr.Position + Vector3.new(0, 3, 0)) else notify("Player not found") end
		end)
		UI.toggle(page, "Spectate player", "Camera follows the player typed above", false, function(on)
			local cam = workspace.CurrentCamera
			if not cam then return end
			if on then
				local p = findPlayer(box.Text)
				local hm = p and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
				if hm then cam.CameraSubject = hm else notify("Player not found") end
			else
				local own = humanoid()
				if own then cam.CameraSubject = own end
			end
		end)
		UI.toggle(page, "Auto enable PvP", "Keeps PvP switched on", false, function(on)
			setLoop("pvp", on, 5, function() commF("EnablePvp") end)
		end)
	end

	-- ===================== UTILITY =====================
	function M.setFly(on)
		if M._flyConn then M._flyConn:Disconnect(); M._flyConn = nil end
		if M._flyBV then M._flyBV:Destroy(); M._flyBV = nil end
		if not on then return end
		M._flyConn = RunService.Heartbeat:Connect(function()
			local h, hm, cam = hrp(), humanoid(), workspace.CurrentCamera
			if not (h and hm and cam) then return end
			if not (M._flyBV and M._flyBV.Parent) then
				local bv = Instance.new("BodyVelocity")
				bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
				bv.Velocity = Vector3.zero
				bv.Parent = h
				M._flyBV = bv
			end
			local dir = hm.MoveDirection
			if dir.Magnitude > 0 then
				local look = cam.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if flat.Magnitude > 0 then
					dir = dir + Vector3.new(0, look.Y * dir:Dot(flat.Unit), 0)
				end
			end
			if UIS:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
			if UIS:IsKeyDown(Enum.KeyCode.LeftShift) then dir = dir - Vector3.new(0, 1, 0) end
			M._flyBV.Velocity = (dir.Magnitude > 0) and (dir.Unit * M.flySpeed) or Vector3.zero
		end)
		M._core.track(M._flyConn)
	end

	function M.setNoClip(on)
		if M._clipConn then M._clipConn:Disconnect(); M._clipConn = nil end
		if not on then return end
		M._clipConn = RunService.Stepped:Connect(function()
			local ch = LP.Character
			if not ch then return end
			for _, p in ipairs(ch:GetDescendants()) do
				if p:IsA("BasePart") then p.CanCollide = false end
			end
		end)
		M._core.track(M._clipConn)
	end

	function M.setAntiAfk(on)
		if M._afkConn then M._afkConn:Disconnect(); M._afkConn = nil end
		if not on then return end
		local VU = game:GetService("VirtualUser")
		M._afkConn = LP.Idled:Connect(function()
			pcall(function() VU:CaptureController(); VU:ClickButton2(Vector2.new()) end)
		end)
		M._core.track(M._afkConn)
	end

	function M.setSpeed(on)
		local hm = humanoid()
		if on and hm and not M._origSpeed then M._origSpeed = hm.WalkSpeed end
		setLoop("speed", on, 0.2, function()
			local h = humanoid()
			if h then h.WalkSpeed = M.speedValue end
		end)
		if not on and hm and M._origSpeed then hm.WalkSpeed = M._origSpeed; M._origSpeed = nil end
	end

	function M.setJump(on)
		local hm = humanoid()
		if on and hm and not M._origJump then M._origJump = hm.JumpPower end
		setLoop("jump", on, 0.2, function()
			local h = humanoid()
			if h then h.UseJumpPower = true; h.JumpPower = M.jumpValue end
		end)
		if not on and hm and M._origJump then hm.JumpPower = M._origJump; M._origJump = nil end
	end

	local function removeVfx(names)
		local eff = RS:FindFirstChild("Effect")
		local box = eff and eff:FindFirstChild("Container")
		if not box then return end
		for _, n in ipairs(names) do
			local o = box:FindFirstChild(n)
			if o then o:Destroy() end
		end
	end

	local function buildUtility(UI, page)
		local combat = M._core.modules.combat

		UI.section(page, "MOVEMENT")
		UI.toggle(page, "Fly", "WASD / thumbstick follows the camera; Space up, Shift down", false, function(on) M.setFly(on) end)
		UI.slider(page, "Fly speed", "Studs per second", 10, 200, M.flySpeed, function(v) M.flySpeed = v end)
		UI.toggle(page, "No clip", "Walk through walls", false, function(on) M.setNoClip(on) end)
		UI.toggle(page, "Custom speed", "Force the walk speed below", false, function(on) M.setSpeed(on) end)
		UI.slider(page, "Walk speed", "Used by Custom speed", 16, 300, M.speedValue, function(v) M.speedValue = v end)
		UI.toggle(page, "Custom jump", "Force the jump power below", false, function(on) M.setJump(on) end)
		UI.slider(page, "Jump power", "Used by Custom jump", 50, 400, M.jumpValue, function(v) M.jumpValue = v end)

		local page = UI.page("Haki")
		UI.section(page, "HAKI / RACE")
		UI.toggle(page, "Auto Observation (Ken)", "Keeps Observation haki on", false, function(on)
			setLoop("ken", on, 1, function() commE("Ken", true) end)
		end)
		UI.toggle(page, "Auto Race V3", "Activates the race ability every 30 s", false, function(on)
			setLoop("v3", on, 30, function() commE("ActivateAbility") end)
		end)
		UI.toggle(page, "Auto Race V4", "Presses Y when the race energy bar is full", false, function(on)
			setLoop("v4", on, 0.5, function()
				local ch = LP.Character
				local e = ch and ch:FindFirstChild("RaceEnergy")
				if e and e.Value == 1 and combat and combat.pressKey then combat.pressKey("Y") end
			end)
		end)
		UI.toggle(page, "Auto set spawn point", "Re-sets the spawn point every 30 s", false, function(on)
			setLoop("spawn", on, 30, function() commF("SetSpawnPoint") end)
		end)

		M.setAntiAfk(true)   -- always on, no button

		local page = UI.page("Effects")
		UI.section(page, "EFFECTS")
		UI.toggle(page, "Remove hit effects", "Deletes slash/hit effects (until you rejoin)", false, function(on)
			setLoop("vfxhit", on, 2, function() removeVfx({ "SlashHit", "CurvedRing", "SwordSlash", "SlashTail" }) end)
		end)
		UI.toggle(page, "Remove death effects", "Deletes death and respawn effects (until you rejoin)", false, function(on)
			setLoop("vfxdeath", on, 2, function() removeVfx({ "Death", "Respawn" }) end)
		end)
	end

	-- ===================== ESP =====================
	local espFolder
	local function ensureFolder()
		if espFolder and espFolder.Parent then return espFolder end
		espFolder = Instance.new("Folder")
		espFolder.Name = "BF_ESP"
		espFolder.Parent = LP:WaitForChild("PlayerGui")
		return espFolder
	end

	local partCache = setmetatable({}, { __mode = "k" })
	local function partOf(o)
		if o:IsA("BasePart") then return o end
		local c = partCache[o]
		if c and c.Parent then return c end
		c = o:FindFirstChild("Handle") or o:FindFirstChildWhichIsA("BasePart", true)
		partCache[o] = c
		return c
	end

	local CATS = {
		Player = { color = Color3.fromRGB(255, 90, 90), scan = function()
			local l = {}
			for _, p in ipairs(Players:GetPlayers()) do
				local hr = p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if hr then l[#l + 1] = { obj = p.Character, part = hr, text = p.Name } end
			end
			return l
		end },
		Chest = { color = Color3.fromRGB(255, 215, 0), scan = function()
			local l = {}
			for _, o in ipairs(CollectionService:GetTagged("_ChestTagged")) do
				local pt = partOf(o)
				if pt and pt.CanTouch and not (o:GetAttribute("IsDisabled") or pt:GetAttribute("IsDisabled")) then l[#l + 1] = { obj = o, part = pt, text = "Chest" } end
			end
			return l
		end },
		Berry = { color = Color3.fromRGB(200, 120, 255), scan = function()
			local l = {}
			for _, o in ipairs(CollectionService:GetTagged("BerryBush")) do
				local pt = partOf(o)
				local names = {}
				for _, v in pairs(o:GetAttributes()) do
					if type(v) == "string" then names[#names + 1] = v end
				end
				if pt and #names > 0 then l[#l + 1] = { obj = o, part = pt, text = table.concat(names, ", ") } end
			end
			return l
		end },
		Fruit = { color = Color3.fromRGB(80, 255, 140), scan = function()
			local l = {}
			for _, o in ipairs(workspace:GetChildren()) do
				if (o:IsA("Tool") or o:IsA("Model")) and o.Name:find("Fruit") then
					local pt = partOf(o)
					if pt then l[#l + 1] = { obj = o, part = pt, text = o.Name } end
				end
			end
			return l
		end },
		Flower = { color = Color3.fromRGB(255, 130, 200), scan = function()
			local l = {}
			for _, n in ipairs({ "Flower1", "Flower2", "Flower3" }) do
				local o = workspace:FindFirstChild(n)
				if o and o:IsA("BasePart") and o.Transparency < 1 then l[#l + 1] = { obj = o, part = o, text = n } end
			end
			return l
		end },
		Island = { color = Color3.fromRGB(120, 200, 255), scan = function()
			local l = {}
			local map = workspace:FindFirstChild("Map")
			if map then
				for _, o in ipairs(map:GetChildren()) do
					if o:IsA("Model") or o:IsA("BasePart") then
						local pt = partOf(o)
						if pt then l[#l + 1] = { obj = o, part = pt, text = o.Name } end
					end
				end
			end
			return l
		end },
	}
	for _, c in pairs(CATS) do c.gui = {} end

	local function clearCat(cat)
		for obj, e in pairs(cat.gui) do e.gui:Destroy(); cat.gui[obj] = nil end
	end

	local function refreshCat(cat)
		local seen, h = {}, hrp()
		for _, e in ipairs(cat.scan()) do
			seen[e.obj] = true
			local g = cat.gui[e.obj]
			if not (g and g.gui.Parent) then
				local b = Instance.new("BillboardGui")
				b.Name = "esp"
				b.AlwaysOnTop = true
				b.Size = UDim2.fromOffset(140, 22)
				b.StudsOffset = Vector3.new(0, 3, 0)
				b.Adornee = e.part
				local t = Instance.new("TextLabel")
				t.BackgroundTransparency = 1
				t.Size = UDim2.fromScale(1, 1)
				t.Font = Enum.Font.GothamBold
				t.TextSize = 13
				t.TextColor3 = cat.color
				t.TextStrokeTransparency = 0.4
				t.Parent = b
				b.Parent = ensureFolder()
				g = { gui = b, lbl = t }
				cat.gui[e.obj] = g
			end
			local d = h and math.floor((h.Position - e.part.Position).Magnitude) or 0
			g.gui.Adornee = e.part
			g.lbl.Text = e.text .. " [" .. d .. "]"
		end
		for obj, g in pairs(cat.gui) do
			if not seen[obj] then g.gui:Destroy(); cat.gui[obj] = nil end
		end
	end

	function M.setEsp(name, on)
		local cat = CATS[name]
		if not cat then return end
		setLoop("esp_" .. name, on, 1, function() refreshCat(cat) end)
		if not on then clearCat(cat) end
	end

	local function buildEsp(UI, page)
		UI.section(page, "WORLD ESP")
		local desc = {
			Player = "Name and distance of other players", Chest = "Chests", Berry = "Berry bushes",
			Fruit = "Fruits lying on the ground", Flower = "Alucard flowers", Island = "Island names",
		}
		for _, name in ipairs({ "Player", "Chest", "Fruit", "Berry", "Flower", "Island" }) do
			UI.toggle(page, "ESP " .. name, desc[name], false, function(on) M.setEsp(name, on) end)
		end
	end

	-- ===================== MISC =====================
	local CODES = {
		"LIGHTNINGABUSE", "1LOSTADMIN", "ADMINFIGHT", "GIFTING_HOURS", "NOMOREHACK", "BANEXPLOIT", "WildDares",
		"BossBuild", "GetPranked", "EARN_FRUITS", "SUB2GAMERROBOT_RESET1", "KITT_RESET", "Bignews", "CHANDLER",
		"Fudd10", "fudd10_v2", "Sub2UncleKizaru", "FIGHT4FRUIT", "kittgaming", "TRIPLEABUSE", "Sub2CaptainMaui",
		"Sub2Fer999", "Enyu_is_Pro", "Magicbus", "JCWK", "Starcodeheo", "Bluxxy", "SUB2GAMERROBOT_EXP1",
		"Sub2NoobMaster123", "Sub2Daigrock", "Axiore", "TantaiGaming", "StrawHatMaine", "Sub2OfficialNoobie",
		"TheGreatAce", "JULYUPDATE_RESET", "ADMINHACKED", "SEATROLLING", "24NOADMIN", "ADMIN_TROLL", "NEWTROLL",
		"SECRET_ADMIN", "staffbattle", "NOEXPLOIT", "NOOB2ADMIN", "CODESLIDE", "fruitconcepts", "krazydares",
	}

	local function redeemAll()
		local r = remote("Redeem")
		if not r then notify("Redeem remote not found"); return end
		M._core.spawn(function()
			for _, c in ipairs(CODES) do
				pcall(function()
					if r:IsA("RemoteFunction") then r:InvokeServer(c) else r:FireServer(c) end
				end)
				task.wait(0.1)
			end
			notify("Codes sent (" .. #CODES .. ")")
		end)
	end

	local function listServers(cursor)
		local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s")
			:format(game.PlaceId, cursor and ("&cursor=" .. cursor) or "")
		local ok, body = pcall(function() return game:HttpGet(url) end)
		if not ok then return nil end
		local ok2, data = pcall(function() return HttpService:JSONDecode(body) end)
		return ok2 and data or nil
	end

	-- mode: "random" | "lowest" (fewest players) | "ping" (best ping)
	local function hop(mode)
		notify("Searching servers...")
		M._core.spawn(function()
			local pool, cursor, pages = {}, nil, 0
			repeat
				local data = listServers(cursor)
				if not (data and data.data) then break end
				for _, s in ipairs(data.data) do
					if s.id ~= game.JobId and s.playing and s.maxPlayers and s.playing < s.maxPlayers then
						pool[#pool + 1] = s
					end
				end
				cursor = data.nextPageCursor
				pages = pages + 1
			until not cursor or pages >= 3
			if #pool == 0 then notify("No server found"); return end
			local best
			if mode == "random" then
				best = pool[math.random(1, #pool)]
			else
				for _, s in ipairs(pool) do
					if not best then best = s
					elseif mode == "lowest" and s.playing < best.playing then best = s
					elseif mode == "ping" and (s.ping or math.huge) < (best.ping or math.huge) then best = s end
				end
			end
			notify(("Hopping (%d players)"):format(best.playing))
			pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, best.id, LP) end)
		end)
	end

	local function fullBright(on)
		if on then
			if not M._lightBackup then
				M._lightBackup = {
					Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd,
					GlobalShadows = Lighting.GlobalShadows, Ambient = Lighting.Ambient,
				}
			end
			setLoop("bright", true, 1, function()
				Lighting.Brightness = 2
				Lighting.ClockTime = 14
				Lighting.FogEnd = 100000
				Lighting.GlobalShadows = false
				Lighting.Ambient = Color3.fromRGB(178, 178, 178)
			end)
		else
			setLoop("bright", false, 1, function() end)
			if M._lightBackup then
				for k, v in pairs(M._lightBackup) do pcall(function() Lighting[k] = v end) end
				M._lightBackup = nil
			end
		end
	end

	local function fastMode()
		M._core.spawn(function()
			local n = 0
			for _, o in ipairs(workspace:GetDescendants()) do
				if o:IsA("BasePart") and not o:IsA("Terrain") then
					pcall(function() o.Material = Enum.Material.Plastic; o.Reflectance = 0 end)
				end
				n = n + 1
				if n % 400 == 0 then task.wait() end
			end
			notify("Fast mode applied")
		end)
	end

	local function lowCpu()
		local terrain = workspace:FindFirstChildOfClass("Terrain")
		if terrain then
			terrain.WaterWaveSize, terrain.WaterWaveSpeed = 0, 0
			terrain.WaterReflectance, terrain.WaterTransparency = 0, 0
		end
		Lighting.GlobalShadows = false
		pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
		for _, o in ipairs(Lighting:GetChildren()) do
			if o:IsA("PostEffect") or o:IsA("Atmosphere") or o:IsA("Sky") then o.Parent = nil end
		end
		notify("Low CPU settings applied")
	end

	local function removeFog()
		for _, n in ipairs({ "BaseAtmosphere", "LightingLayers", "SeaTerrorCC", "Atmosphere" }) do
			local o = Lighting:FindFirstChild(n)
			if o then o:Destroy() end
		end
		Lighting.FogEnd = 100000
		notify("Fog / lighting layers removed")
	end

	local function buildMisc(UI, page)
		UI.section(page, "ACCOUNT")
		UI.button(page, "Redeem all codes", "Sends every known code (expired ones are ignored)", redeemAll)
		UI.button(page, "Set Pirates team", "SetTeam Pirates", function() commF("SetTeam", "Pirates") end)
		UI.button(page, "Set Marines team", "SetTeam Marines", function() commF("SetTeam", "Marines") end)
		UI.button(page, "Open title selection", "getTitles", function() commF("getTitles", true) end)
		UI.button(page, "Open awakening expert", "Shows the awakening window", function()
			pcall(function() LP.PlayerGui.Main.AwakeningToggler.Visible = true end)
		end)
		local hdd = UI.dropdown(page, "Haki color stage", "ChangeBusoStage value", { "0", "1", "2" }, function(_) end)
		UI.button(page, "Apply haki color stage", "Sends the selected stage", function()
			commF("ChangeBusoStage", tonumber(hdd.Get()) or 0)
		end)

		UI.section(page, "SERVER")
		UI.button(page, "Rejoin server", "Teleport back into this place", function()
			pcall(function() TeleportService:Teleport(game.PlaceId, LP) end)
		end)
		UI.button(page, "Hop to a random server", "Not full, not this one", function() hop("random") end)
		UI.button(page, "Hop to fewest players", "Looks at the first 300 servers", function() hop("lowest") end)
		UI.button(page, "Hop to best ping", "Looks at the first 300 servers", function() hop("ping") end)
		local jobBox = UI.textbox(page, "Job ID...")
		UI.button(page, "Teleport to Job ID", "Join the server typed above", function()
			if jobBox.Text == "" then notify("Type a Job ID first"); return end
			pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, jobBox.Text, LP) end)
		end)
		UI.button(page, "Copy this Job ID", "Copies the current server id", function()
			if setclipboard then setclipboard(tostring(game.JobId)); notify("Job ID copied") else notify("No clipboard in this executor") end
		end)

		UI.section(page, "INTERFACE")
		UI.toggle(page, "Hide chat", "Turns the chat window off", false, function(on)
			pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, not on) end)
		end)
		UI.toggle(page, "Hide leaderboard", "Turns the player list off", false, function(on)
			pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, not on) end)
		end)

		UI.section(page, "GRAPHICS")
		UI.toggle(page, "Full bright", "Bright, no fog, no shadows", false, fullBright)
		UI.slider(page, "Clock time", "Hour of day, used by Lock clock", 0, 24, 14, function(v) M.clock = v end)
		UI.toggle(page, "Lock clock", "Keep the time of day fixed", false, function(on)
			setLoop("clock", on, 1, function() Lighting.ClockTime = M.clock or 14 end)
		end)
		UI.button(page, "Remove fog / sky layers", "Deletes atmosphere and sea fog layers", removeFog)
		UI.button(page, "Fast mode", "Plastic material on every part (reduces lag)", fastMode)
		UI.button(page, "Low CPU", "Lower quality, no shadows, no post effects", lowCpu)

	end

	-- ===================== lifecycle =====================
	function M.stop()
		for k in pairs(M._on) do M._on[k] = false end
		for k in pairs(M._gen) do M._gen[k] = (M._gen[k] or 0) + 1 end
		M.setFly(false)
		M.setNoClip(false)
		M.setAntiAfk(false)
		for _, c in pairs(CATS) do clearCat(c) end
		if espFolder then pcall(function() espFolder:Destroy() end); espFolder = nil end
		if M._lightBackup then
			for k, v in pairs(M._lightBackup) do pcall(function() Lighting[k] = v end) end
			M._lightBackup = nil
		end
		local hm = humanoid()
		if hm and M._origSpeed then hm.WalkSpeed = M._origSpeed end
		if hm and M._origJump then hm.JumpPower = M._origJump end
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI
		buildShop(UI, UI.page("Shop"))
		buildUtility(UI, UI.page("Movement"))
		buildEsp(UI, UI.page("ESP"))
		buildMisc(UI, UI.page("Misc"))
		buildTravel(UI, UI.page("Teleport"))
		buildPlayers(UI, UI.page("PVP"))
		Core.register("port", M)
		Core.info("port module loaded (sea " .. SEA .. ")")
		return M
	end

	return M
end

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

local function createRaid()
	-- Raid: mua chip, bấm nút, dọn từng đảo, lặp lại. Logic đánh lấy từ bản "RaidAuto TEST 4".
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = {
		weapon = "Melee", chip = "Light", pay = "Trái xám",
		autoBuy = false, autoStart = true, retreatOn = true, bossAt = math.huge,
	}
	-- chỉ đổi trái rẻ (Common) lấy chip, rẻ nhất trước
	local TRADE = { "Rocket", "Spin", "Blade", "Chop", "Spring", "Bomb", "Smoke", "Spike" }
	local BOSS_HP = 40000
	local ORBIT_SPEED = 2   -- rad/giây
	local HEIGHT, RADIUS, SPEED = 40, 20, 200   -- cố định
	local KILL_HEIGHT, KILL_RADIUS = 10, 5   -- dùng khi đã bật instant kill
	local killPhase = false
	local function height() return killPhase and KILL_HEIGHT or HEIGHT end
	local function radius() return killPhase and KILL_RADIUS or RADIUS end
	local RETREAT = 0.35   -- máu dưới 35% thì bay lên hồi
	local REACH = 70   -- server bỏ qua đòn lên quái xa hơn khoảng này (theo log test)

	local function weak() return setmetatable({}, { __mode = "k" }) end

	local on, gen = false, 0
	local island, center, goal, anchor = 0, nil, nil, nil
	local sawMobs, emptyAt, healing, boss = false, nil, false, false
	-- recs[quái] = { ws, claimed, pulled, tries, home, hp, at, visitAt }; anchor = điểm gom
	local recs, circle = weak(), false
	local killed = weak()   -- [quái] = lúc instant kill
	local raidLeft = nil   -- số giây còn lại đọc được
	local spawnY = weak()   -- [quái] = độ cao lúc mới thấy (xác bị instant kill hay rơi xuyên đất)
	local function safePos(e)
		local p = e.HumanoidRootPart.Position
		return Vector3.new(p.X, math.max(p.Y, spawnY[e] or p.Y), p.Z)
	end
	-- tight: 1 = vòng đủ, 0.5 = thu nửa, 0 = đứng ngay trên đầu (khi không đánh trúng ai)
	local tight, progressAt, turn, combo = 1, 0, 0, 0
	local nextTry, done, flying, label, lastStatus = 0, 0, false, nil, nil
	local busoAt, healAt = 0, 0
	local function log(...) if M._core then M._core.info("[raid]", ...) end end

	local function status(s)
		if label then label.Text = s end
		if s ~= lastStatus then lastStatus = s; log(s) end
	end

	local function hrp() local c = LP.Character; return c and c:FindFirstChild("HumanoidRootPart") end
	local function flat(v) return Vector3.new(v.X, 0, v.Z).Magnitude end

	local function unpull(e, r)
		if not r.pulled then return end
		r.pulled = false
		local part = e:FindFirstChild("HumanoidRootPart")
		if part and r.home then part.CFrame = r.home end
	end

	local function release()
		for e, r in pairs(recs) do
			unpull(e, r)
			local eh = e:FindFirstChildOfClass("Humanoid")
			if eh and r.ws then eh.WalkSpeed = r.ws end
			if eh and r.ar ~= nil then eh.AutoRotate = r.ar end
		end
	end

	local function locations()
		local wo = workspace:FindFirstChild("_WorldOrigin")
		local loc = wo and wo:FindFirstChild("Locations")
		return loc and loc:GetChildren() or {}
	end

	-- marker "Island N" gần điểm from nhất, trong phạm vi maxDist
	local function findIsland(n, from, maxDist)
		local best, bestD
		for _, c in ipairs(locations()) do
			if c:IsA("BasePart") and tonumber(c.Name:match("^Island%s*(%d+)")) == n then
				local d = (c.Position - from).Magnitude
				if d <= maxDist and (not bestD or d < bestD) then best, bestD = c.Position, d end
			end
		end
		return best
	end

	local function reset(why)
		release()
		if island > 0 then
			if island == 5 and sawMobs and emptyAt then done = done + 1 end
			log("rời raid ở đảo " .. island .. ": " .. why .. " | raid xong: " .. done)
		end
		island, center, goal, anchor = 0, nil, nil, nil
		sawMobs, emptyAt, healing, circle = false, nil, false, false
	end

	local function enter(n, pos)
		release()
		island, center, sawMobs, emptyAt = n, pos, false, nil
		anchor, circle, tight = nil, false, 1
		status("Đảo " .. n .. "/5")
	end

	local function mobsNear()
		local list, folder = {}, workspace:FindFirstChild("Enemies")
		for _, e in ipairs(folder and folder:GetChildren() or {}) do
			local hum = e:FindFirstChildOfClass("Humanoid")
			local part = e:FindFirstChild("HumanoidRootPart")
			if hum and part and hum.Health > 0 and not killed[e] and not spawnY[e] then spawnY[e] = part.Position.Y end
			local since = killed[e] and os.clock() - killed[e]
			-- đã đặt máu 0 mà sau 1.5 giây vẫn còn đó: server chưa nhận, đánh tiếp như thường
			local alive_ = hum and (hum.Health > 0 or (since and since > 1.5 and since < 25))
			if alive_ and part and flat(part.Position - center) <= 600 then list[#list + 1] = e end
		end
		return list
	end

	local function tools()
		local list = {}
		for _, pool in ipairs({ LP.Character, LP:FindFirstChild("Backpack") }) do
			for _, t in ipairs(pool and pool:GetChildren() or {}) do
				if t:IsA("Tool") then list[#list + 1] = t end
			end
		end
		return list
	end

	local function hasChip()
		for _, t in ipairs(tools()) do
			if t.Name:find("Microchip") then return true end
		end
		return false
	end

	-- một đòn trúng cả đám: RegisterHit(bộPhậnChính, { {quái, bộPhận}, ... }, nil, hitId)
	local function swing(list)
		local h = hrp()
		local mods = RS:FindFirstChild("Modules")
		local net = mods and mods:FindFirstChild("Net")
		local attack = net and net:FindFirstChild("RE/RegisterAttack")
		local hitRemote = net and net:FindFirstChild("RE/RegisterHit")
		if not (h and attack and hitRemote) then return end
		local near = {}
		for _, e in ipairs(list) do
			if (e.HumanoidRootPart.Position - h.Position).Magnitude <= REACH then near[#near + 1] = e end
		end
		if #near == 0 then return end
		turn, combo = turn % #near + 1, combo % 4 + 1   -- đổi con "chính" mỗi đòn
		local others = {}
		for i, e in ipairs(near) do
			if i ~= turn then others[#others + 1] = { e, e.HumanoidRootPart } end
		end
		attack:FireServer(0.4, combo)
		hitRemote:FireServer(near[turn].HumanoidRootPart, others, nil, M._core.modules.combat.lastHitId)
	end

	local function alive(myGen) return on and gen == myGen end

	-- trái đang cầm trên tay (nếu là trái rẻ trong TRADE) hoặc trái rẻ nhất trong túi
	local function isTradeFruit(t)
		for _, name in ipairs(TRADE) do
			if t.Name == name .. " Fruit" then return true end
		end
		return false
	end

	local function pickFruit()
		local held = LP.Character and LP.Character:FindFirstChildOfClass("Tool")
		if held and isTradeFruit(held) then return held end
		for _, name in ipairs(TRADE) do
			for _, t in ipairs(tools()) do
				if t.Name == name .. " Fruit" then return t end
			end
		end
	end

	local function buyChip(myGen)
		local fruit
		if M.config.pay ~= "Beli" then
			fruit = pickFruit()
			if not fruit then status("Không có trái xám (Rocket/Spin/Blade/...) trên tay hoặc trong túi"); return false end
			-- cầm trái lên tay trước khi đổi
			local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			if hum and fruit.Parent ~= LP.Character then pcall(function() hum:EquipTool(fruit) end) end
			for _ = 1, 10 do
				if fruit.Parent == LP.Character then break end
				task.wait(0.1)
			end
			task.wait(0.5)
			if not alive(myGen) then return false end
		end
		local CommF = RS.Remotes.CommF_
		-- thử lần lượt vài kiểu gọi, dừng khi đã có chip; log kết quả từng kiểu để biết kiểu nào đúng
		local attempts
		if fruit then
			attempts = {
				{ "tay", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip) end },
				{ "tay+tool", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip, "Fruit", fruit) end },
				{ "tay+tên", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip, "Fruit", fruit.Name) end },
			}
		else
			attempts = { { "beli", function() return CommF:InvokeServer("RaidsNpc", "Select", M.config.chip, "Beli") end } }
		end
		for _, a in ipairs(attempts) do
			local ok, res = pcall(a[2])
			log("mua chip", M.config.chip, fruit and fruit.Name or "Beli", "[" .. a[1] .. "]", "->", tostring(ok), tostring(res))
			task.wait(1.5)
			if not alive(myGen) then return false end
			if hasChip() then return true end
			if fruit and fruit.Parent == nil then break end   -- trái đã mất mà chưa thấy chip: đừng thử tiếp
		end
		status(fruit and "Chưa nhận được chip, xem log [raid] để biết server trả gì" or "Chưa nhận được chip (Beli đang hồi hoặc chưa đủ 100k)")
		return false
	end

	local function findButton()
		local h, map = hrp(), workspace:FindFirstChild("Map")
		if not (h and map) then return end
		local best, bd
		local function consider(d)
			local part = d.Parent
			if part and part:IsA("BasePart") then
				local dist = (part.Position - h.Position).Magnitude
				if not bd or dist < bd then best, bd = d, dist end
			end
		end
		-- đường dẫn đã biết: Map.CircleIsland.RaidSummon2.Button.Main
		local ci = map:FindFirstChild("CircleIsland")
		local rs = ci and ci:FindFirstChild("RaidSummon2")
		if rs then
			for _, d in ipairs(rs:GetDescendants()) do
				if d:IsA("ClickDetector") then consider(d) end
			end
		end
		if best then return best, bd end
		-- dự phòng: mọi RaidSummon* khác (Sea 3...)
		for _, d in ipairs(map:GetDescendants()) do
			if d:IsA("ClickDetector") and d:GetFullName():find("RaidSummon") then consider(d) end
		end
		return best, bd
	end

	-- ===== tìm phòng raid (không ghi cứng toạ độ) =====
	-- Ở xa thì game chưa tải nút raid. Khi đó dựa vào NPC bán chip, hoặc chỗ nút đã thấy lần trước.
	local HttpService = game:GetService("HttpService")
	local function spotFile() return "BF_raidspot_" .. tostring(game.PlaceId) .. ".json" end
	local savedSpot, spotLoaded = nil, false

	local function loadSpot()
		if spotLoaded then return savedSpot end
		spotLoaded = true
		pcall(function()
			if isfile and readfile and isfile(spotFile()) then
				local t = HttpService:JSONDecode(readfile(spotFile()))
				savedSpot = Vector3.new(t[1], t[2], t[3])
			end
		end)
		return savedSpot
	end

	local function saveSpot(p)
		if savedSpot and (savedSpot - p).Magnitude < 5 then return end
		savedSpot, spotLoaded = p, true
		pcall(function()
			if writefile then writefile(spotFile(), HttpService:JSONEncode({ p.X, p.Y, p.Z })) end
		end)
	end

	-- NPC "Mysterious Scientist": thử thư mục NPCs, rồi tìm toàn workspace (chỉ khi NPC đã được tải)
	local npcCache
	local function npcSpot()
		if npcCache and npcCache.Parent then
			local ok, cf = pcall(function() return npcCache:GetPivot() end)
			if ok and cf then return cf.Position end
		end
		npcCache = nil
		for _, root in ipairs({ workspace, RS }) do
			local folder = root:FindFirstChild("NPCs")
			local npc = folder and folder:FindFirstChild("Mysterious Scientist")
			if npc then npcCache = npc; break end
		end
		if not npcCache then
			for _, d in ipairs(workspace:GetDescendants()) do
				if d:IsA("Model") and d.Name:find("Scientist") then npcCache = d; break end
			end
		end
		if npcCache then
			local ok, cf = pcall(function() return npcCache:GetPivot() end)
			if ok and cf then return cf.Position end
		end
	end

	-- dự phòng khi NPC/nút chưa tải (ở xa): phòng raid mỗi sea. Bay tới đó game sẽ tải NPC + nút,
	-- rồi saveSpot lưu vị trí nút thật cho lần sau.
	local FALLBACK = {
		[4442272183] = {   -- Sea 2: nút raid (đo bằng explorer), rồi vị trí NPC theo trí nhớ
			Vector3.new(-6529.4, 306.5, -4799.8),
			Vector3.new(-6438.7, 250.6, -4501.5),
		},
		[7449423635] = { Vector3.new(-5017.4, 314.8, -2823.0) },   -- Sea 3 (chưa kiểm chứng)
	}

	local function flyTo(pos, myGen)
		local tp = M._core.modules.teleport
		flying = true
		local tw = tp.go(pos)
		while tw and tp._tween == tw and alive(myGen) do task.wait(0.2) end
		flying = false
		local h = hrp()
		return alive(myGen) and h ~= nil and (h.Position - pos).Magnitude < 20
	end

	-- trả về nút raid và khoảng cách; nếu nút chưa tải thì bay tới gần để game tải
	local function locate(myGen)
		local button, dist = findButton()
		if button then saveSpot(button.Parent.Position); return button, dist end
		local tried = {}
		local npc, last = npcSpot(), loadSpot()
		if npc then tried[#tried + 1] = npc end
		if last then tried[#tried + 1] = last end
		for _, p in ipairs(FALLBACK[game.PlaceId] or {}) do tried[#tried + 1] = p end
		for _, spot in ipairs(tried) do
			status("Bay tới phòng raid")
			if flyTo(spot + Vector3.new(0, 4, 0), myGen) then
				pcall(function() LP:RequestStreamAroundAsync(spot) end)
				for _ = 1, 10 do
					if not alive(myGen) then return end
					button, dist = findButton()
					if button then saveSpot(button.Parent.Position); return button, dist end
					task.wait(0.5)
				end
			end
			if not alive(myGen) then return end
			log("tới điểm " .. tostring(spot) .. " nhưng chưa thấy nút RaidSummon")
		end
	end

	-- ngoài raid: tới phòng raid, lấy chip, bấm nút
	local function startRaid(myGen)
		local button, dist
		if M.config.autoStart then
			button, dist = locate(myGen)
			if not alive(myGen) then return end
			-- chưa có chip thì cũng bay sẵn tới đó (chỉ khi còn ở xa)
			if button and dist > 150 then
				status("Bay tới phòng raid")
				if not flyTo(button.Parent.Position + Vector3.new(0, 4, 0), myGen) then nextTry = os.clock() + 5; return end
			end
		end
		if not hasChip() then
			if not M.config.autoBuy then status("Chờ chip (hoặc tự vào raid)"); nextTry = os.clock() + 3; return end
			-- phải đứng gần NPC bán chip mới đổi được
			local npc = npcSpot() or (button and button.Parent.Position)
			local h = hrp()
			if not npc then
				status("Không tìm thấy NPC bán chip, hãy bay tới phòng raid một lần"); nextTry = os.clock() + 10; return
			end
			if h and (h.Position - npc).Magnitude > 25 then
				status("Bay tới NPC bán chip")
				if not flyTo(npc + Vector3.new(0, 4, 0), myGen) then nextTry = os.clock() + 5; return end
			end
			if not buyChip(myGen) then nextTry = os.clock() + (M.config.pay == "Beli" and 60 or 15); return end
		end
		if not M.config.autoStart then status("Có chip, hãy bấm nút raid"); nextTry = os.clock() + 3; return end
		if not fireclickdetector then status("Executor không có fireclickdetector, hãy tự bấm nút"); nextTry = os.clock() + 30; return end
		button, dist = findButton()
		if not button then status("Không tìm được phòng raid, hãy đứng ở đó một lần"); nextTry = os.clock() + 10; return end
		if dist > 12 then
			status("Bay tới nút raid")
			if not flyTo(button.Parent.Position + Vector3.new(0, 4, 0), myGen) then nextTry = os.clock() + 5; return end
		end
		log("bấm nút", button:GetFullName())
		fireclickdetector(button)
		status("Đã bấm nút, chờ vào đảo 1")
		nextTry = os.clock() + 45
	end

	-- đọc đồng hồ raid trên màn hình, trả về số giây còn lại (nil nếu không thấy)
	local timerLabel, timerScan, killLogAt, clockLogAt = nil, 0, 0, 0
	local function shown(g)
		while g and not g:IsA("PlayerGui") do
			if g:IsA("GuiObject") and not g.Visible then return false end
			if g:IsA("ScreenGui") and not g.Enabled then return false end
			g = g.Parent
		end
		return g ~= nil
	end
	-- trả về số giây và độ chắc chắn: 2 = chữ "còn lại", 1 = chỉ có chữ timer/time
	local function secondsOf(l)
		-- bỏ qua thông báo (vd "hoàn thành ... thời gian còn lại 08:53"), đó không phải đồng hồ
		if l:GetFullName():find("Notification", 1, true) then return end
		local text = l.Text:lower()
		local m, sec = text:match("(%d+):(%d%d)")
		if not m then return end
		local t = tonumber(m) * 60 + tonumber(sec)
		if text:find("còn lại", 1, true) or text:find("remain", 1, true) or text:find("left", 1, true) then return t, 2 end
		local path = (l.Name .. " " .. (l.Parent and l.Parent.Name or "")):lower()
		if path:find("timer", 1, true) or text:find("time", 1, true) then return t, 1 end
	end
	local function timeLeft()
		if timerLabel and timerLabel.Parent and shown(timerLabel) then
			local t = secondsOf(timerLabel)
			if t then return t end
		end
		timerLabel = nil
		if os.clock() - timerScan < 2 then return end
		timerScan = os.clock()
		local gui = LP:FindFirstChildOfClass("PlayerGui")
		local best, bestT, bestScore = nil, nil, 0
		for _, d in ipairs(gui and gui:GetDescendants() or {}) do
			if d:IsA("TextLabel") and shown(d) then
				local t, score = secondsOf(d)
				if t and score > bestScore then best, bestT, bestScore = d, t, score end
			end
		end
		if best then
			if bestScore == 2 then timerLabel = best end
			log("đồng hồ raid: " .. best:GetFullName() .. " = " .. best.Text)
		end
		return bestT
	end

	-- đảo 5: boss cuối (máu cao nhất, >= BOSS_HP) được để lại tới khi đồng hồ còn <= 8:30
	local function holdBoss(list, left)
		if island ~= 5 or not left or left <= M.config.bossAt then return list end
		local boss_, top = nil, BOSS_HP - 1
		for _, e in ipairs(list) do
			local eh = e:FindFirstChildOfClass("Humanoid")
			if eh.MaxHealth > top then boss_, top = e, eh.MaxHealth end
		end
		if not boss_ then return list end
		local rest = {}
		for _, e in ipairs(list) do
			if e ~= boss_ then rest[#rest + 1] = e end
		end
		return rest, boss_
	end

	-- chỗ chờ an toàn khi còn đang để dành boss: cách boss 350 stud ngang, cao hơn 250 (chiêu boss với tới 150)
	local function awaySpot(boss_, h)
		local bp = boss_.HumanoidRootPart.Position
		local away = Vector3.new(h.Position.X - bp.X, 0, h.Position.Z - bp.Z)
		away = away.Magnitude > 1 and away.Unit or Vector3.new(1, 0, 0)
		return bp + away * 350 + Vector3.new(0, 250, 0)
	end

	local function tick(myGen)
		local farm, combat = M._core.modules.farm, M._core.modules.combat
		local gift = M._core.modules.gift
		if farm._farmOn or farm._nearestOn or farm._bossOn or (gift and gift.isOn()) then
			reset("farm khác đang bật"); status("Tạm dừng: hãy tắt các farm khác"); return
		end
		local h = hrp()
		local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
		if not (h and hum and hum.Health > 0) then
			reset("nhân vật chết"); nextTry = os.clock() + 8; return
		end

		if island == 0 then
			-- đang đứng trong raid nào thì đánh raid đó (chạy lại giữa chừng vẫn được)
			local n, pos, bestD
			for i = 1, 5 do
				local p = findIsland(i, h.Position, 1000)
				if p and (not bestD or (p - h.Position).Magnitude < bestD) then n, pos, bestD = i, p, (p - h.Position).Magnitude end
			end
			if n then combat.setupHitId(); enter(n, pos)
			elseif os.clock() >= nextTry then startRaid(myGen) end
			return
		end
		if flat(h.Position - center) > 4000 or not findIsland(island, center, 100) then
			reset("đã ra khỏi raid"); nextTry = os.clock() + 10; status("Raid kết thúc, đã xong: " .. done); return
		end

		do   -- chạy TRƯỚC phần hồi máu, để đang bay lên hồi vẫn instant kill
			-- instant kill từ lúc vào raid:
			-- quái nào mình giữ quyền (network owner) thì đặt máu về 0, con chưa có quyền vẫn đánh để lấy
			local list, now, farm_ = mobsNear(), os.clock(), farm
			local left = timeLeft()
			if now - clockLogAt > 10 then clockLogAt = now; log(("đảo %d, đồng hồ còn %s giây"):format(island, tostring(left))) end
			killPhase = true   -- instant kill ngay từ đầu raid
			raidLeft = left
			list = holdBoss(list, left)   -- không instant kill boss cuối trước 8:30
			if killPhase then
				local owned = 0
				for _, e in ipairs(list) do
					local eh = e:FindFirstChildOfClass("Humanoid")
					local mine = farm_.owns(e.HumanoidRootPart)
					-- executor không báo quyền (nil) thì giết con đã gom
					if eh and eh.Health > 0 and not killed[e] and (mine == true or (mine == nil and recs[e] and recs[e].pulled)) then
						eh.Health = 0; killed[e] = now; owned = owned + 1
					end
				end
				if owned > 0 or now - killLogAt > 3 then
					killLogAt = now
					log(("instant kill: đảo %d, còn %s giây, có quyền %d/%d, isnetworkowner=%s"):format(
						island, tostring(left), owned, #list, tostring(isnetworkowner ~= nil)))
				end
			end
		end

		local hp = hum.Health / hum.MaxHealth
		if M.config.retreatOn and not healing and hp < RETREAT then
			healing, healAt = true, os.clock()
			local left = mobsNear()
			local info = {}
			for _, e in ipairs(left) do
				local eh = e:FindFirstChildOfClass("Humanoid")
				if eh.MaxHealth >= BOSS_HP then info[#info + 1] = e.Name .. " " .. math.floor(eh.Health / eh.MaxHealth * 100) .. "%" end
			end
			log(("đảo %d: máu %d%%, bay lên hồi | quái còn %d %s"):format(island, math.floor(hp * 100), #left, table.concat(info, ",")))
		elseif healing and (hp > 0.65 or not M.config.retreatOn) then
			healing = false
			log(("hồi xong sau %d giây"):format(math.floor(os.clock() - healAt)))
		end
		if healing then
			release()
			anchor, circle = nil, false
			local boss_
			if island == 5 then   -- hồi máu thì tránh xa boss cuối
				for _, e in ipairs(mobsNear()) do
					if e:FindFirstChildOfClass("Humanoid").MaxHealth >= BOSS_HP then boss_ = e end
				end
			end
			goal = boss_ and awaySpot(boss_, h) or center + Vector3.new(0, 150, 0)
			return
		end

		local list, held = holdBoss(mobsNear(), raidLeft)
		if held and #list == 0 then   -- chỉ còn boss: đứng trên cao chờ
			release()
			anchor, circle = nil, false
			goal = awaySpot(held, h)
			sawMobs, emptyAt = true, nil
			status("Chỉ còn boss, chờ đồng hồ còn 8:30")
			return
		end
		if #list == 0 then
			release()
			anchor, circle = nil, false
			goal = center + Vector3.new(0, 60, 0)
			emptyAt = emptyAt or os.clock()
			local waited = os.clock() - emptyAt
			local nextPos = findIsland(island + 1, center, 3000)
			if nextPos and ((sawMobs and waited > 7) or waited > 10) then enter(island + 1, nextPos) end
			return
		end
		sawMobs, emptyAt = true, nil

		local now = os.clock()
		local farm_ = farm
		farm_.equipWeapon(M.config.weapon)
		farm_.boostSim()

		-- ghi nhận quái (kể cả vừa spawn), khóa WalkSpeed tất cả
		local anyPulled, bigBoss = false, nil
		boss = false
		for _, e in ipairs(list) do
			local eh = e:FindFirstChildOfClass("Humanoid")
			local r = recs[e]
			if not r then r = { ws = eh.WalkSpeed, ar = eh.AutoRotate, tries = 0 }; recs[e] = r end
			eh.WalkSpeed = 0
			eh.AutoRotate = false   -- luôn khoá hướng quay
			if eh.MaxHealth >= BOSS_HP then boss, bigBoss = true, e end
			if r.pulled then anyPulled = true end
		end
		if not anyPulled then anchor = nil end

		local function claim(e, r)
			local part = e.HumanoidRootPart
			anchor = anchor or Vector3.new(center.X, safePos(e).Y, center.Z)   -- gom giữa đảo, đứng yên
			r.claimed, r.pulled, r.visitAt = true, true, nil
			r.home, r.seen, r.at = part.CFrame, e:FindFirstChildOfClass("Humanoid").Health, now
			r.rot = part.CFrame - part.CFrame.Position
		end

		-- con nào đã có quyền sẵn thì gom ngay; còn lại chọn con gần nhất để bay tới lấy
		local fetch, fetchD
		for _, e in ipairs(list) do
			local r = recs[e]
			if not r.pulled then
				local mine = farm.owns(e.HumanoidRootPart)
				if (r.claimed and mine ~= false) or (r.tries == 0 and mine == true) then
					claim(e, r)
				elseif r.tries < 3 then
					local d = (e.HumanoidRootPart.Position - h.Position).Magnitude
					if not fetchD or d < fetchD then fetch, fetchD = e, d end
				end
			end
		end
		local function hitAll() swing(list) end
		local function notAttacking()   -- đang bay / đi lấy quái: không tính giờ "không mất máu"
			progressAt = now
			for _, r in pairs(recs) do r.at = now end
		end
		-- con bị bỏ qua được thử gom lại sau 10 giây
		for _, e in ipairs(list) do
			local r = recs[e]
			if r.tries >= 3 and now - r.badAt > 10 then r.tries = 0 end
		end

		local up = Vector3.new(0, height(), 0)
		if fetch then
			local r, part = recs[fetch], fetch.HumanoidRootPart
			circle = false
			goal = safePos(fetch) + up
			notAttacking()
			if (h.Position - goal).Magnitude < 45 then
				local eh = fetch:FindFirstChildOfClass("Humanoid")
				r.visitAt, r.visitHp = r.visitAt or now, r.visitHp or eh.Health
				hitAll()
				local waited = now - r.visitAt
				local mine = farm.owns(part)
				if mine == nil then   -- executor không báo quyền: làm như cũ
					if (waited > 0.15 and eh.Health < r.visitHp) or waited > 0.6 then r.visitHp = nil; claim(fetch, r) end
				elseif mine and waited > 0.15 then
					r.visitHp = nil
					claim(fetch, r)
				elseif waited > 0.8 then   -- chưa có quyền thì không kéo, tránh quái bị giật qua lại
					r.claimed, r.visitAt, r.visitHp, r.tries, r.badAt = false, nil, nil, r.tries + 1, now
				end
			else
				r.visitAt = nil
			end
			return
		end

		-- không còn con nào phải đi lấy: bay vòng trên điểm gom và đánh tất cả
		local spot = anchor or safePos(list[1])
		goal, circle = spot + up, true
		if (h.Position - goal).Magnitude > radius() + 30 then
			notAttacking()
			return
		end
		hitAll()

		local function giveBack(e, r)
			r.claimed, r.tries, r.badAt = false, r.tries + 1, now
			unpull(e, r)
		end

		local any = false
		for _, e in ipairs(list) do
			local r = recs[e]
			local hpNow = e:FindFirstChildOfClass("Humanoid").Health
			if hpNow <= 0 or (r.seen and hpNow < r.seen) then any, r.at, r.tries = true, now, 0 end
			r.seen = hpNow
		end
		if any then progressAt = now end

		if now - progressAt > (tight == 1 and 2 or 5) then
			-- không con nào mất máu: trước hết là do đứng xa, thu vòng lại
			progressAt = now
			if tight == 1 then
				tight = 0.6
				log("không ai mất máu, thu hẹp vòng bay")
			else
				tight = 1
				log("vòng hẹp vẫn không trúng, gom lại từ đầu")
				for _, e in ipairs(list) do
					if recs[e].pulled then giveBack(e, recs[e]) end
				end
			end
		elseif any then
			-- con khác mất máu mà con này không: server không nhận vị trí của nó, đi lấy lại
			for _, e in ipairs(list) do
				local r = recs[e]
				if r.pulled and now - r.at > 3 and farm.owns(e.HumanoidRootPart) ~= true then
					giveBack(e, r)
					log("lấy lại " .. e.Name .. " (lần " .. r.tries .. ")")
				end
			end
		end
	end

	-- mỗi frame: bay tới goal và giữ quái đã gom
	local function move(dt)
		local h = hrp()
		if not (on and not flying and h and island > 0 and goal) then return end
		h.AssemblyLinearVelocity = Vector3.zero
		local dest = goal
		if circle and (h.Position - goal).Magnitude < radius() + 40 then
			local r = radius() * tight
			local a = os.clock() * ORBIT_SPEED
			dest = goal + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		end
		if anchor then
			for e, rec in pairs(recs) do
				local part = rec.pulled and e:FindFirstChild("HumanoidRootPart")
				local eh = part and e:FindFirstChildOfClass("Humanoid")
				if eh and (eh.Health > 0 or killed[e]) then
					for _, bp in ipairs(e:GetChildren()) do
						if bp:IsA("BasePart") then bp.CanCollide = false end
					end
					eh.WalkSpeed = 0
					part.CFrame = CFrame.new(anchor) * (rec.rot or CFrame.identity)
					part.AssemblyLinearVelocity = Vector3.zero
					part.AssemblyAngularVelocity = Vector3.zero
				end
			end
		end
		local diff = dest - h.Position
		local step = math.min(diff.Magnitude, SPEED * dt)
		if step > 0.01 then h.CFrame = CFrame.new(h.Position + diff.Unit * step) end
	end

	function M.set(v)
		v = v and true or false
		if v == on then return end
		on, gen, nextTry = v, gen + 1, 0
		if not on then
			reset("tắt")
			if flying and M._core then M._core.modules.teleport.abort() end
			flying = false
			status("Đang tắt")
			return
		end
		local myGen = gen
		M._core.spawn(function()
			task.wait(1)   -- chờ config cũ nạp xong rồi mới mua / đổi
			while alive(myGen) do
				local ok, err = pcall(tick, myGen)
				if not ok then flying = false; log("lỗi:", tostring(err)); task.wait(1) end
				task.wait(0.03)
			end
		end)
	end

	function M.stop() M.set(false) end

	function M.init(Core, UI)
		M._core = Core
		local page = UI.page("Raid")
		UI.toggle(page, "Auto Raid", "Đánh hết 5 đảo rồi làm raid tiếp (tắt các farm khác)", false, function(s) M.set(s) end)
		label = UI.stat(page, "Trạng thái")
		label.Text = "Đang tắt"
		UI.toggle(page, "Auto start raid", "Bay tới nút raid và bấm khi đã có chip", true, function(s) M.config.autoStart = s end)
		UI.toggle(page, "Auto buy chip", "Đổi trái xám hoặc trả 100k Beli", false, function(s) M.config.autoBuy = s end)
		UI.dropdown(page, "Pay with", "Beli hồi 2 giờ, đổi trái thì không", { "Trái xám", "Beli" }, function(s) M.config.pay = s end)
		UI.dropdown(page, "Chip", "Loại raid", { "Light", "Flame", "Ice", "Quake", "Dark", "Spider", "Magma", "Buddha", "Sand" },
			function(s) M.config.chip = s end)
		UI.dropdown(page, "Weapon", "Vũ khí đánh raid", { "Melee", "Sword" }, function(s) M.config.weapon = s end)
		UI.toggle(page, "Retreat at 35% HP", "Máu dưới 35% thì bay lên hồi", M.config.retreatOn, function(s) M.config.retreatOn = s and true or false end)
		UI.button(page, "Copy raid log", "Copy toàn bộ log raid để gửi khi có lỗi", function()
			local out = {}
			for _, e in ipairs(Core.logs) do
				if e.msg:find("[raid]", 1, true) then out[#out + 1] = ("%.1f %s"):format(e.t, e.msg) end
			end
			if setclipboard then setclipboard(table.concat(out, "\n")); UI.notify("Đã copy " .. #out .. " dòng")
			else UI.notify("Executor không có setclipboard") end
		end)
		Core.track(RunService.Heartbeat:Connect(move))
		Core.register("raid", M)
		return M
	end

	return M
end

-- Entry point: wires Core + modules, builds the UI, restores the last saved config.
local Core = genv.__BF_CORE or createCore()
genv.BF = Core

Core.configure({ verbose = true })
Core.info("core loaded")

local UI = genv.__BF_UI or createUI()
Core.register("ui", UI)
UI.build(Core)
local TABS = {
	{ "Info",          "Player, script and server" },
	{ "Player",        "Move, teleport, haki, PvP, ESP" },
	{ "Farm",          "Level, nearest, boss, material, fruit" },
	{ "Sea Event",     "Empty for now" },
	{ "Shop",          "Fruit stock and shop" },
	{ "Event",         "Sea quests, Saber, Katakuri, bounty" },
	{ "Config & Logs", "Settings, server, graphics, logs" },
}
for _, t in ipairs(TABS) do UI.addTab(t[1], t[2], t[3]) end

local Teleport = genv.__BF_TELEPORT or createTeleport()
Teleport.init(Core, UI)
local Combat = genv.__BF_COMBAT or createCombat()
Combat.init(Core, UI)
local Farm = genv.__BF_FARM or createFarm()
Farm.init(Core, UI)
local Info = genv.__BF_INFO or createInfo()
Info.init(Core, UI)
local Coords = genv.__BF_COORDS or createCoords()
Coords.init(Core, UI)

do
	local page = UI.page("Config")
	UI.slider(page, "UI size", "Window size in % (lower = smaller)", 40, 100, UI._autoScale or 100, function(v)
		if UI._uiscale then UI._uiscale.Scale = v / 100 end
	end)
	local nameBox = UI.textbox(page, "Config name...")
	UI.button(page, "Save config", "Save current settings under this name", function()
		local n = (nameBox.Text ~= "" and nameBox.Text) or "default"
		UI.notify(Core.saveNamedConfig(n) and ("Saved: " .. n) or "Save failed (executor?)")
	end)
	UI.section(page, "LOAD (type the name above, or pick below)")
	local saved = Core.listConfigs()
	if #saved == 0 then saved = { "(type name above)" } end
	local dd = UI.dropdown(page, "Saved", "Existing configs (at launch)", saved, function(_) end)
	UI.button(page, "Load config", "Load the name in the box, else the dropdown", function()
		local n = (nameBox.Text ~= "" and nameBox.Text) or dd.Get()
		UI.notify(Core.loadNamedConfig(n) and ("Loaded: " .. n) or "Not found: " .. tostring(n))
	end)
	UI.section(page, "Last config auto-loads on start")
end

do
	local page = UI.page("Logs")
	local out
	UI.button(page, "Refresh", "Reload the log buffer", function() out.Text = Core.dumpLogs() end)
	UI.button(page, "Clear", "Empty the log buffer", function() Core.logs = {}; out.Text = "" end)
	out = UI.output(page)
	out.Text = Core.dumpLogs()
end

local Extras = genv.__BF_EXTRAS or createExtras()
Extras.init(Core, UI)

local Port = genv.__BF_PORT or createPort()
Port.init(Core, UI)
local Gift = genv.__BF_GIFT or createGift()
Gift.init(Core, UI)
local Raid = genv.__BF_RAID or createRaid()
Raid.init(Core, UI)

if Core.loadLastConfig() then Core.info("last config restored") end

Core.info("all modules loaded")
return Core

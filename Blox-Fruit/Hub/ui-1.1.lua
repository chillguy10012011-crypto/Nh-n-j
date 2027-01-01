-- @module ui @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành ui-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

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

	-- Chọn người chơi: mỗi dòng có avatar tròn + tên hiển thị + @username.
	-- Get() trả username, GetPlayer() trả Player đang chọn (nil nếu đã rời server). Tự cập nhật khi có người vào/ra.
	function UI.playerPicker(page)
		local Plrs = game:GetService("Players")
		local ROW, ITEM, SHOW = 46, 44, 5
		local f = new("Frame", { BackgroundColor3 = C.side, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, ROW) }, page)
		corner(f, 6)
		f.ClipsDescendants = false
		local cache = {}
		local function loadAvatar(img, userId)
			if cache[userId] then img.Image = cache[userId]; return end
			task.spawn(function()
				local ok, content = pcall(function()
					return (Plrs:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48))
				end)
				if ok and content then
					cache[userId] = content
					if img.Parent then img.Image = content end
				end
			end)
		end
		local function fill(parent, p, z, selected)
			local img = new("ImageLabel", {
				BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.fromOffset(32, 32), Position = UDim2.fromOffset(8, 6), ZIndex = z,
			}, parent)
			corner(img, 16)
			loadAvatar(img, p.UserId)
			new("TextLabel", {
				Text = p.DisplayName, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = selected and C.accent or C.text,
				TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
				Size = UDim2.new(1, -90, 0, 16), Position = UDim2.fromOffset(48, 6), ZIndex = z,
			}, parent)
			new("TextLabel", {
				Text = "@" .. p.Name, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.dim,
				TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
				Size = UDim2.new(1, -90, 0, 14), Position = UDim2.fromOffset(48, 23), ZIndex = z,
			}, parent)
		end

		local head = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, ROW), ZIndex = 3 }, f)
		new("TextLabel", {
			Text = "▾", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.dim, BackgroundTransparency = 1,
			Size = UDim2.fromOffset(24, ROW), Position = UDim2.new(1, -30, 0, 0), ZIndex = 3,
		}, f)
		local list = new("ScrollingFrame", {
			Visible = false, BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 6,
			Size = UDim2.new(1, -4, 0, ITEM), Position = UDim2.new(0, 2, 0, ROW - 2),
			CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 4,
		}, f)
		corner(list, 6)
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, list)
		fitCanvas(list, 0)

		local players, current, open, listH = {}, nil, false, 0
		local api = { frame = f }
		function api.GetPlayer() if current and current.Parent == Plrs then return current end end
		function api.Get() local p = api.GetPlayer(); return p and p.Name end

		local function drawHead()
			for _, ch in ipairs(head:GetChildren()) do ch:Destroy() end
			if current then
				fill(head, current, 4, false)
			else
				new("TextLabel", {
					Text = "No other players in this server", Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.dim,
					TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
					Size = UDim2.new(1, -40, 1, 0), Position = UDim2.fromOffset(12, 0), ZIndex = 4,
				}, head)
			end
		end
		local function setOpen(v)
			open = v
			list.Visible = v
			f.Size = UDim2.new(1, 0, 0, ROW + (v and listH or 0))
		end
		local function build()
			for _, ch in ipairs(list:GetChildren()) do
				if ch:IsA("GuiButton") then ch:Destroy() end
			end
			listH = math.min(#players, SHOW) * ITEM
			list.Size = UDim2.new(1, -4, 0, listH)
			for _, p in ipairs(players) do
				local row = new("TextButton", {
					Text = "", AutoButtonColor = true, BackgroundColor3 = C.panel, BorderSizePixel = 0,
					Size = UDim2.new(1, 0, 0, ITEM), ZIndex = 7,
				}, list)
				fill(row, p, 8, p == current)
				onClick(row, function()
					current = p
					setOpen(false)
					drawHead()
					build()
				end)
			end
			if open then f.Size = UDim2.new(1, 0, 0, ROW + listH) end
		end
		function api.Refresh()
			players = {}
			for _, p in ipairs(Plrs:GetPlayers()) do
				if p ~= Plrs.LocalPlayer and p.Parent == Plrs then players[#players + 1] = p end
			end
			table.sort(players, function(a, b) return a.DisplayName:lower() < b.DisplayName:lower() end)
			local keep = false
			for _, p in ipairs(players) do if p == current then keep = true end end
			if not keep then current = players[1] end
			if #players == 0 then setOpen(false) end
			drawHead()
			build()
		end

		local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, ROW), ZIndex = 5 }, f)
		onClick(hit, function()
			if open then setOpen(false); return end
			api.Refresh()
			if #players > 0 then setOpen(true) end
		end)
		UI._core.track(Plrs.PlayerAdded:Connect(function() task.delay(0.3, api.Refresh) end))
		UI._core.track(Plrs.PlayerRemoving:Connect(function() task.delay(0.3, api.Refresh) end))
		api.Refresh()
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

genv.__BF_UI = createUI()

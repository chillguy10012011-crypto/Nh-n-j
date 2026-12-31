--[[
	Dead Rails Hub
	QUY TAC PHIEN BAN (bat buoc cho NGUOI hoac AI sua code):
	  1. Moi lan update nho: tang VERSION them 0.0.01.
	  2. Dinh dang: v0.0.00 (vi du v0.0.01 -> v0.0.02; v0.0.99 -> v0.1.00).
	  3. Sua VERSION ben duoi va doi ten file theo phien ban.
	  4. Ghi them 1 dong vao LICH SU.
	LICH SU:
	  v0.0.01 - Dung UI cua ban BF; don ban cu khi chay; aimbot chay sau camera; tab Debug.
	  v0.0.02 - Ghi remote game gui (tham so that) va cau truc item vao bao cao.
	  v0.0.03 - Kill aura goi SwingMelee(tool, GetServerTimeNow(), nil) dung nhu remote spy bat duoc.
	  v0.0.04 - Tham so 3 cua SwingMelee = attribute entity_server trong Humanoid cua muc tieu.
	  v0.0.05 - Kill aura nhanh hon: 0.5s -> 0.15s moi nhat.
	  v0.0.06 - Kill aura 0.1s; tam danh mac dinh 25, co thanh chinh 10-40.
	  v0.0.07 - Tim do truc tiep trong Workspace (attribute entity_server); them Nhat vao tui (Store).
	  v0.0.08 - Keo do bang StartDrag/StopDrag(entity_server); nhien lieu tam thoi chi lay than.
	  v0.0.09 - Gom do/nhien lieu: cat vao tui roi tha (khong keo nua, tranh vang do).
	  v0.0.10 - Kill aura nhanh hon: danh nhieu quai/luot (tranh bay dan), co thanh toc do + so muc tieu.
	  v0.0.11 - Auto Bond: nhat Bond gan nhat truoc, kiem tra nhat duoc, bo qua Bond loi, ve cho cu; bao cao Debug them Bond/map/tau.
]]
local VERSION = "v0.0.11"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local LP = Players.LocalPlayer
local G = (getgenv and getgenv()) or _G

-- don sach ban DR cu (vong lap, ket noi, UI) truoc khi chay ban nay
if G.DRHub then pcall(G.DRHub.stop) end
pcall(function() Run:UnbindFromRenderStep("DRAim") end)
for _, host in ipairs({ (gethui and gethui()) or false, game:GetService("CoreGui"), LP:FindFirstChild("PlayerGui") or false }) do
	if host then
		pcall(function()
			for _, o in ipairs(host:GetChildren()) do
				if o.Name == "DRHub" or o.Name == "DeadRailsHub" then o:Destroy() end
			end
		end)
	end
end
local Hub = { alive = true, on = {}, conns = {} }
G.DRHub = Hub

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
			Name = "DeadRailsHub", ResetOnSpawn = false, IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, host)
		UI.gui, UI._core = gui, Core
		Core.onCleanup(function() gui:Destroy() end)

		local root = new("Frame", {
			Name = "Root", Size = UDim2.fromOffset(560, 340),
			Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = C.bg, BorderSizePixel = 0,
		}, gui)
		corner(root, 10)
		-- Fit the window to the screen (phones are short): auto scale, adjustable in Config > UI size.
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
		local auto = math.clamp(math.min(vp.X * 0.7 / 560, vp.Y * 0.7 / 340), 0.5, 1)
		UI._uiscale = new("UIScale", { Scale = auto }, root)
		UI._autoScale = math.floor(auto * 100 + 0.5)

		local header = new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, 56), BackgroundTransparency = 1 }, root)
		new("TextLabel", {
			Text = "Dead Rails Hub", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = C.accent,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -120, 0, 22), Position = UDim2.fromOffset(16, 10),
		}, header)
		new("TextLabel", {
			Text = VERSION, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -120, 0, 16), Position = UDim2.fromOffset(16, 32),
		}, header)

		local function hdrBtn(text, size, x)
			local b = new("TextButton", {
				Text = text, Font = Enum.Font.GothamBold, TextSize = size, TextColor3 = C.dim,
				AutoButtonColor = false, BackgroundColor3 = C.panel, BorderSizePixel = 0,
				Size = UDim2.fromOffset(24, 24), Position = UDim2.new(1, x, 0, 10),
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
			Name = "Side", Size = UDim2.new(0, 176, 1, -56), Position = UDim2.fromOffset(0, 56),
			BackgroundColor3 = C.side, BorderSizePixel = 0,
		}, root)
		local searchWrap = new("Frame", {
			BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -20, 0, 30), Position = UDim2.fromOffset(10, 8),
		}, side)
		corner(searchWrap, 6)
		local search = new("TextBox", {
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

		local content = new("Frame", {
			Name = "Content", Size = UDim2.new(1, -176, 1, -56), Position = UDim2.fromOffset(176, 56),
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
			Name = "DRToggle", Text = "DR", Font = Enum.Font.GothamBold, TextSize = 16,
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
			BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 46),
			Visible = seaMatches(sea, UI._currentSea),
		}, UI._tabList)
		corner(btn, 6)
		new("TextLabel", {
			Name = "Name", Text = name, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -16, 0, 18), Position = UDim2.fromOffset(10, 5),
		}, btn)
		new("TextLabel", {
			Name = "Desc", Text = desc or "", Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -16, 0, 14), Position = UDim2.fromOffset(10, 24),
		}, btn)

		local page = new("ScrollingFrame", {
			Name = name, Visible = false, BackgroundTransparency = 1, BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4,
		}, UI._pages)
		new("UIListLayout", { Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, page)
		new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, page)

		btn.MouseButton1Click:Connect(function() UI.select(name) end)
		UI.tabs[name] = { button = btn, page = page, sea = sea }
		if not UI._current then UI.select(name) end
		return page
	end

	-- old page name -> { new tab, header (nil = always open), order, open at start, sea }
	local SECTIONS = {}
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
				BackgroundColor3 = C.side, BorderSizePixel = 0, AutoButtonColor = false,
				Size = UDim2.new(1, 0, 0, 30), LayoutOrder = order * 2,
			}, tab.page)
			corner(head, 6)
			new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, head)
		end
		local body = new("Frame", {
			Name = name, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order * 2 + 1,
		}, tab.page)
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, body)
		local function refresh()
			local ok = seaMatches(sea, UI._currentSea)
			if head then
				head.Visible = ok
				head.Text = (open and "▾  " or "▸  ") .. title
			end
			body.Visible = ok and open
		end
		if head then head.MouseButton1Click:Connect(function() open = not open; refresh() end) end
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

	local function rowBase(page, h, title, desc)
		local sub = subPages[page]
		if sub then h = (h or 50) - 6 end
		local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h or 50) }, page)
		new("TextLabel", {
			Name = "Title", Text = title or "", Font = sub and Enum.Font.Gotham or Enum.Font.GothamBold, TextSize = sub and 12 or 14, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
			Size = UDim2.new(1, -150, 0, 18), Position = UDim2.fromOffset(2, desc and 8 or 16),
		}, f)
		if desc then
			new("TextLabel", {
				Name = "Desc", Text = desc, Font = Enum.Font.Gotham, TextSize = sub and 10 or 12, TextColor3 = C.dim,
				TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
				Size = UDim2.new(1, -150, 0, 15), Position = UDim2.fromOffset(2, 27),
			}, f)
		end
		new("Frame", { BackgroundColor3 = C.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }, f)
		return f
	end

	function UI.section(page, title)
		local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28) }, page)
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
			AutoButtonColor = false, Size = UDim2.new(1, 0, 0, 26),
		}, page)
		corner(head, 6)
		new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, head)
		local body = new("Frame", {
			Name = page.Name .. "/" .. title, Visible = false, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		}, page)
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, body)
		new("UIPadding", { PaddingLeft = UDim.new(0, 20) }, body)
		subPages[body] = true
		head.MouseButton1Click:Connect(function()
			body.Visible = not body.Visible
			head.Text = (body.Visible and "▾  " or "▸  ") .. title
		end)
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 10) }, page)   -- gap before the next main toggle
		return body
	end

	-- small gap between a main toggle and its sub option list
	function UI.gap(page)
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 6) }, page)
	end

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

	function UI.toggle(page, title, desc, default, cb)
		local f = rowBase(page, 50, title, desc)
		local knob = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = C.panel, BorderSizePixel = 0,
			Size = UDim2.fromOffset(42, 22), Position = UDim2.new(1, -50, 0.5, -11),
		}, f)
		corner(knob, 11)
		if subPages[page] then
			new("UIScale", { Scale = 0.75 }, knob)
			knob.Position = UDim2.new(1, -40, 0.5, -8)
		end
		local dot = new("Frame", { BackgroundColor3 = C.dim, BorderSizePixel = 0, Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3) }, knob)
		corner(dot, 8)
		local state = default and true or false
		local api = {}
		function api.Set(v)
			state = v and true or false
			dot.Position = state and UDim2.new(1, -19, 0, 3) or UDim2.fromOffset(3, 3)
			dot.BackgroundColor3 = state and Color3.new(1, 1, 1) or C.dim
			knob.BackgroundColor3 = state and C.accent or C.panel
			if cb then cb(state) end
		end
		function api.Get() return state end
		knob.MouseButton1Click:Connect(function() api.Set(not state) end)
		if state then api.Set(true) end
		register(page, title, api)
		return api
	end

	function UI.slider(page, title, desc, min, max, default, cb)
		local f = rowBase(page, 62, title, desc)
		local val = new("TextLabel", {
			Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.accent,
			TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
			Size = UDim2.fromOffset(60, 18), Position = UDim2.new(1, -62, 0, 8),
		}, f)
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

	function UI.dropdown(page, title, desc, options, cb)
		local ROW, ITEM = 50, 26
		local listH = math.min(#options, 6) * ITEM
		local f = rowBase(page, ROW, title, desc)
		f.ClipsDescendants = false
		local btn = new("TextButton", {
			Text = (options[1] or "-") .. "  ▾", Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, AutoButtonColor = false,
			Size = UDim2.fromOffset(150, ROW), Position = UDim2.new(1, -152, 0, 0), ZIndex = 3,
		}, f)
		local list = new("ScrollingFrame", {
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
		for _, opt in ipairs(options) do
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
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 4) }, page)
		return v
	end

	-- Slider + typeable number box + -step/-10/-5/+5/+10/+step buttons. A test tool, so it is not saved in configs.
	function UI.levelPicker(page, title, desc, min, max, default, step, cb)
		local f = rowBase(page, 92, title, desc)
		-- button row: -step -10 -5 [box] +5 +10 +step (left to right, ascending)
		local holder = new("Frame", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), Position = UDim2.fromOffset(0, 46),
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
		-- typed value: digits only; empty / invalid input restores the current level
		box.FocusLost:Connect(function()
			local n = tonumber((box.Text:gsub("%D", "")))
			api.Set(n or value)
		end)
		for _, e in ipairs(btns) do e.b.MouseButton1Click:Connect(function() api.Set(value + e.d) end) end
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
		btn.MouseButton1Click:Connect(function()
			local ok, err = onCopy()
			btn.Text = ok and "Copied!" or "Failed"
			if not ok and err then UI.notify(err) end
			task.delay(1.2, function() if btn and btn.Parent then btn.Text = "Copy" end end)
		end)
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 4) }, page)
		return value
	end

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

local AURA_RANGE, AIM_RANGE = 25, 200
local AURA_DELAY, AURA_TARGETS = 0.05, 4   -- giay giua 2 luot; so quai danh moi luot
local FRIENDLY = { "horse", "unicorn", "shopkeeper", "merchant", "doctor", "sheriff" }
local FUEL = { "coal" }

local status = {}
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
	if not r then warn("DR: khong thay remote " .. name); status[name] = "khong thay remote" end
	return r
end
local function items()
	local f = workspace:FindFirstChild("RuntimeItems")
	local list = f and f:GetChildren() or {}
	for _, o in ipairs(workspace:GetChildren()) do
		if o:IsA("Model") and o:GetAttribute("entity_server") and not o:FindFirstChildOfClass("Humanoid") then
			list[#list + 1] = o
		end
	end
	return list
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

local function warp(pos)
	local r = root()
	if not r then return end
	r.CFrame = CFrame.new(pos)
	task.wait(0.35)
	r = root()
	status.teleport = (r and (r.Position - pos).Magnitude > 20) and "bi server keo ve" or "ok"
end

-- drag an item to a position (used by loot and fuel)
-- bag an item: Store(id), success when the model disappears
local function storeRemote()
	local net = RS:FindFirstChild("Shared")
	for _, n in ipairs({ "Universe", "Network", "RemoteEvent", "Store" }) do net = net and net:FindFirstChild(n) end
	return net
end
local function stash(item)
	local net, id = storeRemote(), item:GetAttribute("entity_server")
	if not net then status.loot = "khong thay remote Store" return false end
	if not id then return false end
	net:FireServer(id)
	for _ = 1, 10 do
		task.wait(0.1)
		if not item.Parent then return true end
	end
	status.loot = item.Name .. ": chua vao tui (xa qua / tui day / chua cam tui?)"
	return false
end
local function dropOne()
	local net = storeRemote()
	if net then net:FireServer(nil) end
	task.wait(0.4)
end

local function loop(key, delay, fn)
	task.spawn(function()
		while Hub.alive do
			if Hub.on[key] then
				local ok, err = pcall(fn)
				if not ok then status[key] = "loi: " .. tostring(err) end
			end
			task.wait(type(delay) == "function" and delay() or delay)
		end
	end)
end

-- one "mover" loop: bond, loot and fuel all move the character, so they must take turns
local tried = setmetatable({}, { __mode = "k" })
local function ready(item) return os.clock() > (tried[item] or 0) end

-- ===== Auto Bond =====
-- Moi luot: tim Bond gan nhat -> bay toi -> kich hoat -> kiem tra model bien mat.
-- Bond khong nhat duoc 3 lan thi bi bo qua 2 phut. Het Bond trong tam thi bay ve cho dung ban dau.
local BOND_RANGE, BOND_RETURN = 1000, true
local bondFails = setmetatable({}, { __mode = "k" })
local bondHome, bondCount = nil, 0

local function isBond(v) return v.Name:find("Bond") and not v.Name:find("Bond.+Bag") end

local function bondList()
	local r, list = root(), {}
	if not r then return list end
	for _, v in ipairs(items()) do
		local p = isBond(v) and partOf(v)
		if p and ready(v) then
			local d = (p.Position - r.Position).Magnitude
			if d <= BOND_RANGE then list[#list + 1] = { v = v, p = p, d = d } end
		end
	end
	table.sort(list, function(a, b) return a.d < b.d end)
	return list
end

local function bondStep()
	local act, r = remote("C_ActivateObject"), root()
	if not (act and r) then return false end
	local b = bondList()[1]
	if not b then
		status.bond = "khong thay Bond trong tam " .. BOND_RANGE .. " (da nhat " .. bondCount .. ")"
		if bondHome and BOND_RETURN then
			local rr = root()
			if rr then rr.CFrame = bondHome end
		end
		bondHome = nil
		return false
	end
	local v, p = b.v, b.p
	bondHome = bondHome or r.CFrame
	bondFails[v] = (bondFails[v] or 0) + 1
	tried[v] = os.clock() + (bondFails[v] >= 3 and 120 or 4)
	warp(p.Position + Vector3.new(0, 3, 0))
	if status.teleport ~= "ok" then
		status.bond = "bay toi " .. v.Name .. " bi server keo ve (xa " .. math.floor(b.d) .. ")"
		return true
	end
	act:FireServer(v)
	local prompt = v:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt and fireproximityprompt then fireproximityprompt(prompt) end
	for _ = 1, 10 do
		task.wait(0.1)
		if not v.Parent then break end
	end
	if v.Parent then
		status.bond = "chua nhat duoc " .. v.Name .. " (lan " .. bondFails[v] .. ")"
	else
		bondCount = bondCount + 1
		status.bond = "nhat duoc Bond #" .. bondCount
	end
	return true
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
				if stash(v) then
					local r = root()
					if not r then return true end
					local back = r.CFrame
					local side = zp.CFrame.RightVector * 4
					r.CFrame = CFrame.lookAt(zp.Position + side + Vector3.new(0, 3, 0), zp.Position + Vector3.new(0, 3, 0))
					task.wait(0.4)
					dropOne()
					r = root()
					if r then r.CFrame = back end
					status.fuel = "da tha " .. v.Name .. " o lo"
				end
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
			and (not v:IsA("Model") or v:GetExtentsSize().Magnitude < 15)
			and (p.Position - lootSpot).Magnitude > 15 and (p.Position - lootSpot).Magnitude < 1000 then
			local r = root()
			if r and (p.Position - r.Position).Magnitude > 15 then
				tried[v] = os.clock() + 30
				if stash(v) then dropOne(); status.loot = "da gom " .. v.Name end
				return true
			end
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
		if not ok then status.move = "loi: " .. tostring(err) end
		task.wait(0.2)
	end
end)

task.spawn(function()
	while Hub.alive do
		if Hub.on.aura or Hub.on.aim or Hub.on.esp then pcall(scanMobs) end
		task.wait(1)
	end
end)

-- put nearby items in the bag: Store:FireServer(entity_server), the model disappears on success
loop("bag", 0.25, function()
	if Hub.on.loot then return end
	local r = root()
	local net = RS:FindFirstChild("Shared")
	for _, n in ipairs({ "Universe", "Network", "RemoteEvent", "Store" }) do net = net and net:FindFirstChild(n) end
	if not (r and net) then status.bag = "khong thay remote Store" return end
	for _, v in ipairs(items()) do
		local p, id = partOf(v), v:GetAttribute("entity_server")
		if p and id and ready(v) and (p.Position - r.Position).Magnitude <= 15 then
			tried[v] = os.clock() + 10
			net:FireServer(id)
			task.wait(0.4)
			status.bag = v.Name .. (v.Parent and ": chua nhat duoc" or ": da nhat")
			return
		end
	end
end)

-- kill aura: melee weapon in hand. Moi luot danh nhieu quai gan nhat (khong chi 1 con)
local function mobsInRange(range, max)
	local r = root()
	if not r then return {} end
	local list = {}
	for _, m in ipairs(mobs) do
		local h, p = m:FindFirstChildOfClass("Humanoid"), partOf(m)
		if h and h.Health > 0 and p then
			local d = (p.Position - r.Position).Magnitude
			if d <= range then list[#list + 1] = { m = m, h = h, d = d } end
		end
	end
	table.sort(list, function(a, b) return a.d < b.d end)
	for i = #list, max + 1, -1 do list[i] = nil end
	return list
end

loop("aura", function() return AURA_DELAY end, function()
	local tool = LP.Character and LP.Character:FindFirstChildOfClass("Tool")
	if not tool then status.aura = "chua cam vu khi" return end
	local targets = mobsInRange(AURA_RANGE, AURA_TARGETS)
	if #targets == 0 then status.aura = "khong co quai gan" return end
	local swing = remote("SwingMelee")
	if not swing then return end
	local now, hit = workspace:GetServerTimeNow(), 0
	for _, t in ipairs(targets) do
		local id = t.h:GetAttribute("entity_server")
		if id then swing:FireServer(tool, now, id); hit = hit + 1 end
	end
	status.aura = "chem " .. hit .. " quai (gan nhat: " .. targets[1].m.Name .. " HP " .. math.floor(targets[1].h.Health) .. ")"
end)

-- aimbot: turns the camera to the nearest NPC, you fire
Run:BindToRenderStep("DRAim", Enum.RenderPriority.Camera.Value + 1, function()
	if not Hub.on.aim then return end
	local m = nearestMob(AIM_RANGE)
	local p = m and (m:FindFirstChild("Head") or partOf(m))
	local cam = workspace.CurrentCamera
	if p then cam.CFrame = CFrame.lookAt(cam.CFrame.Position, p.Position) end
end)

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

-- ===== UI =====
local Core = {}
function Core.info() end
function Core.track(c) table.insert(Hub.conns, c) return c end
local cleanups = {}
function Core.onCleanup(f) table.insert(cleanups, f) end

local UI = createUI()

function Hub.stop()
	G.DRSpy = false
	Hub.alive, Hub.on = false, {}
	pcall(function() Run:UnbindFromRenderStep("DRAim") end)
	for _, c in ipairs(Hub.conns) do c:Disconnect() end
	clearEsp()
	for _, f in ipairs(cleanups) do pcall(f) end
end
Core.unload = Hub.stop

UI.build(Core)
UI.addTab("Farm", "Bond, gom do, nhien lieu")
UI.addTab("Combat", "Kill aura, aimbot")
UI.addTab("ESP", "Do va quai")
UI.addTab("Debug", "Trang thai, copy bao cao")

local function toggle(tab, title, desc, key, changed)
	UI.toggle(UI.page(tab), title, desc, false, function(s)
		Hub.on[key] = s
		if changed then changed(s) end
	end)
end
toggle("Farm", "Nhat vao tui", "Cam Tui, dung gan do (15 stud)", "bag")
toggle("Farm", "Auto Bond", "Bay toi Bond gan nhat va nhat", "bond", function(s) if not s then bondHome = nil end end)
UI.slider(UI.page("Farm"), "Tam tim Bond", "Stud", 100, 2000, BOND_RANGE, function(v) BOND_RANGE = v end)
UI.toggle(UI.page("Farm"), "Bond: ve cho cu", "Nhat xong thi bay ve cho ban dau", true, function(s) BOND_RETURN = s end)
toggle("Farm", "Gom do", "Cam Tui: cat do xa roi tha truoc mat", "loot", function(s) local r = root(); lootSpot = s and r and r.Position or nil end)
toggle("Farm", "Tiep nhien lieu", "Cam Tui: cat than roi tha vao lo", "fuel")
toggle("Combat", "Kill aura", "Can cam vu khi can chien", "aura")
UI.slider(UI.page("Combat"), "Tam Kill aura", "Stud", 10, 40, AURA_RANGE, function(v) AURA_RANGE = v end)
UI.slider(UI.page("Combat"), "So quai moi luot", "Danh cung luc nhieu quai", 1, 10, AURA_TARGETS, function(v) AURA_TARGETS = v end)
UI.slider(UI.page("Combat"), "Toc do Kill aura", "ms giua 2 luot (thap = nhanh)", 20, 200, math.floor(AURA_DELAY * 1000), function(v) AURA_DELAY = v / 1000 end)
toggle("Combat", "Aimbot", "Xoay camera vao quai gan nhat", "aim")
toggle("ESP", "ESP do va quai", "Ten va khoang cach", "esp", function(s) if not s then clearEsp() end end)

-- ghi lai nhung gi CHINH GAME gui len server khi ban tu thao tac
local calls, seenCall = {}, {}
local function show(v, depth)
	local t = typeof(v)
	if t == "Instance" then return v:GetFullName() end
	if t == "string" then return '"' .. v:sub(1, 60) .. '"' end
	if t == "buffer" then
		local raw = buffer.tostring(v)
		return "buffer(" .. #raw .. ") " .. raw:sub(1, 40):gsub(".", function(c) return string.format("%02x", c:byte()) end)
	end
	if t == "table" and depth < 2 then
		local out = {}
		for k, x in pairs(v) do out[#out + 1] = tostring(k) .. "=" .. show(x, depth + 1) end
		return "{" .. table.concat(out, ", ") .. "}"
	end
	return t .. ":" .. tostring(v)
end
G.DRLog = function(remote, method, args)
	if not G.DRSpy then return end
	local out = {}
	for i = 1, args.n do out[i] = show(args[i], 0) end
	local line = remote:GetFullName() .. ":" .. method .. "(" .. table.concat(out, ", ") .. ")"
	-- moi remote chi giu vai mau, de khong bi spam
	local n = seenCall[remote] or 0
	if n < 3 and #calls < 40 then seenCall[remote] = n + 1; calls[#calls + 1] = line end
	status.spy = #calls .. " lenh da ghi"
end
if not G.DRHooked and hookmetamethod and getnamecallmethod then
	G.DRHooked = true
	local old
	old = hookmetamethod(game, "__namecall", function(self, ...)
		local method = getnamecallmethod()
		if G.DRSpy and (method == "FireServer" or method == "InvokeServer") and not checkcaller() then
			task.defer(G.DRLog, self, method, table.pack(...))
		end
		return old(self, ...)
	end)
end
G.DRSpy = false
UI.toggle(UI.page("Debug"), "Ghi remote", "Bat roi tu nhat, keo, danh, ban", false, function(s)
	if s then
		calls, seenCall = {}, {}
		if not G.DRHooked then status.spy = "executor khong ho tro hook" end
	end
	G.DRSpy = s
end)

local function describe(v)
	local out = { "item " .. v.Name .. " (" .. v.ClassName .. ")" }
	for k, x in pairs(v:GetAttributes()) do out[#out + 1] = "  @" .. k .. "=" .. tostring(x) end
	for _, c in ipairs(v:GetDescendants()) do
		if c:IsA("ProximityPrompt") or c:IsA("ClickDetector") or c:IsA("ValueBase") then
			out[#out + 1] = "  " .. c.ClassName .. " " .. c.Name
		end
	end
	return table.concat(out, "\n")
end

local function report()
	local out = { "DR " .. VERSION }
	for k, v in pairs(status) do out[#out + 1] = k .. " = " .. v end
	for _, o in ipairs(RS:GetDescendants()) do
		local n = o.Name:lower()
		if (o:IsA("RemoteEvent") or o:IsA("RemoteFunction"))
			and (n:find("activate") or n:find("drag") or n:find("store") or n:find("swing") or n:find("shoot")) then
			out[#out + 1] = "remote " .. o:GetFullName()
		end
	end
	local seen = {}
	for _, v in ipairs(items()) do
		if not seen[v.Name] then seen[v.Name] = true; out[#out + 1] = describe(v) end
	end
	out[#out + 1] = "StreamingEnabled " .. tostring(workspace.StreamingEnabled)
	local top = {}
	for _, c in ipairs(workspace:GetChildren()) do top[#top + 1] = c.Name .. "(" .. c.ClassName .. ")" end
	out[#out + 1] = "workspace: " .. table.concat(top, ", ")
	local rr = root()
	out[#out + 1] = "player pos " .. (rr and tostring(rr.Position) or "?")
	local nb = 0
	for _, v in ipairs(items()) do
		if isBond(v) then
			nb = nb + 1
			local p = partOf(v)
			out[#out + 1] = "bond " .. v:GetFullName() .. " @ " .. (p and tostring(p.Position) or "?")
		end
	end
	out[#out + 1] = "bond dang thay: " .. nb
	local nt = 0
	for _, o in ipairs(workspace:GetDescendants()) do
		local n = o.Name:lower()
		if o:IsA("Model") and (n:find("train") or n:find("locomotive") or n:find("engine")) and nt < 8 then
			nt = nt + 1
			local p = partOf(o)
			out[#out + 1] = "train? " .. o:GetFullName() .. " @ " .. (p and tostring(p.Position) or "?")
		end
	end
	local z = workspace:FindFirstChild("FuelZone", true)
	out[#out + 1] = "FuelZone " .. (z and z:GetFullName() or "khong thay")
	local tool = LP.Character and LP.Character:FindFirstChildOfClass("Tool")
	if tool then
		out[#out + 1] = "tool " .. tool.Name
		for _, c in ipairs(tool:GetChildren()) do out[#out + 1] = "  " .. c.ClassName .. " " .. c.Name end
	end
	for _, c in ipairs(calls) do out[#out + 1] = "call " .. c end
	return table.concat(out, "\n")
end
local live = UI.copyBox(UI.page("Debug"), "Bao cao (bat tinh nang, thu, roi bam Copy)", function()
	if not setclipboard then print(report()); return false, "Khong co clipboard, xem F9" end
	setclipboard(report())
	return true
end)
task.spawn(function()
	while Hub.alive do
		local t = {}
		for k, v in pairs(status) do t[#t + 1] = k .. ": " .. v end
		live.Text = table.concat(t, " | ")
		task.wait(1)
	end
end)
UI.notify("Dead Rails Hub " .. VERSION)

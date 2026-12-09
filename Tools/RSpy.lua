--[[
================================================================================
 RSpy.lua — Theo dõi HÀM & BIẾN phía client (cả của script hub khác)
 UI riêng: nền đen, viền đỏ. Không cần UILib.

 TÍNH NĂNG
   • Trực tiếp : lệnh gọi / biến bắt được theo thời gian thực, bấm để xem & copy
   • Bộ lọc tick: CLIENT (hàm executor, remote gửi lên, biến getgenv, hàm hub,
                  biến LocalScript) — SERVER (remote server gửi về, giá trị replicate)
   • Lịch sử  : mọi thứ đã bắt (không trùng), tìm kiếm, lưu/mở file
   • Hub      : quét hàm + upvalue của script hub khác (getgc), biến LocalScript
   • Log      : lỗi / cảnh báo / output kèm stack trace
   • Nút tròn "RS" kéo được để ẩn/hiện (tiện cho điện thoại)

 LƯU Ý: client KHÔNG đọc được biến bên trong script server. Mục SERVER là dữ
 liệu server gửi xuống client (OnClientEvent, Value/Attribute được replicate).
 Chạy RSpy TRƯỚC script hub cần soi để bắt được nhiều nhất.
================================================================================
]]

local MAIN = [===[
local TOKEN = "__RSPY__"
local genv  = (getgenv and getgenv()) or _G
if genv.__RSPY and genv.__RSPY.unload then pcall(genv.__RSPY.unload) end

local Players     = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local LogService  = game:GetService("LogService")
local ScriptCtx   = game:GetService("ScriptContext")
local UIS         = game:GetService("UserInputService")
local RS          = game:GetService("ReplicatedStorage")
local LP          = Players.LocalPlayer

---------------------------------------------------------------- tham chiếu gốc
local dinfo   = debug.info
local hookfn  = hookfunction or hookfunc or replaceclosure
local hookmm  = hookmetamethod
local ncc     = newcclosure or function(f) return f end
local getnc   = getnamecallmethod
local setnc   = setnamecallmethod
local isC     = iscclosure
local isL     = islclosure or function(f) return isC and not isC(f) end
local isExec  = isexecutorclosure or checkclosure or is_synapse_function
local chk     = checkcaller or function() return true end
local getups  = (debug and debug.getupvalues) or getupvalues
local getcons = (debug and debug.getconstants) or getconstants
local setclip = setclipboard or toclipboard
local fmt, cat_ = string.format, table.concat
local spack   = table.pack
local running_ = coroutine.running

local S = { on = true, onlyExec = true, allMethods = false, autoSave = true,
	maxStr = 3000, maxDepth = 4, maxItems = 60 }

local function set(t) local r = {} for _, v in ipairs(t) do r[v] = true end return r end

---------------------------------------------------------------- danh mục
local CATS = {
	{ id = "exec",  side = "client", label = "Hàm executor" },
	{ id = "send",  side = "client", label = "Remote gửi lên" },
	{ id = "genv",  side = "client", label = "Biến getgenv" },
	{ id = "hubfn", side = "client", label = "Hàm/upvalue hub" },
	{ id = "senv",  side = "client", label = "Biến LocalScript" },
	{ id = "recv",  side = "server", label = "Remote server gửi" },
	{ id = "repl",  side = "server", label = "Giá trị replicate" },
}
local CAT, FILTER, CATCOUNT = {}, {}, {}
for _, c in ipairs(CATS) do CAT[c.id] = c; FILTER[c.id] = true; CATCOUNT[c.id] = 0 end

local WATCH = {
	"loadstring","require","setclipboard","toclipboard","writefile","appendfile","readfile",
	"delfile","makefolder","listfiles","isfile","request","http_request","queue_on_teleport",
	"queueonteleport","getconnections","firesignal","fireclickdetector","firetouchinterest",
	"fireproximityprompt","getsenv","getgc","getreg","getinstances","getnilinstances","decompile",
	"getscriptbytecode","setfpscap","getrawmetatable","setreadonly","sethiddenproperty",
	"gethiddenproperty","setsimulationradius","getcustomasset","identifyexecutor","getupvalues",
	"getconstants","setupvalue","setconstant","getcallbackvalue",
}
local NEVER = set{
	"print","warn","error","assert","type","typeof","tostring","tonumber","pairs","ipairs","next",
	"select","rawget","rawset","rawequal","rawlen","setmetatable","getmetatable","pcall","xpcall",
	"unpack","getfenv","setfenv","newproxy","gcinfo","collectgarbage","tick","time","wait","delay",
	"spawn","getgenv","getrenv","getnamecallmethod","setnamecallmethod","checkcaller","newcclosure",
	"hookfunction","hookfunc","replaceclosure","hookmetamethod","clonefunction","restorefunction",
	"iscclosure","islclosure","isexecutorclosure","checkclosure","getcallingscript",
	"getthreadidentity","setthreadidentity","getidentity","setidentity","elapsedTime","settings",
	"UserSettings","version","printidentity","gethui","cloneref",
}
local LIB_TABLES = set{
	"string","table","math","os","debug","coroutine","bit32","utf8","task","buffer","_G","shared",
	"syn","crypt","crypto","Drawing","http","cache","base64","fluxus","game","workspace","Enum",
}
local SEND_M = set{ "FireServer", "InvokeServer" }
local EXEC_M = set{
	"HttpGet","HttpGetAsync","HttpPost","HttpPostAsync","GetObjects","Kick","Teleport",
	"TeleportToPlaceInstance","TeleportAsync","SetCore","RequestAsync","LoadAsset",
	"SendKeyEvent","SendMouseButtonEvent","PromptPurchase",
}
local NOISY = set{
	"FindFirstChild","FindFirstChildOfClass","FindFirstChildWhichIsA","FindFirstAncestor",
	"FindFirstAncestorOfClass","FindFirstAncestorWhichIsA","WaitForChild","GetChildren",
	"GetDescendants","IsA","IsDescendantOf","IsAncestorOf","GetService","GetPropertyChangedSignal",
	"GetAttribute","GetAttributes","SetAttribute","Clone","Destroy","GetFullName","Raycast",
	"GetPartsInPart","GetPlayers","GetMouse","GetState","ChangeState","Move","MoveTo",
	"LoadAnimation","Play","Stop","GetPivot","PivotTo","GetPlayerFromCharacter","IsKeyDown",
	"GetFocusedTextBox","GetTouchingParts","WorldToViewportPoint","WorldToScreenPoint",
	"ViewportPointToRay","ScreenPointToRay","GetPlayingAnimationTracks","JSONDecode","JSONEncode",
	"GetBoundingBox","HasTag","GetTags","AdjustSpeed","FindPartOnRayWithIgnoreList",
}

---------------------------------------------------------------- tự loại trừ
local function callerInfo()
	local first
	for lv = 3, 40 do
		local s, l = dinfo(lv, "sl")
		if s == nil then break end
		if s:find(TOKEN, 1, true) then return true end
		if not first and s ~= "[C]" then first = s .. ":" .. tostring(l) end
	end
	return false, first or "?"
end
local busy = setmetatable({}, { __mode = "k" })

---------------------------------------------------------------- serialize
local function instPath(o)
	local segs, cur = {}, o
	while cur do
		if cur == game then table.insert(segs, 1, "game"); break end
		local p = cur.Parent
		if p == game then table.insert(segs, 1, fmt("game:GetService(%q)", cur.ClassName)); break end
		local n = cur.Name
		local seg = n:match("^[%a_][%w_]*$") and ("." .. n) or fmt("[%q]", n)
		if p == nil then table.insert(segs, 1, "--[[nil]] " .. seg:gsub("^%.", "")); break end
		table.insert(segs, 1, seg)
		cur = p
	end
	return cat_(segs)
end

local ser
ser = function(v, depth, seen, ind)
	depth, ind = depth or 0, ind or ""
	local t = typeof(v)
	if t == "string" then
		if #v > S.maxStr then return fmt("%q", v:sub(1, S.maxStr)) .. fmt(" --[[+%d ký tự]]", #v - S.maxStr) end
		return fmt("%q", v)
	elseif t == "number" or t == "boolean" or t == "nil" then return tostring(v)
	elseif t == "Instance" then return instPath(v)
	elseif t == "Vector3" then return fmt("Vector3.new(%s, %s, %s)", v.X, v.Y, v.Z)
	elseif t == "Vector2" then return fmt("Vector2.new(%s, %s)", v.X, v.Y)
	elseif t == "CFrame" then return "CFrame.new(" .. cat_({ CFrame.GetComponents(v) }, ", ") .. ")"
	elseif t == "Color3" then return fmt("Color3.fromRGB(%d, %d, %d)", math.floor(v.R * 255 + .5), math.floor(v.G * 255 + .5), math.floor(v.B * 255 + .5))
	elseif t == "UDim2" then return fmt("UDim2.new(%s, %s, %s, %s)", v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset)
	elseif t == "BrickColor" then return fmt("BrickColor.new(%q)", v.Name)
	elseif t == "EnumItem" then return tostring(v)
	elseif t == "function" then
		local n, s, l = dinfo(v, "nsl")
		return fmt("function --[[%s @ %s:%s]]", (n and n ~= "") and n or "anon", s or "?", tostring(l))
	elseif t == "table" then
		seen = seen or {}
		if seen[v] then return "{--[[vòng lặp]]}" end
		if depth >= S.maxDepth then return "{--[[...]]}" end
		seen[v] = true
		local out, i2, cnt = {}, ind .. "    ", 0
		for k, val in pairs(v) do
			cnt += 1
			if cnt > S.maxItems then out[#out + 1] = i2 .. "--[[còn nữa...]]"; break end
			local ks = (type(k) == "string" and k:match("^[%a_][%w_]*$")) and k or ("[" .. ser(k, depth + 1, seen, i2) .. "]")
			out[#out + 1] = i2 .. ks .. " = " .. ser(val, depth + 1, seen, i2)
		end
		seen[v] = nil
		if #out == 0 then return "{}" end
		return "{\n" .. cat_(out, ",\n") .. "\n" .. ind .. "}"
	end
	return fmt("%s(%s)", t, tostring(v))
end
local function safeSer(v) local ok, r = pcall(ser, v) return ok and r or "--[[lỗi serialize]]" end
local function serArgs(args)
	local a = {}
	for i = 1, args.n do a[i] = safeSer(args[i]) end
	return cat_(a, ", ")
end

---------------------------------------------------------------- kho dữ liệu
local events, history, histIndex, nextId = {}, {}, {}, 0
local logs, traces = {}, {}
local dirty = false

local function record(cat, name, text, src)
	local now = os.date("%H:%M:%S")
	local key = cat .. "|" .. name .. "|" .. #text .. "|" .. text:sub(1, 300)
	local h = histIndex[key]
	if h then
		h.count += 1; h.last = now
	else
		nextId += 1
		h = { id = nextId, cat = cat, side = CAT[cat].side, name = name, text = text,
			src = src or "", t = now, last = now, count = 1, key = key }
		history[#history + 1] = h
		histIndex[key] = h
		CATCOUNT[cat] += 1
		if #history > 1500 then
			local old = table.remove(history, 1)
			histIndex[old.key] = nil
			CATCOUNT[old.cat] -= 1
		end
	end
	local last = events[#events]
	if last and last.ref == h then last.n += 1; last.t = now
	else
		events[#events + 1] = { ref = h, n = 1, t = now }
		if #events > 400 then table.remove(events, 1) end
	end
	dirty = true
end

---------------------------------------------------------------- hook hàm global
local hooked, hookedSet, conns = {}, {}, {}
local function track(c) conns[#conns + 1] = c; return c end

local function hookOne(name, target, catId)
	if type(target) ~= "function" or hookedSet[target] or not hookfn then return false end
	local old
	local function handler(...)
		if old and S.on then
			local th = running_()
			if not busy[th] then
				busy[th] = true
				local me, src = callerInfo()
				if not me then
					local args = spack(...)
					pcall(function() record(catId, name, name .. "(" .. serArgs(args) .. ")", src) end)
				end
				busy[th] = nil
			end
		end
		return old(...)
	end
	local h = (isC and isC(target)) and ncc(handler) or handler
	local ok, res = pcall(hookfn, target, h)
	if ok and type(res) == "function" then
		old = res
		hookedSet[target] = true
		hooked[#hooked + 1] = { target = target, old = old }
		return true
	end
	return false
end

local function hookDefaults()
	for _, n in ipairs(WATCH) do hookOne(n, genv[n], "exec") end
	for _, p in ipairs({ { "syn", "request" }, { "http", "request" }, { "fluxus", "request" } }) do
		local t = genv[p[1]]
		if type(t) == "table" then hookOne(p[1] .. "." .. p[2], rawget(t, p[2]), "exec") end
	end
end

-- hook mọi hàm trong getgenv (hàm do hub tạo -> "hubfn")
local function hookAllGenv()
	local n = 0
	for k, v in pairs(genv) do
		if type(k) == "string" and type(v) == "function" and not NEVER[k] and not k:find("^__") then
			local catId = (isC and isC(v)) and "exec" or "hubfn"
			if hookOne(k, v, catId) then n += 1 end
		end
	end
	return n
end

---------------------------------------------------------------- hook namecall
local namecallOk = false
if hookmm and getnc then
	local oldNC
	pcall(function()
		oldNC = hookmm(game, "__namecall", ncc(function(self, ...)
			if oldNC and S.on then
				local m = getnc()
				if m and (SEND_M[m] or EXEC_M[m] or (S.allMethods and not NOISY[m])) and (not S.onlyExec or chk()) then
					local th = running_()
					if not busy[th] then
						busy[th] = true
						local me, src = callerInfo()
						if not me then
							local args = spack(...)
							pcall(function()
								local path = instPath(self)
								record(SEND_M[m] and "send" or "exec", path .. ":" .. m,
									path .. ":" .. m .. "(" .. serArgs(args) .. ")", src)
							end)
						end
						busy[th] = nil
						if setnc then setnc(m) end
					end
				end
			end
			return oldNC(self, ...)
		end))
	end)
	namecallOk = oldNC ~= nil
end

---------------------------------------------------------------- SERVER -> client
local remotes, remoteOn = {}, setmetatable({}, { __mode = "k" })
local function watchRemote(r)
	if remoteOn[r] then return end
	-- chỉ nghe remote mà game đã có listener, để không "cướp" sự kiện đang xếp hàng
	if getconnections then
		local ok, cs = pcall(getconnections, r.OnClientEvent)
		if not ok or type(cs) ~= "table" or #cs == 0 then return end
	end
	remoteOn[r] = true
	track(r.OnClientEvent:Connect(function(...)
		if not S.on then return end
		local args = spack(...)
		pcall(function()
			local path = instPath(r)
			local a = {}
			for i = 1, args.n do a[i] = fmt("  [%d] = %s", i, safeSer(args[i])) end
			record("recv", path, "-- Server -> Client: " .. path .. ".OnClientEvent\n"
				.. (args.n == 0 and "  (không có tham số)" or cat_(a, "\n")), "server")
		end)
	end))
end
local function addRemote(o)
	if o:IsA("RemoteEvent") or o:IsA("UnreliableRemoteEvent") then
		remotes[#remotes + 1] = o; watchRemote(o)
	end
end

local valueOn, valueCount = setmetatable({}, { __mode = "k" }), 0
local function watchValue(v)
	if valueOn[v] or not v:IsA("ValueBase") or valueCount >= 400 then return end
	valueOn[v] = true; valueCount += 1
	track(v.Changed:Connect(function(val)
		if S.on then
			pcall(function() local p = instPath(v); record("repl", p, p .. ".Value = " .. safeSer(val), "replicate") end)
		end
	end))
end
local function watchAttrs(inst)
	track(inst.AttributeChanged:Connect(function(a)
		if S.on then
			pcall(function()
				local p = instPath(inst)
				record("repl", p .. "@" .. a, fmt("%s:SetAttribute(%q, %s)", p, a, safeSer(inst:GetAttribute(a))), "replicate")
			end)
		end
	end))
end

---------------------------------------------------------------- biến getgenv
local OWN = set{ "__RSPY", "__FSPY", "UILib", "UILIB_DEMO" }
local prevSer = {}
local function scanGenv()
	for k, v in pairs(genv) do
		local tv = type(v)
		if type(k) == "string" and not OWN[k] and not LIB_TABLES[k] and tv ~= "userdata"
			and not (tv == "function" and (not isC or isC(v))) then
			local s = safeSer(v)
			if prevSer[k] ~= s then
				prevSer[k] = s
				record("genv", "getgenv()." .. k, fmt("getgenv()[%q] = %s", k, s), "getgenv")
			end
		end
	end
end

---------------------------------------------------------------- quét hub (getgc)
local function isHubFn(f)
	if isExec then local ok, r = pcall(isExec, f); return ok and r end
	local ok, env = pcall(getfenv, f)
	return ok and type(env) == "table" and rawget(env, "script") == nil
end

local function scanHub()
	if not getgc then return 0, "Executor không có getgc" end
	local n = 0
	for _, f in ipairs(getgc(false)) do
		if type(f) == "function" and isL(f) and isHubFn(f) then
			local s, l, nm = dinfo(f, "sln")
			if s and not s:find(TOKEN, 1, true) then
				local parts = {}
				if getups then
					local ok, ups = pcall(getups, f)
					if ok and type(ups) == "table" and next(ups) then parts[#parts + 1] = "-- Upvalue (biến local hàm dùng):\n" .. safeSer(ups) end
				end
				if getcons then
					local ok, cs = pcall(getcons, f)
					if ok and type(cs) == "table" then
						local strs = {}
						for _, c in ipairs(cs) do
							if type(c) == "string" and #strs < 40 then strs[#strs + 1] = fmt("%q", c) end
						end
						if #strs > 0 then parts[#parts + 1] = "-- Chuỗi hằng trong hàm:\n" .. cat_(strs, ", ") end
					end
				end
				if #parts > 0 then
					n += 1
					record("hubfn", fmt("%s @ %s:%s", (nm and nm ~= "") and nm or "anon", s, tostring(l)), cat_(parts, "\n\n"), s)
					if n >= 300 then break end
				end
			end
		end
	end
	return n
end

local function scanSenv()
	if not getsenv then return 0, "Executor không có getsenv" end
	local n = 0
	local roots = { LP:FindFirstChild("PlayerScripts"), LP:FindFirstChild("PlayerGui"), LP.Character,
		game:GetService("ReplicatedFirst") }
	for _, root in ipairs(roots) do
		if root then
			for _, sc in ipairs(root:GetDescendants()) do
				if sc:IsA("LocalScript") then
					local ok, env = pcall(getsenv, sc)
					if ok and type(env) == "table" then
						local vars = {}
						for k, v in pairs(env) do if k ~= "script" and k ~= "_G" then vars[k] = v end end
						if next(vars) then
							n += 1
							record("senv", instPath(sc), "-- getsenv(" .. instPath(sc) .. ")\n" .. safeSer(vars), "getsenv")
						end
					end
				end
			end
		end
	end
	return n
end

---------------------------------------------------------------- log
local LOGTYPE = {
	[Enum.MessageType.MessageError] = "err", [Enum.MessageType.MessageWarning] = "warn",
	[Enum.MessageType.MessageInfo] = "info", [Enum.MessageType.MessageOutput] = "out",
}
local LOGFILTER = { err = true, warn = true, info = true, out = true }
local function addLog(msg, typ, t)
	logs[#logs + 1] = { msg = msg, typ = LOGTYPE[typ] or "out", t = t or os.date("%H:%M:%S") }
	if #logs > 600 then table.remove(logs, 1) end
	dirty = true
end
pcall(function()
	for _, e in ipairs(LogService:GetLogHistory()) do addLog(e.message, e.messageType, "trước") end
end)
track(LogService.MessageOut:Connect(function(m, t) addLog(m, t) end))
track(ScriptCtx.Error:Connect(function(m, trace, sc)
	traces[m] = (trace or "") .. (sc and ("\nScript: " .. sc:GetFullName()) or "")
end))

---------------------------------------------------------------- UI
local C = {
	bg = Color3.fromRGB(10, 10, 12), panel = Color3.fromRGB(20, 20, 24), panel2 = Color3.fromRGB(32, 32, 38),
	red = Color3.fromRGB(225, 38, 52), redDim = Color3.fromRGB(70, 16, 22), text = Color3.fromRGB(236, 236, 240),
	dim = Color3.fromRGB(135, 135, 145), client = Color3.fromRGB(150, 205, 255), server = Color3.fromRGB(255, 130, 130),
	warn = Color3.fromRGB(245, 195, 80), err = Color3.fromRGB(255, 80, 80), info = Color3.fromRGB(120, 180, 255),
}
local function new(cls, props, parent)
	local o = Instance.new(cls)
	for k, v in pairs(props or {}) do o[k] = v end
	if parent then o.Parent = parent end
	return o
end
local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end
local function stroke(o, c, th)
	return new("UIStroke", { Color = c or C.red, Thickness = th or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
local function txt(parent, text, props)
	local p = { Text = text, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left }
	for k, v in pairs(props or {}) do p[k] = v end
	return new("TextLabel", p, parent)
end
local function button(parent, text, props, cb)
	local p = { Text = text, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.text,
		BackgroundColor3 = C.panel2, AutoButtonColor = true, BorderSizePixel = 0 }
	for k, v in pairs(props or {}) do p[k] = v end
	local b = new("TextButton", p, parent)
	corner(b, 6); stroke(b, C.red, 1)
	if cb then b.MouseButton1Click:Connect(cb) end
	return b
end
local function textbox(parent, placeholder, props)
	local p = { Text = "", PlaceholderText = placeholder, ClearTextOnFocus = false, Font = Enum.Font.Gotham,
		TextSize = 12, TextColor3 = C.text, PlaceholderColor3 = C.dim, BackgroundColor3 = C.panel,
		BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left }
	for k, v in pairs(props or {}) do p[k] = v end
	local b = new("TextBox", p, parent)
	corner(b, 6); stroke(b, C.panel2, 1)
	new("UIPadding", { PaddingLeft = UDim.new(0, 8) }, b)
	return b
end
local function checkbox(parent, text, default, cb, props)
	local p = { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24) }
	for k, v in pairs(props or {}) do p[k] = v end
	local f = new("TextButton", p, parent)
	local box = new("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.new(0, 2, 0.5, -8), BorderSizePixel = 0 }, f)
	corner(box, 4); stroke(box, C.red, 1)
	local tick = txt(box, "✓", { Font = Enum.Font.GothamBold, TextSize = 13, Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = Color3.new(1, 1, 1) })
	local lbl = txt(f, text, { Position = UDim2.fromOffset(24, 0), Size = UDim2.new(1, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd })
	local state = default
	local function apply() box.BackgroundColor3 = state and C.red or C.panel2; tick.Visible = state end
	apply()
	f.MouseButton1Click:Connect(function() state = not state; apply(); if cb then cb(state) end end)
	return { label = lbl, set = function(v) state = v; apply() end }
end
local function makeList(parent, props, wrap)
	local p = { BackgroundColor3 = C.panel, BorderSizePixel = 0, ScrollBarThickness = 3,
		ScrollBarImageColor3 = C.red, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y }
	for k, v in pairs(props or {}) do p[k] = v end
	local sf = new("ScrollingFrame", p, parent)
	corner(sf, 6); stroke(sf, C.panel2, 1)
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, sf)
	new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 7) }, sf)
	local rows, refs, L = {}, {}, {}
	function L.render(data)
		for i = 1, math.max(#rows, #data) do
			local r = rows[i]
			if i <= #data then
				if not r then
					r = new("TextButton", { AutoButtonColor = true, BackgroundColor3 = C.panel2, BorderSizePixel = 0,
						Font = Enum.Font.Code, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
						Size = UDim2.new(1, 0, 0, 22), TextWrapped = wrap or false,
						AutomaticSize = wrap and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
						TextTruncate = wrap and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd }, sf)
					corner(r, 4)
					new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 4), PaddingTop = UDim.new(0, 3), PaddingBottom = UDim.new(0, 3) }, r)
					r.MouseButton1Click:Connect(function() if L.onClick and refs[r] then L.onClick(refs[r]) end end)
					rows[i] = r
				end
				r.Text = data[i].text; r.TextColor3 = data[i].color or C.text
				r.LayoutOrder = i; r.Visible = true; refs[r] = data[i].ref
			elseif r then r.Visible = false; refs[r] = nil end
		end
	end
	return L, sf
end

-- cửa sổ
local host = (gethui and gethui()) or game:GetService("CoreGui")
local gui = new("ScreenGui", { Name = "RSpy", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, host)
local root = new("Frame", { Size = UDim2.fromOffset(600, 380), Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = C.bg, BorderSizePixel = 0 }, gui)
corner(root, 10); stroke(root, C.red, 1.5)
local cam = workspace.CurrentCamera
local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
new("UIScale", { Scale = math.clamp(math.min(vp.X * 0.92 / 600, vp.Y * 0.85 / 380), 0.5, 1) }, root)

local header = new("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1 }, root)
txt(header, "RSPY", { Font = Enum.Font.GothamBlack, TextSize = 18, TextColor3 = C.red, Position = UDim2.fromOffset(14, 0), Size = UDim2.new(0, 60, 1, 0) })
txt(header, "theo dõi hàm & biến client", { TextColor3 = C.dim, Position = UDim2.fromOffset(72, 0), Size = UDim2.new(0, 200, 1, 0) })
local statLbl = txt(header, "", { TextColor3 = C.dim, Font = Enum.Font.Code, TextXAlignment = Enum.TextXAlignment.Right,
	Position = UDim2.new(1, -330, 0, 0), Size = UDim2.new(0, 250, 1, 0) })
local minBtn = button(header, "–", { Size = UDim2.fromOffset(26, 22), Position = UDim2.new(1, -66, 0.5, -11) })
local closeBtn = button(header, "×", { Size = UDim2.fromOffset(26, 22), Position = UDim2.new(1, -36, 0.5, -11), BackgroundColor3 = C.redDim })
new("Frame", { BackgroundColor3 = C.red, BorderSizePixel = 0, Size = UDim2.new(1, -20, 0, 1), Position = UDim2.new(0, 10, 1, -1), BackgroundTransparency = 0.6 }, header)

local tabbar = new("Frame", { Size = UDim2.new(1, -12, 0, 28), Position = UDim2.fromOffset(6, 44), BackgroundTransparency = 1 }, root)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, tabbar)
local body = new("Frame", { Size = UDim2.new(1, -12, 1, -82), Position = UDim2.fromOffset(6, 76), BackgroundTransparency = 1 }, root)

-- toast
local toast = txt(gui, "", { Size = UDim2.fromOffset(320, 30), Position = UDim2.new(0.5, -160, 0, 20), BackgroundTransparency = 0,
	BackgroundColor3 = C.bg, TextXAlignment = Enum.TextXAlignment.Center, Visible = false, Font = Enum.Font.GothamBold })
corner(toast, 8); stroke(toast, C.red, 1)
local toastId = 0
local function notify(m)
	toastId += 1; local my = toastId
	toast.Text = m; toast.Visible = true
	task.delay(2.5, function() if toastId == my then toast.Visible = false end end)
end
local function copy(s)
	if not setclip then return notify("Executor không có setclipboard") end
	notify(pcall(setclip, s) and "Đã copy!" or "Copy thất bại")
end

-- cột bộ lọc (dùng chung cho Trực tiếp & Lịch sử)
local filterCol = new("ScrollingFrame", { Size = UDim2.new(0, 168, 1, 0), BackgroundColor3 = C.panel, BorderSizePixel = 0,
	ScrollBarThickness = 2, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y }, body)
corner(filterCol, 6); stroke(filterCol, C.panel2, 1)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, filterCol)
new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingRight = UDim.new(0, 4) }, filterCol)
local catBoxes, order = {}, 0
local function groupLabel(t, col)
	order += 1
	txt(filterCol, t, { Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = col, Size = UDim2.new(1, 0, 0, 20), LayoutOrder = order })
end
for _, side in ipairs({ "client", "server" }) do
	groupLabel(side == "client" and "● CLIENT" or "● SERVER → CLIENT", side == "client" and C.client or C.server)
	for _, c in ipairs(CATS) do
		if c.side == side then
			order += 1
			catBoxes[c.id] = checkbox(filterCol, c.label, true, function(v) FILTER[c.id] = v; dirty = true end, { LayoutOrder = order })
		end
	end
end

-- trang
local pages, tabBtns, current = {}, {}, nil
local function addPage(name, withFilter)
	local p = new("Frame", { BackgroundTransparency = 1, Visible = false,
		Size = withFilter and UDim2.new(1, -174, 1, 0) or UDim2.new(1, 0, 1, 0),
		Position = withFilter and UDim2.fromOffset(174, 0) or UDim2.new() }, body)
	pages[name] = { frame = p, filter = withFilter }
	local b = button(tabbar, name, { Size = UDim2.new(0.2, -4, 1, 0), BackgroundColor3 = C.panel, TextColor3 = C.dim, LayoutOrder = #tabBtns + 1 })
	tabBtns[#tabBtns + 1] = { name = name, b = b, s = b:FindFirstChildOfClass("UIStroke") }
	return p
end
local function selectTab(name)
	current = name
	for n, p in pairs(pages) do p.frame.Visible = (n == name) end
	for _, t in ipairs(tabBtns) do
		local on = t.name == name
		t.b.BackgroundColor3 = on and C.redDim or C.panel
		t.b.TextColor3 = on and C.text or C.dim
		t.s.Color = on and C.red or C.panel2
	end
	filterCol.Visible = pages[name].filter
	dirty = true
end

-- chi tiết (overlay)
local detail = new("Frame", { Size = UDim2.new(1, 0, 1, -40), Position = UDim2.fromOffset(0, 40), BackgroundColor3 = C.bg,
	BorderSizePixel = 0, Visible = false, ZIndex = 5 }, root)
corner(detail, 10)
local dTitle = txt(detail, "", { Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.red, Position = UDim2.fromOffset(12, 6),
	Size = UDim2.new(1, -24, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd })
local dMeta = txt(detail, "", { TextColor3 = C.dim, Position = UDim2.fromOffset(12, 26), Size = UDim2.new(1, -24, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd })
local dScroll = new("ScrollingFrame", { Position = UDim2.fromOffset(12, 46), Size = UDim2.new(1, -24, 1, -92), BackgroundColor3 = C.panel,
	BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.red, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.XY }, detail)
corner(dScroll, 6); stroke(dScroll, C.red, 1)
new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 6) }, dScroll)
local dBody = new("TextBox", { Text = "", TextEditable = false, ClearTextOnFocus = false, MultiLine = true, Font = Enum.Font.Code,
	TextSize = 12, TextColor3 = C.text, BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0) }, dScroll)
local dFull, dName = "", ""
button(detail, "Copy nội dung", { Size = UDim2.new(0.33, -10, 0, 30), Position = UDim2.new(0, 12, 1, -38), BackgroundColor3 = C.redDim }, function() copy(dFull) end)
button(detail, "Copy tên", { Size = UDim2.new(0.33, -10, 0, 30), Position = UDim2.new(0.33, 4, 1, -38) }, function() copy(dName) end)
button(detail, "Đóng", { Size = UDim2.new(0.34, -14, 0, 30), Position = UDim2.new(0.66, 2, 1, -38) }, function() detail.Visible = false end)

local function openItem(h)
	dName = h.name
	dTitle.Text = h.name
	dMeta.Text = fmt("%s • %s • lần đầu %s • gần nhất %s • ×%d • %s", h.side == "server" and "SERVER" or "CLIENT",
		CAT[h.cat].label, h.t, h.last or h.t, h.count, h.src)
	dFull = h.text
	dBody.Text = #dFull > 15000 and (dFull:sub(1, 15000) .. "\n\n--[[ Còn nữa, bấm Copy để lấy đủ ]]") or dFull
	dScroll.CanvasPosition = Vector2.new()
	detail.Visible = true
end
local function openLog(e)
	local names = { err = "LỖI", warn = "CẢNH BÁO", info = "INFO", out = "OUTPUT" }
	dName = e.msg
	dTitle.Text = names[e.typ] .. " — " .. e.msg:sub(1, 80)
	dMeta.Text = "Lúc " .. e.t
	dFull = e.msg .. (traces[e.msg] and ("\n\n-- Stack trace:\n" .. traces[e.msg]) or "")
	dBody.Text = dFull:sub(1, 15000)
	detail.Visible = true
end

-- TAB: Trực tiếp
local live = addPage("Trực tiếp", true)
local liveQ, paused = "", false
local liveSearch = textbox(live, "Tìm theo tên...", { Size = UDim2.new(1, -172, 0, 26) })
liveSearch:GetPropertyChangedSignal("Text"):Connect(function() liveQ = liveSearch.Text:lower(); dirty = true end)
local pauseBtn
pauseBtn = button(live, "Tạm dừng", { Size = UDim2.fromOffset(82, 26), Position = UDim2.new(1, -168, 0, 0) }, function()
	paused = not paused; pauseBtn.Text = paused and "Tiếp tục" or "Tạm dừng"; dirty = true
end)
button(live, "Xoá", { Size = UDim2.fromOffset(80, 26), Position = UDim2.new(1, -80, 0, 0), BackgroundColor3 = C.redDim },
	function() table.clear(events); dirty = true end)
local liveList = makeList(live, { Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 1, -32) })
liveList.onClick = openItem

-- TAB: Lịch sử
local hist = addPage("Lịch sử", true)
local histQ = ""
local histSearch = textbox(hist, "Tìm trong lịch sử...", { Size = UDim2.new(1, -252, 0, 26) })
histSearch:GetPropertyChangedSignal("Text"):Connect(function() histQ = histSearch.Text:lower(); dirty = true end)

local HFILE = "RSpy/history_" .. game.PlaceId .. ".json"
local function saveHistory()
	if not writefile then return false end
	if makefolder and isfolder and not isfolder("RSpy") then pcall(makefolder, "RSpy") end
	local arr = {}
	for _, h in ipairs(history) do
		arr[#arr + 1] = { cat = h.cat, name = h.name, text = h.text, src = h.src, t = h.t, last = h.last, count = h.count }
	end
	local ok, js = pcall(HttpService.JSONEncode, HttpService, arr)
	return ok and pcall(writefile, HFILE, js)
end
local function loadHistory()
	if not (isfile and readfile and isfile(HFILE)) then return 0 end
	local ok, arr = pcall(function() return HttpService:JSONDecode(readfile(HFILE)) end)
	if not ok or type(arr) ~= "table" then return 0 end
	local n = 0
	for _, it in ipairs(arr) do
		if type(it) == "table" and CAT[it.cat] and type(it.name) == "string" and type(it.text) == "string" then
			local key = it.cat .. "|" .. it.name .. "|" .. #it.text .. "|" .. it.text:sub(1, 300)
			if not histIndex[key] then
				nextId += 1; n += 1
				local h = { id = nextId, cat = it.cat, side = CAT[it.cat].side, name = it.name, text = it.text,
					src = (it.src or "") .. " (đã lưu)", t = it.t, last = it.last, count = it.count or 1, key = key }
				history[#history + 1] = h; histIndex[key] = h; CATCOUNT[it.cat] += 1
			end
		end
	end
	dirty = true
	return n
end
local function fullText(list)
	local t = {}
	for _, h in ipairs(list) do t[#t + 1] = fmt("-- [%s] %s  (×%d, %s)\n%s", CAT[h.cat].label, h.name, h.count, h.src, h.text) end
	return cat_(t, "\n\n")
end
local function filteredHistory()
	local out = {}
	for _, h in ipairs(history) do
		if FILTER[h.cat] and (histQ == "" or h.name:lower():find(histQ, 1, true)) then out[#out + 1] = h end
	end
	return out
end
button(hist, "Lưu", { Size = UDim2.fromOffset(58, 26), Position = UDim2.new(1, -248, 0, 0) }, function()
	notify(saveHistory() and ("Đã lưu " .. HFILE) or "Lưu thất bại")
end)
button(hist, "Mở", { Size = UDim2.fromOffset(58, 26), Position = UDim2.new(1, -186, 0, 0) }, function()
	notify("Đã mở " .. loadHistory() .. " mục từ file")
end)
button(hist, "Copy", { Size = UDim2.fromOffset(58, 26), Position = UDim2.new(1, -124, 0, 0) }, function() copy(fullText(filteredHistory())) end)
button(hist, "Xoá", { Size = UDim2.fromOffset(58, 26), Position = UDim2.new(1, -62, 0, 0), BackgroundColor3 = C.redDim }, function()
	table.clear(history); table.clear(histIndex); table.clear(events); table.clear(prevSer)
	for k in pairs(CATCOUNT) do CATCOUNT[k] = 0 end
	dirty = true
end)
local histList = makeList(hist, { Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 1, -32) })
histList.onClick = openItem

-- TAB: Hub
local hub = addPage("Hub", false)
local HUBCATS = set{ "hubfn", "senv", "genv" }
local hubInfo = txt(hub, "Quét hàm/biến của script hub khác đang chạy", { TextColor3 = C.dim, Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 0, 18) })
button(hub, "Quét hàm hub (getgc)", { Size = UDim2.new(0.25, -4, 0, 26) }, function()
	local n, e = scanHub(); notify(e or ("Bắt được " .. n .. " hàm hub"))
end)
button(hub, "Biến LocalScript", { Size = UDim2.new(0.25, -4, 0, 26), Position = UDim2.new(0.25, 0, 0, 0) }, function()
	local n, e = scanSenv(); notify(e or ("Bắt được " .. n .. " LocalScript"))
end)
button(hub, "Hook hàm getgenv", { Size = UDim2.new(0.25, -4, 0, 26), Position = UDim2.new(0.5, 0, 0, 0) }, function()
	notify("Đã hook thêm " .. hookAllGenv() .. " hàm")
end)
button(hub, "Copy tất cả", { Size = UDim2.new(0.25, -4, 0, 26), Position = UDim2.new(0.75, 0, 0, 0), BackgroundColor3 = C.redDim }, function()
	local l = {}
	for _, h in ipairs(history) do if HUBCATS[h.cat] then l[#l + 1] = h end end
	copy(fullText(l))
end)
local hubList = makeList(hub, { Position = UDim2.fromOffset(0, 54), Size = UDim2.new(1, 0, 1, -54) })
hubList.onClick = openItem

-- TAB: Log
local logPage = addPage("Log", false)
local LOGCOL = { err = C.err, warn = C.warn, info = C.info, out = C.text }
local LOGTAG = { err = "[LỖI] ", warn = "[WARN]", info = "[INFO]", out = "[OUT] " }
local logBoxes = {}
for i, it in ipairs({ { "err", "Lỗi" }, { "warn", "Cảnh báo" }, { "out", "Output" }, { "info", "Info" } }) do
	logBoxes[it[1]] = checkbox(logPage, it[2], true, function(v) LOGFILTER[it[1]] = v; dirty = true end,
		{ Size = UDim2.fromOffset(92, 26), Position = UDim2.fromOffset((i - 1) * 94, 0) })
end
local function logText()
	local t = {}
	for _, e in ipairs(logs) do
		if LOGFILTER[e.typ] then
			t[#t + 1] = fmt("%s %s %s", e.t, LOGTAG[e.typ], e.msg) .. (traces[e.msg] and ("\n" .. traces[e.msg]) or "")
		end
	end
	return cat_(t, "\n")
end
button(logPage, "Copy log", { Size = UDim2.fromOffset(84, 26), Position = UDim2.new(1, -172, 0, 0) }, function() copy(logText()) end)
button(logPage, "Xoá", { Size = UDim2.fromOffset(84, 26), Position = UDim2.new(1, -84, 0, 0), BackgroundColor3 = C.redDim },
	function() table.clear(logs); table.clear(traces); dirty = true end)
local logList = makeList(logPage, { Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 1, -32) }, true)
logList.onClick = openLog

-- TAB: Cài đặt
local setPage = addPage("Cài đặt", false)
local setScroll = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
	ScrollBarThickness = 2, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y }, setPage)
new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, setScroll)
new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingTop = UDim.new(0, 4), PaddingRight = UDim.new(0, 6) }, setScroll)
local so = 0
local function sopt() so += 1; return so end
checkbox(setScroll, "Đang theo dõi (tắt để tạm ngưng ghi)", true, function(v) S.on = v end, { LayoutOrder = sopt() })
checkbox(setScroll, "Chỉ ghi script executor (bỏ script gốc của game)", true, function(v) S.onlyExec = v end, { LayoutOrder = sopt() })
checkbox(setScroll, "Ghi mọi method namecall (bỏ loại ồn ào)", false, function(v) S.allMethods = v end, { LayoutOrder = sopt() })
checkbox(setScroll, "Tự lưu lịch sử mỗi 30 giây", true, function(v) S.autoSave = v end, { LayoutOrder = sopt() })
local unload
button(setScroll, "Gỡ hook & đóng RSpy", { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = sopt(), BackgroundColor3 = C.redDim }, function() unload() end)
txt(setScroll, "• Client không đọc được biến trong script server. Mục SERVER là dữ liệu server gửi xuống (OnClientEvent, Value/Attribute).\n• Remote server gửi chỉ được nghe khi game đã có listener, để không làm hỏng game.\n• Chạy RSpy trước script hub để bắt được nhiều nhất.",
	{ TextColor3 = C.dim, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0), LayoutOrder = sopt() })
local apiLbl = txt(setScroll, "", { TextColor3 = C.dim, Font = Enum.Font.Code, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
	Size = UDim2.new(1, 0, 0, 0), LayoutOrder = sopt() })

selectTab("Trực tiếp")
for _, t in ipairs(tabBtns) do t.b.MouseButton1Click:Connect(function() selectTab(t.name) end) end

-- kéo cửa sổ + nút nổi
local function draggable(handle, target, onClick)
	local drag, start, startPos, moved
	handle.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			drag, start, startPos, moved = true, i.Position, target.Position, false
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - start
			if d.Magnitude > 6 then moved = true end
			target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if drag and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			drag = false
			if not moved and onClick then onClick() end
		end
	end))
end
draggable(header, root)
local fab = new("TextButton", { Text = "RS", Font = Enum.Font.GothamBlack, TextSize = 14, TextColor3 = C.red, BackgroundColor3 = C.bg,
	Size = UDim2.fromOffset(46, 46), Position = UDim2.new(0, 12, 0.4, 0), AutoButtonColor = false }, gui)
corner(fab, 23); stroke(fab, C.red, 2)
draggable(fab, fab, function() root.Visible = not root.Visible end)
track(UIS.InputBegan:Connect(function(i, gpe)
	if not gpe and i.KeyCode == Enum.KeyCode.RightShift then root.Visible = not root.Visible end
end))
local minimized = false
minBtn.MouseButton1Click:Connect(function()
	minimized = not minimized
	tabbar.Visible, body.Visible = not minimized, not minimized
	detail.Visible = false
	root.Size = minimized and UDim2.fromOffset(600, 40) or UDim2.fromOffset(600, 380)
end)

---------------------------------------------------------------- vẽ lại
local function refresh()
	local nC, nS = 0, 0
	for _, c in ipairs(CATS) do
		local n = CATCOUNT[c.id]
		if c.side == "client" then nC += n else nS += n end
		catBoxes[c.id].label.Text = fmt("%s (%d)", c.label, n)
	end
	statLbl.Text = fmt("C:%d  S:%d  hook:%d%s", nC, nS, #hooked, namecallOk and "+nc" or "")
	if current == "Trực tiếp" and not paused then
		local data = {}
		for i = #events, 1, -1 do
			local e = events[i]; local h = e.ref
			if FILTER[h.cat] and (liveQ == "" or h.name:lower():find(liveQ, 1, true)) then
				data[#data + 1] = { ref = h, color = h.side == "server" and C.server or C.client,
					text = fmt("%s %s %s%s", e.t, h.side == "server" and "[S]" or "[C]", h.name, e.n > 1 and ("  ×" .. e.n) or "") }
				if #data >= 80 then break end
			end
		end
		liveList.render(data)
	elseif current == "Lịch sử" then
		local data, list = {}, filteredHistory()
		for i = #list, math.max(1, #list - 149), -1 do
			local h = list[i]
			data[#data + 1] = { ref = h, color = h.side == "server" and C.server or C.client,
				text = fmt("#%d %s [%s] %s  ×%d", h.id, h.side == "server" and "S" or "C", CAT[h.cat].label, h.name, h.count) }
		end
		histList.render(data)
	elseif current == "Hub" then
		local data = {}
		for i = #history, 1, -1 do
			local h = history[i]
			if HUBCATS[h.cat] then
				data[#data + 1] = { ref = h, color = h.cat == "hubfn" and C.red or C.client,
					text = fmt("[%s] %s", CAT[h.cat].label, h.name) }
				if #data >= 150 then break end
			end
		end
		hubInfo.Text = fmt("%d mục — bấm để xem upvalue / giá trị và copy", #data)
		hubList.render(data)
	elseif current == "Log" then
		local data = {}
		for i = #logs, 1, -1 do
			local e = logs[i]
			if LOGFILTER[e.typ] then
				local m = e.msg:sub(1, 220)
				data[#data + 1] = { ref = e, color = LOGCOL[e.typ], text = fmt("%s %s %s%s", e.t, LOGTAG[e.typ], m, traces[e.msg] and "  ⓘ" or "") }
				if #data >= 120 then break end
			end
		end
		logList.render(data)
	end
end

---------------------------------------------------------------- khởi động
hookDefaults()
pcall(function() for _, o in ipairs(game:GetDescendants()) do addRemote(o) end end)
track(game.DescendantAdded:Connect(function(o) pcall(addRemote, o) end))
pcall(function() for _, o in ipairs(LP:GetDescendants()) do watchValue(o) end end)
pcall(function() for _, o in ipairs(RS:GetDescendants()) do watchValue(o) end end)
track(LP.DescendantAdded:Connect(function(o) pcall(watchValue, o) end))
watchAttrs(LP)
if LP.Character then watchAttrs(LP.Character) end
track(LP.CharacterAdded:Connect(watchAttrs))

local function has(f) return f and "có" or "KHÔNG" end
apiLbl.Text = fmt("API executor: hookfunction %s • hookmetamethod %s • getgc %s • getupvalues %s • getsenv %s • getconnections %s • isexecutorclosure %s",
	has(hookfn), has(hookmm), has(getgc), has(getups), has(getsenv), has(getconnections), has(isExec))

local alive = true
task.spawn(function()
	local n = 0
	while alive do
		if dirty and root.Visible then dirty = false; pcall(refresh) end
		n += 1
		if n % 5 == 0 and S.on then pcall(scanGenv) end
		if n % 25 == 0 then for _, r in ipairs(remotes) do if r.Parent then pcall(watchRemote, r) end end end
		if n % 75 == 0 and S.autoSave then pcall(saveHistory) end
		task.wait(0.4)
	end
end)

unload = function()
	if not alive then return end
	alive = false; S.on = false
	if S.autoSave then pcall(saveHistory) end
	for _, h in ipairs(hooked) do
		if restorefunction then pcall(restorefunction, h.target) else pcall(hookfn, h.target, h.old) end
	end
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	genv.__RSPY = nil
end
closeBtn.MouseButton1Click:Connect(unload)
genv.__RSPY = { unload = unload, history = history }

notify(fmt("RSpy chạy — hook %d hàm%s", #hooked, namecallOk and " + namecall" or ""))
]===]

local fn, err = loadstring(MAIN, "=__RSPY__Main")
if not fn then warn("[RSpy] Lỗi biên dịch: " .. tostring(err)) return end
local ok, e = pcall(fn)
if not ok then warn("[RSpy] Lỗi khi chạy: " .. tostring(e)) end

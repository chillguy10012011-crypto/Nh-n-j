--[[
================================================================================
 FuncSpy.lua — Theo dõi các hàm mà SCRIPT KHÁC đang gọi + in giá trị để copy
 UI: UILib.lua (dark/red)

 CÁCH DÙNG
   1) Đặt file UILib.lua vào thư mục workspace của Delta
      (hoặc dán link raw vào UILIB_URL bên dưới).
   2) Chạy FuncSpy.lua TRƯỚC, rồi chạy script bạn muốn soi.
   3) RightShift để ẩn/hiện. Chấm đỏ trên header = gỡ hook + đóng.

 CÁCH LOẠI TRỪ CHÍNH NÓ
   Toàn bộ code của FuncSpy (và UILib) được nạp bằng loadstring với tên chunk
   chứa "__FSPY__". Mỗi lần có lệnh gọi, hook dò call-stack: hễ có frame nào
   thuộc chunk đó là bỏ qua -> hàm/biến của chính FuncSpy không bị ghi.
================================================================================
]]

local UILIB_URL = ""   -- ví dụ: "https://raw.githubusercontent.com/.../UILib.lua"

local MAIN = [==[
local UILIB_URL = ...
local genv  = (getgenv and getgenv()) or _G
local TOKEN = "__FSPY__"

if genv.__FSPY and genv.__FSPY.unload then pcall(genv.__FSPY.unload) end

---------------------------------------------------------------- tham chiếu gốc
local dinfo    = debug.info
local hookfn   = hookfunction or hookfunc or replaceclosure
local hookmm   = hookmetamethod
local ncc      = newcclosure or function(f) return f end
local getnc    = getnamecallmethod
local setnc    = setnamecallmethod
local isC      = iscclosure
local isL      = islclosure
local chk      = checkcaller or function() return true end
local getups   = (debug and debug.getupvalues) or getupvalues
local setclip  = setclipboard or toclipboard
local fmt, cat = string.format, table.concat
local spack, sunpack = table.pack, table.unpack
local running_ = coroutine.running

local S = {
	active = true, hookGlobals = true, namecall = true, allMethods = false,
	onlyExec = true, captureRet = false, filter = "",
	maxStr = 4000, maxDepth = 4, maxItems = 60,
}

local function set(t) local r = {} for _, v in ipairs(t) do r[v] = true end return r end

-- Hàm hay bị script dùng (hook mặc định)
local WATCH = {
	"loadstring","require","setclipboard","toclipboard","writefile","appendfile","readfile",
	"delfile","makefolder","delfolder","listfiles","isfile","isfolder","request","http_request",
	"queue_on_teleport","queueonteleport","getconnections","firesignal","fireclickdetector",
	"firetouchinterest","fireproximityprompt","getsenv","getgc","getreg","getinstances",
	"getnilinstances","decompile","getscriptbytecode","setfpscap","getrawmetatable","setreadonly",
	"make_writeable","sethiddenproperty","gethiddenproperty","setsimulationradius","getcustomasset",
	"identifyexecutor","getexecutorname","getscripts","getrunningscripts","getloadedmodules",
	"fireserver","getupvalues","getconstants","getprotos","setupvalue","setconstant",
}
local WATCH_NESTED = { {"syn","request"}, {"http","request"}, {"fluxus","request"}, {"Drawing","new"} }

-- KHÔNG BAO GIỜ hook (FuncSpy cần dùng / dễ treo game)
local NEVER = set{
	"print","warn","error","assert","type","typeof","tostring","tonumber","pairs","ipairs","next",
	"select","rawget","rawset","rawequal","rawlen","setmetatable","getmetatable","pcall","xpcall",
	"unpack","getfenv","setfenv","newproxy","gcinfo","collectgarbage","tick","time","wait","delay",
	"spawn","getgenv","getrenv","getnamecallmethod","setnamecallmethod","checkcaller","newcclosure",
	"hookfunction","hookfunc","replaceclosure","hookmetamethod","clonefunction","restorefunction",
	"iscclosure","islclosure","isexecutorclosure","checkclosure","getcallingscript",
	"getthreadidentity","setthreadidentity","getidentity","setidentity","getthreadcontext",
	"setthreadcontext","elapsedTime","settings","UserSettings","version","printidentity",
}
local LIB_TABLES = set{
	"string","table","math","os","debug","coroutine","bit32","utf8","task","buffer","_G","shared",
	"syn","crypt","crypto","Drawing","http","cache","base64","fluxus","cloneref","game","workspace",
}

-- Namecall
local IMPORTANT = set{
	"HttpGet","HttpGetAsync","HttpPost","HttpPostAsync","GetObjects","FireServer","InvokeServer",
	"Kick","Teleport","TeleportToPlaceInstance","TeleportAsync","SetCore","RequestAsync",
	"PostAsync","GetAsync","LoadAsset","PromptPurchase","PromptProductPurchase","SendKeyEvent",
	"SendMouseButtonEvent","CaptureController","BindToRenderStep",
}
local NOISY = set{
	"FindFirstChild","FindFirstChildOfClass","FindFirstChildWhichIsA","FindFirstAncestor",
	"FindFirstAncestorOfClass","FindFirstAncestorWhichIsA","WaitForChild","GetChildren",
	"GetDescendants","IsA","IsDescendantOf","IsAncestorOf","GetService","GetPropertyChangedSignal",
	"GetAttribute","GetAttributes","SetAttribute","Clone","Destroy","ClearAllChildren","GetFullName",
	"Raycast","GetPartsInPart","GetPartBoundsInBox","GetPlayers","GetMouse","GetState","ChangeState",
	"Move","MoveTo","LoadAnimation","Play","Stop","GetPivot","PivotTo","GetPlayerFromCharacter",
	"IsKeyDown","GetFocusedTextBox","GetTouchingParts","GetMass","GetConnectedParts",
	"WorldToViewportPoint","WorldToScreenPoint","ViewportPointToRay","ScreenPointToRay",
	"GetPlayingAnimationTracks","AdjustSpeed","FindPartOnRay","FindPartOnRayWithIgnoreList",
	"GetChildrenWithTag","HasTag","GetTags","GetBoundingBox","GetExtentsSize","JSONDecode","JSONEncode",
}

---------------------------------------------------------------- tự nhận diện
-- true nếu bất kỳ frame nào trên stack thuộc FuncSpy/UILib
local function callerInfo()
	local first
	for lv = 3, 40 do
		local s, l, f = dinfo(lv, "slf")
		if s == nil then break end
		if s:find(TOKEN, 1, true) then return true end
		if not first and s ~= "[C]" then first = { s, l, f } end
	end
	if first then return false, first[1], first[2], first[3] end
	return false, "?", -1, nil
end

local busy = setmetatable({}, { __mode = "k" })

---------------------------------------------------------------- serialize
local function key(k, ser)
	if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
	return "[" .. ser(k) .. "]"
end

local function instPath(o)
	local segs, cur = {}, o
	while cur do
		if cur == game then table.insert(segs, 1, "game"); break end
		local p = cur.Parent
		if p == game then
			table.insert(segs, 1, fmt("game:GetService(%q)", cur.ClassName)); break
		end
		local n = cur.Name
		table.insert(segs, 1, n:match("^[%a_][%w_]*$") and ("." .. n) or fmt("[%q]", n))
		if p == nil then table.insert(segs, 1, "--[[nil parent]] "); segs[2] = segs[2]:gsub("^%.", ""); break end
		cur = p
	end
	return cat(segs)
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
	elseif t == "CFrame" then return "CFrame.new(" .. cat({ CFrame.GetComponents(v) }, ", ") .. ")"
	elseif t == "Color3" then return fmt("Color3.fromRGB(%d, %d, %d)", math.floor(v.R * 255 + .5), math.floor(v.G * 255 + .5), math.floor(v.B * 255 + .5))
	elseif t == "UDim2" then return fmt("UDim2.new(%s, %s, %s, %s)", v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset)
	elseif t == "UDim" then return fmt("UDim.new(%s, %s)", v.Scale, v.Offset)
	elseif t == "BrickColor" then return fmt("BrickColor.new(%q)", v.Name)
	elseif t == "EnumItem" then return tostring(v)
	elseif t == "function" then
		local n, s, l = dinfo(v, "nsl")
		return fmt("function --[[%s @ %s:%s]]", (n and n ~= "") and n or "anon", s or "?", l or "?")
	elseif t == "table" then
		seen = seen or {}
		if seen[v] then return "{--[[vòng lặp]]}" end
		if depth >= S.maxDepth then return "{--[[...]]}" end
		seen[v] = true
		local out, i2, cnt = {}, ind .. "    ", 0
		for k, val in pairs(v) do
			cnt += 1
			if cnt > S.maxItems then out[#out + 1] = i2 .. "--[[còn nữa...]]"; break end
			out[#out + 1] = i2 .. key(k, ser) .. " = " .. ser(val, depth + 1, seen, i2)
		end
		seen[v] = nil
		if #out == 0 then return "{}" end
		return "{\n" .. cat(out, ",\n") .. "\n" .. ind .. "}"
	end
	return fmt("%s(%s)", t, tostring(v))
end

local function safeSer(v) local ok, r = pcall(ser, v) return ok and r or "--[[lỗi serialize]]" end

---------------------------------------------------------------- log
local entries, nextId, counts, total, dirty = {}, 0, {}, 0, false

local function addEntry(countName, prefix, args, src, line, func, rets)
	local a = {}
	for i = 1, args.n do a[i] = safeSer(args[i]) end
	local call = prefix .. "(" .. cat(a, ", ") .. ")"
	counts[countName] = (counts[countName] or 0) + 1
	total += 1
	local last = entries[#entries]
	if last and last.call == call and last.src == src and last.line == line then
		last.times += 1; last.t = os.date("%H:%M:%S"); dirty = true; return
	end
	local r
	if rets then
		local rr = {}
		for i = 1, rets.n do rr[i] = safeSer(rets[i]) end
		r = cat(rr, ", ")
	end
	nextId += 1
	entries[#entries + 1] = {
		id = nextId, call = call, src = tostring(src), line = line, func = func,
		times = 1, t = os.date("%H:%M:%S"), ret = r,
	}
	if #entries > 500 then table.remove(entries, 1) end
	dirty = true
end

---------------------------------------------------------------- hook global
local hooked, hookedSet = {}, {}

local function hookOne(name, target)
	if type(target) ~= "function" or hookedSet[target] or not hookfn then return end
	local old
	local function handler(...)
		if old and S.active and S.hookGlobals then
			local th = running_()
			if not busy[th] then
				busy[th] = true
				local me, src, line, f = callerInfo()
				if not me then
					local args = spack(...)
					if S.captureRet then
						busy[th] = nil
						local r = spack(old(...))
						pcall(addEntry, name, name, args, src, line, f, r)
						return sunpack(r, 1, r.n)
					end
					pcall(addEntry, name, name, args, src, line, f)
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
		hooked[#hooked + 1] = { target = target, old = old, name = name }
	end
end

local function hookDefaults()
	for _, n in ipairs(WATCH) do
		if not NEVER[n] then hookOne(n, rawget(genv, n) or genv[n]) end
	end
	for _, p in ipairs(WATCH_NESTED) do
		local t = genv[p[1]]
		if type(t) == "table" then hookOne(p[1] .. "." .. p[2], rawget(t, p[2])) end
	end
end

local function hookAll()
	local before = #hooked
	for k, v in pairs(genv) do
		if type(k) == "string" and type(v) == "function" and not NEVER[k] and not k:find("^__") then
			hookOne(k, v)
		end
	end
	return #hooked - before
end

---------------------------------------------------------------- hook namecall
local namecallOk = false
if hookmm and getnc then
	local oldNC
	local ok = pcall(function()
		oldNC = hookmm(game, "__namecall", ncc(function(self, ...)
			if oldNC and S.active and S.namecall then
				local m = getnc()
				if m and (IMPORTANT[m] or (S.allMethods and not NOISY[m])) and (not S.onlyExec or chk()) then
					local th = running_()
					if not busy[th] then
						busy[th] = true
						local me, src, line, f = callerInfo()
						if not me then
							pcall(addEntry, ":" .. m, safeSer(self) .. ":" .. m, spack(...), src, line, f)
						end
						busy[th] = nil
						if setnc then setnc(m) end
					end
				end
			end
			return oldNC(self, ...)
		end))
	end)
	namecallOk = ok and oldNC ~= nil
end

---------------------------------------------------------------- biến getgenv
local baseline = {}
for k in pairs(genv) do baseline[k] = true end
local OWN = set{ "__FSPY", "UILib", "UILIB_DEMO" }

local function scanVars()
	local lines = {}
	local function scan(tbl, label, base)
		for k, v in pairs(tbl) do
			local tv = type(v)
			local skip = OWN[k] or LIB_TABLES[k] or tv == "userdata"
				or (tv == "function" and (not isC or isC(v)))
			if not skip then
				local tag = (base and not base[k]) and "  -- (mới)" or ""
				lines[#lines + 1] = fmt("%s[%q] = %s%s", label, tostring(k), safeSer(v), tag)
			end
		end
	end
	scan(genv, "getgenv()", baseline)
	if type(shared) == "table" and shared ~= genv then scan(shared, "shared") end
	table.sort(lines)
	return #lines == 0 and "-- (chưa có biến nào từ script khác)" or cat(lines, "\n\n")
end

---------------------------------------------------------------- nạp UILib
local src
if isfile and readfile then
	for _, f in ipairs({ "UILib.lua", "UILib_lua.txt", "UILib.txt" }) do
		if isfile(f) then src = readfile(f); break end
	end
end
if not src and UILIB_URL and UILIB_URL ~= "" then src = game:HttpGet(UILIB_URL) end
if not src then warn("[FuncSpy] Không tìm thấy UILib.lua trong workspace và chưa có UILIB_URL"); return end

local prevLib = genv.UILib
genv.UILib = nil                                   -- tránh UILib tự tắt hub khác đang dùng nó
local chunk, cerr = loadstring(src, "=" .. TOKEN .. "UILib")
if not chunk then warn("[FuncSpy] UILib lỗi: " .. tostring(cerr)); return end
local Lib = chunk()
genv.UILib = prevLib
local Core, UI = Lib.Core, Lib.UI

---------------------------------------------------------------- bắt đầu hook
hookDefaults()

---------------------------------------------------------------- UI
local function copy(text)
	if not setclip then return false, "Executor không có setclipboard" end
	local ok = pcall(setclip, text)
	return ok, ok and nil or "Copy thất bại"
end

local function fmtEntry(e, short)
	local call = e.call
	if short and #call > 180 then call = call:sub(1, 180) .. " …" end
	local s = fmt("[#%d] %s  %s%s\n   ↳ %s:%s", e.id, e.t, call, e.times > 1 and ("  ×" .. e.times) or "", e.src, tostring(e.line))
	if e.ret then s ..= "\n   = " .. (short and e.ret:sub(1, 120) or e.ret) end
	return s
end

local function passFilter(e)
	return S.filter == "" or e.call:lower():find(S.filter:lower(), 1, true) ~= nil
end

local function fullLog()
	local t = {}
	for _, e in ipairs(entries) do if passFilter(e) then t[#t + 1] = fmtEntry(e, false) end end
	return cat(t, "\n\n")
end

local function summary()
	local arr = {}
	for n, c in pairs(counts) do arr[#arr + 1] = { n, c } end
	table.sort(arr, function(a, b) return a[2] > b[2] end)
	local t = {}
	for _, p in ipairs(arr) do t[#t + 1] = fmt("%-28s %d lần", p[1], p[2]) end
	return #t == 0 and "(chưa có lệnh gọi nào)" or cat(t, "\n")
end

UI.build(Core, { title = "FuncSpy", subtitle = "theo dõi hàm" })

-- TAB: Điều khiển
local ctl = UI.addTab("Điều khiển", "Bật/tắt theo dõi")
UI.section(ctl, "TRẠNG THÁI")
local hookLbl  = UI.stat(ctl, "Hàm đã hook")
local totalLbl = UI.stat(ctl, "Tổng lần gọi")
UI.section(ctl, "THEO DÕI")
UI.toggle(ctl, "Đang theo dõi", "Tắt để tạm dừng ghi log", true, function(v) S.active = v end)
UI.toggle(ctl, "Hàm executor", "loadstring, request, writefile...", true, function(v) S.hookGlobals = v end)
UI.toggle(ctl, "Namecall quan trọng", "HttpGet, FireServer, InvokeServer...", true, function(v) S.namecall = v end)
UI.toggle(ctl, "Mọi method", "Ghi cả method khác (bỏ loại ồn ào)", false, function(v) S.allMethods = v end)
UI.toggle(ctl, "Chỉ script executor", "Bỏ qua script gốc của game", true, function(v) S.onlyExec = v end)
UI.toggle(ctl, "Ghi giá trị trả về", "Có thể lỗi với hàm yield (HttpGet...)", false, function(v) S.captureRet = v end)
UI.button(ctl, "Hook tất cả getgenv", "Gồm cả hàm do script khác tạo", function()
	UI.notify("Đã hook thêm " .. hookAll() .. " hàm", 3); dirty = true
end)
UI.section(ctl, "DỮ LIỆU")
UI.button(ctl, "Xoá log", "Xoá toàn bộ lịch sử", function()
	table.clear(entries); table.clear(counts); total = 0; dirty = true
end)
UI.button(ctl, "Lưu log ra file", "FuncSpy_log.txt trong workspace", function()
	if not writefile then return UI.notify("Executor không có writefile") end
	local ok = pcall(writefile, "FuncSpy_log.txt", fullLog() .. "\n\n==== HÀM ĐÃ DÙNG ====\n" .. summary())
	UI.notify(ok and "Đã lưu FuncSpy_log.txt" or "Lưu thất bại")
end)

-- TAB: Log
local logPage = UI.addTab("Log", "Lệnh gọi mới nhất")
UI.textbox(logPage, "Lọc theo tên hàm (vd: FireServer)...", function(t) S.filter = t; dirty = true end)
local latestFull = ""
local latestBox = UI.copyBox(logPage, "LẦN GỌI MỚI NHẤT", function() return copy(latestFull) end)
local logOut = UI.output(logPage)
UI.button(logPage, "Copy toàn bộ log", "Theo bộ lọc hiện tại", function()
	local ok, e = copy(fullLog()); UI.notify(ok and "Đã copy log" or e)
end)

-- TAB: Hàm đã dùng
local sumPage = UI.addTab("Hàm đã dùng", "Thống kê số lần gọi")
local sumOut = UI.output(sumPage)
UI.button(sumPage, "Copy danh sách", "", function()
	local ok, e = copy(summary()); UI.notify(ok and "Đã copy" or e)
end)

-- TAB: Biến
local varPage = UI.addTab("Biến genv", "Biến script khác tạo")
local varFull = ""
local varOut = UI.output(varPage)
UI.button(varPage, "Quét lại", "Tự quét mỗi 3 giây", function() varFull = scanVars(); varOut.Text = varFull:sub(1, 3000) end)
UI.button(varPage, "Copy tất cả biến", "", function()
	local ok, e = copy(varFull); UI.notify(ok and "Đã copy biến" or e)
end)

-- TAB: Chi tiết
local detPage = UI.addTab("Chi tiết", "Xem đầy đủ 1 lệnh gọi")
local detCall, detFull = "", ""
local detBox, detOut
UI.textbox(detPage, "Nhập số # của log rồi Enter...", function(t, enter)
	if not enter then return end
	local id, found = tonumber(t:match("%d+")), nil
	for _, e in ipairs(entries) do if e.id == id then found = e break end end
	if not found then return UI.notify("Không thấy #" .. tostring(id)) end
	detCall = found.call
	local parts = { fmtEntry(found, false) }
	if found.func and getups and isL and isL(found.func) then
		local ok, ups = pcall(getups, found.func)
		if ok and type(ups) == "table" then
			parts[#parts + 1] = "\n-- Upvalue của hàm gọi:\n" .. safeSer(ups)
		end
	end
	detFull = cat(parts, "\n")
	detBox.Text = detCall:sub(1, 200)
	detOut.Text = detFull:sub(1, 3000)
end)
detBox = UI.copyBox(detPage, "LỆNH GỌI (copy để chạy lại)", function() return copy(detCall) end)
detOut = UI.output(detPage)
UI.button(detPage, "Copy chi tiết", "Gồm nguồn, dòng, upvalue", function()
	local ok, e = copy(detFull); UI.notify(ok and "Đã copy" or e)
end)

---------------------------------------------------------------- vòng cập nhật
local alive = true
local function refresh()
	hookLbl.Text  = #hooked .. (namecallOk and " + namecall" or "")
	totalLbl.Text = tostring(total)
	local shown = {}
	for i = #entries, 1, -1 do
		local e = entries[i]
		if passFilter(e) then
			shown[#shown + 1] = fmtEntry(e, true)
			if #shown >= 20 then break end
		end
	end
	logOut.Text = #shown == 0 and "(chưa có lệnh gọi nào — hãy chạy script cần soi)" or cat(shown, "\n")
	local last = entries[#entries]
	if last then latestFull = last.call; latestBox.Text = last.call:sub(1, 200) end
	sumOut.Text = summary():sub(1, 3000)
end

task.spawn(function()
	local tick_ = 0
	refresh()
	while alive do
		if dirty then dirty = false; pcall(refresh) end
		tick_ += 1
		if tick_ % 8 == 0 then
			local ok, r = pcall(scanVars)
			if ok then varFull = r; varOut.Text = r:sub(1, 3000) end
		end
		task.wait(0.4)
	end
end)

---------------------------------------------------------------- gỡ
local function unhookAll()
	alive = false; S.active = false
	for _, h in ipairs(hooked) do
		if restorefunction then pcall(restorefunction, h.target) else pcall(hookfn, h.target, h.old) end
	end
	table.clear(hooked); table.clear(hookedSet)
	genv.__FSPY = nil
end
Core.onCleanup(unhookAll)

UI.button(ctl, "Gỡ & đóng", "Trả lại hàm gốc, đóng UI", function() Core.unload() end)

genv.__FSPY = { unload = function() Core.unload() end, entries = entries }
UI.notify(fmt("FuncSpy chạy — hook %d hàm%s", #hooked, namecallOk and " + namecall" or ""), 4)
]==]

local fn, err = loadstring(MAIN, "=__FSPY__Main")
if not fn then warn("[FuncSpy] Lỗi biên dịch: " .. tostring(err)) return end
fn(UILIB_URL)

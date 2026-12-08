--[[
  DeobPro v1 - Công cụ phân tích script Roblox (mobile)
  - Bắt NHIỀU CHUNK: mọi lần script gọi loadstring đều được lưu lại (có số thứ tự)
  - Bắt HttpGet / request: lưu URL + nội dung trả về
  - THEO DÕI MÔI TRƯỜNG: ghi lại script đã "hỏi" những hàm/biến nào (identifyexecutor, getgenv...)
  - THEO DÕI GỌI HÀM (cho script VM): ghi lại print/warn/setclipboard/writefile/... kèm tham số
  - Chặn mọi POST / webhook / RequestAsync (chỉ ghi lại, KHÔNG gửi đi)
  - Quét cảnh báo: webhook, cookie, Kick, ghi file...
  Cần executor có: loadstring, setfenv. Không cần writefile.
]]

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
				local ok, res = pcall(function() return realGame:HttpGet(url, ...) end)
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

-- ====== GIAO DIỆN ======
local parent = (gethui and gethui()) or game:GetService("CoreGui")
pcall(function() local o = parent:FindFirstChild("DeobPro"); if o then o:Destroy() end end)

local function mk(cls, props, par)
	local o = Instance.new(cls)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = par
	return o
end

local gui = mk("ScreenGui", { Name = "DeobPro", ResetOnSpawn = false }, parent)
local main = mk("Frame", {
	Size = UDim2.new(0, 330, 0, 440), Position = UDim2.new(0.5, -165, 0.5, -220),
	BackgroundColor3 = Color3.fromRGB(24, 24, 30), BorderSizePixel = 0, Active = true, Draggable = true,
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 8) }, main)
mk("TextLabel", {
	Size = UDim2.new(1, -34, 0, 24), Position = UDim2.new(0, 8, 0, 2), BackgroundTransparency = 1,
	Text = "DeobPro - Phân tích script", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold,
	TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
}, main)

local function btn(text, x, y, w, h, color)
	local b = mk("TextButton", {
		Text = text, Size = UDim2.new(0, w, 0, h), Position = UDim2.new(0, x, 0, y),
		BackgroundColor3 = color or Color3.fromRGB(55, 90, 160), TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold, TextSize = 12, BorderSizePixel = 0, AutoButtonColor = true,
	}, main)
	mk("UICorner", { CornerRadius = UDim.new(0, 6) }, b)
	return b
end

local close = btn("X", 298, 3, 24, 20, Color3.fromRGB(170, 50, 50))
close.MouseButton1Click:Connect(function() gui:Destroy() end)

local inBox = mk("TextBox", {
	Size = UDim2.new(1, -16, 0, 100), Position = UDim2.new(0, 8, 0, 28),
	BackgroundColor3 = Color3.fromRGB(14, 14, 18), TextColor3 = Color3.fromRGB(220, 220, 220),
	PlaceholderText = "Dán script hoặc link (https://...) vào đây", PlaceholderColor3 = Color3.fromRGB(120, 120, 120),
	Text = "", MultiLine = true, ClearTextOnFocus = false, TextWrapped = true, Font = Enum.Font.Code, TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, BorderSizePixel = 0,
}, main)

local runBtn = btn("Phân tích", 8, 134, 100, 30)
local modeBtn = btn("Chế độ: Chỉ bắt", 112, 134, 140, 30, Color3.fromRGB(120, 90, 30))
local clearBtn = btn("Xóa", 256, 134, 66, 30, Color3.fromRGB(110, 60, 60))

local prevBtn = btn("<", 8, 170, 36, 30, Color3.fromRGB(60, 60, 75))
local viewBtn = btn("Kết luận", 48, 170, 150, 30, Color3.fromRGB(60, 60, 75))
local nextBtn = btn(">", 202, 170, 36, 30, Color3.fromRGB(60, 60, 75))
local copyBtn = btn("Copy", 242, 170, 80, 30, Color3.fromRGB(40, 120, 70))

local outBox = mk("TextBox", {
	Size = UDim2.new(1, -16, 1, -212), Position = UDim2.new(0, 8, 0, 204),
	BackgroundColor3 = Color3.fromRGB(14, 14, 18), TextColor3 = Color3.fromRGB(190, 240, 190),
	Text = "", MultiLine = true, ClearTextOnFocus = false, TextWrapped = true, Font = Enum.Font.Code,
	TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	BorderSizePixel = 0,
}, main)

-- Tab: 1 Kết luận (kèm log) | 2 Chunk | 3 HTTP | 4 Môi trường | 5 Gọi hàm | 6 Cảnh báo | 7 Log
local VIEWS = { "Kết luận", "Chunk", "HTTP", "Môi trường", "Gọi hàm", "Cảnh báo", "Log" }
local viewI, chunkI, fullText = 1, 1, ""

local function render()
	local txt
	if viewI == 1 then
		if S.report then
			fullText = S.report
			txt = S.report
		else
			fullText = "Chưa phân tích.\n\nKHẢ NĂNG EXECUTOR:\n" .. table.concat(capLines(), "\n")
			txt = fullText
		end
	elseif viewI == 2 then
		local c = S.chunks[chunkI]
		if c then
			fullText = c.src
			txt = ("[Chunk %d/%d | %s | %d ký tự]\n\n"):format(chunkI, #S.chunks, c.from, #c.src) .. c.src:sub(1, SHOW_LIMIT)
			if #c.src > SHOW_LIMIT then txt = txt .. "\n...(đã cắt bớt khi hiển thị, nút Copy lấy đủ)" end
		else
			fullText = ""
			txt = "Chưa có chunk nào."
		end
	elseif viewI == 3 then
		fullText = table.concat(S.http, "\n\n")
		txt = (#S.http > 0) and fullText or "Chưa có request nào."
	elseif viewI == 4 then
		local keys = {}
		for k in pairs(S.envs) do keys[#keys + 1] = k end
		table.sort(keys)
		local lines = {}
		for _, k in ipairs(keys) do lines[#lines + 1] = k .. " : " .. S.envs[k] end
		fullText = table.concat(lines, "\n")
		txt = (#keys > 0) and ("Script đã truy cập các tên sau (dấu hiệu kiểm tra môi trường):\n\n" .. fullText) or "Chưa ghi nhận."
	elseif viewI == 5 then
		fullText = table.concat(S.calls, "\n")
		txt = (#S.calls > 0) and fullText or "Chưa ghi nhận lệnh gọi nào."
	elseif viewI == 6 then
		fullText = table.concat(S.flags, "\n")
		txt = (#S.flags > 0) and fullText or "Không có cảnh báo."
	else
		fullText = table.concat(S.log, "\n")
		txt = (#S.log > 0) and fullText or "Chưa có log."
	end
	outBox.Text = txt
	viewBtn.Text = VIEWS[viewI] .. (viewI == 2 and (" " .. chunkI .. "/" .. #S.chunks) or "")
end

prevBtn.MouseButton1Click:Connect(function()
	if viewI == 2 then chunkI = math.max(1, chunkI - 1) else viewI = (viewI - 2) % #VIEWS + 1 end
	render()
end)
nextBtn.MouseButton1Click:Connect(function()
	if viewI == 2 then chunkI = math.min(math.max(#S.chunks, 1), chunkI + 1) else viewI = viewI % #VIEWS + 1 end
	render()
end)
viewBtn.MouseButton1Click:Connect(function()
	viewI = viewI % #VIEWS + 1
	render()
end)
modeBtn.MouseButton1Click:Connect(function()
	MODE.run = not MODE.run
	modeBtn.Text = MODE.run and "Chế độ: Chạy nhiều tầng" or "Chế độ: Chỉ bắt"
end)
clearBtn.MouseButton1Click:Connect(function()
	reset(); chunkI = 1; viewI = 1; inBox.Text = ""; render()
end)
copyBtn.MouseButton1Click:Connect(function()
	if clip and fullText ~= "" then
		clip(fullText)
		copyBtn.Text = "Đã copy"
		task.delay(1.2, function() copyBtn.Text = "Copy" end)
	else
		copyBtn.Text = clip and "Trống" or "Không có clipboard"
		task.delay(1.2, function() copyBtn.Text = "Copy" end)
	end
end)

local busy = false
runBtn.MouseButton1Click:Connect(function()
	if busy then return end
	local src = inBox.Text
	if src == "" then outBox.Text = "Hãy dán script hoặc link trước."; return end
	busy = true
	reset()
	outBox.Text = "Đang phân tích..."
	task.spawn(function()
		local code = src
		local fetched = true
		if src:match("^%s*https?://") then
			local url = src:gsub("%s+", "")
			local ok, res = pcall(function() return realGame:HttpGet(url) end)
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
		chunkI = math.max(#S.chunks, 1)
		viewI = 1
		render()
		busy = false
	end)
end)

render()

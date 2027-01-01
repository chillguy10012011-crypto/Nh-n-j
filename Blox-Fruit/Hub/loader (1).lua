-- Loader tổng: tự chọn PHIÊN BẢN CAO NHẤT của từng module trong repo rồi chạy theo order.lua.
-- Đổi 3 dòng dưới cho đúng repo của bạn. Repo phải để Public.
local OWNER, REPO, BRANCH = "TEN_GITHUB", "TEN_REPO", "main"

local genv = (getgenv and getgenv()) or _G
local Http = game:GetService("HttpService")
local RAW = ("https://raw.githubusercontent.com/%s/%s/%s/"):format(OWNER, REPO, BRANCH)

local function get(url)
	local ok, res = pcall(function() return game:HttpGet(url, true) end)
	if ok and type(res) == "string" and #res > 0 then return res end
end

local function parse(v)
	local t = {}
	for n in v:gmatch("%d+") do t[#t + 1] = tonumber(n) end
	return t
end
local function newer(a, b)   -- a > b ?  (so sánh từng số: 1.10 > 1.9)
	local x, y = parse(a), parse(b)
	for i = 1, math.max(#x, #y) do
		local p, q = x[i] or 0, y[i] or 0
		if p ~= q then return p > q end
	end
	return false
end

-- 1 lần gọi API: liệt kê mọi file trong repo (tên file mới => không dính cache của raw)
local api = ("https://api.github.com/repos/%s/%s/git/trees/%s?recursive=1"):format(OWNER, REPO, BRANCH)
local ok, data = pcall(function() return Http:JSONDecode(get(api)) end)
if not (ok and type(data) == "table" and data.tree) then
	return warn("[Hub] Không liệt kê được repo (sai OWNER/REPO, repo private, hoặc hết lượt API ~60/giờ)")
end

-- file có thể đặt dạng  core-1.0.lua  (cùng thư mục gốc)  hoặc  core/1.0.lua  (thư mục riêng cho từng module)
local versions = {}   -- versions[module][version] = path
for _, f in ipairs(data.tree) do
	if f.type == "blob" then
		local mod, ver = f.path:match("^([%w_]+)/(%d[%d%.]*)%.lua$")
		if not mod then mod, ver = f.path:match("^([%w_]+)%-(%d[%d%.]*)%.lua$") end
		if mod then
			versions[mod] = versions[mod] or {}
			versions[mod][ver] = f.path
		end
	end
end

local function pick(mod)
	local pin = genv.BF_PIN and genv.BF_PIN[mod]   -- ghim bản cũ: getgenv().BF_PIN = { farm = "1.3" } (đặt trước khi chạy loader)
	local best
	for ver in pairs(versions[mod] or {}) do
		if not best or newer(ver, best) then best = ver end
	end
	local v = (pin and versions[mod] and versions[mod][pin]) and pin or best
	return v, v and versions[mod][v]
end

-- thứ tự chạy
local order
local osrc = get(RAW .. "order.lua?t=" .. os.time())
local ofn = osrc and loadstring(osrc)
order = ofn and ofn()
if type(order) ~= "table" then
	order = { "core", "ui", "teleport", "combat", "farm", "info", "coords", "extras", "port", "gift", "raid", "main" }
end
local listed = {}
for _, n in ipairs(order) do listed[n] = true end
for mod in pairs(versions) do
	if not listed[mod] then warn("[Hub] Module '" .. mod .. "' có trong repo nhưng chưa có trong order.lua nên bị bỏ qua") end
end

-- xoá module cũ còn sót từ lần chạy trước (tránh dùng nhầm bản cũ khi tải lỗi)
for k in pairs(genv) do
	if type(k) == "string" and k:sub(1, 5) == "__BF_" then genv[k] = nil end
end

-- tải song song, chạy tuần tự theo order
local code, paths, pending = {}, {}, 0
for _, name in ipairs(order) do
	local ver, path = pick(name)
	if path then
		paths[name] = { ver = ver, path = path }
		pending = pending + 1
		task.spawn(function()
			code[name] = get(RAW .. path)
			pending = pending - 1
		end)
	else
		warn("[Hub] Không thấy file của module '" .. name .. "' trong repo")
	end
end
while pending > 0 do task.wait() end

-- Phiên bản cả hub: TỰ TÍNH, không ai phải sửa tay. Mỗi lần một module tăng 1 nấc (1.1 -> 1.2) thì hub tăng 1.
-- v1.9.60 là mốc của script gốc trước khi chia module.
local build, shown = 0, {}
for _, name in ipairs(order) do
	local p = paths[name]
	if p then
		local a, b = p.ver:match("^(%d+)%.?(%d*)")
		build = build + ((tonumber(a) or 1) - 1) * 100 + (tonumber(b) or 0)
		shown[name] = p.ver
	end
end
genv.BF_HUB_VERSION = "v1.9." .. (60 + build)
genv.BF_VERSIONS = shown

for _, name in ipairs(order) do
	local p = paths[name]
	if p then
		local fn, err = code[name] and loadstring(code[name], "@" .. p.path)
		-- dòng 1 của file phải khớp tên file: bắt lỗi AI sửa xong mà quên đổi @version
		local hm, hv = (code[name] or ""):match("^%-%- @module ([%w_]+) @version ([%d%.]+)")
		if code[name] and not hv then
			warn("[Hub] " .. p.path .. ": thiếu dòng 1 '-- @module <tên> @version <số>'")
		elseif hv and (hv ~= p.ver or hm ~= name) then
			warn("[Hub] " .. p.path .. ": dòng 1 ghi " .. hm .. " " .. hv .. ", không khớp tên file (quên đổi @version?)")
		end
		if not fn then
			warn("[Hub] Lỗi " .. p.path .. ": " .. tostring(err or "không tải được"))
		else
			local ok2, e = pcall(fn)
			if ok2 then print("[Hub] " .. name .. " " .. p.ver)
			else warn("[Hub] " .. p.path .. " chạy lỗi: " .. tostring(e)) end
		end
	end
end
print("[Hub] phiên bản " .. genv.BF_HUB_VERSION)

--[[
  LinkRunner - Dán link là chạy, không cần gõ loadstring
  - Mỗi dòng là 1 link (https://...) -> tự chạy loadstring(game:HttpGet(link))()
  - Dán nguyên dòng loadstring(game:HttpGet("..."))() cũng được, tool tự tách link
  - Dán code Lua thường (không phải link) -> chạy thẳng code đó
  - Link nào lỗi thì báo lỗi riêng, các link còn lại vẫn chạy tiếp
]]

local parent = (gethui and gethui()) or game:GetService("CoreGui")
pcall(function() local o = parent:FindFirstChild("LinkRunner"); if o then o:Destroy() end end)

local function mk(cls, props, par)
	local o = Instance.new(cls)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = par
	return o
end

local gui = mk("ScreenGui", { Name = "LinkRunner", ResetOnSpawn = false }, parent)
local main = mk("Frame", {
	Size = UDim2.new(0, 320, 0, 330), Position = UDim2.new(0.5, -160, 0.5, -165),
	BackgroundColor3 = Color3.fromRGB(24, 24, 30), BorderSizePixel = 0, Active = true, Draggable = true,
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 8) }, main)
mk("TextLabel", {
	Size = UDim2.new(1, -40, 0, 24), Position = UDim2.new(0, 8, 0, 3), BackgroundTransparency = 1,
	Text = "LinkRunner - dán link là chạy", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold,
	TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
}, main)

local function btn(text, x, y, w, h, color)
	local b = mk("TextButton", {
		Text = text, Size = UDim2.new(0, w, 0, h), Position = UDim2.new(0, x, 0, y),
		BackgroundColor3 = color, TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold,
		TextSize = 12, BorderSizePixel = 0,
	}, main)
	mk("UICorner", { CornerRadius = UDim.new(0, 6) }, b)
	return b
end

local closeBtn = btn("X", 288, 4, 24, 20, Color3.fromRGB(170, 50, 50))
closeBtn.MouseButton1Click:Connect(function() gui:Destroy() end)

local input = mk("TextBox", {
	Size = UDim2.new(1, -16, 0, 150), Position = UDim2.new(0, 8, 0, 30),
	BackgroundColor3 = Color3.fromRGB(14, 14, 18), TextColor3 = Color3.fromRGB(220, 220, 220),
	PlaceholderText = "Dán link vào đây (mỗi dòng 1 link)\nhoặc dán code Lua", PlaceholderColor3 = Color3.fromRGB(120, 120, 120),
	Text = "", MultiLine = true, ClearTextOnFocus = false, TextWrapped = true, Font = Enum.Font.Code, TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, BorderSizePixel = 0,
}, main)

local runBtn = btn("Chạy", 8, 186, 150, 32, Color3.fromRGB(40, 120, 70))
local clearBtn = btn("Xóa", 164, 186, 148, 32, Color3.fromRGB(110, 60, 60))

local status = mk("TextLabel", {
	Size = UDim2.new(1, -16, 1, -228), Position = UDim2.new(0, 8, 0, 222),
	BackgroundColor3 = Color3.fromRGB(14, 14, 18), TextColor3 = Color3.fromRGB(190, 240, 190),
	Text = "Sẵn sàng.", TextWrapped = true, Font = Enum.Font.Code, TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, BorderSizePixel = 0,
}, main)

local lines = {}
local function say(msg)
	lines[#lines + 1] = msg
	status.Text = table.concat(lines, "\n")
end

-- Tách link từ 1 dòng: link thuần, hoặc loadstring(game:HttpGet("..."))()
local function extractUrl(line)
	line = line:gsub("^%s+", ""):gsub("%s+$", "")
	line = line:gsub("^[\"']", ""):gsub("[\"']$", "")
	if line:match("^https?://%S+$") then return line end
	local u = line:match("^loadstring%s*%(%s*game:HttpGet%w*%(%s*[\"']([^\"']+)[\"']")
	return u
end

local function runUrl(url, idx)
	local ok, body = pcall(function() return game:HttpGet(url) end)
	if not ok then
		say(("[%d] LỖI tải link: %s"):format(idx, tostring(body):sub(1, 120)))
		return
	end
	local f, err = loadstring(body)
	if not f then
		say(("[%d] LỖI cú pháp: %s"):format(idx, tostring(err):sub(1, 120)))
		return
	end
	local ok2, e2 = pcall(f)
	if ok2 then
		say(("[%d] OK: %s"):format(idx, url:sub(1, 70)))
	else
		say(("[%d] LỖI khi chạy: %s"):format(idx, tostring(e2):sub(1, 120)))
	end
end

runBtn.MouseButton1Click:Connect(function()
	lines = {}
	local text = input.Text
	if text:gsub("%s", "") == "" then status.Text = "Hãy dán link hoặc code trước."; return end

	-- Mỗi dòng phải là link/loadstring thì mới chạy kiểu danh sách link; nếu không thì coi cả ô là code
	local urls, isLinkList = {}, true
	for line in (text .. "\n"):gmatch("(.-)\r?\n") do
		local t = line:gsub("^%s+", ""):gsub("%s+$", "")
		if t ~= "" and t:sub(1, 2) ~= "--" then
			local u = extractUrl(t)
			if u then urls[#urls + 1] = u else isLinkList = false break end
		end
	end

	if isLinkList and #urls > 0 then
		say("Chạy " .. #urls .. " link...")
		for i, u in ipairs(urls) do
			task.spawn(runUrl, u, i)
		end
	else
		local f, err = loadstring(text)
		if not f then say("LỖI cú pháp code: " .. tostring(err):sub(1, 150)); return end
		task.spawn(function()
			local ok, e = pcall(f)
			say(ok and "Chạy code xong." or ("LỖI khi chạy: " .. tostring(e):sub(1, 150)))
		end)
	end
end)

clearBtn.MouseButton1Click:Connect(function()
	input.Text = ""
	lines = {}
	status.Text = "Sẵn sàng."
end)

-- @module main @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành main-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

-- các module phải được loader nạp trước (core-x.x.lua ... raid-x.x.lua)
for _, k in ipairs({ "CORE", "UI", "TELEPORT", "COMBAT", "FARM", "INFO", "COORDS", "EXTRAS", "PORT", "GIFT", "RAID" }) do
	if not genv["__BF_" .. k] then return warn("[Hub] Thiếu module " .. k:lower() .. ": kiểm tra order.lua / tên file trong repo") end
end

if genv.BF then genv.BF.unload() end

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


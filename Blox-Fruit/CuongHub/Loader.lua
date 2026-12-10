local function run(url)
    local src = game:HttpGet(url)
    local f, err = loadstring(src)
    if not f then warn("Lỗi biên dịch: " .. tostring(err)) return false end
    local ok, e = pcall(f)
    if not ok then warn("Lỗi chạy: " .. tostring(e)) end
    return ok
end

if run("https://raw.githubusercontent.com/chillguy10012011-crypto/Nh-n-j/refs/heads/main/Blox-Fruit/CuongHub/CuongHub_Base.lua") then
    local t = 0
    repeat task.wait(1) t += 1 until getgenv().CuongHub_L1 or t > 60
    task.wait(3)
    run("https://raw.githubusercontent.com/chillguy10012011-crypto/Nh-n-j/refs/heads/main/Blox-Fruit/CuongHub/CuongHub_Addon.lua")
end

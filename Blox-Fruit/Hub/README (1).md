# BF Hub – quy tắc repo (ĐỌC TRƯỚC KHI SỬA)

Mỗi module là một file có phiên bản: `core-1.1.lua`, `farm-1.1.lua`, ... (hoặc thư mục: `core/1.1.lua`).
`loader.lua` chạy **phiên bản cao nhất** của từng module theo `order.lua` (`main` luôn cuối).

## 0. Bản đồ: chức năng nằm ở module nào (đọc để biết mở file nào)
Tên trong cột "Tab / mục" là tên hiển thị trong UI. Tên trong ngoặc `như_này` là chỗ để tìm trong code.

| Module | Nội dung | Tab / mục trong UI |
|---|---|---|
| `core` | Log, lưu/đọc config (`Core.saveNamedConfig`, `loadLastConfig`), đăng ký module, dọn dẹp khi unload | (không có giao diện) |
| `ui` | Cửa sổ, tab, các widget (`UI.toggle/slider/dropdown/button/playerPicker/stat`), thông báo, tab theo sea. **Bảng `SECTIONS` quyết định mỗi page nằm ở tab nào** | khung giao diện |
| `teleport` | Bay tween (`M.go`), danh sách **đảo và vị trí boss để bay tới** (`M.islands/islands2/islands3`, `M.bosses/bosses2/bosses3`), tự thêm đảo từ `_WorldOrigin.Locations` (`refreshLocations`), waypoint, **Fly to player** (chọn người + nút bật/tắt), Auto Second/Third Sea, đi bộ trên nước, Set Spawn | Player > Teleport & travel; Event > Second / Third Sea; Info (nút Notify position) |
| `combat` | Đánh thường, kill aura, aimbot, bắt hit id (`installCapture`), skill tự động, PvP, **Auto Bounty** | Player > PvP / Auto skills; Event > Auto bounty |
| `farm` | **Auto farm level** theo sea (`M.sea1/sea2/sea3` danh sách quái + quest), **danh sách boss để farm** (`M.bosses/bosses2/bosses3`, có level), Farm Nearest, Material Farm (`M.sea2materials/sea3materials`), Auto Saber, auto cộng điểm, ESP quest mob, kéo/gom quái (`pullMobs`, `huntClaim`) | Farm > Farm 1/2/3; Event > Saber |
| `info` | Màn hình trạng thái: phiên bản hub, executor, sea, người chơi | Info |
| `coords` | Hiện toạ độ, đặt level thử cho auto farm | Config & Logs > Coords & test tools |
| `extras` | **Auto chest**, **trái cây** (random / nhặt / cất / thả), **Auto Katakuri** (`setKatakuri`, `openMirror`, `MIRROR_SPOT`), tuổi server, theme | Farm > Chest, Fruit; Event > Katakuri; Config |
| `port` | Phần lấy từ CuongHub: Shop, bay/noclip/tốc độ/nhảy, Haki + Race, ESP, codes, đổi server (hop), hiệu ứng, Fly to NPC, spectate, đi sang Sea khác (Travel East Blue/Dressrosa/Zou) | Shop; Player > Movement / Haki & race / ESP; Config & Logs > Misc, Effects |
| `gift` | Farm kẹo từ hộp quà Giáng Sinh | Event > Gift box candy |
| `raid` | **Auto Raid**: mua chip, bấm nút, dọn từng đảo, lặp lại; instant kill từ đảo `killFrom` (mặc định 4); retreat HP | Event > Auto raid |
| `main` | Nối mọi module: danh sách tab (`TABS`), trang Config (lưu/tải config, cỡ UI) và Logs, khôi phục config lần trước | Config & Logs > Config, Logs |

### Dễ nhầm (đọc kỹ trước khi sửa)
- **Hai danh sách boss khác nhau:** `teleport` có `M.bosses*` chỉ để *bay tới vị trí*; `farm` có `M.bosses*` để *auto farm boss* (có level, alt name). Sửa danh sách boss farm thì vào `farm`, sửa điểm bay tới thì vào `teleport`.
- **"Fly to player" có ở hai nơi:** `teleport` (chọn người trong bảng có avatar + nút bật/tắt) và `port` (ô gõ tên + nút). Xác nhận với chủ repo xem cần sửa cái nào.
- **Một page có thể do nhiều module cùng thêm vào:** page `Teleport` có nút của `teleport` và `port`; `PVP` có của `combat` và `port`; `Info` có của `info`, `teleport` và `extras`. Tìm theo chữ hiển thị trên nút (ví dụ `"Auto Katakuri"`) rồi xem file nào chứa.
- Muốn đổi **một page nằm ở tab nào** thì sửa `SECTIONS` trong `ui`, không sửa trong module tạo page đó.
- Module nào cũng chỉ tạo bảng module; phần `init` (dựng giao diện) nằm trong chính module đó nhưng được **gọi từ `main`**. Thêm module mới thì nhớ thêm dòng `init` vào `main` và tên vào `order.lua`.

## 1. Xem code: luôn lấy PHIÊN BẢN CAO NHẤT
- Đừng đọc file theo tên bạn đoán. Mở danh sách file của repo
  (trang repo trên GitHub, hoặc `https://api.github.com/repos/OWNER/REPO/git/trees/main?recursive=1`)
  rồi chọn file có số lớn nhất của module cần sửa.
- So sánh từng số, không so như số thập phân: `1.10` lớn hơn `1.9`.
- Các file cũ (phiên bản thấp) chỉ để tham khảo / quay lại, KHÔNG dùng làm gốc để sửa.

## 2. Sửa code: tăng phiên bản của module đã sửa
1. KHÔNG ghi đè file cũ. Lưu thành file phiên bản kế tiếp: `farm-1.1.lua` -> `farm-1.2.lua`.
   (minor chạy 0..99; quá 99 thì tăng major: `1.99` -> `2.0`.)
2. Đổi số `@version` ở **dòng 1** của file mới cho khớp tên file:
   `-- @module farm @version 1.2`
3. Chỉ module nào bị sửa mới có file mới. Module khác giữ nguyên, không cần đụng tới.
4. Sửa nhiều module trong một lần thì mỗi module tự tăng phiên bản của riêng nó.

## 3. Phiên bản cả hub: KHÔNG ai phải sửa
Loader tự tính từ phiên bản các module: mỗi lần một module tăng 1 nấc thì hub tăng 1
(mốc gốc là v1.9.60, sau khi chia module là v1.9.72). Hiển thị ở tab Info và trong log `[Hub] phiên bản ...`.
Nên chỉ cần nhớ quy tắc ở mục 2. Quên đổi `@version` thì loader in cảnh báo màu vàng.

## 4. Khác
- Muốn quay lại bản cũ: xoá file mới, hoặc đặt `getgenv().BF_PIN = { farm = "1.1" }` trước khi chạy loader.
- Thêm module mới: tạo `<tên>-1.0.lua` (dòng 1 `-- @module <tên> @version 1.0`), thêm tên vào `order.lua` trước `main`.
- Mỗi module chỉ tạo bảng module và gán `getgenv().__BF_<TÊN>`; việc nối (`init`) nằm trong `main`.

## Chạy trong executor
loadstring(game:HttpGet("https://raw.githubusercontent.com/OWNER/REPO/main/loader.lua"))()

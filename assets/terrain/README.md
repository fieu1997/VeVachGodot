# assets/terrain — chất liệu địa hình (cỏ, đất, vách, nước)

Bộ vẽ đọc chất liệu **từ thư mục này**. Mỗi chất liệu là một PNG riêng; tên và thứ tự hiển thị nằm trong `terrain_catalog.json`. Khi mở map, `addons/terrain_atlas/terrain_textures.gd` ghép các PNG này lại thành atlas đúng layout native v8. Vì vậy shader, file `.atlasmap` và `terrain.zip` không đổi định dạng. Map xuất cho game vẫn tự chứa, có nhúng atlas đã ghép kèm SHA-256 mới.

Xem nhanh mọi chất liệu: `preview/terrain_overview.png`. Sau khi sửa, chạy `python tools/build_terrain_preview.py` để vẽ lại ảnh này.

## Thư mục

| Đường dẫn | Kích thước bắt buộc | Nội dung |
|---|---|---|
| `grass/grass.png` | 256×256 | Texture cỏ gốc. 9 màu cỏ được tô bằng shader từ ảnh này |
| `grass/edge.png` | 1024×256 | Mép cỏ (128 dòng RGBA). Dòng 385 của atlas (dòng 129 trong file) là bảng lệch mép, kênh R |
| `grass/edge-shadow.png` | 1024×128 | Bóng dưới mép cỏ (kênh R) |
| `ground/00-*.png` | 128×128 | Đất id 0 ("Đất đường gốc") |
| `ground/01..20-*.png` | 96×96 | Đất/gạch id 1–20. Ảnh phải lặp liền mép; viền 1px được tự thêm khi ghép |
| `ground/special/cat-256.png` | 256×256 | Ô cát 256 trong header |
| `ground/special/gach-mat-tren-256.png` | 256×256 | Mặt trên vách gạch (có sẵn viền 1px bên trong) |
| `wall/1..3-*.png` | tùy ý (≤ 4096) | Thân vách: đá xám, đá nâu, gạch xám. Lặp ngang; chiều dọc 144 đơn vị (gạch: 72) |
| `water/shore-bank.png` | 768×192 | Bờ đất/cát, 16 trường hợp marching squares (lưới ô 96px) |
| `water/shore-sea.png` | 768×192 | Bờ biển có bọt |
| `water/shore-field.png` | 768×192 | ⚠️ **Dữ liệu** khoảng cách/dòng chảy, không vẽ tay |
| `water/waves.png` | 768×576 | 8 frame sóng × 3 bộ |

## Sửa hoặc thêm

- **Thay hình:** ghi đè PNG, giữ đúng kích thước rồi chạy lại app (F5). Nếu sửa ô đất, bộ vẽ tự bake lại nền của map đang mở.
- **Đổi tên:** sửa `name` trong `terrain_catalog.json`.
- **Đổi thứ tự màu cỏ:** đổi thứ tự trong `grass.tints`.
- **Thêm kiểu nước:** thêm một mục vào `water.styles` với `id` liên tiếp (13, 14, …, tối đa 32):
  ```json
  {"id": 13, "name": "Hồ dung nham", "base": 1, "color": "ff5a1f", "speed": 0.5}
  ```
  `base` chọn bộ sóng gốc: 1 hồ, 2 hồ gợn, 3 sông, 4 sông gợn, 5 biển. Kiểu 1–5 giữ nguyên `base`.
- Nếu catalog hoặc ảnh sai, thanh trạng thái báo lỗi và bộ vẽ dùng ảnh nhúng sẵn trong map, không bị hỏng.

## Giới hạn của định dạng map v8

Số lượng **đất (21), màu cỏ (9), thân vách (3)** và **chất liệu bờ nước (12, sinh bằng thuật toán)** đang là số tối đa của native v8: `groundBlend` 21 byte/đỉnh, mã `surface ≤ 31`, `material ≤ 3`. Muốn thêm loại mới phải nâng định dạng map lên v9, việc này sẽ làm riêng. Riêng kiểu nước thì thêm tự do tới 32.

## Tạo lại từ map gốc

```sh
python tools/extract_terrain_textures.py --force   # trích lại từ demo/demo-map.zip
python tools/extract_terrain_textures.py --verify  # kiểm tra ghép ngược khớp từng pixel
```

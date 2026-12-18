# Chất liệu địa hình nằm ngoài: `assets/terrain/`

Cỏ, 21 loại đất/gạch, 3 thân vách và atlas nước giờ là **từng PNG riêng trong `assets/terrain/`**, kèm `terrain_catalog.json` chứa tên và thứ tự. Trước đây chúng nằm trong `terrain_map/` của từng `terrain.zip`; riêng đất là dữ liệu thô trong `tops.rgba`. Bộ vẽ đọc thư mục này rồi ghép lại atlas native v8 khớp từng pixel. Shader, `.atlasmap` và ZIP xuất cho game giữ nguyên định dạng. Sửa một ô đất thì nền của map đang mở được bake lại; ZIP xuất mang atlas mới kèm SHA-256 mới. Kiểu nước giờ lấy từ catalog, nên thêm được tới 32 kiểu chỉ bằng JSON. Shader nước nhận bảng `uStyle` và giữ hằng số cũ làm dự phòng. Catalog lỗi thì bộ vẽ dùng ảnh trong map và báo trên thanh trạng thái.

Xem nhanh: `assets/terrain/preview/terrain_overview.png`; hướng dẫn chi tiết và giới hạn v8 ở `assets/terrain/README.md`. Công cụ: `tools/extract_terrain_textures.py` (trích và kiểm tra ghép ngược), `tools/build_terrain_preview.py`. Kiểm tra: `godot --headless --path . --script tests/terrain_textures_checks.gd`. Bản export Android cũng đã thêm `*.atlasmap` vào bộ lọc, để hai map mẫu bờ nước/vách nước có mặt trong APK.

---

# Terrain Atlas 2.7.1 — App Android vẽ map, icon và Eff

**Bản 2.7.1 sửa lỗi khởi động báo thiếu `.pck`.** Pack nằm trong APK và được nạp bằng `res://editor.pck` qua Android AssetManager; không cần tải/copy PCK riêng. Giữ package và chữ ký của 2.7.0, tăng versionCode lên 271 để cài đè mà giữ map nội bộ.

**Cài APK Terrain Atlas trên Android 8 trở lên, có OpenGL ES 3.** App mở trực tiếp bộ vẽ Godot, chạy offline, không có WebView. Mở nguồn bằng Godot 4.4.1 → F5 cũng dùng cùng bộ vẽ.

Thanh dưới có công cụ cỏ/đất/gạch/hòa nền, nước, vách, icon và Eff. Chọn hình trong popup rồi chạm map để đặt; công cụ kéo và xóa dành riêng cho icon và Eff. Eff có **đốm sáng, lửa, khói, gợn nước, ánh sáng cổng**. Chọn Eff bằng công cụ kéo rồi bấm nút vật liệu để đổi màu, cỡ, tốc độ, độ đậm hoặc bật/tắt. Menu ba chấm → Eff trong map giúp tìm lại cả Eff đã tắt. Tối đa 256 Eff; mỗi Eff chỉ có một sprite với shader và số phép tính cố định, không tăng hạt/node theo thời gian. Nút animation dừng/chạy cả Eff, icon và nước.

Trên điện thoại, một ngón vẽ/kéo; hai ngón di chuyển và thu phóng. Icon/Eff chỉ được đặt khi nhả một ngón; bắt đầu thao tác hai ngón hủy việc đặt. Giao diện tối, thanh công cụ cuộn ngang và canvas ở giữa; hỗ trợ xoay điện thoại. Chọn Lưu để đặt tên map: lưu một bản trong app và có thể chọn nơi sao chép qua trình chọn tệp Android. Mở hiển thị các map đã lưu hoặc nhập `.atlasmap` từ điện thoại. Khi app chuyển nền, bản `_autosave` giúp khôi phục phần chưa lưu.

Xuất trên Android tạo một ZIP gồm terrain, layout có icon/Eff, asset dùng chung, addon và cảnh xem trước có camera. Giải nén, mở `project.godot` để xem trong Godot hoặc lấy các layer vào game. `.atlasmap` là tệp để vẽ tiếp trong app. Icon 7/32 vẫn có chuyển động riêng; guồng giữ nước qua đỉnh rồi rót xuống mặt nước/đất thực tế như 2.6.

`android_launcher` dùng thư viện Android chính thức **Godot 4.4.1**, launcher Java và plugin chọn tệp Storage Access Framework; giao diện/map/Eff là GDScript. Để build kiểm tra giả lập x86_64, dùng Gradle `-PatlasAbis=x86_64`; mặc định APK điện thoại chỉ gồm ARM64/ARMv7. `tools/verify_android_apk.py` kiểm tra pack, URI, chữ ký nâng cấp và bytecode giữa hai APK. Build bằng `GODOT_BIN=/path/to/godot ./android_launcher/build.sh`, Android SDK 35, JDK 17+ và Gradle wrapper. Thiết lập SDK qua `local.properties` hoặc Android Studio. PCK, APK, Gradle cache và thư mục `android_raw` là đầu ra sinh lúc build, không cần kèm trong nguồn. `tools/prepare_android_assets.gd` giữ PNG gốc bằng `.bytes` để alpha picking và xuất asset vẫn hoạt động sau texture import. Các ảnh gốc không đổi.

Đã kiểm tra thao tác Eff và icon, render GPU desktop/portrait, cùng pack tài nguyên APK thật (load, chọn icon, đặt Eff, lưu và xuất). Bản 2.7.1 đã được kiểm tra khởi động trên Android 8 giả lập x86_64; pack tài nguyên và bytecode Java/Dex giống hệt APK ARM giao cho điện thoại. APK có chữ ký debug, ARM64 và ARMv7. Chưa chạy trên điện thoại Android thật; các thao tác trình chọn tệp Android chưa được kiểm chứng trên thiết bị. Godot dùng giấy phép MIT, xem `GODOT-LICENSE.txt`.

---

# Terrain Atlas 2.3 — Guồng góc 3/4 có bề dày

**Icon 32** được dựng theo góc tham khảo trong `authoring/source/waterwheel-angle-reference.png`: mặt trước là elip, vành sau lệch phải/lên, giữa hai vành có các mặt gỗ/gầu và khe lõm. Mặt sau tối hơn; vành phía trước sáng hơn. Trục, thanh ngang và cột chống nằm ở lớp trước và giữ đứng yên khi bánh quay. Nguồn PNG dùng lại từ atlas máy hiện tại; ID, ảnh icon/cầu/thang và map vẫn giữ nguyên byte.

`waterwheel_volume.gd` định nghĩa ma trận chiếu cố định `(0.67, 0.035; 0.10, 0.94)`, tâm trước `(284,314)` và độ sâu `(92,-26)` trong canvas `627×704`. Rotor quay trong mặt tròn mô hình, sau đó được chiếu lên màn hình. Hai vành dùng cùng góc quay, giữ cùng độ lệch ở mọi thời điểm. Shader tìm giao điểm tia với mặt gỗ giữa hai vành và với các gầu để vẽ bề dày; không cần đổi node/collider hoặc tạo frame ảnh theo thời gian. Khung đỡ trước/sau dùng các vùng gỗ của atlas.

Nước 2.2 dùng cùng ma trận/tâm mới, với góc múc và mặt nước đã chỉnh theo đáy elip. Nước trong gầu, tia rơi, gợn, tiếp xúc cùng tầng, tốc độ và nút dừng đều giữ hoạt động. Hệ thống chọn icon kiểm tra alpha của cả vành sau, mặt bên, gầu và khung trước; khe trong hình vẫn cho phép chạm xuyên. Vị trí map/anchor/collider và thao tác kéo giữ nguyên cách sử dụng.

15 kiểm tra hình khối/picking GPU, 19 kiểm tra nước GPU, 29 kiểm tra động học/tiếp xúc, 29 kiểm tra thao tác icon và 19 kiểm tra animation khác đều qua. Bản nhẹ đã import và chạy từ dự án sạch. Ảnh/video render thực tế ở `verification/godot-waterwheel.*`. Các kiểm tra mới so sánh bốn pha quay 0/90/180/270 độ, độ lệch hai vành, khung đứng yên và picking từ pixel render thực. `wheel_debug` trong shader là tham số kiểm tra từng mặt, mặc định 0 (hiển thị đầy đủ).
```sh
godot --path . --script tests/waterwheel_volume_gpu_checks.gd
godot --path . --script tests/waterwheel_gpu_checks.gd
godot --headless --path . --script tests/animation_checks.gd
```
Mở `project.godot` bằng Godot 4.4.1, nhấn F5 rồi chọn icon 32 để đặt guồng. Đây là góc giả 3D trong bộ vẽ; chưa kèm APK mới hoặc đo trên phần cứng Android.

---

# Terrain Atlas 2.2 — Guồng múc và mang nước

Guồng **icon 32** có 12 vị trí chứa nước theo vành quay: đi vào nước thì đầy dần, mang nước lên ở phía đang đi lên, tới góc cao thì đổ, rồi trở về rỗng. Mặt nước trong từng gầu giữ nằm ngang theo trọng lực. Tia nước rời gầu lấy vận tốc tiếp tuyến tại lúc thoát ra; sau đó chịu gia tốc rơi, tới mặt nước mới tạo gợn. Các phần khung và chân đế giữ nguyên vị trí. Cối gió và các animation 2.1 vẫn hoạt động.

Guồng chỉ múc khi footprint chạm raster nước **trên cùng tầng**. Vẽ/xóa nước, kéo guồng sang nền khô, đổi tầng, hoàn tác hoặc nạp map đều cập nhật tiếp xúc. Trên nền khô chỉ bánh quay; không sinh nước. Cấu hình ướt/khô dùng material riêng nên nhiều guồng trên một map không ảnh hưởng nhau. Nút dừng và tốc độ từng icon/toàn map áp dụng cả gầu, tia nước và gợn.

`waterwheel_water.gd` giữ thông số và hình học kiểm chứng; `animated_prop.gdshader` tính fill, vận tốc tiếp tuyến và quỹ đạo trọng lực trên GPU. Mỗi pixel chỉ xét tối đa bốn lần đổ gần nhất, không thêm node/particle/history theo thời gian. Kiểm tra tiếp xúc chỉ chạy khi chỉnh map/layout. Đây là mô hình động học cho hình vẽ 2D; chưa tính thể tích nước sông, va đập dòng chảy hoặc lực/mô-men kéo bánh.

Giữ toàn bộ PNG/ID/anchor/collider cũ; atlas máy không đổi byte. Layout và `.atlasmap` tương thích 2.1, không thêm trường bắt buộc. Khi đưa vào game, copy addon mới cùng các asset; loader tự kiểm tra nước từ terrain v8. Bộ vẽ dùng raster đang chỉnh, không dùng dữ liệu nước cũ của ZIP.

Kiểm tra mới:
```sh
godot --headless --path . --script tests/waterwheel_checks.gd
godot --path . --script tests/waterwheel_gpu_checks.gd
# Render các frame thật để dựng video kiểm tra:
godot --path . --script tests/waterwheel_gpu_checks.gd -- --waterwheel-clip
ffmpeg -framerate 12 -i verification/waterwheel-frames/%03d.png -c:v libx264 -pix_fmt yuv420p verification/godot-waterwheel.mp4
```
29 kiểm tra động học/tiếp xúc, 19 kiểm tra nước guồng GPU, 29 kiểm tra thao tác icon và 19 kiểm tra animation khác đều qua. Bản nhẹ đã được giải nén, import và chạy từ dự án sạch. Ảnh/video và báo cáo ở `verification/godot-waterwheel.*`, `waterwheel-*-report.json`. Kiểm tra GPU đối chiếu các gầu đi lên, gầu đã rỗng, điểm trên quỹ đạo rơi không bị nan/khung che và tốc độ ×0.5/2/3. Chưa kèm APK mới hoặc kiểm tra phần cứng Android.

---

# Terrain Atlas 2.1 — Icon và animation trong map

F5 mở bộ vẽ. **Ba nút thêm / di chuyển / xóa icon nằm ngay đầu thanh dưới**, sau nút kéo map. Thêm mở popup 40 icon; chọn hình rồi chạm map. Di chuyển: chạm vào phần hình thật và kéo; giữ đúng vị trí đang cầm, không nhảy tâm, tự đổi tầng khi đặt lên vách. Xóa: chạm hoặc quét qua nhiều icon. Khung chọn và dấu chân giúp nhìn vị trí. Tất cả thao tác đều lưu và hoàn tác được, kể cả vị trí, tầng và animation riêng.

Animation tự chạy cho icon có hỗ trợ:

- **7: cối xay gió** — cánh quay một vòng mặc định 12 giây; thân và chân đế đứng yên.
- **32: guồng nước** — bánh quay một vòng mặc định 18 giây trong mặt phẳng elip nghiêng; khung, trục và chân đế đứng yên.
- **1, 2, 4, 23, 24, 25, 26, 27, 28** — tán cây, bụi và hoa lay nhẹ; phần gốc được giữ cố định.
- **35, 36** — thuyền và sen nhấp nhô nhẹ; sen có thêm chuyển động bề mặt nhỏ.
- **11, 12** — phần rune xanh sáng nhịp nhẹ. Nước vẫn dùng shader sóng hiện tại.

Nút animation trên thanh trên dừng/chạy toàn map, gồm cả nước. Menu ba chấm → **Chuyển động** chọn tốc độ map ×0.5/1/2. Chọn một icon bằng công cụ di chuyển rồi mở menu này để bật/tắt và đổi tốc độ riêng cho icon đó. `.atlasmap` và layout xuất cho game đều giữ các tùy chọn. Dừng toàn map giữ nguyên tư thế hiện tại; tắt riêng icon đưa nó về tư thế tĩnh ban đầu. Không ghi phase theo thời gian vào file; animation bắt đầu lại khi nạp map.

`assets/animation/machinery.png` là atlas RGBA chứa bốn bộ phận rời; `metadata.json` lưu hộp ảnh, tâm quay, anchor, độ nghiêng và nguồn ảnh. Bộ phận được model ảnh dựng lại từ icon 7/32; không phải tách pixel chính xác khỏi ảnh đã ghép. 40 icon gốc, ID, cầu, thang và các map mẫu được giữ nguyên. `catalog.json` gắn metadata animation; công cụ dựng lại asset giữ các metadata này. Dùng atlas chung cho nhiều map, không nhân đôi mỗi lần đặt icon.

`prop_animation.gd` cấu hình material; `shaders/animated_prop.gdshader` ghép khung và rotor, quay trước rồi mới chiếu thành elip để bánh guồng không đổi độ nghiêng khi quay. Animation chỉ đổi tham số shader dùng chung, không replay nét, sửa raster, di chuyển collider hoặc dựng lại mesh địa hình. Khung chọn chỉ vẽ lại khi lựa chọn/camera/vị trí thay đổi. Bật/tắt anim khi debug bằng `village.set_animation_time(seconds)` để xem một thời điểm chính xác.

Xuất map kèm thư mục `assets/animation` và metadata. Khi đưa vào game khác, copy addon cập nhật, layout, ZIP và toàn bộ `assets` tới gốc dự án. Bản nhẹ cũng có đầy đủ animation và công cụ icon. Chưa có APK mới hoặc thử nghiệm trên thiết bị Android.

Kiểm thử thao tác thực và render GPU:
```sh
godot --headless --path . --script tests/animation_checks.gd
godot --path . --script tests/animation_gpu_checks.gd
```
Báo cáo ở `verification/animation-runtime-report.json`, `animation-gpu-report.json`; video minh họa được ghép từ các frame render Godot thật. 29 kiểm tra thao tác icon, 19 kiểm tra animation GPU, 61 kiểm tra bộ vẽ, 19 kiểm tra tương thích và 3 kiểm tra che khuất tán cây đều qua. Công cụ dựng lại asset giữ metadata animation và toàn bộ PNG gốc.

---

# Terrain Atlas 2.0 — Bộ vẽ map Godot

**Mở `project.godot` bằng Godot 4.4.1, nhấn F5 hoặc nút “Vẽ map” trên toolbar Godot.** Giao diện mở ra là bộ chỉnh sửa tương tác: kéo cọ sửa dữ liệu địa hình rồi dựng lại mesh/cache bằng GDScript. Có thể sửa bốn map mẫu hoặc bấm biểu tượng tệp mới để tạo map trống. Không cần Java, Python, trình duyệt hay API AI để vẽ và lưu map.

- Nền: 9 màu cỏ, 21 chất liệu đất/gạch; cọ hòa trộn có độ mạnh riêng, giữ tổng trọng số 255.
- Vách: cọ tròn/vuông, tầng 1–4, nâng/hạ một tầng mỗi nét, đổi thân đá xám/đá nâu/gạch xám và mặt trên độc lập. Cọ đất/cỏ cũng đổi mặt trên vách.
- Nước: vẽ/xóa ở tầng đang chọn, 5 loại nước, shader sóng và chuyển tiếp bờ từ atlas hiện tại.
- Trang trí: chọn icon 1–40, đặt/di chuyển/xóa; kéo nối hai bờ để ghép cầu, nối hai tầng để đặt cầu thang. Asset cầu/thang vẫn ở thư mục riêng và được tái dùng.
- Hoàn tác/làm lại bao gồm cả địa hình và trang trí; xóa sạch cũng hoàn tác được. Menu lớp ở nút ba chấm.

Chuột trái kéo cọ, chuột phải kéo map, cuộn để thu phóng. Trên màn hình cảm ứng: một ngón vẽ, hai ngón kéo/thu phóng. Hai thanh trên/dưới có thể cuộn ngang khi màn hình hẹp; chọn vật liệu qua popup ảnh. `Ctrl+Z/Y/S` là hoàn tác/làm lại/lưu.

## Lưu để chỉnh tiếp và xuất cho game

Biểu tượng đĩa mềm lưu **`.atlasmap`**: dữ liệu raster v8, trọng số hòa trộn và layout trang trí riêng. Biểu tượng thư mục mở lại để vẽ tiếp. Tệp tham chiếu atlas/map nguồn trong dự án, nên gửi kèm dự án hoặc giữ các thư mục `maps`/`assets` tương ứng.

Biểu tượng xuất tạo **ZIP terrain + `*-layout.json` + thư mục `assets`** cạnh tệp. Copy layout, ZIP và assets vào game Godot cùng addon; catalog dùng đường dẫn `res://assets`, vì vậy đặt `assets` ở gốc dự án. Attach `village.gd` và đặt `layout_path` tới layout vừa xuất. ZIP có mesh/cache/SHA-256 và nạp được qua `terrain.gd` hiện tại. Collision địa hình được tạo khi nạp ZIP vào game; bộ vẽ dùng picking theo dữ liệu raster và không dựng lại collision địa hình trong mỗi nét. Cầu/thang có mặt đi riêng; đặt thang cần mở hành lang vách bằng cọ phù hợp.

Bộ vẽ này chạy trong cửa sổ game của Godot (F5), không phải cọ vẽ trực tiếp trong viewport 3D của Godot Editor. Bản nguồn đầy đủ và bản nhẹ đều có bộ vẽ; bản nhẹ chỉ bỏ nguồn ảnh/công cụ bake ngoại tuyến và PNG layer. Chưa kèm APK mới và chưa kiểm tra trên thiết bị Android.

## Hệ thống chỉnh sửa

`addons/terrain_atlas/editor/terrain_model.gd` giữ raster; `terrain_builder.gd` dựng marching squares, mép cỏ, bóng chân vách và trường bờ nước; `live_terrain.gd` quản lý worker và mesh theo chunk 128 đơn vị; `map_editor.gd` xử lý cọ/UI/lưu/props. Một nét giữ mặt phẳng vẽ từ lúc bắt đầu, tránh con trỏ tự lùi khi nâng vách. Model/history/worker dùng bản sao sâu; revision/generation chặn kết quả cũ sau hoàn tác, mở file và đổi map.

Chỉ vùng bẩn cần dựng lại; lúc nghỉ không chạy lại lịch sử nét. Lịch sử giới hạn 32 lần hoặc khoảng 48 MiB, kích thước raster native tối đa 1536×768. Không cam kết hiệu năng vô hạn hay một tỉ nét. Sóng của map mẫu giữ cache gốc; bờ biển mới vẽ tạo trường khoảng cách và biến thiên theo tọa độ thế giới, chưa tái tạo hoàn toàn profile dọc contour của công cụ MapX cũ.

Kiểm thử:
```sh
godot --headless --path . --script tests/editor_checks.gd
```
Ảnh giao diện render thực tế và log kiểm tra ở `verification/godot-map-editor.png`, `verification/editor-checks.log`.

---

# Terrain Atlas 1.3.0 — Nền cỏ xen đất tự nhiên

Hai map làng tre dùng cỏ rêu dịu hơn, đất nâu/be lộ quanh rễ cây, cửa nhà, quầy chợ và vài khoảng đất mòn. `tools/ground_variation.py` tạo contour có biến thiên theo seed, hòa hai chất liệu đất bằng trọng số chuẩn hóa, tái dùng diềm cỏ và bóng đổ từ atlas hiện tại. Mảng đất được bake vào coverage v8/cache; runtime không thêm đối tượng hay công việc mỗi frame. Vách, nước, đường chính, sân lát, asset và vị trí trang trí giữ nguyên. Hai map làng đồng cỏ giữ nền cũ.

Chạy lại `automate_map.py --theme tropical` tự áp dụng bước này cho seed mới. `ground-variation-report.json` và `earth-patches-mask.png` ghi các vùng đất lộ; `tools/check_natural_ground.py` kiểm tra tính lặp lại, trọng số, vùng đường/sân và hình học/nước giữ nguyên. Preview cùng 9 layer đã render bằng Godot; chưa có APK mới hay thử nghiệm trên điện thoại.

## Bản 1.2.2 — Chừa lối đi qua hàng rào

Hàng rào được kiểm tra với mask đường và khoảng trống 12 đơn vị cho nhân vật, theo toàn bộ footprint của mỗi đoạn. `tools/fence_routes.py` bỏ các đoạn cắt ngang đường/nước và giữ cửa vào ruộng ở `fenceGates`; không coi toàn bộ nền cát của ruộng là đường. Trên mỗi map hiện bỏ hai đoạn ở đường phía đông và một đoạn ở cửa ruộng, còn 29 đoạn rào. Làng đồng cỏ có 211 vị trí trang trí, làng tre có 173. ID/ảnh asset, vị trí và ID của các đồ vật còn lại, terrain JSON và ZIP giữ nguyên.

Hai recipe đều dùng bước kiểm tra này, nên chạy `automate_map.py` để dựng lại không nối kín hàng rào qua lối đi nữa. `tools/check_fence_routes.py` kiểm tra bốn map bằng raster footprint, tuyến đường liên thông với khoảng trống cho nhân vật rộng 24 đơn vị, cửa ruộng và dữ liệu không liên quan giữ nguyên. Preview và 9 layer của từng map đã được render lại bằng Godot.

## Bản 1.2.1 — Sửa cây lớn bị vách cắt mất tán

Cây/nhà billboard dùng `shaders/upright_sprite.gdshader`: giữ nguyên hình và vị trí trên màn hình, tính độ sâu phần phía trên gốc như vật thể đứng trên nền. Cách này sửa tán cây bị vách phía sau che khi camera nhìn từ trên xuống, giữ vị trí gốc/va chạm và vẫn cho vách thật sự phía trước che cây. Shader chạy theo vertex trên GPU; material dùng chung theo texture. Ruộng, sen, thuyền và các sprite nằm ngang giữ cách vẽ cũ.

Đã render lại bốn map và PNG từng lớp. `tests/sprite_occlusion_checks.gd` kiểm tra hai tán đa với vách phía sau, cùng một vách cao phía trước để xác nhận depth test vẫn hoạt động. Báo cáo trước/sau và ảnh kiểm tra ở `verification/sprite-occlusion-*`; cả hai tán đạt 100% pixel lá hiển thị trong phép đo. Kiểm tra runtime map/cầu/va chạm tiếp tục qua.

## Bộ làng tre 1.2 — Ruộng lúa và đình mái ngói

Map mẫu làng tre được mở sẵn trong bộ vẽ F5. Nút **▦** ở thanh trên chọn giữa bốn map: hai làng đồng cỏ cũ và hai làng tre seed 875/876. Map mới giữ nền cỏ/đất, chuyển tiếp mép, shader nước, vách, mesh/collision và công cụ bake của dự án cũ; tái dùng 12 loại icon cũ, bổ sung 16 loại mới. Mỗi map mới có **173 vị trí trang trí**, cầu tre tự dò bờ sông và cầu thang dùng lại.

- `assets/icon/1.png … 24.png`: giữ nguyên ảnh, ID và các map cũ.
- `assets/icon/25.png … 40.png`: cây đa, tre, chuối, dừa, nhà mái rạ, đình, cổng làng, guồng nước, quầy chợ, xe bò, thuyền, sen, ruộng lúa, bù nhìn, bia thờ và lư hương.
- `assets/bridge/5.png` và `assets/bridge/parts/5/`: cầu tre AI, dùng cùng factory ghép đầu/giữa/cuối và va chạm của cầu cũ.
- `maps/tropical_village/` và `maps/tropical_village_alt/`: layout, terrain v8/ZIP, preview và **9 PNG layer** riêng cho từng map.
- `authoring/source/reference-tropical.jpg`, `tropical-decoration-ai.png`, `bamboo-bridge-ai.png`: nguồn ảnh mới, cùng metadata/provenance. Bộ trang trí AI được dựng lại theo mẫu, không phải tách pixel chính xác từ JPEG.

ID mới nối tiếp catalog chung; mỗi map chỉ nạp những texture có dùng. Thuộc tính `projection` trong catalog tách đồ vật đứng (cây/nhà) khỏi đồ vật nằm ngang (thuyền/sen/ruộng), nên thêm ID mới không làm cây bị nằm bẹp. Công cụ dựng lại atlas gốc cũng giữ các entry mở rộng, không xóa icon 25–40 hoặc cầu 5.

```sh
pip install -r tools/requirements.txt
# JDK 17/21 cần cho bước bake, không dùng trong game runtime.
python tools/automate_map.py --theme tropical
python tools/automate_map.py --theme tropical --seed 876 --output maps/tropical_village_alt
python tools/automate_map.py --theme tropical --seed 877 --output maps/my_village --render --godot /path/to/godot
```

Recipe tự dựng nền/cát, sân đá, nhánh nước cạnh guồng, vị trí trang trí, sen/thuyền theo dòng sông, dò/ghép cầu tre và xuất model/cache. Bố cục làng bám mẫu; đổi seed thay sông, màu cỏ và scatter, **không tự thiết kế lại toàn bộ làng**. Atlas AI tạo một lần rồi tái dùng offline; không cần API key. Có thể đặt cùng ID vào nhiều layout khác. Các ô ruộng lúa dùng nước được vẽ sẵn trong sprite; sông và nhánh guồng dùng shader nước động. Guồng hiện là trang trí tĩnh.

Kiểm tra mới: 19 kiểm tra Godot về đặt sprite, tái dùng, ghép cầu/va chạm và nạp lại map cũ; kiểm tra asset/model, byte cũ, seed khác và rebuild catalog ở `verification/tropical-*-report.json`. Render thực tế bằng Godot 4.4.1/Mesa; chưa thử trên điện thoại, không kèm APK mới.

## Bộ làng đồng cỏ 1.1 và hướng dẫn terrain

Mở `project.godot` bằng **Godot 4.4+**, nhấn F5 để mở bộ vẽ trên map làng theo bố cục ảnh mẫu: sông giữa map, cầu nối đường đất, ruộng bên trái, khu nhà/cổng đá bên phải và vách phía bắc. Đây là địa hình mesh + đối tượng riêng, không dùng ảnh JPEG gốc làm nền. Bộ trang trí là **AI dựng lại theo ảnh mẫu**, không phải tách pixel chính xác hoặc khôi phục phần bị che khuất của JPEG. Cầu được tạo bằng model ảnh từ sheet người dùng; cầu thang được model làm sạch và giữ hướng.

## Tài nguyên đã chia thư mục

```text
assets/
  icon/1.png ... 24.png      # PNG RGBA, ID ổn định, không chứa nền cỏ/đất
  bridge/1.png ... 4.png     # hai cầu ngang, hai cầu dọc
  bridge/parts/1 ... 4/      # left / middle / right để ghép theo độ dài
  stairs/1.png ... 4.png     # hai mặt trước, hai hướng chéo
  catalog.json              # tên, kích thước, anchor, solid, SHA-256
maps/village/
  terrain-v8.json           # nền/vách/nước, mở được trong editor Android 2.8
  terrain.zip               # mesh + cache đã dựng cho Godot
  layout.json               # 211 vị trí trang trí, cầu, cầu thang và seed
  preview.png               # ảnh render map thực tế
  layers/00 ... 08-*.png     # 9 PNG layer cùng canvas 1440×900, có alpha
maps/village_alt/            # map seed 863, dùng lại toàn bộ catalog/art
```

24 icon: cây tán rộng/hẹp/cây khô, bụi cây, nhà rơm, đống rơm, cối xay gió, quầy xanh, xe hàng, cổng đá, hai bệ rune, thùng gỗ/thùng rượu, biển, đá lớn/nhỏ, củi, hai hàng rào, ô đất trồng, luống hoa tím, hoa trắng và hoa vàng cam. Xem bảng ID ở `verification/icon-index.png`. Thư mục `authoring/source` giữ atlas AI nguyên bản và ảnh tham chiếu; không cần đưa thư mục này vào game.

## Layer, cầu và cầu thang trong Godot

Node **AtlasVillage** nạp `layout.json`; **AtlasTerrain** nạp mesh địa hình. Plugin có hai custom node này. Cây/đồ vật/ruộng/hàng rào/hoa/cầu/cầu thang ở các node riêng. Sprite cây và nhà neo ở chân, billboard hướng camera; ruộng và hoa nằm trên mặt nền. Props lặp lại dùng chung texture, không nhân đôi ảnh theo mỗi lần đặt.

Cầu dò vùng nước liên tục tại vị trí đường giao sông, thêm phần chồng lên hai bờ, rồi ghép hai đầu cầu và lặp đoạn giữa. Bốn style có module riêng; đầu cầu giữ nguyên pixel khi đổi độ dài. Hai điểm `start/end` quyết định hướng cầu, kể cả dọc hoặc chéo. Mặt cầu có `StaticBody3D` để nhân vật đi qua; nước bên dưới vẫn chạy shader.

Cầu thang có mesh nghiêng và collision dạng ramp giữa `from_floor/to_floor`, độc lập texture. Recipe mở hành lang trong vách phía dưới cầu thang để vách không chặn ramp. Map làng dùng tầng 0→2 và `height_scale=2`; một tầng lõi vẫn là 36 đơn vị. Khi đặt stair vào map khác, cần mở hành lang phù hợp trong địa hình, không chỉ chồng ảnh lên vách.

```gdscript
const Village = preload("res://addons/terrain_atlas/village.gd")

func _ready():
    var map = Village.new()
    map.layout_path = "res://maps/village/layout.json"
    add_child(map)
    map.set_layer_visible("Trees", false)  # chỉ ẩn hiển thị; collision vẫn giữ
    map.set_water_visible(false)
    var pos = map.walk_point_to_world(Vector2(620, 416))
    # pos dùng mặt cầu/ramp khi điểm nằm trong vùng đi lại.
```

Đưa vào game khác: copy **addons/terrain_atlas**, **assets**, và map cần dùng trong **maps**. Bật plugin hoặc attach `village.gd` vào Node3D. Đổi `layout_path` để nạp map khác; catalog vẫn dùng cùng các ID. Các layer PNG là ảnh tĩnh để chỉnh trong phần mềm ảnh; trong game, nước là shader đang chạy. Cát ướt dùng blend-multiply riêng, được giữ trong scene runtime/cache, không được gộp vào PNG nước như một lớp alpha thông thường.

## Tự động hóa tạo map

Cần Python 3.10+, JDK 17/21 và `pip install -r tools/requirements.txt`. Shader/model generator hoàn toàn chạy local; jar JSON public-domain kèm ở `authoring/lib`, không cần tải dependency khi chạy. Nguồn cỏ/đất/vách/nước được đọc từ gói mẫu native `demo/demo-map.zip`.

```sh
# Cắt sprite, gán ID/anchor, dựng mask, đặt đồ vật, chừa lối qua rào, dò/ghép cầu,
# và bake JSON + mesh + texture/cache nước trong một lệnh:
python tools/automate_map.py

# Tạo map khác với cùng assets; đổi dòng sông, màu cỏ và vị trí hoa:
python tools/automate_map.py --seed 863 --output maps/village_alt

# Thêm render PNG preview và từng lớp bằng Godot:
python tools/automate_map.py --seed 864 --output maps/village_864 --render --godot /path/to/godot
```

Ảnh AI đã tạo và lưu sẵn; các lần đổi seed **tái dùng atlas AI**, không gọi dịch vụ sinh ảnh hoặc yêu cầu API key. Để thay bộ art, thay atlas trong `authoring/source` theo cùng 24/4/4 bố cục rồi chạy lại. Bộ cắt tìm connected components của alpha, không cắt mù theo ô cố định; vì vậy cây rộng không bị mất tán khi model lệch ô. Seed giữ bố cục chính theo mẫu; map khác hiện thay sông, màu cỏ và scatter hoa, không tự thiết kế lại toàn bộ làng bằng AI.

Đường đất, cát, sông và vùng vách được dựng từ recipe; cọ/atlas và logic chuyển tiếp lấy từ lõi native. `terrain-v8.json` chỉ chứa địa hình/nước; các đối tượng nằm riêng trong `layout.json`, chưa được thêm vào editor Android 2.8. APK editor native trước đó vẫn dùng được để chỉnh nền rồi xuất lại `terrain.zip`; khi sửa địa hình cần kiểm tra tầng/điểm neo của đồ vật và hành lang cầu thang.

## Kiểm tra bản 1.1

- Godot runtime: 28 kiểm tra map làng và 24 kiểm tra terrain đã qua; gồm node/layer, texture dùng chung, bốn style cầu, giữ pixel đầu cầu, raycast đáp mặt cầu và ramp, corridor dưới cầu thang, query chiều cao.
- GPU Godot/Mesa: render map và 9 lớp alpha; hoa tím không bị chìm trong nền; map seed khác giữ bộ asset chung.
- Catalog/model: 548 kiểm tra asset/map đã qua; gồm PNG alpha thật, ID và hash, mỗi instance hợp lệ, JSON v8 trùng cache đã bake, trọng số nền chuẩn hóa.

Báo cáo/log/ảnh ở `verification`. Đã kiểm tra trên Godot **4.4.1 Compatibility + Mesa llvmpipe**. Chưa chạy game Godot trên điện thoại; không kèm APK Godot. Khi export Android cần export templates/SDK và filter non-resource **`*.zip,*.json`**; dùng `export_presets.example.cfg` làm mẫu. Game cần GLES 3.0 phù hợp Godot 4.

---

# Tài liệu terrain gốc — scene demo/main.tscn

Dự án mẫu và addon **GDScript cho Godot 4.4+**, đã kiểm tra trên **4.4.1 stable**, Compatibility renderer. Đây là luồng dùng app Android native để vẽ rồi nạp map đã dựng vào game Godot. Addon dựng mesh thật, không dùng ảnh chụp map/WebView hoặc chạy Java trong game. Công cụ vẽ vẫn chạy trong app Android; addon chưa cung cấp cọ chỉnh địa hình tại runtime Godot.

## Chạy dự án mẫu

1. Giải nén, mở `project.godot` bằng Godot 4.4.1 hoặc phiên bản 4.x mới hơn tương thích.
2. Mở `demo/main.tscn` và nhấn F6 để xem demo terrain gốc. F5 chạy map làng mới. Gói terrain mẫu cũ nằm trong `demo/demo-map.zip`.
3. Thanh trên: vừa màn hình, thu/phóng, mặt bằng/xem vách, chạy/dừng sóng. Kéo chuột/ngón tay di chuyển, cuộn chuột phóng to. Camera nhìn theo trục map, không xoay chéo map.

`verification/godot-raised.png` và `godot-plan.png` là ảnh chụp renderer Godot thực tế, không phải ảnh AI. Góc nhìn vách có foreshortening theo camera 3D; mặt bằng nhìn thẳng từ trên xuống.

## Đưa vào game đang có

1. Copy `addons/terrain_atlas/` vào thư mục gốc dự án game.
2. Project → Project Settings → Plugins → bật **Terrain Atlas**.
3. Add Node → **AtlasTerrain**. Hoặc attach `addons/terrain_atlas/terrain.gd` vào một `Node3D`.
4. Trong app Android 2.8.0: **Bản đồ → Xuất map Godot**, lưu ZIP, chuyển nguyên tệp vào game, ví dụ `res://maps/my-map.zip`. Không cần giải nén ZIP.
5. Chọn ZIP trong `bundle_path` ở Inspector. Mesh và vật liệu xuất hiện trong editor và khi chạy game. Addon cũng đọc được gói ở `user://`.
6. Thêm camera game; dùng camera orthographic khi muốn kiểu hình của bản đồ gốc. Bật `plan_view` khi nhìn thẳng từ trên xuống, để ẩn diềm cỏ và bóng chân vách như app.

```gdscript
const AtlasTerrain = preload("res://addons/terrain_atlas/terrain.gd")

func _ready():
    var terrain = AtlasTerrain.new()
    terrain.bundle_path = "res://maps/my-map.zip"
    terrain.collision_enabled = true
    add_child(terrain)
    var floor_level = terrain.get_floor_level(Vector2(155, 124))
    var spawn_world = terrain.map_to_world(Vector2(155, 124), floor_level)
    # Đặt nhân vật vào spawn_world + Vector3.UP * chiều cao chân nhân vật.
```

`reload_map() -> bool` trả lỗi qua `last_error` và signal `load_failed(message)`; signal `map_loaded(size)` báo map nạp xong. Nếu gói hỏng, map trước đó vẫn được giữ. Đặt đường dẫn trước `add_child()` như ví dụ để có thể dùng signal sớm trong `_ready()`. Khi đổi đường dẫn trong cây scene, việc nạp được deferred. File ZIP nhỏ vài MiB, việc dựng mesh/collision thực hiện một lần khi nạp; nên nạp trong màn hình loading, không thay ZIP mỗi frame.

## Tọa độ và va chạm

- Android `(x, y, height)` thành Godot `(x, height, z)`: trục map y chuyển thành Godot z.
- Một ô địa hình 4 đơn vị, một tầng 36 đơn vị; tầng 0–4. Map 768×512, mở rộng tối đa 1536×768.
- `map_to_world(Vector2, floor_level)` và `world_to_map(Vector3)` tôn trọng position/rotation/scale của node. Có thể thu nhỏ node để khớp đơn vị game.
- `get_floor_level(Vector2)` dùng cùng 16 trường hợp marching squares, trả −1 ngoài map. Mép chéo không bị đổi thành ô vuông khi truy vấn.
- `StaticBody3D` chứa va chạm nền, đỉnh và thân vách; không đưa diềm cỏ trang trí vào collision. Nước không có collider riêng. Chọn `collision_layer` trước khi nạp; tắt `collision_enabled` khi không cần physics.
- Địa hình là mesh tĩnh; chưa sinh NavigationMesh, cầu/ramp hoặc controller nhân vật. Có thể dùng mesh/collision làm đầu vào hệ navigation của game.

## Chất liệu và sóng

Gói dùng đúng texture gốc: cỏ và mép cỏ có alpha/bóng, 9 màu cỏ, đỉnh độc lập thân vách, 21 trọng số hòa trộn nền, atlas đá/gạch, bóng chân vách; cùng mesh và cache do lõi Java của app dựng. Shader Godot được chuyển từ shader native bằng `tools/sync_shaders.py`, giữ phép lấy mẫu và logic chuyển tiếp, không vẽ lại chất liệu.

Nước giữ 5 tầng, mask, hướng chảy, tám frame authored, distance bờ biển và profile theo contour của logic MapX. Render nước và cát ướt bằng hai pass. `animate_water` tắt/bật và `water_speed` đổi tốc độ; pause giữ nguyên phase. Mỗi frame chỉ đổi thời gian shader, không phát lại nét hoặc dựng mesh. Addon dùng material unshaded vì texture có ánh sáng đã vẽ sẵn.

## Export game Android

Chọn Compatibility renderer; máy cần OpenGL ES 3.0 phù hợp Godot 4. Cài export templates đúng phiên bản Godot, JDK và Android SDK theo tài liệu Godot. Dùng preset ví dụ `export_presets.example.cfg` bằng cách copy thành `export_presets.cfg`, rồi cấu hình SDK/keystore trong Godot. ZIP nằm trong `res://` phải được thêm vào **Resources → Filters to export non-resource files: `*.zip,*.json`**. Không quên bước này, vì file ZIP được đọc bằng `ZIPReader` chứ không phải resource importer.

Có thể dùng addon trên desktop và Android, không cần Java/JNI/plugin Android. APK editor native 2.8.0 được bàn giao ở lượt trước; gói mã nguồn này không kèm APK. Chưa export/test game Godot trên điện thoại. Không hỗ trợ Godot 3.

## Kiểm tra và phát triển

```sh
godot --headless --editor --import
godot --headless --script res://tests/runtime_checks.gd
godot --rendering-method gl_compatibility --audio-driver Dummy --script res://tests/gpu_checks.gd
```

Runtime kiểm tra nạp map, ArrayMesh custom attributes, query tầng, đổi tọa độ, collision ray, pause, map mở rộng, map trống và checksum hỏng. GPU kiểm tra cỏ nguồn, sóng chuyển động, nền không đổi theo sóng, pause giữ pixel, camera và đỉnh cỏ. Báo cáo/ảnh ở `verification/`. GPU được chạy thực tế bằng Godot + Mesa llvmpipe, không phải benchmark điện thoại.

Lõi xuất gói nằm trong dự án Android `GodotExport.java`; `tools/GodotExportChecks.java` dùng cùng lớp để dựng fixtures mẫu và xác minh byte mesh/cache/atlas. Khi thay shader native, chạy `python tools/sync_shaders.py /path/to/VeVachTuDoNative/app/src/main/assets` rồi chạy lại kiểm tra. Bản port tự động không thay geometry theo góc nhìn; GPU depth/camera do Godot quản lý.

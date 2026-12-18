# Khởi động Android — 2.7.1

Launcher truyền `--main-pack res://editor.pck`. URI `res://` chọn FileAccessAndroid và Android AssetManager; đường dẫn trần `editor.pck` chọn filesystem nên không tìm thấy file trong APK. Giữ PCK không nén và byte-identical giữa APK ARM điện thoại và bản x86_64 dùng kiểm tra giả lập. Giữ package/chữ ký để nâng cấp không xóa user://maps. Không đổi schema layout/map.

# Hiệu ứng đặt trên map và Android — 2.7

Layout v1 có trường tùy chọn `effects: []`, không thay đổi native terrain v8 hoặc `.atlasmap` v1. Mỗi Eff có `instance`, `kind` 1–5, `point` [x,y], `floor` 0–4, `width`, `speed`, `strength`, `tint` 0–5 và `enabled`. Layer Effects riêng, không có collider, không trộn vào danh sách icon. Validate trước khi thay scene; giữ tối đa 256 Eff. Undo/saved layout giữ toàn bộ tham số.

`map_effects.gd` tạo sprite; shader tính các dạng hiệu ứng bằng đồng hồ chung. Thay camera/vị trí không dựng lại terrain. Tắt Eff ẩn visual, không xóa dữ liệu. Danh sách Eff cho phép chọn lại các Eff đã tắt. Vùng chọn là quad/handle ổn định, không truy từng hạt đang bay.

Android nhúng pack được export từ cùng `project.godot`, dùng thư viện Godot chính thức. `AtlasFiles` dùng ACTION_OPEN_DOCUMENT/ACTION_CREATE_DOCUMENT, không xin quyền truy cập toàn bộ bộ nhớ. Map nội bộ ở user://maps; export game là ZIP tự chứa. PNG được giữ thêm trong android_raw dưới dạng .bytes khi build để FileAccess đọc byte gốc, độc lập với .ctex import. Nguồn kèm script tạo lại, không kèm cache/PCK sinh tự động.

---

# Điểm chạm nền của dòng nước — 2.6

Không đổi layout v1, native v8 hoặc `.atlasmap`. Guồng giữ nước qua 2π và xả 7.00–7.35 rad như trước. `waterwheel_water.SURFACE=639.232` chỉ là fallback theo chân; `INTAKE_SURFACE=532.74` giữ tham chiếu gầu múc. Nước rơi render bằng Sprite3D con `WaterDischarge`, canvas hiệu ứng 627×16384, cùng anchor gốc và tỷ lệ pixel của sprite chính; không đổi canvas/anchor/picking/collider của phần cứng. Chỉ một node con cho mỗi guồng ướt; material dùng chung theo tốc độ/trạng thái.

`village._bind_wheel_terrain()` cấp texture tHeight/tWater và uGrid/uFields từ renderer, cùng transform terrain và nghịch đảo. Bind lại khi edit/load, kể cả nếu trạng thái ướt không đổi. Shader dùng marching squares xác định tầng và mask nước, chiếu điểm nền theo camera hiện tại, tìm giao điểm đầu tiên 32 mẫu + 6 refine (giới hạn 8 giây). Lớp hiệu ứng dựng theo mặt phẳng world thẳng đứng để depth tại chân đúng với nền. Tạm dừng và tốc độ cấu hình cho cả sprite chính và con; xuất map chỉ lưu layout, không serialize node hiệu ứng. Copy addon cập nhật và asset gốc khi đưa vào game.

---

# Guồng góc 3/4 — 2.3

Giữ schema layout v1, native v8 và `.atlasmap`. `waterwheel_volume.gd`/shader dựng hai vành cùng pha, mặt bên, gầu và khung trước; `metadata.json` ghi `frontPivotCanvas`, `rearPivotCanvas`, `axialDepthCanvas`, `projection`, `bodyProjection` và `foregroundFrame`. Alpha picking hợp các mặt cứng, sử dụng cùng hình chiếu với renderer. Thông số nước được chiếu theo góc mới. Trạng thái ướt/khô vẫn tính từ raster cùng tầng khi chỉnh/lấy map. Copy addon cập nhật và assets khi đưa vào game.

---

# Guồng nước 2.2

Không đổi schema layout v1, terrain v8 hoặc `.atlasmap`. `animation.enabled/speed` và `animation_settings.playing/speed` điều khiển cả nước guồng. `wheel_water` là trạng thái material tính lại từ raster theo footprint/tầng, không lưu vào layout. Native loader dùng `terrain._map.water`; bộ vẽ cung cấp `water_contact_provider` để đọc model hiện tại. Guồng ướt/khô không chia sẻ cùng material. `assets/animation/metadata.json` thêm thông số fill/release/gravity; PNG máy vẫn giữ nguyên.

---

# Animation and icon editing — version 2.1

Optional `animation_settings` in village layout: `{ "playing": true, "speed": 1.0 }`. Each object may have `animation: { "enabled": true, "speed": 1.0 }` to override its catalog defaults. Speeds are finite numbers in `[0.25, 3]`; malformed values reject the layout before replacing its scene. Existing v1 layouts without these keys remain compatible.

`catalog.icon[].animation.kind` names foliage, lotus, boat, rune, windmill, or waterwheel. Mechanical entries reference `assets/animation/machinery.png` with corresponding part metadata. Original numeric IDs and static PNGs are unchanged. Export includes the animation atlas and metadata, and layout stores both map and icon controls. Runtime painter and game loader use the same factory.

Moving an icon preserves the screen grab offset, picks its foot at destination floor plus elevation, and changes its root anchor once. Hit testing ignores transparent pixels, hidden layers and uses the actual ground-plane quad or mechanical composite. Render animation leaves object transforms and physical collision fixed; floating boat/lotus motion is visual. New water-bound icons are raised above the native water plane.

---

# Editable Godot maps — version 2.0

`demo/map_editor.tscn` opens the GDScript painter with F5. `.atlasmap` is JSON with `format: terrain-atlas-editor`, `version: 1`, `base_bundle`, `base_layout`, `model` (native v8), and independent `layout` (village v1). Keep the source bundle and shared catalog/assets in the project to reopen it. Model is the authoritative raster; generated chunks/textures are derived cache, never brush history.

Export writes native terrain ZIP below, plus a sibling `*-layout.json` and `assets`. Copy the assets folder to `res://assets` in the target game, and keep layout next to its terrain ZIP. Runtime `village.gd` loads the layout, shared art, and updated terrain collision. The painter disables baked terrain collision and uses model picking; it does not publish updated game collision while painting.

Workers receive deep-copied model/cache. Requests merge dirty rectangles; `generation` and a revision barrier prevent results from an older load/undo replacing current state. Painting height latches the starting plane for a gesture. Undo is bounded by 32 snapshots or approximately 48 MiB, not an unbounded stroke log.

---

# Bundle version 1

ZIP root `terrain_map/`. Loader reads directly, does not extract paths. Manifest `format=terrain-atlas-godot`, `version=1`; source model `map.json` is native JSON v8. `files` lists byte count and SHA-256; invalid/missing data aborts replacement.

`terrain.bin`: float32 little-endian, ten floats per vertex: native x,y,height,u,v,type,nx,ny,rim,head. Godot converts positions to x,height,z and carries type,nx,ny,rim in ARRAY_CUSTOM0 (RGBA_FLOAT), head in ARRAY_CUSTOM1.x. Triangles occur as independent groups of three. Decoration types9–11/50–55 are excluded from physical collision.

`water.bin`: float32 little-endian native x,y,height. `waterStarts` and `waterCounts` describe five contiguous ranges in vertices, with all counts divisible by three.

`*.rgba`: uncompressed row-major bytes, dimensions/channels declared in manifest. `state`: height,groundCoverage,dominantGroundMaterial,grassTint; `contact`: single-byte foot shadow; `water`: waterCellMask,kind,flow,255; `shore` and `profile`: original native caches; `tops`: atlas header512 rows then per-world-pixel baked blended ground. Nearest sampling for ID textures; linear sampling for color/distance profiles.

Source PNGs are embedded byte-for-byte. Runtime loads buffers directly; no dependency on PNG importer or Godot's import metadata. Bundle validates dimensions compatible with v8 maps before constructing a replacement scene. Geometry, shadows, masks and profiles are baked once; only shader clock changes at runtime. Editing JSON alone requires matching caches; the Godot map editor builds and exports these in GDScript.

#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Export Tool: Xuất bản đồ từ VeVachGodot sang /storage/emulated/0/Download/map/
- data/: CHỈ chứa duy nhất các file JSON (0.json, 1.json...)
- image/: Chứa toàn bộ tài nguyên dùng chung (icon, bridge, stairs, animation, terrain)
- README.md: Hướng dẫn chi tiết cho Developer tích hợp vào Game Engine
"""

import os
import sys
import json
import shutil
import zipfile

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGET_DIR = "/storage/emulated/0/Download/map" if os.path.isdir("/storage/emulated/0/Download") else os.path.join(BASE_DIR, "export_map")
DATA_DIR = os.path.join(TARGET_DIR, "data")
IMAGE_DIR = os.path.join(TARGET_DIR, "image")

MAPS = [
    ("coastal_altar", "Bờ Biển Tàu Đắm & Đài Lửa Trại", "Bản đồ bờ biển sóng bọt tự nhiên, xác tàu cổ, đài đá vát 4 mặt và cổng làng mái tranh."),
    ("village", "Làng đồng cỏ 1", "Bản đồ làng đồng cỏ với sông uốn lượn, cối xay gió, cầu và cổng đá."),
]

def load_catalog():
    catalog_path = os.path.join(BASE_DIR, "assets", "catalog.json")
    with open(catalog_path, "r", encoding="utf-8") as f:
        return json.load(f)

def copy_clean_tree(src, dst):
    if os.path.exists(dst):
        shutil.rmtree(dst)
    os.makedirs(dst, exist_ok=True)
    for root, dirs, files in os.walk(src):
        rel = os.path.relpath(root, src)
        cur_dst = os.path.join(dst, rel) if rel != "." else dst
        os.makedirs(cur_dst, exist_ok=True)
        for f in files:
            if f.endswith(".import") or f.endswith(".uid") or f == ".DS_Store":
                continue
            shutil.copy2(os.path.join(root, f), os.path.join(cur_dst, f))

def sync_shared_images():
    print("[1/4] Đồng bộ tài nguyên dùng chung sang image/...")
    os.makedirs(IMAGE_DIR, exist_ok=True)
    
    # 1. assets/icon -> image/icon
    src_icon = os.path.join(BASE_DIR, "assets", "icon")
    dst_icon = os.path.join(IMAGE_DIR, "icon")
    copy_clean_tree(src_icon, dst_icon)
    print(f"  + Đã sao chép {len(os.listdir(dst_icon))} icon sạch (loại bỏ .import) vào image/icon/")

    # 2. assets/bridge -> image/bridge
    src_bridge = os.path.join(BASE_DIR, "assets", "bridge")
    dst_bridge = os.path.join(IMAGE_DIR, "bridge")
    copy_clean_tree(src_bridge, dst_bridge)
    print("  + Đã sao chép bridge vào image/bridge/")

    # 3. assets/stairs -> image/stairs
    src_stairs = os.path.join(BASE_DIR, "assets", "stairs")
    dst_stairs = os.path.join(IMAGE_DIR, "stairs")
    copy_clean_tree(src_stairs, dst_stairs)
    print("  + Đã sao chép stairs vào image/stairs/")

    # 4. assets/animation -> image/animation
    src_anim = os.path.join(BASE_DIR, "assets", "animation")
    dst_anim = os.path.join(IMAGE_DIR, "animation")
    copy_clean_tree(src_anim, dst_anim)
    print("  + Đã sao chép animation vào image/animation/")

    # 5. assets/terrain -> image/terrain
    src_terrain = os.path.join(BASE_DIR, "assets", "terrain")
    dst_terrain = os.path.join(IMAGE_DIR, "terrain")
    copy_clean_tree(src_terrain, dst_terrain)
    print("  + Đã sao chép terrain vào image/terrain/")

    # 6. catalog.json -> image/catalog.json
    shutil.copy2(os.path.join(BASE_DIR, "assets", "catalog.json"), os.path.join(IMAGE_DIR, "catalog.json"))
    print("  + Đã sao chép catalog.json vào image/catalog.json")

def clean_data_directory():
    print("[2/4] Chuẩn bị thư mục data/ (Chỉ cho phép duy nhất file JSON)...")
    if os.path.exists(DATA_DIR):
        shutil.rmtree(DATA_DIR)
    os.makedirs(DATA_DIR, exist_ok=True)

def parse_map_source(map_name):
    maps_dir = os.path.join(BASE_DIR, "maps")
    dir_path = os.path.join(maps_dir, map_name)
    layout = {}
    model = {}

    if os.path.exists(os.path.join(dir_path, "layout.json")):
        with open(os.path.join(dir_path, "layout.json"), "r", encoding="utf-8") as f:
            layout = json.load(f)

    if os.path.exists(os.path.join(dir_path, "terrain-v8.json")):
        with open(os.path.join(dir_path, "terrain-v8.json"), "r", encoding="utf-8") as f:
            model = json.load(f)
    elif os.path.exists(os.path.join(dir_path, "map.atlasmap")):
        with open(os.path.join(dir_path, "map.atlasmap"), "r", encoding="utf-8") as f:
            atlas = json.load(f)
            layout = atlas.get("layout", layout)
            model = atlas.get("model", {})
    elif os.path.exists(os.path.join(dir_path, "terrain.zip")):
        with zipfile.ZipFile(os.path.join(dir_path, "terrain.zip")) as z:
            model = json.loads(z.read("terrain_map/map.json").decode("utf-8"))
    elif map_name == "effects_demo":
        base_zip = os.path.join(maps_dir, "tropical_village", "terrain.zip")
        with zipfile.ZipFile(base_zip) as z:
            model = json.loads(z.read("terrain_map/map.json").decode("utf-8"))

    return layout, model

def export_all_maps(catalog):
    print("[3/4] Xuất toàn bộ bản đồ sang data/{id}.json...")
    icon_lookup = {item["id"]: item for item in catalog.get("icon", [])}

    for idx, (map_name, title, desc) in enumerate(MAPS):
        layout, model = parse_map_source(map_name)

        grid = model.get("grid", {"nx": 320, "ny": 180, "cell": 4, "step": 36})
        nx = int(grid.get("nx", 320))
        ny = int(grid.get("ny", 180))
        cell_size = int(grid.get("cell", 4))
        floor_step = int(grid.get("step", 36))
        map_width = nx * cell_size
        map_height = ny * cell_size
        height_scale = float(layout.get("height_scale", 2.0))

        # Dựng danh sách objects với đường dẫn ảnh tương đối và anchor đầy đủ
        processed_objects = []
        for obj in layout.get("objects", []):
            asset_str = str(obj.get("asset", ""))
            icon_id = None
            if asset_str.startswith("icon:"):
                try:
                    icon_id = int(asset_str.split(":")[1])
                except ValueError:
                    pass
            elif "id" in obj:
                icon_id = int(obj["id"])

            icon_meta = icon_lookup.get(icon_id, {})
            name = icon_meta.get("name", f"Icon {icon_id}")
            size = icon_meta.get("size", [96, 96])
            anchor = icon_meta.get("anchor", [0.5, 0.9])
            solid = icon_meta.get("solid", True)
            width = float(obj.get("width", 96.0))
            height = float(obj["height"]) if "height" in obj else (round(width * float(size[1]) / float(size[0]), 1) if size[0] > 0 else width)
            proj_str = str(obj.get("projection") or icon_meta.get("projection") or ("ground" if icon_id and 19 <= icon_id <= 24 else "billboard"))

            anim = obj.get("animation") or icon_meta.get("animation") or None

            processed_objects.append({
                "instance": str(obj.get("instance", f"obj_{len(processed_objects)+1}")),
                "asset": f"icon:{icon_id}" if icon_id else asset_str,
                "icon_id": icon_id,
                "name": name,
                "image": f"image/icon/{icon_id}.png" if icon_id else "",
                "point": obj.get("point", [0, 0]),
                "floor": int(obj.get("floor", 0)),
                "elevation": float(obj.get("elevation", 1.1 if icon_id == 22 else 0.3)),
                "width": width,
                "height": height,
                "anchor": anchor,
                "projection": proj_str,
                "flip": bool(obj.get("flip", False)),
                "rotation": float(obj.get("rotation", 0.0)),
                "layer": str(obj.get("layer", "Decorations")),
                "solid": solid,
                "animation": anim
            })

        # Dựng danh sách bridges
        processed_bridges = []
        for b in layout.get("bridges", []):
            style = int(b.get("style", 1))
            processed_bridges.append({
                "instance": str(b.get("instance", f"bridge_{len(processed_bridges)+1}")),
                "style": style,
                "image": f"image/bridge/{style}.png",
                "start": b.get("start", [0, 0]),
                "end": b.get("end", [0, 0]),
                "width": float(b.get("width", 70.0)),
                "bank_overlap": float(b.get("bank_overlap", 15.0)),
                "floor": int(b.get("floor", 0))
            })

        # Dựng danh sách stairs
        processed_stairs = []
        for s in layout.get("stairs", []):
            style = int(s.get("style", 0))
            if style <= 0:
                s_asset = str(s.get("asset", ""))
                if s_asset.startswith("stairs:"):
                    try:
                        style = int(s_asset.split(":")[1])
                    except ValueError:
                        pass
            if style <= 0:
                style = 1
            s_start = s.get("start", s.get("point", [0, 0]))
            s_end = s.get("end", s.get("point", [0, 0]))
            s_pt = s.get("point", [(float(s_start[0]) + float(s_end[0])) * 0.5, (float(s_start[1]) + float(s_end[1])) * 0.5])
            processed_stairs.append({
                "instance": str(s.get("instance", f"stair_{len(processed_stairs)+1}")),
                "asset": f"stairs:{style}",
                "style": style,
                "image": f"image/stairs/{style}.png",
                "start": s_start,
                "end": s_end,
                "width": float(s.get("width", 48.0)),
                "point": s_pt,
                "from_floor": int(s.get("from_floor", 0)),
                "to_floor": int(s.get("to_floor", 1))
            })

        # Dựng danh sách effects
        processed_effects = []
        eff_names = ["", "Đốm sáng", "Lửa", "Khói", "Gợn nước", "Ánh sáng cổng"]
        for eff in layout.get("effects", []):
            kind = int(eff.get("kind", 1))
            k_name = eff_names[kind] if kind < len(eff_names) else f"Eff {kind}"
            processed_effects.append({
                "instance": str(eff.get("instance", f"eff_{len(processed_effects)+1}")),
                "kind": kind,
                "name": k_name,
                "point": eff.get("point", [0, 0]),
                "floor": int(eff.get("floor", 0)),
                "width": float(eff.get("width", 32.0)),
                "speed": float(eff.get("speed", 1.0)),
                "strength": float(eff.get("strength", 1.0)),
                "tint": int(eff.get("tint", kind - 1)),
                "enabled": bool(eff.get("enabled", True))
            })

        # Trích xuất dữ liệu địa hình (Terrain Procedural Data)
        terrain_data = {
            "height": model.get("height", []),
            "ground_coverage": model.get("ground", []),
            "ground_material": model.get("groundMaterial", []),
            "cliff_wall": model.get("material", []),
            "cliff_top": model.get("surface", []),
            "grass_tint": model.get("grassTint", []),
            "water": model.get("water", []),
            "flow": model.get("flow", []),
            "water_bank": model.get("waterBank", [])
        }
        for opt_key in ("waterGrid", "groundBlend", "grassBlend", "softGrass", "grassColor"):
            if opt_key in model:
                terrain_data[opt_key] = model[opt_key]

        # Tạo file map JSON hoàn chỉnh
        map_json = {
            "id": idx,
            "key": map_name,
            "title": title,
            "description": desc,
            "width": map_width,
            "height": map_height,
            "floor_step": floor_step,
            "height_scale": height_scale,
            "grid": {
                "cell_size": cell_size,
                "nx": nx,
                "ny": ny,
                "vertices_count": (nx + 1) * (ny + 1)
            },
            "layers": [
                "Terrain", "Water", "Trees", "Decorations",
                "Farm", "Fences", "Flowers", "Bridges", "Stairs", "Effects"
            ],
            "terrain": terrain_data,
            "objects": processed_objects,
            "bridges": processed_bridges,
            "stairs": processed_stairs,
            "effects": processed_effects,
            "resources": {
                "icons": "image/icon/",
                "bridges": "image/bridge/",
                "stairs": "image/stairs/",
                "animation": "image/animation/",
                "terrain": "image/terrain/",
                "catalog": "image/catalog.json"
            }
        }

        output_path = os.path.join(DATA_DIR, f"{idx}.json")
        with open(output_path, "w", encoding="utf-8") as out:
            json.dump(map_json, out, ensure_ascii=False, separators=(",", ":"))

        print(f"  + Xuất thành công data/{idx}.json: {title} ({len(processed_objects)} objects, {nx}x{ny} grid)")

def create_developer_guide():
    print("[4/4] Tạo tài liệu hướng dẫn Developer Integration Guide (README.md)...")
    readme_content = r"""# Hướng Dẫn Tích Hợp Bản Đồ Cho Game Developer (Integration Guide)

Tài liệu này hướng dẫn cách đọc, dựng và hiển thị bản đồ từ thư mục **`Download/map/`** vào các Game Engine hiện đại (**Godot 4**, **Phaser**, **PixiJS / HTML5 Canvas**, **Unity 2D/3D**).

---

## 1. Cấu trúc thư mục

```text
Download/map/
├── data/
│   ├── 0.json        # Làng đồng cỏ 1
│   ├── 1.json        # Làng đồng cỏ 2
│   ├── 2.json        # Làng tre & đình mái ngói 1
│   ├── 3.json        # Làng tre & đình mái ngói 2
│   ├── 4.json        # Bản đồ hiệu ứng Eff
│   ├── 5.json        # Bờ nước & phù điêu
│   └── 6.json        # Vách đá nước
├── image/
│   ├── icon/         # 40 icon trong suốt (1.png ... 40.png)
│   ├── bridge/       # Cầu gỗ, cầu tre (1.png ... 5.png + parts/)
│   ├── stairs/       # Cầu thang (1.png ... 4.png)
│   ├── animation/    # Atlas chuyển động (machinery.png + metadata.json)
│   ├── terrain/      # Cỏ, 21 loại đất, 3 vách đá, atlas nước sóng
│   └── catalog.json  # Metadata chi tiết kích thước & điểm neo của các icon
└── README.md         # Hướng dẫn này
```

> [!IMPORTANT]
> **Quy tắc Bất biến:**
> - Thư mục `data/` **chỉ chứa duy nhất các file JSON** (`0.json`, `1.json`...).
> - **Tuyệt đối không sử dụng ảnh nền preview**: Bản đồ được dựng động 100% bằng cách vẽ từng thành phần địa hình, vách đá, nước và icon từ thư mục `image/`.

---

## 2. Hệ Tọa Độ & Điểm Neo (Coordinate System)

- **Kích thước thế giới ($Width \times Height$):** Mặc định $1280 \times 720$ (hoặc $nx \times cell\_size$).
- **Trục Tọa Độ:**
  - $X$: Trục ngang, từ trái sang phải ($0 \to 1280$).
  - $Y$: Trục dọc, từ trên xuống dưới ($0 \to 720$).
  - $Floor$: Độ cao tầng ($0, 1, 2, 3$). Mỗi tầng nâng đối tượng lên $floor \times 36$ pixel ($floor\_step = 36$).
- **Vị trí hiển thị thực tế trên màn hình:**
  $$\text{screen\_x} = point[0]$$
  $$\text{screen\_y} = point[1] - (\text{floor} \times 36)$$
- **Điểm neo (Anchor):** $[anchor\_x, anchor\_y]$:
  - Mặc định là $[0.5, 0.93]$: Tâm ngang ở giữa ($50\%$), chân đứng đặt sát mép đáy ($93\%$).
  - Điểm neo này giúp nhân vật và cây cối cắm chân chính xác trên mặt đất.

---

## 3. Thứ Tự Vẽ Lớp (Render Layer Order & Y-Sort)

Để hình ảnh hiển thị đúng chiều sâu 2.5D, engine cần vẽ theo đúng thứ tự sau:

| Thứ tự | Lớp (Layer) | Mô tả & Cách Dựng | Nguồn Tài Nguyên |
|:---:|:---|:---|:---|
| **1** | **Terrain Base** | Nền cỏ và các mảng đất/cát theo `terrain.ground_coverage` và `terrain.ground_material` | `image/terrain/grass/`, `image/terrain/ground/` |
| **2** | **Cliff Walls** | Thân vách đá tại các ô có `terrain.height > 0` | `image/terrain/wall/` |
| **3** | **Water & Shore** | Mặt sông, hồ, biển và sóng nước theo `terrain.water` | `image/terrain/water/` |
| **4** | **Bridges & Stairs** | Cầu gỗ/cầu tre và cầu thang nối giữa các tầng | `image/bridge/`, `image/stairs/` |
| **5** | **Props (Y-Sorted)** | Cây cối, nhà cửa, đá, hàng rào, cối xay gió. **Bắt buộc bật Y-Sort** theo `point[1]` để đối tượng ở dưới che đối tượng ở trên | `image/icon/` |
| **6** | **Effects (Eff)** | Đốm sáng, lửa, khói, cổng sáng | GPU Shader hoặc Particle Sprite |

---

## 4. Mã Nguồn Mẫu (Reference Implementations)

### Mẫu 1: Godot 4 (GDScript 2D)

Tạo file `MapLoader2D.gd` và gắn vào một `Node2D`:

```gdscript
extends Node2D

const BASE_PATH = "res://Download/map/" # hoặc đường dẫn tuyệt đối

func load_map(json_index: int = 0) -> void:
    var json_file := BASE_PATH + "data/%d.json" % json_index
    var json_text := FileAccess.get_file_as_string(json_file)
    var map_data: Dictionary = JSON.parse_string(json_text)
    
    # 1. Bật Y-Sort cho node cha để tự động sắp xếp chiều sâu theo trục Y
    y_sort_enabled = true
    
    # 2. Dựng các đối tượng trang trí (Objects / Props)
    for obj in map_data.get("objects", []):
        var icon_id: int = int(obj.get("icon_id", 0))
        var img_path: String = BASE_PATH + str(obj.get("image", ""))
        if not FileAccess.file_exists(img_path):
            continue
            
        var tex: Texture2D = load(img_path)
        var sprite := Sprite2D.new()
        sprite.texture = tex
        
        # Thiết lập điểm neo (Anchor Offset)
        var anchor: Array = obj.get("anchor", [0.5, 0.9])
        sprite.offset = Vector2((0.5 - anchor[0]) * tex.get_width(), (0.5 - anchor[1]) * tex.get_height())
        
        # Tọa độ thế giới (tính cả độ cao tầng floor)
        var pt: Array = obj.get("point", [0, 0])
        var floor_lvl: int = int(obj.get("floor", 0))
        sprite.position = Vector2(pt[0], pt[1] - floor_lvl * 36)
        
        # Tỷ lệ kích thước
        var target_width: float = float(obj.get("width", tex.get_width()))
        var scale_factor: float = target_width / float(tex.get_width())
        sprite.scale = Vector2(scale_factor, scale_factor)
        
        add_child(sprite)

    print("Map đã tải thành công: ", map_data.get("title", ""))
```

---

### Mẫu 2: HTML5 Canvas 2D / JavaScript (Web 60fps)

Chạy trực tiếp trên trình duyệt chỉ với thẻ `<canvas>`:

```javascript
async function loadAndRenderMap(mapIndex = 0) {
    const canvas = document.getElementById("gameCanvas");
    const ctx = canvas.getContext("2d");
    
    // Tải JSON dữ liệu map
    const response = await fetch(`data/${mapIndex}.json`);
    const map = await response.json();
    
    canvas.width = map.width;
    canvas.height = map.height;
    
    // Thu thập và nạp sẵn ảnh
    const imageCache = {};
    const loadImg = (src) => new Promise(res => {
        if (imageCache[src]) return res(imageCache[src]);
        const img = new Image();
        img.src = src;
        img.onload = () => { imageCache[src] = img; res(img); };
    });
    
    // Sắp xếp các objects theo thứ tự trục Y (Y-Sorting)
    const sortedObjects = [...map.objects].sort((a, b) => a.point[1] - b.point[1]);
    
    // Vẽ từng đối tượng lên Canvas
    for (const obj of sortedObjects) {
        if (!obj.image) continue;
        const img = await loadImg(obj.image);
        
        const screenX = obj.point[0];
        const screenY = obj.point[1] - (obj.floor * 36);
        const anchorX = obj.anchor[0];
        const anchorY = obj.anchor[1];
        
        // Vẽ đúng vị trí neo chân
        const drawX = screenX - (obj.width * anchorX);
        const drawY = screenY - (obj.height * anchorY);
        
        ctx.drawImage(img, drawX, drawY, obj.width, obj.height);
    }
}
```

---

## 5. Danh Mục 40 Icon Mẫu Trong `image/icon/`

Mọi icon được cắt tỉa sắc nét viền trong suốt, định dạng PNG 32-bit:
- **1 đến 4**: Cây cổ thụ tán rộng, tán hẹp, cây đa, cây khô.
- **5 đến 10**: Bụi rậm, nhà mái rơm, đống rơm, cối xay gió, quầy chợ, xe hàng.
- **11 đến 15**: Bệ rune cổ kính, thùng gỗ, rương kho báu, cổng đá, bia mộ.
- **16 đến 24**: Đống củi, bờ rào gỗ ngang/dọc, bãi sỏi đá, luống hoa ngũ sắc.
- **25 đến 32**: Đình làng mái cong, rặng tre ngà, khóm chuối cảnh, cây dừa nước, nhà tranh vách đất, cổng tam quan, guồng nước bánh xe.
- **33 đến 40**: Xe bò kéo, thuyền nan bến sông, hoa sen mặt hồ, bù nhìn rơm, ô ruộng lúa, án thờ đá, đỉnh hương trầm.
"""
    readme_path = os.path.join(TARGET_DIR, "README.md")
    with open(readme_path, "w", encoding="utf-8") as f:
        f.write(readme_content)
    print("  + Đã tạo thành công Download/map/README.md")

def main():
    print("==================================================")
    print("   BẮT ĐẦU XUẤT BẢN ĐỒ SANG DOWNLOAD/MAP (JSON)")
    print("==================================================")
    catalog = load_catalog()
    sync_shared_images()
    clean_data_directory()
    export_all_maps(catalog)
    create_developer_guide()
    print("==================================================")
    print("   HOÀN THÀNH XUẤT XƯỞNG THÀNH CÔNG 100%!")
    print("   Vị trí: /storage/emulated/0/Download/map/")
    print("==================================================")

if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Verification Script for Download/map Export
Asserts:
1. data/ contains ONLY *.json files.
2. Zero preview backgrounds used; all elements are procedural/individual.
3. Every image referenced in any JSON exists on disk in image/.
4. image/ has complete icons, bridges, stairs, animations, and terrain.
5. README.md exists and is complete.
"""

import os
import sys
import json

TARGET_DIR = "/storage/emulated/0/Download/map"
DATA_DIR = os.path.join(TARGET_DIR, "data")
IMAGE_DIR = os.path.join(TARGET_DIR, "image")
README_FILE = os.path.join(TARGET_DIR, "README.md")

passed = 0
failed = 0

def check(condition, message):
    global passed, failed
    if condition:
        passed += 1
        print(f"[PASS] {message}")
    else:
        failed += 1
        print(f"[FAIL] {message}")

def run_verification():
    print("==================================================")
    print("   KIỂM ĐỊNH CHẤT LƯỢNG DOWNLOAD/MAP EXPORT")
    print("==================================================")

    # 1. Thư mục chính
    check(os.path.isdir(TARGET_DIR), f"Thư mục chính tồn tại: {TARGET_DIR}")
    check(os.path.isdir(DATA_DIR), f"Thư mục data tồn tại: {DATA_DIR}")
    check(os.path.isdir(IMAGE_DIR), f"Thư mục image tồn tại: {IMAGE_DIR}")
    check(os.path.isfile(README_FILE), f"File hướng dẫn README.md tồn tại: {README_FILE}")

    # 2. Quy tắc data/ chỉ chứa duy nhất JSON
    data_files = sorted(os.listdir(DATA_DIR))
    check(len(data_files) >= 7, f"data/ chứa ít nhất 7 map (đang có {len(data_files)} file)")
    
    non_json = [f for f in data_files if not f.endswith(".json")]
    check(len(non_json) == 0, f"data/ CHỈ CHỨA DUY NHẤT FILE .JSON (tìm thấy file lạ: {non_json})")

    # Kiểm tra tên file dạng {idx}.json
    numbered_files = [f for f in data_files if f[:-5].isdigit()]
    check(len(numbered_files) == len(data_files), f"Toàn bộ file trong data/ được đặt tên dạng số (0.json, 1.json...): {numbered_files}")

    # 3. Kiểm tra từng file JSON
    total_objects = 0
    all_referenced_images = set()

    for fname in data_files:
        fpath = os.path.join(DATA_DIR, fname)
        try:
            with open(fpath, "r", encoding="utf-8") as f:
                map_data = json.load(f)
            check(True, f"Parse JSON thành công: {fname}")
        except Exception as e:
            check(False, f"Lỗi đọc JSON {fname}: {e}")
            continue

        # Kiểm tra trường bắt buộc
        check("id" in map_data and "title" in map_data, f"{fname} có trường id và title")
        check("width" in map_data and "height" in map_data, f"{fname} có width/height: {map_data.get('width')}x{map_data.get('height')}")
        check("grid" in map_data, f"{fname} có thông tin lưới grid")
        check("terrain" in map_data, f"{fname} có dữ liệu terrain")
        check("objects" in map_data, f"{fname} có mảng objects")

        # Kiểm tra tuyệt đối không có preview image
        json_str = json.dumps(map_data).lower()
        check("preview.png" not in json_str, f"{fname} KHÔNG chứa preview.png")
        check("00-terrain.png" not in json_str, f"{fname} KHÔNG chứa 00-terrain.png")

        # Thu thập đường dẫn ảnh
        for obj in map_data.get("objects", []):
            total_objects += 1
            img = obj.get("image")
            if img:
                all_referenced_images.add(img)

        for b in map_data.get("bridges", []):
            img = b.get("image")
            if img:
                all_referenced_images.add(img)

        for s in map_data.get("stairs", []):
            img = s.get("image")
            if img:
                all_referenced_images.add(img)

    print(f"\n-> Tổng số đối tượng (objects) được kiểm tra: {total_objects}")
    print(f"-> Tổng số tài nguyên ảnh được tham chiếu: {len(all_referenced_images)}")

    # 4. Kiểm tra sự tồn tại của 100% tài nguyên ảnh trong image/
    missing_images = []
    for rel_path in all_referenced_images:
        # Đường dẫn từ Download/map/
        full_path = os.path.join(TARGET_DIR, rel_path)
        if not os.path.exists(full_path):
            missing_images.append(rel_path)

    check(len(missing_images) == 0, f"100% tài nguyên ảnh tham chiếu tồn tại trong image/ (thiếu: {missing_images})")

    # 5. Kiểm tra các thư mục thành phần trong image/
    check(os.path.isdir(os.path.join(IMAGE_DIR, "icon")), "image/icon/ tồn tại")
    check(len(os.listdir(os.path.join(IMAGE_DIR, "icon"))) >= 40, f"image/icon/ có đủ 40 icon (đang có {len(os.listdir(os.path.join(IMAGE_DIR, 'icon')))})")
    check(os.path.isdir(os.path.join(IMAGE_DIR, "bridge")), "image/bridge/ tồn tại")
    check(os.path.isdir(os.path.join(IMAGE_DIR, "stairs")), "image/stairs/ tồn tại")
    check(os.path.isdir(os.path.join(IMAGE_DIR, "animation")), "image/animation/ tồn tại")
    check(os.path.isdir(os.path.join(IMAGE_DIR, "terrain")), "image/terrain/ tồn tại")
    check(os.path.isfile(os.path.join(IMAGE_DIR, "catalog.json")), "image/catalog.json tồn tại")

    # 6. Kiểm tra nội dung README.md
    with open(README_FILE, "r", encoding="utf-8") as f:
        readme_text = f.read()
    check("Godot 4" in readme_text, "README.md có hướng dẫn Godot 4")
    check("Canvas" in readme_text, "README.md có hướng dẫn HTML5 Canvas")
    check("Y-Sort" in readme_text, "README.md có hướng dẫn cơ chế Y-Sort / Chiều sâu 2.5D")

    print("==================================================")
    print(f"KẾT QUẢ KIỂM ĐỊNH: {passed} PASS, {failed} FAIL")
    print("==================================================")
    if failed > 0:
        sys.exit(1)

if __name__ == "__main__":
    run_verification()

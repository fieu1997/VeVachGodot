extends SceneTree

const MapEditorClass = preload("res://addons/terrain_atlas/editor/map_editor.gd")
const SharedExport = preload("res://addons/terrain_atlas/editor/shared_export.gd")

func _init() -> void:
	print("==================================================")
	print("   TEST: ĐẶT TÊN, ĐỔI TÊN VÀ XUẤT MAP JSON SẠCH   ")
	print("==================================================")
	call_deferred("_run_checks")

func _run_checks() -> void:
	var stats := {"passed": 0, "failed": 0}

	var check = func(cond: bool, msg: String):
		if cond:
			stats["passed"] += 1
			print("[PASS] " + msg)
		else:
			stats["failed"] += 1
			print("[FAIL] " + msg)

	var root_node := Node3D.new()
	root.add_child(root_node)

	var editor = MapEditorClass.new()
	root_node.add_child(editor)

	# Chờ 3 frame để editor khởi tạo hoàn tất
	for i in range(3):
		await process_frame

	# 1. Kiểm tra map_name_button trên TopBar
	check.call(editor.map_name_button != null, "Nút map_name_button đã được tạo trên TopBar")
	if editor.map_name_button != null:
		check.call(editor.map_name_button.text.begins_with("🏷️"), "Nút map_name_button có tiền tố icon nhãn: " + editor.map_name_button.text)

	# 2. Kiểm tra hàm set_map_name
	editor.set_map_name("Làng Hoa Tết", "7")
	check.call(editor.village.layout.get("title") == "Làng Hoa Tết", "village.layout.title cập nhật thành 'Làng Hoa Tết'")
	check.call(editor.village.layout.get("name") == "7", "village.layout.name cập nhật thành '7'")
	if editor.map_name_button != null:
		check.call(editor.map_name_button.text == "🏷️ Làng Hoa Tết", "Nút map_name_button cập nhật text hiển thị đúng: " + editor.map_name_button.text)
	check.call(editor.core.dirty == true, "core.dirty được đánh dấu true sau khi đổi tên")

	# 3. Kiểm tra SharedExport.get_next_map_index
	var next_idx: int = SharedExport.get_next_map_index()
	check.call(next_idx >= 0, "get_next_map_index trả về chỉ số hợp lệ: %d" % next_idx)

	# 4. Kiểm tra xuất JSON sạch sang Download/map/data/7.json
	var exp_res: Dictionary = editor.export_download_map_json("7", "Làng Hoa Tết")
	check.call(exp_res.get("success", false) == true, "export_download_map_json trả về thành công")
	
	var target_file: String = str(exp_res.get("path", ""))
	check.call(FileAccess.file_exists(target_file), "File map JSON đích tồn tại trên đĩa: " + target_file)

	# Đọc và thẩm định file JSON vừa xuất
	if FileAccess.file_exists(target_file):
		var json_str: String = FileAccess.get_file_as_string(target_file)
		var map_data = JSON.parse_string(json_str)
		check.call(map_data is Dictionary, "Nội dung file 7.json là JSON Object hợp lệ")
		if map_data is Dictionary:
			check.call(map_data.get("title") == "Làng Hoa Tết", "Trường title trong JSON khớp: 'Làng Hoa Tết'")
			check.call(str(map_data.get("key")) == "7", "Trường key trong JSON khớp: '7'")
			check.call(map_data.has("grid") and map_data.grid.has("cell_size"), "JSON chứa thông tin lưới grid chuẩn")
			check.call(map_data.has("terrain") and map_data.terrain.has("height"), "JSON chứa dữ liệu địa hình procedural terrain")
			check.call(map_data.has("objects") and map_data.objects is Array, "JSON chứa danh sách objects")
			check.call(map_data.has("resources"), "JSON chứa cấu trúc resources trỏ tới image/")
			# Kiểm tra tuyệt đối không có preview
			check.call(not map_data.has("preview") and not json_str.contains("preview.png"), "Bản đồ 100% độc lập, TUYỆT ĐỐI KHÔNG chứa preview.png")

	# 5. Kiểm tra hàm đổi tên lần 2
	editor.set_map_name("Sơn Trang Bồng Lai", "8")
	check.call(editor.village.layout.get("title") == "Sơn Trang Bồng Lai", "Đổi tên lần 2 thành công")
	if editor.map_name_button != null:
		check.call(editor.map_name_button.text == "🏷️ Sơn Trang Bồng Lai", "TopBar cập nhật đúng tên mới lần 2")

	print("==================================================")
	print("KẾT QUẢ: %d PASS / %d FAIL" % [stats["passed"], stats["failed"]])
	print("==================================================")

	# Thoát scene tree
	quit(0 if stats["failed"] == 0 else 1)

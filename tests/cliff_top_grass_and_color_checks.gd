extends SceneTree

const TerrainTextures = preload("res://addons/terrain_atlas/terrain_textures.gd")
const Editor = preload("res://addons/terrain_atlas/editor/map_editor.gd")
const TerrainModel = preload("res://addons/terrain_atlas/editor/terrain_model.gd")

var passed := 0
var failed := 0

func check(value: bool, label: String) -> void:
	if value:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		printerr("FAIL: ", label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	print("--- Running Cliff Top Grass and Color Checks ---")
	root.size = Vector2i(1440, 900)
	await process_frame

	TerrainTextures.root = "res://assets/terrain"
	TerrainTextures.clear_cache()

	# 1. Model Stamping Checks with cliff top and grass color
	var model := TerrainModel.new()
	model.new_map(768, 512)

	# Paint cliff with top = Cỏ 2 and custom color Red
	var brush_cliff := {
		"mode": "cliff",
		"radius": 40.0,
		"square": true,
		"level": 1,
		"wall": 1,
		"top": 2,
		"grass_color": Color(1.0, 0.0, 0.0, 1.0),
		"custom_grass_color": true
	}
	model.begin_stroke("cliff")
	var res_cliff := model.paint_segment(Vector2(128, 128), Vector2(128, 128), brush_cliff, 0)
	model.end_stroke()

	check(res_cliff.geometry == true, "Cliff stroke created geometry")
	check(res_cliff.grass == true, "Cliff stroke flagged grass_changed == true for GPU upload")

	var center_idx := 32 * (model.nx + 1) + 32
	check(model.data.height[center_idx] == 1, "Center height is level 1")
	check(model.data.surface[center_idx] == 2, "Center surface is Grass 2")
	var col_bytes: PackedByteArray = model.data.grassColor
	check(col_bytes[center_idx * 4 + 3] == 255, "Cliff top grass has active custom tint alpha (255)")
	check(col_bytes[center_idx * 4] == 255 and col_bytes[center_idx * 4 + 1] == 0, "Cliff top grass is tinted Red")

	# Paint cliff top with top mode: Cỏ 3 with 'Màu gốc' (no tint)
	var brush_top_orig := {
		"mode": "top",
		"radius": 40.0,
		"square": true,
		"top": 3,
		"grass": 3,
		"grass_type": 3,
		"custom_grass_color": false,
		"grass_color": Color(0, 0, 0, 0)
	}
	model.begin_stroke("top")
	var res_top_orig := model.paint_segment(Vector2(128, 128), Vector2(128, 128), brush_top_orig, 1)
	model.end_stroke()

	check(res_top_orig.grass == true, "Top stroke with grass flagged grass_changed == true")
	check(model.data.surface[center_idx] == 3, "Center surface updated to Grass 3")
	check(model.data.grassColor[center_idx * 4 + 3] == 0, "Cliff top with 'Màu gốc' has alpha 0 (clean texture)")

	# Paint cliff top with top mode: Soil 0 (surface = 4)
	var brush_top_soil := {
		"mode": "top",
		"radius": 40.0,
		"square": true,
		"top": 4,
		"custom_grass_color": false
	}
	model.begin_stroke("top")
	var res_top_soil := model.paint_segment(Vector2(128, 128), Vector2(128, 128), brush_top_soil, 1)
	model.end_stroke()

	check(model.data.surface[center_idx] == 4, "Center surface updated to Soil 0 (surface 4)")
	check(model.data.grassColor[center_idx * 4 + 3] == 0, "Cliff top with soil has alpha 0")

	# Paint cliff top with top mode: Cỏ 1 with custom Blue tint
	var brush_top_blue := {
		"mode": "top",
		"radius": 40.0,
		"square": true,
		"top": 1,
		"grass": 1,
		"grass_type": 1,
		"custom_grass_color": true,
		"grass_color": Color(0.0, 0.2, 0.9, 1.0)
	}
	model.begin_stroke("top")
	var res_top_blue := model.paint_segment(Vector2(128, 128), Vector2(128, 128), brush_top_blue, 1)
	model.end_stroke()

	check(model.data.surface[center_idx] == 1, "Center surface updated to Grass 1 (surface 1)")
	check(model.data.grassColor[center_idx * 4 + 3] == 255, "Cliff top grass alpha is 255")
	check(model.data.grassColor[center_idx * 4 + 2] > 200, "Cliff top grass blue channel is active")

	# 2. Map Editor UI Integration Checks
	var app := Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()

	# Select top tool
	app._select_tool("top")
	check(app.brush.mode == "top", "Selected tool is 'top'")
	check(app.material_button.visible, "Material button visible for top tool")

	# Open material popup in top mode
	app._material_popup()
	await process_frame
	check(app.popup.visible, "Material popup opened for top mode")

	var grid_nodes: Array = app.popup.find_children("*", "GridContainer", true, false)
	check(not grid_nodes.is_empty(), "Popup contains GridContainer")
	var grid: GridContainer = grid_nodes[0]

	var entries: Array = grid.get_children()
	# Entry 0: Color Picker
	var btn_color: Button = entries[0]
	check(btn_color.text.contains("Bảng đổi màu cỏ") or btn_color.tooltip_text.contains("Bảng đổi màu cỏ"), "Entry 0 is Color Picker button")

	# Dynamic grass entries follow
	var grass_ids := TerrainTextures.grass_type_ids()
	check(grass_ids.size() >= 3, "At least 3 grass types loaded dynamically")

	var found_g1 := false
	var found_g2 := false
	var found_g3 := false
	var found_old_palettes := false

	for b in entries:
		var txt: String = b.text + " " + b.tooltip_text
		if txt.contains("Cỏ 1"): found_g1 = true
		if txt.contains("Cỏ 2"): found_g2 = true
		if txt.contains("Cỏ 3"): found_g3 = true
		if txt.contains("Cỏ chanh sáng") or txt.contains("Cỏ xanh rêu") or txt.contains("Cỏ xanh non"):
			found_old_palettes = true

	check(found_g1, "Popup lists dynamic 'Cỏ 1'")
	check(found_g2, "Popup lists dynamic 'Cỏ 2'")
	check(found_g3, "Popup lists dynamic 'Cỏ 3'")
	check(not found_old_palettes, "Legacy hardcoded 9-palette buttons are completely removed from top popup")

	# Click Cỏ 2 in popup
	for b in entries:
		if (b.text + " " + b.tooltip_text).contains("Cỏ 2"):
			b.pressed.emit()
			break
	await process_frame

	check(int(app.brush.top) == 2, "Selecting Cỏ 2 updates brush.top = 2")
	check(int(app.brush.grass) == 2, "Selecting Cỏ 2 updates brush.grass = 2")
	check(app.caption.text.contains("Cỏ 2"), "Caption reflects 'Cỏ 2': " + app.caption.text)

	# Click Cỏ 3 in popup
	app._material_popup()
	await process_frame
	grid = app.popup.find_children("*", "GridContainer", true, false)[0]
	for b in grid.get_children():
		if (b.text + " " + b.tooltip_text).contains("Cỏ 3"):
			b.pressed.emit()
			break
	await process_frame

	check(int(app.brush.top) == 3, "Selecting Cỏ 3 updates brush.top = 3")
	check(int(app.brush.grass) == 3, "Selecting Cỏ 3 updates brush.grass = 3")
	check(app.caption.text.contains("Cỏ 3"), "Caption reflects 'Cỏ 3': " + app.caption.text)

	# Open Color Picker through entry 0 in top mode
	app._material_popup()
	await process_frame
	grid = app.popup.find_children("*", "GridContainer", true, false)[0]
	grid.get_children()[0].pressed.emit()
	await process_frame

	check(app.popup.visible, "Color picker dialog remains open when opened from top popup")

	# Find and click 'Màu gốc' button in color popup
	var orig_btn: Button = null
	for b in app.popup.find_children("*", "Button", true, false):
		if b.text == "Màu gốc":
			orig_btn = b
			break
	check(orig_btn != null, "Found 'Màu gốc' button in color popup")

	orig_btn.pressed.emit()
	await process_frame

	check(app.brush.custom_grass_color == false, "Clicking 'Màu gốc' sets brush.custom_grass_color = false")
	check(app.caption.text.contains("Màu gốc"), "Caption reflects '(Màu gốc)' in top mode: " + app.caption.text)

	# Clean up
	app.queue_free()
	await process_frame

	print("--- Cliff Top Grass and Color Checks Finished ---")
	print("Passed: %d, Failed: %d" % [passed, failed])
	if failed > 0:
		quit(1)
	else:
		quit(0)

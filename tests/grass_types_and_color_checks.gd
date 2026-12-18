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
	print("--- Running Grass Types and Color Checks ---")
	root.size = Vector2i(1440, 900)
	await process_frame

	TerrainTextures.root = "res://assets/terrain"
	TerrainTextures.clear_cache()

	# 1. Test grass offsets
	check(TerrainTextures.grass_offset(1) == Vector2i(0, 0), "Grass 1 offset is (0, 0)")
	check(TerrainTextures.grass_offset(2) == Vector2i(0, 640), "Grass 2 offset is (0, 640)")
	check(TerrainTextures.grass_offset(3) == Vector2i(256, 640), "Grass 3 offset is (256, 640)")
	check(TerrainTextures.grass_offset(4) == Vector2i(512, 640), "Grass 4 offset is (512, 640)")
	check(TerrainTextures.grass_offset(5) == Vector2i(768, 640), "Grass 5 offset is (768, 640)")
	check(TerrainTextures.grass_offset(6) == Vector2i(384, 0), "Grass 6 offset is (384, 0)")
	check(TerrainTextures.grass_offset(7) == Vector2i(640, 0), "Grass 7 offset is (640, 0)")

	# 2. Composition verifies grass types in grass-source-atlas
	var composed := TerrainTextures.compose()
	check(TerrainTextures.is_valid(composed), "Compose succeeds: " + str(composed.get("error", "")))
	check(composed.has("grass_1.png"), "Contains grass_1.png")
	check(composed.has("grass_2.png"), "Contains grass_2.png")
	check(composed.has("grass_3.png"), "Contains grass_3.png")

	var atlas_img := Image.new()
	atlas_img.load_png_from_buffer(composed["grass-source-atlas.png"])
	check(atlas_img.get_width() == 1024 and atlas_img.get_height() == 1024, "Atlas is 1024x1024")

	var g2_region := atlas_img.get_region(Rect2i(0, 640, 256, 256))
	var g2_non_blank := false
	for y in range(0, 256, 16):
		for x in range(0, 256, 16):
			if g2_region.get_pixel(x, y).a > 0.0:
				g2_non_blank = true
				break
		if g2_non_blank:
			break
	check(g2_non_blank, "Grass 2 region at (0, 640) has non-blank pixel data")

	var g3_region := atlas_img.get_region(Rect2i(256, 640, 256, 256))
	var g3_non_blank := false
	for y in range(0, 256, 16):
		for x in range(0, 256, 16):
			if g3_region.get_pixel(x, y).a > 0.0:
				g3_non_blank = true
				break
		if g3_non_blank:
			break
	check(g3_non_blank, "Grass 3 region at (256, 640) has non-blank pixel data")

	# 3. TerrainModel Stamping with different grass types & colors
	var model := TerrainModel.new()
	model.new_map(768, 512)

	# Paint with Grass 2 + custom tint #FF0000
	var brush_g2 := {
		"mode": "grass",
		"radius": 32.0,
		"square": true,
		"grass": 2,
		"grass_type": 2,
		"custom_grass_color": true,
		"grass_color": Color(1.0, 0.0, 0.0, 1.0)
	}
	model.begin_stroke("grass")
	model.paint_segment(Vector2(100, 100), Vector2(100, 100), brush_g2, 0)
	model.end_stroke()

	var p_idx := 25 * (model.nx + 1) + 25
	check(model.data.grassTint[p_idx] == 2, "Center stamped with Grass 2 (g_tint == 2)")
	var col_bytes: PackedByteArray = model.data.grassColor
	check(col_bytes[p_idx * 4 + 3] == 255, "Custom tint alpha is 255 (active)")
	check(col_bytes[p_idx * 4] == 255 and col_bytes[p_idx * 4 + 1] == 0, "Custom tint red channel is 255")

	# Paint with Grass 3 + original color (custom_grass_color = false)
	var brush_g3 := {
		"mode": "grass",
		"radius": 32.0,
		"square": true,
		"grass": 3,
		"grass_type": 3,
		"custom_grass_color": false,
		"grass_color": Color(0, 0, 0, 0)
	}
	model.begin_stroke("grass")
	model.paint_segment(Vector2(250, 100), Vector2(250, 100), brush_g3, 0)
	model.end_stroke()

	var p3_idx := 25 * (model.nx + 1) + 62
	check(model.data.grassTint[p3_idx] == 3, "Center stamped with Grass 3 (g_tint == 3)")
	check(col_bytes[p3_idx * 4 + 3] == 0, "Màu gốc (no tint) has custom alpha == 0")

	# 4. Map Editor UI integration & Dialog flow
	var app := Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()

	# Select grass tool
	app._select_tool("grass")
	check(app.brush.mode == "grass", "Editor selected grass tool")
	check(app.material_button.visible, "Material button is visible for grass tool")

	# Open material popup
	app._material_popup()
	await process_frame
	check(app.popup.visible, "Material popup opened")

	# Verify grid children inside popup
	var grid_nodes: Array = app.popup.find_children("*", "GridContainer", true, false)
	check(not grid_nodes.is_empty(), "Popup contains GridContainer")
	var grid: GridContainer = grid_nodes[0] if not grid_nodes.is_empty() else null
	check(grid != null, "GridContainer is not null")

	var buttons: Array = grid.get_children()
	# Button 0 is Color Picker, followed by Grass 1, Grass 2, Grass 3
	check(buttons.size() >= 4, "Grid has color picker button + >= 3 grass types")

	# Click Grass 2 button
	var btn_g2: Button = buttons[2]
	btn_g2.pressed.emit()
	await process_frame

	check(int(app.brush.grass) == 2, "Selecting Grass 2 updates brush.grass = 2")
	check(int(app.brush.grass_type) == 2, "Selecting Grass 2 updates brush.grass_type = 2")
	check(app.caption.text.contains("Cỏ 2"), "Caption reflects 'Cỏ 2': " + app.caption.text)

	# Click Grass 3 button
	var btn_g3: Button = buttons[3]
	btn_g3.pressed.emit()
	await process_frame

	check(int(app.brush.grass) == 3, "Selecting Grass 3 updates brush.grass = 3")
	check(int(app.brush.grass_type) == 3, "Selecting Grass 3 updates brush.grass_type = 3")
	check(app.caption.text.contains("Cỏ 3"), "Caption reflects 'Cỏ 3': " + app.caption.text)

	# Open color popup through button 0
	app._material_popup()
	await process_frame
	var cur_grids: Array = app.popup.find_children("*", "GridContainer", true, false)
	var btn_col: Button = cur_grids[0].get_children()[0]
	btn_col.pressed.emit()
	await process_frame

	# Popup should REMAIN OPEN (not closed by keep_open fix)
	check(app.popup.visible, "Color picker popup remains open after clicking Color button")

	# Find 'Màu gốc' button in color popup
	var orig_btn: Button = null
	for b in app.popup.find_children("*", "Button", true, false):
		if b.text == "Màu gốc":
			orig_btn = b
			break
	check(orig_btn != null, "Found 'Màu gốc' button in color popup")

	orig_btn.pressed.emit()
	await process_frame

	check(app.brush.custom_grass_color == false, "Clicking 'Màu gốc' sets brush.custom_grass_color = false")
	check(app.caption.text.contains("Màu gốc"), "Caption reflects '(Màu gốc)': " + app.caption.text)

	app.queue_free()
	await process_frame

	print("--- Grass Types and Color Checks Finished ---")
	print("Passed: %d, Failed: %d" % [passed, failed])
	if failed > 0:
		quit(1)
	else:
		quit(0)

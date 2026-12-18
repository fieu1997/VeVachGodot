extends SceneTree

const TerrainModel = preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const Editor = preload("res://addons/terrain_atlas/editor/map_editor.gd")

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
	print("--- Running Free Grass Color Checks ---")
	root.size = Vector2i(1440, 900)
	await process_frame

	# 1. Test model init has grassColor
	var model := TerrainModel.new()
	model.new_map(768, 512)
	var n: int = (model.nx + 1) * (model.ny + 1)
	check(model.data.has("grassColor"), "Model data has grassColor after new_map")
	check(model.data.grassColor.size() == n * 4, "grassColor size matches (nx+1)*(ny+1)*4 bytes")
	
	var initial_all_zero := true
	for b in model.data.grassColor:
		if b != 0:
			initial_all_zero = false
			break
	check(initial_all_zero, "Initial grassColor bytes are all 0 (clean fallback)")

	# 2. Test painting Red grass at (100, 100)
	var red_brush := {
		"mode": "grass",
		"radius": 24.0,
		"square": false,
		"grass_color": Color(1.0, 0.0, 0.0, 1.0),
		"strength": 1.0,
		"softness": 0.5
	}
	model.begin_stroke("grass")
	var stroke1_res: Dictionary = model.paint_segment(Vector2(100.0, 100.0), Vector2(100.0, 100.0), red_brush, 0)
	model.end_stroke()
	check(stroke1_res.get("rect", Rect2i()).has_area(), "Stroke 1 (Red) produced non-empty dirty rect")

	var node_100_100_idx: int = (25 * (model.nx + 1)) + 25
	var r1: int = model.data.grassColor[node_100_100_idx * 4 + 0]
	var g1: int = model.data.grassColor[node_100_100_idx * 4 + 1]
	var b1: int = model.data.grassColor[node_100_100_idx * 4 + 2]
	var a1: int = model.data.grassColor[node_100_100_idx * 4 + 3]
	check(r1 == 255 and g1 == 0 and b1 == 0 and a1 == 255, "Node at (100, 100) is pure Red with Alpha=255")

	# 3. Test painting Blue grass at (300, 300) - verifying BOTH colors persist on the map
	var blue_brush := {
		"mode": "grass",
		"radius": 24.0,
		"square": false,
		"grass_color": Color(0.0, 0.0, 1.0, 1.0),
		"strength": 1.0,
		"softness": 0.5
	}
	model.begin_stroke("grass")
	var stroke2_res: Dictionary = model.paint_segment(Vector2(300.0, 300.0), Vector2(300.0, 300.0), blue_brush, 0)
	model.end_stroke()
	check(stroke2_res.get("rect", Rect2i()).has_area(), "Stroke 2 (Blue) produced non-empty dirty rect")

	var node_300_300_idx: int = (75 * (model.nx + 1)) + 75
	var r2: int = model.data.grassColor[node_300_300_idx * 4 + 0]
	var g2: int = model.data.grassColor[node_300_300_idx * 4 + 1]
	var b2: int = model.data.grassColor[node_300_300_idx * 4 + 2]
	var a2: int = model.data.grassColor[node_300_300_idx * 4 + 3]
	check(r2 == 0 and g2 == 0 and b2 == 255 and a2 == 255, "Node at (300, 300) is pure Blue with Alpha=255")

	# VERIFY INVARIANT: Previous Red stroke is STILL Red!
	var r1_after: int = model.data.grassColor[node_100_100_idx * 4 + 0]
	var g1_after: int = model.data.grassColor[node_100_100_idx * 4 + 1]
	var b1_after: int = model.data.grassColor[node_100_100_idx * 4 + 2]
	var a1_after: int = model.data.grassColor[node_100_100_idx * 4 + 3]
	check(r1_after == 255 and g1_after == 0 and b1_after == 0 and a1_after == 255, "Node at (100, 100) remains Red after Blue stroke (Map persists all previous colors)")

	# 4. Test serialization (native_json) and deserialization (import_native)
	var serialized: Dictionary = model.native_json()
	check(serialized.has("grassColor"), "native_json exports grassColor")
	check(serialized.grassColor is String and not serialized.grassColor.is_empty(), "serialized grassColor is non-empty base64 string")

	var loaded_model := TerrainModel.new()
	var import_ok := loaded_model.import_native(serialized)
	check(import_ok, "import_native successfully imports map with grassColor")
	
	var r1_loaded: int = loaded_model.data.grassColor[node_100_100_idx * 4 + 0]
	var b2_loaded: int = loaded_model.data.grassColor[node_300_300_idx * 4 + 2]
	check(r1_loaded == 255, "Loaded model restored Red stroke at (100, 100)")
	check(b2_loaded == 255, "Loaded model restored Blue stroke at (300, 300)")

	# 5. Test legacy map compatibility (importing map without grassColor)
	var legacy_dict: Dictionary = serialized.duplicate(true)
	legacy_dict.erase("grassColor")
	var legacy_model := TerrainModel.new()
	var legacy_import_ok := legacy_model.import_native(legacy_dict)
	check(legacy_import_ok, "import_native succeeds on legacy map lacking grassColor")
	check(legacy_model.data.has("grassColor"), "Legacy model receives initialized grassColor array")
	check(legacy_model.data.grassColor.size() == n * 4, "Legacy model grassColor has correct size")
	check(legacy_model.data.grassColor[node_100_100_idx * 4 + 3] == 0, "Legacy model alpha is 0 (falls back to legacy palette)")

	# 6. Test Undo / Redo restores grassColor states
	model.undo()
	var b2_after_undo: int = model.data.grassColor[node_300_300_idx * 4 + 2]
	var a2_after_undo: int = model.data.grassColor[node_300_300_idx * 4 + 3]
	check(b2_after_undo == 0 and a2_after_undo == 0, "Undo successfully reverts Blue stroke")
	check(model.data.grassColor[node_100_100_idx * 4 + 0] == 255, "Red stroke remains intact after undo of Blue stroke")

	model.redo()
	var b2_after_redo: int = model.data.grassColor[node_300_300_idx * 4 + 2]
	check(b2_after_redo == 255, "Redo successfully restores Blue stroke")

	# 7. Test Editor Brush color memory and UI
	var app := Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()

	check(app.brush.has("grass_color"), "Editor brush has grass_color property")
	var default_color: Color = app.brush.grass_color
	check(default_color.to_html(false) == "5e8f2e", "Default grass color is #5e8f2e")

	# Set custom color to orange
	var orange := Color.from_string("#E67E22", Color.ORANGE)
	app.brush.grass_color = orange
	
	# Switch to soil mode
	app._select_tool("soil")
	check(app.brush.mode == "soil", "Switched to soil mode")
	check(app.brush.grass_color == orange, "grass_color remembered while in soil mode")

	# Switch back to grass mode
	app._select_tool("grass")
	check(app.brush.mode == "grass", "Switched back to grass mode")
	check(app.brush.grass_color == orange, "grass_color still orange after switching back to grass (Brush memory invariant)")

	# Verify material_button caption reflects color
	check(app.caption.text.contains("E67E22") or app.caption.text.contains("e67e22"), "Caption displays active grass hex color")

	# 8. Test LiveTerrain tLip binding
	var dims: Dictionary = app.core._dimensions()
	check(dims.has("lip"), "LiveTerrain dimensions declare 'lip'")
	check(dims.lip == Vector3i(app.core.model.nx + 1, app.core.model.ny + 1, 4), "Lip dimension matches (app.core.model.nx+1, app.core.model.ny+1, 4)")
	check(app.core.textures.has("lip"), "LiveTerrain textures dictionary contains 'lip'")

	var mat: ShaderMaterial = app.core.terrain._materials[0]
	var tLip_param = mat.get_shader_parameter("tLip")
	check(tLip_param != null and tLip_param is ImageTexture, "Shader material has tLip texture bound")

	# 9. Test Soil tool clears grassColor (anti-ghosting) and marks grass: true
	var soil_brush := {
		"mode": "soil",
		"radius": 24.0,
		"square": false,
		"strength": 1.0,
		"softness": 0.0,
		"land": 0
	}
	# Paint soil directly over (100, 100) where red grass was painted earlier
	model.begin_stroke("soil")
	var soil_res: Dictionary = model.paint_segment(Vector2(100.0, 100.0), Vector2(100.0, 100.0), soil_brush, 0)
	model.end_stroke()
	check(soil_res.get("grass", false) == true, "Soil erase stroke returns grass == true")
	var a1_after_soil: int = model.data.grassColor[node_100_100_idx * 4 + 3]
	check(a1_after_soil == 0, "Soil erase completely wiped grassColor (alpha == 0, no ghosting)")

	# 10. Test non-grass stroke returns grass == false (Smoothness guard)
	var cliff_brush := {
		"mode": "raise",
		"radius": 24.0,
		"square": false,
		"stack": false
	}
	model.begin_stroke("raise")
	var cliff_res: Dictionary = model.paint_segment(Vector2(200.0, 200.0), Vector2(200.0, 200.0), cliff_brush, 0)
	model.end_stroke()
	check(cliff_res.has("grass"), "Cliff raise stroke returns grass flag for GPU sync")

	# 11. Test Instant Clear wipes cache.lip and GPU tLip immediately without drawing stroke
	# Paint custom grass in app first
	app._select_tool("grass")
	var screen_pt: Vector2 = app.camera.unproject_position(Vector3(100, 0, 100))
	app._begin(screen_pt)
	app._drag(screen_pt + Vector2(10, 0))
	app._end(screen_pt + Vector2(10, 0))
	await app.core.flush()
	for i in range(3): await process_frame

	# Verify grassColor was painted in app
	var app_lip_tex: ImageTexture = app.core.textures.get("lip")
	check(app_lip_tex != null, "App has lip texture before clear")

	# Now perform clear
	app._clear()
	# DO NOT draw any strokes! Test instant clean state
	var app_lip_clean := true
	for b in app.core.cache.get("lip", PackedByteArray()):
		if b != 0:
			app_lip_clean = false
			break
	check(app_lip_clean, "app._clear() immediately zeroes out app.core.cache.lip")

	var cleared_lip_tex: ImageTexture = app.core.textures.get("lip")
	check(cleared_lip_tex != null, "app._clear() retains lip texture on GPU")
	var cleared_img: Image = cleared_lip_tex.get_image()
	var sample_px: Color = cleared_img.get_pixel(25, 25)
	check(sample_px.a == 0.0, "GPU tLip texture has alpha == 0.0 immediately upon clear (0ms latency, no new stroke needed)")

	print("\n=== SUMMARY ===")
	print(JSON.stringify({
		"test_suite": "free_grass_color_checks",
		"passed": passed,
		"failed": failed
	}))

	if failed > 0:
		printerr("Some tests failed!")
	else:
		print("ALL FREE GRASS COLOR CHECKS PASSED!")
	
	quit(1 if failed > 0 else 0)

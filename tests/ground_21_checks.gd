extends SceneTree

const TerrainTextures = preload("res://addons/terrain_atlas/terrain_textures.gd")
const TerrainModel = preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const TerrainBuilder = preload("res://addons/terrain_atlas/editor/terrain_builder.gd")
const MapEditor = preload("res://addons/terrain_atlas/editor/map_editor.gd")

var passed := 0
var failed := 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
		print("PASS: ", message)
	else:
		failed += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	print("\n=== Running Ground 21 & Unlimited Dynamic Assets Checks ===")
	root.size = Vector2i(1440, 900)
	await process_frame

	TerrainTextures.root = "res://assets/terrain"
	TerrainTextures.clear_cache()
	var cat := TerrainTextures.catalog("res://assets/terrain")
	check(TerrainTextures.is_valid(cat), "Catalog is valid")
	var g_count := TerrainTextures.ground_count()
	print("Detected total ground tiles in catalog: ", g_count)
	check(g_count >= 22, "Catalog includes ground tile 21 (total count >= 22)")

	# 1. Test Ground 21 with Soil tool on Model
	var model := TerrainModel.new()
	model.new_map(768, 512)

	var brush_soil_21 := {
		"mode": "soil",
		"radius": 32.0,
		"square": true,
		"land": 21,
		"strength": 1.0
	}
	model.begin_stroke("soil")
	var res_soil := model.paint_segment(Vector2(128, 128), Vector2(128, 128), brush_soil_21, 0)
	model.end_stroke()

	check(res_soil.land == true, "Soil stroke with Ground 21 flagged land == true")
	var center_idx: int = 32 * (model.nx + 1) + 32
	var mat_at_center: int = model.data.groundMaterial[center_idx]
	check(mat_at_center == 21, "Center ground material is 21 (NOT clamped to 20): %d" % mat_at_center)

	# Verify groundBlend buffer is safe (no out-of-bounds corruption for vertex slices)
	check(model.data.groundBlend.size() == (model.nx + 1) * (model.ny + 1) * 21, "groundBlend buffer size matches v8 format")
	var i21 := center_idx * 21
	var blend_sum := 0
	for j in range(21):
		blend_sum += model.data.groundBlend[i21 + j]
	check(blend_sum == 0, "All 21 blend weights for material 21 are 0 (pure dynamic material slot)")

	# 2. Test Ground 21 baking via LiveTerrain & TerrainBuilder
	var app := MapEditor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()

	app.core.model = model
	app.core._resize_cache()
	app.core.request(res_soil)
	await app.core.flush()

	check(app.core.cache.has("tops"), "LiveTerrain cache has baked 'tops' ground texture")
	var tops_bank: PackedByteArray = app.core.cache.tops
	check(tops_bank.size() > 0, "Baked tops buffer has valid size: %d" % tops_bank.size())

	# 3. Test Ground 21 as Cliff Top Surface
	var brush_top_21 := {
		"mode": "cliff",
		"radius": 32.0,
		"square": true,
		"level": 1,
		"wall": 1,
		"top": 32, # 11 + 21 = 32 (surface for Ground 21+)
		"custom_grass_color": false
	}
	model.begin_stroke("cliff")
	var res_cliff := model.paint_segment(Vector2(256, 256), Vector2(256, 256), brush_top_21, 0)
	model.end_stroke()
	app.core.request(res_cliff)
	await app.core.flush()

	var cliff_center_idx: int = 64 * (model.nx + 1) + 64
	var surf_at_center: int = model.data.surface[cliff_center_idx]
	check(surf_at_center == 32, "Cliff top surface is 32 for Ground 21: %d" % surf_at_center)
	check(not TerrainBuilder.is_grass(32), "TerrainBuilder.is_grass(32) is FALSE (Ground 21 is not grass)")
	var ct_32: int = TerrainBuilder.cap_type(32)
	check(ct_32 == 37, "TerrainBuilder.cap_type(32) is 37 (16 + 21, maps to landColor(..., 21)): %d" % ct_32)

	# 4. Test Grass 4 surface separation (surface 26)
	check(TerrainBuilder.is_grass(26), "TerrainBuilder.is_grass(26) is TRUE (Grass 4 is grass)")
	var ct_26: int = TerrainBuilder.cap_type(26)
	check(ct_26 == 80, "TerrainBuilder.cap_type(26) is 80 (Grass 4 cap type in safe 80..85 range): %d" % ct_26)

	# 5. Test MapEditor UI integration for Ground 21

	# Select top tool
	app._select_tool("top")
	# Set brush.top = 32 (Ground 21)
	app.brush.top = 32
	app.brush.land = 21
	app._update_caption()
	check(app.caption.text.contains("Gạch") or app.caption.text.contains("Đất") or app.caption.text.contains("21"),
		"Editor caption displays Ground 21 correctly: " + app.caption.text)

	# Select soil tool
	app._select_tool("soil")
	app.brush.land = 21
	app._update_caption()
	check(app.caption.text.contains("21") or app.caption.text.contains("Gạch"),
		"Editor caption for soil tool displays Ground 21: " + app.caption.text)

	# 6. Test Atlas Origin wrap for id > 35
	var orig_21 := TerrainTextures.ground_padded_origin(21)
	check(orig_21.x >= 0 and orig_21.x + 98 <= 1024, "Ground 21 padded origin fits in 1024 width: %s" % str(orig_21))
	check(orig_21.y >= 0 and orig_21.y + 98 <= 512, "Ground 21 padded origin fits in 512 height: %s" % str(orig_21))

	var orig_35 := TerrainTextures.ground_padded_origin(35)
	check(orig_35.x >= 0 and orig_35.x + 98 <= 1024 and orig_35.y + 98 <= 512, "Ground 35 padded origin fits in header: %s" % str(orig_35))

	var orig_36 := TerrainTextures.ground_padded_origin(36)
	check(orig_36 == TerrainTextures.ground_padded_origin(1), "Ground 36 gracefully wraps to slot 1: %s" % str(orig_36))

	app.queue_free()
	await process_frame

	print("\n=== Ground 21 & Unlimited Assets Checks Finished ===")
	print("Passed: %d, Failed: %d" % [passed, failed])
	if failed > 0:
		quit(1)
	else:
		quit(0)

extends SceneTree

const TerrainTextures = preload("res://addons/terrain_atlas/terrain_textures.gd")
const Editor = preload("res://addons/terrain_atlas/editor/map_editor.gd")
const TerrainModel = preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const TEST_DIR := "user://natural_test"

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

func copy_dir_recursive(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for fname in DirAccess.get_files_at(from):
		if fname.ends_with(".png") or fname.ends_with(".json"):
			var content := FileAccess.get_file_as_bytes(from.path_join(fname))
			var out := FileAccess.open(to.path_join(fname), FileAccess.WRITE)
			out.store_buffer(content)
			out.close()
	for dname in DirAccess.get_directories_at(from):
		copy_dir_recursive(from.path_join(dname), to.path_join(dname))

func remove_dir_recursive(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for fname in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(fname))
	for dname in DirAccess.get_directories_at(path):
		remove_dir_recursive(path.path_join(dname))
	DirAccess.remove_absolute(path)

func run() -> void:
	print("--- Running Natural Numbered Terrain Assets Checks ---")
	root.size = Vector2i(1440, 900)
	await process_frame

	# 1. Shipped assets natural sorting and catalog validation
	TerrainTextures.root = "res://assets/terrain"
	TerrainTextures.clear_cache()
	var g_ids := TerrainTextures.ground_ids()
	check(g_ids.size() >= 21, "Shipped ground IDs count is at least 21")
	var is_sorted_ground := true
	for i in range(g_ids.size()):
		if g_ids[i] != i:
			is_sorted_ground = false
			break
	check(is_sorted_ground, "Ground IDs are in exact natural order [0, 1, 2 ... N]")

	var w_ids := TerrainTextures.wall_ids()
	check(w_ids.size() >= 3, "Shipped wall IDs count is at least 3")
	check(w_ids.slice(0, 3) == [1, 2, 3], "Wall IDs start with [1, 2, 3]")

	var grass_ids := TerrainTextures.grass_type_ids()
	check(grass_ids == [1, 2, 3], "Shipped grass type IDs has 3 types: [1, 2, 3]")

	# 2. Dynamic +n zero-code filesystem addition
	remove_dir_recursive(TEST_DIR)
	copy_dir_recursive("res://assets/terrain", TEST_DIR)

	# Add ground/21.png (96x96 green tile)
	var tile21 := Image.create_empty(96, 96, false, Image.FORMAT_RGBA8)
	tile21.fill(Color(0.2, 0.8, 0.2, 1.0))
	tile21.save_png(TEST_DIR.path_join("ground/21.png"))

	# Add wall/4.png (256x256 purple tile)
	var wall4 := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	wall4.fill(Color(0.7, 0.2, 0.8, 1.0))
	wall4.save_png(TEST_DIR.path_join("wall/4.png"))

	# Add grass/4.png (256x256 yellow tile)
	var grass4 := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	grass4.fill(Color(0.9, 0.8, 0.1, 1.0))
	grass4.save_png(TEST_DIR.path_join("grass/4.png"))

	# Reload TerrainTextures with TEST_DIR
	TerrainTextures.root = TEST_DIR
	TerrainTextures.clear_cache()

	var new_g_ids := TerrainTextures.ground_ids()
	check(new_g_ids.size() == 22, "Ground dynamically auto-scanned to 22 tiles (0..21)")
	check(new_g_ids[21] == 21, "New ground tile 21 is appended at index 21")
	check(TerrainTextures.names("ground")[21] == "Đất 21", "Auto-generated name for tile 21 is 'Đất 21'")

	var new_w_ids := TerrainTextures.wall_ids()
	check(new_w_ids.size() == 4, "Wall dynamically auto-scanned to 4 walls (1..4)")
	check(new_w_ids[3] == 4, "New wall 4 is appended at index 3")
	check(TerrainTextures.names("wall")[4] == "Vách 4", "Auto-generated name for wall 4 is 'Vách 4'")

	var new_grass_ids := TerrainTextures.grass_type_ids()
	check(new_grass_ids.size() == 4, "Grass dynamically auto-scanned to 4 types (1..4)")
	check(new_grass_ids == [1, 2, 3, 4], "Grass types sorted [1, 2, 3, 4]")
	check(TerrainTextures.names("grass_types")[4] == "Cỏ 4", "Auto-generated name for grass 4 is 'Cỏ 4'")

	# 3. Dynamic composition
	var composed := TerrainTextures.compose()
	check(TerrainTextures.is_valid(composed), "Compose succeeds with +n ground, wall, and grass types: " + str(composed.get("error", "")))
	check(composed.has("wall_4.png"), "Composed materials dictionary contains wall_4.png")
	check(composed.has("grass_4.png"), "Composed materials dictionary contains grass_4.png")
	check(composed.has("tops_header") and composed.tops_header.size() == 1024 * 512 * 4, "tops_header generated with valid 1024x512 RGBA8 size")

	var offset21 := TerrainTextures.ground_offset(21)
	check(offset21.x >= 0 and offset21.y >= 0, "Ground offset for tile 21 is valid: " + str(offset21))

	# 4. Map Editor integration with dynamic assets
	var app := Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()

	check(app.core.external_materials, "Editor loads external materials from dynamic folder")
	check(app.core.source_files.has("wall_4.png"), "Editor core.source_files has wall_4.png")
	check(app.core.source_files.has("grass_2.png"), "Editor core.source_files has grass_2.png")

	var swatch_g21: Texture2D = app._swatch(21, "land")
	check(swatch_g21 != null, "Swatch for ground 21 successfully created")

	var swatch_w4: Texture2D = app._swatch(4, "wall")
	check(swatch_w4 != null, "Swatch for wall 4 successfully created")

	var swatch_grass2: Texture2D = app._swatch(2, "grass_type")
	check(swatch_grass2 != null, "Swatch for grass 2 successfully created")

	# Test soil popup lists 22 entries
	app.brush.mode = "soil"
	check(TerrainTextures.ground_ids().size() == 22, "Soil popup has 22 items")

	# Test wall popup lists 4 entries
	app.brush.mode = "wall"
	check(TerrainTextures.wall_ids().size() == 4, "Wall popup has 4 items")

	# Test grass mode with 4 grass types
	app.brush.mode = "grass"
	check(TerrainTextures.grass_type_ids().size() == 4, "Grass mode recognizes 4 grass types")

	# Clean up
	app.queue_free()
	await process_frame
	remove_dir_recursive(TEST_DIR)
	TerrainTextures.root = "res://assets/terrain"
	TerrainTextures.clear_cache()

	print("NATURAL TERRAIN ASSETS CHECKS: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

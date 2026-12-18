extends SceneTree

const TerrainTextures = preload("res://addons/terrain_atlas/terrain_textures.gd")
const LiveTerrain = preload("res://addons/terrain_atlas/editor/live_terrain.gd")
const Model = preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const Builder = preload("res://addons/terrain_atlas/editor/terrain_builder.gd")
const Editor = preload("res://addons/terrain_atlas/editor/map_editor.gd")

var passed := 0
var failed := 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
		print("PASS: ", message)
	else:
		failed += 1
		print("FAIL: ", message)

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	print("\n--- Running Dynamic Wall and Auto-Resize Checks ---")
	
	# 1. Test Auto-Resize for Ground 22+ and Grass 4+ with non-standard dimensions
	var temp_dir := "user://dynamic_auto_resize_test"
	if DirAccess.dir_exists_absolute(temp_dir):
		var dir := DirAccess.open(temp_dir)
		for sub in ["ground", "wall", "grass"]:
			if dir.dir_exists(sub):
				var sdir := DirAccess.open(temp_dir.path_join(sub))
				for f in sdir.get_files():
					sdir.remove(f)
				dir.remove(sub)
		for f in dir.get_files():
			dir.remove(f)
		DirAccess.remove_absolute(temp_dir)
	
	DirAccess.make_dir_recursive_absolute(temp_dir.path_join("ground"))
	DirAccess.make_dir_recursive_absolute(temp_dir.path_join("wall"))
	DirAccess.make_dir_recursive_absolute(temp_dir.path_join("grass"))
	
	# Copy core files
	var orig_cat := FileAccess.get_file_as_string("res://assets/terrain/terrain_catalog.json")
	var fa := FileAccess.open(temp_dir.path_join("terrain_catalog.json"), FileAccess.WRITE)
	fa.store_string(orig_cat)
	fa.close()
	
	# Create arbitrary size image for ground 22: (312, 195)
	var odd_ground := Image.create_empty(312, 195, false, Image.FORMAT_RGBA8)
	odd_ground.fill(Color(0.8, 0.4, 0.2, 1.0))
	odd_ground.save_png(temp_dir.path_join("ground/22.png"))
	
	# Create arbitrary size image for grass 4: (180, 290)
	var odd_grass := Image.create_empty(180, 290, false, Image.FORMAT_RGBA8)
	odd_grass.fill(Color(0.2, 0.7, 0.3, 1.0))
	odd_grass.save_png(temp_dir.path_join("grass/4.png"))
	
	# Create wall 4 with dimensions (237, 170)
	var wall4_img := Image.create_empty(237, 170, false, Image.FORMAT_RGBA8)
	wall4_img.fill(Color(0.5, 0.5, 0.6, 1.0))
	wall4_img.save_png(temp_dir.path_join("wall/4.png"))
	
	# Copy remaining needed textures from default root
	for f in DirAccess.get_files_at("res://assets/terrain/ground"):
		if not f.ends_with(".import") and not FileAccess.file_exists(temp_dir.path_join("ground").path_join(f)):
			var bytes := FileAccess.get_file_as_bytes("res://assets/terrain/ground/" + f)
			var out_f := FileAccess.open(temp_dir.path_join("ground").path_join(f), FileAccess.WRITE)
			out_f.store_buffer(bytes)
			out_f.close()
	for f in DirAccess.get_files_at("res://assets/terrain/wall"):
		if not f.ends_with(".import") and not FileAccess.file_exists(temp_dir.path_join("wall").path_join(f)):
			var bytes := FileAccess.get_file_as_bytes("res://assets/terrain/wall/" + f)
			var out_f := FileAccess.open(temp_dir.path_join("wall").path_join(f), FileAccess.WRITE)
			out_f.store_buffer(bytes)
			out_f.close()
	for f in DirAccess.get_files_at("res://assets/terrain/grass"):
		if not f.ends_with(".import") and not FileAccess.file_exists(temp_dir.path_join("grass").path_join(f)):
			var bytes := FileAccess.get_file_as_bytes("res://assets/terrain/grass/" + f)
			var out_f := FileAccess.open(temp_dir.path_join("grass").path_join(f), FileAccess.WRITE)
			out_f.store_buffer(bytes)
			out_f.close()
	DirAccess.make_dir_recursive_absolute(temp_dir.path_join("ground/special"))
	for f in DirAccess.get_files_at("res://assets/terrain/ground/special"):
		if not f.ends_with(".import"):
			var bytes := FileAccess.get_file_as_bytes("res://assets/terrain/ground/special/" + f)
			var out_f := FileAccess.open(temp_dir.path_join("ground/special").path_join(f), FileAccess.WRITE)
			out_f.store_buffer(bytes)
			out_f.close()
	DirAccess.make_dir_recursive_absolute(temp_dir.path_join("water"))
	for f in DirAccess.get_files_at("res://assets/terrain/water"):
		if not f.ends_with(".import"):
			var bytes := FileAccess.get_file_as_bytes("res://assets/terrain/water/" + f)
			var out_f := FileAccess.open(temp_dir.path_join("water").path_join(f), FileAccess.WRITE)
			out_f.store_buffer(bytes)
			out_f.close()

	TerrainTextures.root = temp_dir
	TerrainTextures.clear_cache()
	
	var cat := TerrainTextures.catalog()
	check(TerrainTextures.is_valid(cat), "Catalog loads successfully with dynamic assets")
	check(cat.ground.size() >= 22, "Catalog lists ground tiles including 22")
	check(cat.wall.size() >= 4, "Catalog lists wall tiles including 4")
	check(cat.grass.types.size() >= 4, "Catalog lists grass types including 4")
	
	var composed := TerrainTextures.compose()
	check(TerrainTextures.is_valid(composed), "Compose succeeds without size errors: " + str(composed.get("error", "")))
	check(composed.has("wall_4.png"), "Composed files contains wall_4.png")
	check(composed.has("grass-source-atlas.png"), "Composed files contains grass-source-atlas.png")
	check(composed.has("tops_header"), "Composed files contains tops_header")
	
	# 2. Test Editor with Wall 4 and dynamic assets
	var app := Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()
	
	check(app.core.external_materials, "Editor loads external materials successfully")
	check(app.core.atlas_textures.has("tWall4"), "Editor atlas_textures has 'tWall4'")
	var twall4: Texture2D = app.core.atlas_textures.get("tWall4")
	check(twall4 != null, "tWall4 is not null in editor")
	check(twall4.get_width() == 237 and twall4.get_height() == 170, "tWall4 texture has dimensions 237x170")
	
	# Apply a stroke with wall 4
	var brush_cliff := {
		"mode": "cliff",
		"radius": 40.0,
		"square": true,
		"level": 1,
		"wall": 4,
		"top": 1,
		"custom_grass_color": false
	}
	app.core.model.begin_stroke()
	var res_cliff: Dictionary = app.core.model.paint_segment(Vector2(128, 128), Vector2(128, 128), brush_cliff, 0)
	app.core.model.end_stroke()
	
	var center_idx: int = 32 * (int(app.core.model.nx) + 1) + 32
	check(app.core.model.data.height[center_idx] == 1, "Center height is level 1")
	check(app.core.model.data.material[center_idx] == 4, "Center material is Wall 4")
	
	app.core.request(res_cliff)
	await app.core.flush()
	
	# Verify chunk mesh has vType == 70.0 for Wall 4
	var found_wall4_vertex := false
	for key in app.core.chunk_data:
		var cd = app.core.chunk_data[key]
		var vals: PackedFloat32Array = Builder.unpack_mesh_arrays(cd) if cd is Array else cd
		for i in range(vals.size() / 10):
			var vtype := vals[i * 10 + 5]
			if is_equal_approx(vtype, 70.0):
				found_wall4_vertex = true
				break
		if found_wall4_vertex:
			break
	check(found_wall4_vertex, "Cliff wall mesh has vertex with vType == 70.0 (Wall 4 mapped out of grassCap)")
	
	# Test reload materials
	app._reload_materials()
	await process_frame
	await app.core.flush()
	check(app.core.external_materials, "Editor reloads materials cleanly via _reload_materials()")
	
	app.queue_free()
	await process_frame
	
	# Restore default root
	TerrainTextures.root = TerrainTextures.DEFAULT_ROOT
	TerrainTextures.clear_cache()
	
	print("--- Dynamic Wall and Auto-Resize Checks Finished ---")
	print("Passed: %d, Failed: %d\n" % [passed, failed])
	quit(0 if failed == 0 else 1)

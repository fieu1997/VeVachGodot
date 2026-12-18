extends SceneTree

const Editor = preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Village = preload("res://addons/terrain_atlas/village.gd")
const Terrain = preload("res://addons/terrain_atlas/terrain.gd")
const Model = preload("res://addons/terrain_atlas/editor/terrain_model.gd")

var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("STARTUP_FPS CHECK FAIL: " + message)

func _clear_bundle_cache() -> void:
	var cache_dir := ProjectSettings.globalize_path("user://bundle_cache")
	if not DirAccess.dir_exists_absolute(cache_dir):
		return
	for fname in DirAccess.get_files_at(cache_dir):
		DirAccess.remove_absolute(cache_dir.path_join(fname))

func _count_named_descendants(node: Node, target_name: String) -> int:
	if node == null:
		return 0
	var total := 1 if node.name == target_name else 0
	for child in node.get_children():
		total += _count_named_descendants(child, target_name)
	return total

func _measure_stroke_120hz(app: Node3D, tool_name: String, world_pt: Vector2, steps: int = 20) -> Dictionary:
	var frame_times := PackedFloat64Array()
	var dt := 1.0 / 120.0
	var scr0: Vector2 = app.camera.unproject_position(Vector3(world_pt.x, 0.0, world_pt.y))
	app._select_tool(tool_name)
	for n_proc in [app, app.village, app.village.terrain, app.core]:
		n_proc.set_process(false)
	var t0 := Time.get_ticks_usec()
	app._begin(scr0)
	app.village._process(dt)
	app.village.terrain._process(dt)
	app.core._process(dt)
	app._process(dt)
	frame_times.append((Time.get_ticks_usec() - t0) / 1000.0)
	for s in range(1, steps + 1):
		var cur_scr := scr0 + Vector2(float(s * 5), float((s % 4) * 3))
		var tf := Time.get_ticks_usec()
		app._drag(cur_scr)
		app.village._process(dt)
		app.village.terrain._process(dt)
		app.core._process(dt)
		app._process(dt)
		frame_times.append((Time.get_ticks_usec() - tf) / 1000.0)
		await process_frame
	var end_scr := scr0 + Vector2(float(steps * 5), 0.0)
	var te := Time.get_ticks_usec()
	app._end(end_scr)
	app.village._process(dt)
	app.village.terrain._process(dt)
	app.core._process(dt)
	app._process(dt)
	frame_times.append((Time.get_ticks_usec() - te) / 1000.0)
	var safety := 0
	while (app.core.task >= 0 or app.core.pending.rect.has_area()) and safety < 180:
		safety += 1
		await process_frame
		var tr := Time.get_ticks_usec()
		app.village._process(dt)
		app.village.terrain._process(dt)
		app.core._process(dt)
		app._process(dt)
		frame_times.append((Time.get_ticks_usec() - tr) / 1000.0)
	for n_proc in [app, app.village, app.village.terrain, app.core]:
		n_proc.set_process(true)
	var sorted_ft: Array[float] = []
	var sum_ms := 0.0
	for v in frame_times:
		sorted_ft.append(v)
		sum_ms += v
	sorted_ft.sort()
	var n := maxi(1, sorted_ft.size())
	return {
		"avg_ms": sum_ms / float(n),
		"p95_ms": sorted_ft[mini(n - 1, int(floor(float(n - 1) * 0.95)))],
	}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	root.size = Vector2i(1440, 900)
	await process_frame

	# 1. ProjectSettings & Engine uncapped FPS invariants
	check(int(ProjectSettings.get_setting("application/run/max_fps", -1)) == 0, "ProjectSettings max_fps is 0 (uncapped)")
	check(bool(ProjectSettings.get_setting("application/run/low_processor_mode", true)) == false, "ProjectSettings low_processor_mode is false")
	check(int(ProjectSettings.get_setting("display/window/vsync/vsync_mode", -1)) == 0, "ProjectSettings vsync_mode is 0 (VSYNC_DISABLED)")

	# 2. Cold startup benchmark & lazy initialization invariants
	_clear_bundle_cache()
	var t_cold0 := Time.get_ticks_usec()
	var app_cold := Editor.new()
	root.add_child(app_cold)
	var cold_ready_ms := (Time.get_ticks_usec() - t_cold0) / 1000.0
	check(app_cold.max_fps_enabled == true and Engine.max_fps == 0, "MapEditor enables uncapped max FPS on startup")
	check(DisplayServer.get_name() == "headless" or DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED, "Window VSync disabled when max FPS enabled")
	check(app_cold.fps_label != null and app_cold.fps_label.is_visible_in_tree(), "TopBar live FPS badge exists and is visible")
	check(app_cold.file_dialog == null, "Desktop FileDialog is lazy-allocated (null during startup)")
	check(app_cold.core._source_pngs_dirty == true, "Atlas PNG re-compression is deferred off the startup path")

	await process_frame
	await app_cold.core.flush()
	var cold_interactive_ms := (Time.get_ticks_usec() - t_cold0) / 1000.0
	check(app_cold.core.chunk_data.size() == 60, "Cold boot populates all 60 editable terrain chunks")
	check(cold_interactive_ms < 4500.0, "Cold interactive startup under 4500 ms (got %.2f ms)" % cold_interactive_ms)

	# Verify FPS mode toggle in runtime
	app_cold.set_max_fps_enabled(false)
	check(app_cold.max_fps_enabled == false and Engine.max_fps == 60, "Disabling max FPS caps Engine.max_fps at 60")
	app_cold.set_max_fps_enabled(true)
	check(app_cold.max_fps_enabled == true and Engine.max_fps == 0, "Re-enabling max FPS restores Engine.max_fps = 0")

	# Verify material swatches work directly from runtime_images without triggering PNG encode
	var wall_sw := app_cold._swatch(1, "wall")
	var grass_sw := app_cold._swatch(1, "grass_type")
	var water_sw := app_cold._swatch(3, "water")
	var bank_sw := app_cold._swatch(9, "bank")
	check(wall_sw != null and grass_sw != null and water_sw != null and bank_sw != null, "Material swatches build cleanly from pre-decoded runtime_images")
	check(app_cold.core._source_pngs_dirty == true, "Building UI swatches never triggers expensive PNG compression")

	var cold_native: Dictionary = app_cold.core.model.native_json()
	var cold_state: PackedByteArray = app_cold.core.cache.state.duplicate()
	var cold_tops: PackedByteArray = app_cold.core.cache.tops.duplicate()
	var cold_shore: PackedByteArray = app_cold.core.cache.shore.duplicate()
	var cold_water: PackedByteArray = app_cold.core.cache.water.duplicate()

	app_cold.queue_free()
	await process_frame
	await process_frame

	# 3. Warm binary-cached startup benchmark & bit-exact parity
	var t_warm0 := Time.get_ticks_usec()
	var app_warm := Editor.new()
	root.add_child(app_warm)
	var warm_ready_ms := (Time.get_ticks_usec() - t_warm0) / 1000.0
	check(app_warm.core.applied_revision >= 0 and app_warm.core.task == -1, "Warm binary cache applies terrain synchronously with zero worker wait")
	check(is_equal_approx(app_warm.core.last_job_ms, 0.0), "Warm binary cache bypasses background Builder job (0.0 ms)")
	await process_frame
	await app_warm.core.flush()
	var warm_interactive_ms := (Time.get_ticks_usec() - t_warm0) / 1000.0
	check(warm_interactive_ms < 2000.0 and warm_interactive_ms < cold_interactive_ms * 0.80, "Warm startup (%.2f ms) is significantly faster than cold startup (%.2f ms)" % [warm_interactive_ms, cold_interactive_ms])
	check(app_warm.core.chunk_data.size() == 60, "Warm boot restores all 60 editable terrain chunks")
	check(app_warm.status != null and app_warm.status.text.begins_with("Sẵn sàng"), "Warm boot sets ready status immediately")
	check(app_warm.core.model.native_json() == cold_native, "Warm cached model matches cold model bit-for-bit")
	check(app_warm.core.cache.state == cold_state, "Warm cached state texture matches cold bake bit-for-bit")
	check(app_warm.core.cache.tops == cold_tops, "Warm cached tops texture matches cold bake bit-for-bit")
	check(app_warm.core.cache.shore == cold_shore, "Warm cached shore SDF texture matches cold bake bit-for-bit")
	check(app_warm.core.cache.water == cold_water, "Warm cached water texture matches cold bake bit-for-bit")

	# 4. Zero wasted 3D physics colliders in Editor vs full colliders in standalone Village
	check(app_warm.village.editor_live_mode == true, "Editor enables Village.editor_live_mode")
	check(app_warm.village.terrain._scene.get_node_or_null("TerrainCollision") == null, "Editor skips building TerrainCollision ConcavePolygonShape3D")
	check(_count_named_descendants(app_warm.village.layers.Bridges, "DeckCollision") == 0, "Editor skips Bridge DeckCollision bodies")
	check(_count_named_descendants(app_warm.village.layers.Stairs, "StairRamp") == 0, "Editor skips StairRamp ConvexPolygonShape3D bodies")

	var game_village := Village.new()
	game_village.layout_path = "res://maps/village/layout.json"
	root.add_child(game_village)
	await process_frame
	check(game_village.editor_live_mode == false and game_village.decoration_collision == true, "Standalone gameplay Village keeps collision defaults")
	check(game_village.terrain._scene.get_node_or_null("TerrainCollision") != null, "Standalone gameplay Village builds TerrainCollision")
	check(_count_named_descendants(game_village.layers.Bridges, "DeckCollision") > 0, "Standalone gameplay Village builds Bridge DeckCollision")
	check(_count_named_descendants(game_village.layers.Stairs, "StairRamp") > 0, "Standalone gameplay Village builds StairRamp")
	game_village.queue_free()
	await process_frame

	# 5. Warm-boot editing, Undo/Redo, lazy PNG export, and corrupt-data rejection
	var pt := Vector2(1140, 620)
	var scr: Vector2 = app_warm.camera.unproject_position(Vector3(pt.x, 0, pt.y))
	app_warm._select_tool("raise")
	app_warm._begin(scr)
	app_warm._end(scr)
	await app_warm.core.flush()
	var pidx: int = int(pt.y / 4.0) * (app_warm.core.model.nx + 1) + int(pt.x / 4.0)
	check(app_warm.core.model.data.height[pidx] == 1, "Painting after warm-cached boot updates terrain height")
	app_warm._undo()
	await app_warm.core.flush()
	check(app_warm.core.model.data.height[pidx] == 0, "Undo after warm-cached boot restores height 0")
	app_warm._redo()
	await app_warm.core.flush()
	check(app_warm.core.model.data.height[pidx] == 1, "Redo after warm-cached boot restores height 1")

	var exp_zip := "user://warm-startup-export.zip"
	check(await app_warm.export_game(exp_zip) == OK, "export_game succeeds after warm-cached boot")
	check(app_warm.core._source_pngs_dirty == false, "export_game flushes lazy PNG source files on demand")
	var verify_terrain := Terrain.new()
	verify_terrain.bundle_path = exp_zip
	root.add_child(verify_terrain)
	await process_frame
	check(verify_terrain.last_error.is_empty() and verify_terrain.get_floor_level(pt) == 1, "Exported ZIP from warm-cached session loads cleanly in runtime Terrain")
	verify_terrain.queue_free()

	# Counterexample: corrupt blend sum & out-of-range height rejected atomically by fast import_native()
	var m_guard := Model.new()
	m_guard.new_map(64, 64)
	var snap_ok: Dictionary = m_guard.data.duplicate(true)
	var bad_h: Dictionary = m_guard.native_json()
	bad_h.height[0] = 256
	check(not m_guard.import_native(bad_h) and m_guard.data == snap_ok, "Fast import_native atomically rejects height=256")
	var bad_blend: Dictionary = m_guard.native_json()
	var raw_gb: PackedByteArray = m_guard.data.groundBlend.duplicate()
	raw_gb[0] = 200
	raw_gb[1] = 100
	bad_blend["groundBlend"] = Marshalls.raw_to_base64(raw_gb)
	check(not m_guard.import_native(bad_blend) and m_guard.data == snap_ok, "Fast import_native atomically rejects unnormalized groundBlend sum!=255")

	# 6. Active Painting Zero-FPS-Drop Invariants (non-blocking worker, selective dirty upload, O(1) layout snapshot, 120Hz frame budget)
	check(not app_warm.core.has_method("_sync_local_task"), "LiveTerrain eliminates synchronous main-thread _sync_local_task blocking")
	var async_scr: Vector2 = app_warm.camera.unproject_position(Vector3(520.0, 0.0, 320.0))
	app_warm._select_tool("soil")
	app_warm._begin(async_scr)
	app_warm._drag(async_scr + Vector2(18.0, 4.0))
	var t_disp0 := Time.get_ticks_usec()
	app_warm.core._process(1.0 / 120.0)
	var dispatch_ms := (Time.get_ticks_usec() - t_disp0) / 1000.0
	check(dispatch_ms < 4.0, "Async worker dispatch on brush stroke never blocks main thread (got %.3f ms)" % dispatch_ms)
	app_warm._end(async_scr + Vector2(18.0, 4.0))
	await app_warm.core.flush()

	var base_layout_snap: Dictionary = app_warm._layout_snapshot
	check(not base_layout_snap.is_empty() and app_warm._layout_dirty == false, "Immutable _layout_snapshot initialized and clean")

	# Selective texture dirty flags & zero layout deep-copy on pure terrain strokes
	var w_perf := await _measure_stroke_120hz(app_warm, "water", Vector2(460.0, 300.0), 20)
	check(app_warm.core.last_tex_dirty.get("water", false) == true, "Pure water stroke marks water texture dirty")
	check(app_warm.core.last_tex_dirty.get("state", true) == false and app_warm.core.last_tex_dirty.get("tops", true) == false, "Pure water stroke skips state and 6.3MB tops texture uploads")
	check(app_warm.core.last_tex_dirty.get("profile", true) == false, "Pure water stroke skips unchanged 4.6MB cliff profile upload")
	check(is_same(app_warm._layout_snapshot, base_layout_snap), "Pure water stroke performs zero deep-copies of village.layout")

	var g_perf := await _measure_stroke_120hz(app_warm, "grass", Vector2(560.0, 350.0), 20)
	check(is_same(app_warm._layout_snapshot, base_layout_snap), "Pure grass stroke performs zero deep-copies of village.layout")

	# Selecting blend right after grass sets blend_grass == true -> tops texture must stay untouched
	var b_perf := await _measure_stroke_120hz(app_warm, "blend", Vector2(600.0, 340.0), 20)
	check(bool(app_warm.brush.get("blend_grass", false)) == true, "Switching from grass to blend activates blend_grass")
	check(app_warm.core.last_tex_dirty.get("tops", true) == false, "Grass-blend stroke skips 6.3MB tops bake and GPU upload")
	check(is_same(app_warm._layout_snapshot, base_layout_snap), "Pure blend stroke performs zero deep-copies of village.layout")

	var s_perf := await _measure_stroke_120hz(app_warm, "soil", Vector2(520.0, 310.0), 20)
	check(app_warm.core.last_tex_dirty.get("tops", false) == true and app_warm.core.last_tex_dirty.get("water", true) == false and app_warm.core.last_tex_dirty.get("shore", true) == false, "Pure soil stroke updates tops/state while skipping water/shore/profile")
	check(is_same(app_warm._layout_snapshot, base_layout_snap), "Pure soil stroke performs zero deep-copies of village.layout")

	var c_perf := await _measure_stroke_120hz(app_warm, "cliff", Vector2(1160.0, 640.0), 20)
	for pair in [["soil", s_perf], ["grass", g_perf], ["blend", b_perf], ["cliff", c_perf], ["water", w_perf]]:
		var m_stat: Dictionary = pair[1]
		check(float(m_stat.avg_ms) < 3.5 and float(m_stat.p95_ms) < 6.5, "Active 120Hz %s stroke sustains high FPS (avg=%.3f ms, p95=%.3f ms)" % [pair[0], m_stat.avg_ms, m_stat.p95_ms])

	# Prop placement mutates _layout_snapshot cleanly and round-trips through Undo/Redo
	var snap_before_prop: Dictionary = app_warm._layout_snapshot
	var obj_before_prop: int = app_warm.village.layout.objects.size()
	var prop_scr: Vector2 = app_warm.camera.unproject_position(Vector3(640.0, 0.0, 360.0))
	app_warm._select_tool("prop")
	app_warm._begin(prop_scr)
	app_warm._end(prop_scr)
	await app_warm.core.flush()
	check(app_warm.village.layout.objects.size() == obj_before_prop + 1 and not is_same(app_warm._layout_snapshot, snap_before_prop), "Prop placement creates new immutable _layout_snapshot")
	app_warm._undo()
	await app_warm.core.flush()
	check(app_warm.village.layout.objects.size() == obj_before_prop and is_same(app_warm._layout_snapshot, snap_before_prop), "Undo prop placement restores prior _layout_snapshot reference")
	app_warm._redo()
	await app_warm.core.flush()
	check(app_warm.village.layout.objects.size() == obj_before_prop + 1, "Redo prop placement restores placed object")

	# Incremental ground partition bit-exact vertex parity with full SAT builder
	var part_state: PackedByteArray = app_warm.core.cache.state.duplicate()
	var part_lip: PackedByteArray = app_warm.core.cache.lip.duplicate()
	var init_part: Dictionary = Terrain.update_partitioned_ground_arrays(app_warm.core.model.width, app_warm.core.model.height, part_state, part_lip, PackedByteArray(), Rect2i())
	var noop_part: Dictionary = Terrain.update_partitioned_ground_arrays(app_warm.core.model.width, app_warm.core.model.height, part_state, part_lip, init_part["part"], Rect2i(64, 64, 64, 64))
	check(bool(noop_part["changed"]) == false, "Incremental ground partition skips mesh rebuild when block classes are unchanged")
	var sw_p: int = app_warm.core.model.width / 4 + 1
	for gy in range(8, 25):
		for gx in range(8, 25):
			part_state[(gy * sw_p + gx) * 4 + 1] = 0
	var mod_part: Dictionary = Terrain.update_partitioned_ground_arrays(app_warm.core.model.width, app_warm.core.model.height, part_state, part_lip, init_part["part"], Rect2i(32, 32, 64, 64))
	var ref_meshes: Dictionary = Terrain.build_partitioned_ground_meshes(app_warm.core.model.width, app_warm.core.model.height, part_state, part_lip)
	check(bool(mod_part["changed"]) == true, "Incremental ground partition detects dirty soil block transition")
	for b_key in ["meadow", "land", "border"]:
		var inc_vcount: int = (mod_part[b_key] as PackedVector3Array).size()
		var ref_m: ArrayMesh = ref_meshes[b_key]
		var ref_vcount: int = (ref_m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if ref_m != null else 0
		check(inc_vcount == ref_vcount, "Incremental ground partition %s vertex count (%d) matches full SAT (%d)" % [b_key, inc_vcount, ref_vcount])

	# Regression (loi1.png): instant_clear() must purge GPU shore/water/profile textures and top-edge water must reach y=0 cleanly
	var pre_clear_bytes: PackedByteArray = app_warm.core.cache.shore
	var had_cliff_alpha := false
	for si in range(3, pre_clear_bytes.size(), 64):
		if pre_clear_bytes[si] > 80:
			had_cliff_alpha = true
			break
	check(had_cliff_alpha, "Loaded village map initially has non-zero cliff-proximity alpha in shore buffer")
	var shore_seq_before_clear := int(app_warm.core.tex_sync_seq.get("shore", 0))
	var water_seq_before_clear := int(app_warm.core.tex_sync_seq.get("water", 0))
	var prof_seq_before_clear := int(app_warm.core.tex_sync_seq.get("profile", 0))

	app_warm._clear()
	await app_warm.core.flush()
	check(int(app_warm.core.tex_sync_seq.get("shore", 0)) > shore_seq_before_clear
		and int(app_warm.core.tex_sync_seq.get("water", 0)) > water_seq_before_clear
		and int(app_warm.core.tex_sync_seq.get("profile", 0)) > prof_seq_before_clear,
		"instant_clear() uploads zeroed shore, water, and profile textures to GPU")

	var brush_river: Dictionary = app_warm.brush.duplicate(true)
	brush_river.mode = "water"
	brush_river.water = 3
	brush_river.bank = 0
	brush_river.square = true
	brush_river.radius = 96.0
	app_warm.core.model.begin_stroke("water")
	app_warm.core.request(app_warm.core.model.paint_segment(Vector2(240.0, 0.0), Vector2(960.0, 80.0), brush_river, 0))
	app_warm.core.model.end_stroke()
	await app_warm.core.flush()

	var post_clear_bytes: PackedByteArray = app_warm.core.cache.shore
	var max_ghost_alpha := 0
	for si in range(3, post_clear_bytes.size(), 16):
		if post_clear_bytes[si] > max_ghost_alpha:
			max_ghost_alpha = post_clear_bytes[si]
	check(max_ghost_alpha == 0, "After _clear() + non-beach water stroke, shore buffer has zero ghost cliff alpha (max=%d)" % max_ghost_alpha)

	var mx_w: int = app_warm.core.model.width / 16
	var top_cell_mask: int = app_warm.core.cache.water[(0 * mx_w + int(480.0 / 16.0)) * 4]
	check(top_cell_mask == 15, "Painting water to top border sets full wet cell mask=15 on y=0 row (mask=%d)" % top_cell_mask)
	var w_shader: Shader = load("res://addons/terrain_atlas/shaders/water.gdshader")
	check(w_shader != null and not w_shader.code.contains("vv.y<0.||vv.x>uFields.z"), "Water shader clamps border stencil instead of forcing phantom dry North bank at y=0")

	# Regression (Double-Undo while worker task in-flight): zero phantom cliffs & zero stale GPU shore textures
	app_warm._clear()
	await app_warm.core.flush()
	var br_ca: Dictionary = app_warm.brush.duplicate(true)
	br_ca.mode = "cliff"; br_ca.level = 2; br_ca.wall = 1; br_ca.top = 1; br_ca.square = true; br_ca.radius = 64.0
	app_warm.core.model.begin_stroke("cliff")
	app_warm.core.request(app_warm.core.model.paint_segment(Vector2(280.0, 280.0), Vector2(360.0, 280.0), br_ca, 0))
	app_warm.core.model.end_stroke()
	await app_warm.core.flush()
	app_warm.core.model.begin_stroke("cliff")
	app_warm.core.request(app_warm.core.model.paint_segment(Vector2(760.0, 420.0), Vector2(880.0, 420.0), br_ca, 0))
	app_warm.core.model.end_stroke()
	await app_warm.core.flush()
	app_warm._undo()
	app_warm.core._process(0.0) # Dispatch Undo #1 worker task so task >= 0 is in-flight
	app_warm._undo() # Supersede in-flight task with Undo #2 back to flat height=0
	await app_warm.core.flush()
	var active_cliff_meshes := 0
	for ck in app_warm.core.chunks:
		if app_warm.core.chunks[ck].mesh != null:
			active_cliff_meshes += 1
	var nonempty_cd := 0
	for ck in app_warm.core.chunk_data:
		var cd_entry = app_warm.core.chunk_data[ck]
		if cd_entry is Array:
			if not (cd_entry as Array).is_empty() and (cd_entry[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 0:
				nonempty_cd += 1
		elif cd_entry is PackedFloat32Array and (cd_entry as PackedFloat32Array).size() > 0:
			nonempty_cd += 1
	check(active_cliff_meshes == 0 and nonempty_cd == 0,
		"Double-Undo while cliff worker task is in-flight leaves zero phantom cliff meshes (meshes=%d, nonempty_cd=%d)" % [active_cliff_meshes, nonempty_cd])

	app_warm._clear()
	await app_warm.core.flush()
	var br_sl: Dictionary = app_warm.brush.duplicate(true)
	br_sl.mode = "soil"; br_sl.soil = 2; br_sl.radius = 64.0
	app_warm.core.model.begin_stroke("soil")
	app_warm.core.request(app_warm.core.model.paint_segment(Vector2(400.0, 300.0), Vector2(460.0, 300.0), br_sl, 0))
	app_warm.core.model.end_stroke()
	await app_warm.core.flush()
	var br_bch: Dictionary = app_warm.brush.duplicate(true)
	br_bch.mode = "water"; br_bch.water = 5; br_bch.bank = 8; br_bch.radius = 72.0
	app_warm.core.model.begin_stroke("water")
	app_warm.core.request(app_warm.core.model.paint_segment(Vector2(400.0, 300.0), Vector2(480.0, 300.0), br_bch, 0))
	app_warm.core.model.end_stroke()
	await app_warm.core.flush()
	var shore_seq_before_dbl := int(app_warm.core.tex_sync_seq.get("shore", 0))
	app_warm._undo()
	app_warm.core._process(0.0) # Dispatch Undo #1 worker task in-flight
	app_warm._undo() # Supersede with Undo #2 back to empty map
	await app_warm.core.flush()
	var cpu_shore_dbl: PackedByteArray = app_warm.core.cache.shore
	var nonzero_shore_dbl := 0
	for bi in range(0, cpu_shore_dbl.size(), 16):
		if cpu_shore_dbl[bi] != 0 or cpu_shore_dbl[bi + 1] != 0 or cpu_shore_dbl[bi + 2] != 0 or cpu_shore_dbl[bi + 3] != 0:
			nonzero_shore_dbl += 1
	check(nonzero_shore_dbl == 0 and int(app_warm.core.tex_sync_seq.get("shore", 0)) > shore_seq_before_dbl,
		"Double-Undo while beach-water worker task is in-flight purges & re-uploads GPU shore texture (nonzero=%d, sync_delta=%d)" % [nonzero_shore_dbl, int(app_warm.core.tex_sync_seq.get("shore", 0)) - shore_seq_before_dbl])

	app_warm.queue_free()
	await process_frame

	print("PERF_SUMMARY: {\"cold_ready_ms\": %.2f, \"cold_interactive_ms\": %.2f, \"warm_ready_ms\": %.2f, \"warm_interactive_ms\": %.2f, \"soil_avg_ms\": %.3f, \"grass_avg_ms\": %.3f, \"blend_avg_ms\": %.3f, \"cliff_avg_ms\": %.3f, \"water_avg_ms\": %.3f}" % [cold_ready_ms, cold_interactive_ms, warm_ready_ms, warm_interactive_ms, s_perf.avg_ms, g_perf.avg_ms, b_perf.avg_ms, c_perf.avg_ms, w_perf.avg_ms])
	print("STARTUP_FPS CHECKS: %d passed, %d failed" % [checks - failures, failures])
	quit(1 if failures else 0)

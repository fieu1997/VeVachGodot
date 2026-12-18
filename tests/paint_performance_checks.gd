extends SceneTree
const Editor = preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Builder = preload("res://addons/terrain_atlas/editor/terrain_builder.gd")
var app: Node3D
var passed := 0
var failed := 0

func check(value: bool, label: String):
	if value:
		passed += 1
		print("PASS ", label)
	else:
		failed += 1
		push_error("PERF_CHECK: " + label)

func _initialize():
	call_deferred("run")

func run():
	root.size = Vector2i(1440, 900)
	await process_frame
	app = Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()
	app._clear()
	await app.core.flush()

	print("=== TEST 1: VERIFY SOIL LUT ACCURACY ===")
	# Test every pixel in 256x256 LUT against original mathematical formula
	var lut_mismatch := 0
	var dummy_builder = Builder.new()
	dummy_builder.atlas = app.core.atlas
	dummy_builder.nx = app.core.model.nx
	dummy_builder.ny = app.core.model.ny
	dummy_builder.w = app.core.model.width
	dummy_builder.h = app.core.model.height
	Builder._ensure_soil_lut(app.core.atlas)

	for y in range(256):
		var sy: float = (1.0 - absf(fmod((y + 0.5) / 128.0, 2.0) - 1.0)) * 127.0
		var iy := int(sy)
		var fy := sy - iy
		var iy_next := mini(127, iy + 1)
		for x in range(256):
			var sx: float = (1.0 - absf(fmod((x + 0.5) / 128.0, 2.0) - 1.0)) * 127.0
			var ix := int(sx)
			var fx := sx - ix
			var ix_next := mini(127, ix + 1)

			var i_a := (iy * 1024 + 256 + ix) * 4
			var i_b := (iy * 1024 + 256 + ix_next) * 4
			var i_c := (iy_next * 1024 + 256 + ix) * 4
			var i_d := (iy_next * 1024 + 256 + ix_next) * 4

			var a := Vector3(app.core.atlas.grass[i_a], app.core.atlas.grass[i_a + 1], app.core.atlas.grass[i_a + 2])
			var b := Vector3(app.core.atlas.grass[i_b], app.core.atlas.grass[i_b + 1], app.core.atlas.grass[i_b + 2])
			var c := Vector3(app.core.atlas.grass[i_c], app.core.atlas.grass[i_c + 1], app.core.atlas.grass[i_c + 2])
			var d := Vector3(app.core.atlas.grass[i_d], app.core.atlas.grass[i_d + 1], app.core.atlas.grass[i_d + 2])
			var expected := a.lerp(b, fx).lerp(c.lerp(d, fx), fy)

			var li := (y * 256 + x) * 3
			var lut_r := Builder.soil_lut[li]
			var lut_g := Builder.soil_lut[li + 1]
			var lut_b := Builder.soil_lut[li + 2]

			if lut_r != roundi(expected.x) or lut_g != roundi(expected.y) or lut_b != roundi(expected.z):
				lut_mismatch += 1

	check(lut_mismatch == 0, "Soil LUT matches 100% (0 mismatches across 65536 pixels)")

	print("\n=== TEST 2: GRASS PAINT PERFORMANCE AND STATE INTEGRITY ===")
	# Paint grass with Builder and measure duration
	app._select_tool("grass")
	var center := Vector2(app.core.model.width * 0.5, app.core.model.height * 0.5)
	var seg_grass: Dictionary = app.core.model.paint_segment(center, center + Vector2(16, 16), app.brush, 0)
	
	var snap: Dictionary = app.core.model.snapshot()
	var t0 := Time.get_ticks_usec()
	var b_grass := Builder.new()
	var c_in: Dictionary = app.core.cache; app.core.cache = {}
	b_grass.run(snap, c_in, app.core.atlas, {
		"rect": seg_grass.rect,
		"geometry": seg_grass.geometry,
		"land": seg_grass.land,
		"water": seg_grass.water,
		"revision": 1
	})
	var t_grass_ms := (Time.get_ticks_usec() - t0) / 1000.0
	app.core.cache = b_grass.result.cache; b_grass = null; c_in = {}
	print("Grass Builder.run execution time: %.2f ms" % t_grass_ms)
	check(t_grass_ms < 15.0, "Grass Builder.run executed in %.2f ms (< 15ms target)" % t_grass_ms)

	# Verify state parity with model data
	var state_mismatch := 0
	var nx: int = snap.grid.nx
	var ny: int = snap.grid.ny
	var state: PackedByteArray = app.core.cache.state
	for i in range((nx + 1) * (ny + 1)):
		var base := i * 4
		if state[base] != snap.data.height[i] or \
		   state[base + 1] != snap.data.ground[i] or \
		   state[base + 2] != snap.data.groundMaterial[i] or \
		   state[base + 3] != snap.data.grassTint[i]:
			state_mismatch += 1
	check(state_mismatch == 0, "Grass cache.state is 100% bit-exact across all " + str((nx + 1) * (ny + 1)) + " grid nodes")
	state = PackedByteArray()

	print("\n=== TEST 3: SOIL PAINT PERFORMANCE AND COLOR INTEGRITY ===")
	# Paint soil with Builder and measure duration
	app._select_tool("soil")
	var seg_soil: Dictionary = app.core.model.paint_segment(center, center + Vector2(24, 24), app.brush, 0)
	var snap_soil: Dictionary = app.core.model.snapshot()

	var t1 := Time.get_ticks_usec()
	var b_soil := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_soil.run(snap_soil, c_in, app.core.atlas, {
		"rect": seg_soil.rect,
		"geometry": seg_soil.geometry,
		"land": seg_soil.land,
		"water": seg_soil.water,
		"revision": 2
	})
	var t_soil_ms := (Time.get_ticks_usec() - t1) / 1000.0
	app.core.cache = b_soil.result.cache; b_soil = null; c_in = {}
	print("Soil Builder.run execution time: %.2f ms" % t_soil_ms)
	check(t_soil_ms < 25.0, "Soil Builder.run executed in %.2f ms (< 25ms target, down from 283ms)" % t_soil_ms)

	print("\n=== TEST 4: SIMULATED MULTI-STEP STROKE DRAG ===")
	# Simulate 10 continuous drag movements and measure overall pipeline latency
	var stroke_start := Time.get_ticks_usec()
	var prev := center
	for step in range(10):
		var next_pt := center + Vector2(step * 5, step * 3)
		var seg: Dictionary = app.core.model.paint_segment(prev, next_pt, app.brush, 0)
		app.core.request(seg)
		prev = next_pt
	await app.core.flush()
	var stroke_ms := (Time.get_ticks_usec() - stroke_start) / 1000.0
	print("Total time for 10-step drag stroke: %.2f ms (%.2f ms/step)" % [stroke_ms, stroke_ms / 10.0])
	check(stroke_ms < 200.0, "10-step drag completed in %.2f ms (< 200ms total, ~60 FPS capable)" % stroke_ms)

	print("\n=== TEST 5: CLIFF, WATER & BLEND PERFORMANCE + UI & TEXTURE CHECKS ===")
	check(not app.CATEGORIES.has("all") and not app.category_buttons.has("all"), "'Tất cả' ('all') category tab is completely removed")
	check(app.current_category == "terrain" and app.category_buttons.size() == 5, "Editor defaults to 'terrain' with 5 category tabs")
	var tool_grid: GridContainer = app.get_node("EditorUI").find_child("ToolGrid", true, false)
	check(tool_grid != null and tool_grid.columns == 6, "ToolGrid uses 6-column single-row layout")
	check(app.core.textures.size() in [6, 7], "LiveTerrain shares 6-7 unique GPU ImageTextures across all chunk/water materials")

	# Cliff raise benchmark
	app._select_tool("raise")
	app.core.model.begin_stroke("raise")
	var seg_cliff: Dictionary = app.core.model.paint_segment(center, center + Vector2(20, 0), app.brush, 0)
	var snap_cliff: Dictionary = app.core.model.snapshot(seg_cliff.land, seg_cliff.water)
	var t_c0 := Time.get_ticks_usec()
	var b_cliff := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_cliff.run(snap_cliff, c_in, app.core.atlas, {
		"rect": seg_cliff.rect,
		"geom_rect": seg_cliff.get("geom_rect", Rect2i()),
		"geometry": seg_cliff.geometry,
		"height_changed": seg_cliff.get("height_changed", true),
		"land": seg_cliff.land,
		"water": seg_cliff.water,
		"water_levels": seg_cliff.get("water_levels", 31),
		"revision": 3
	})
	var t_cliff_ms := (Time.get_ticks_usec() - t_c0) / 1000.0
	app.core.cache = b_cliff.result.cache; b_cliff = null; c_in = {}
	print("Cliff Builder.run execution time: %.2f ms" % t_cliff_ms)
	check(t_cliff_ms < 10.0, "Cliff Builder.run executed in %.2f ms (< 10ms target, down from 16.95ms)" % t_cliff_ms)

	# 10-step continuous cliff drag benchmark
	app._select_tool("cliff")
	app.core.model.begin_stroke("cliff")
	var cliff_drag_start := Time.get_ticks_usec()
	var c_prev := center + Vector2(40, 40)
	for step in range(10):
		var c_next := c_prev + Vector2(6, 4)
		var seg_c: Dictionary = app.core.model.paint_segment(c_prev, c_next, app.brush, 0)
		app.core.request(seg_c)
		c_prev = c_next
	await app.core.flush()
	var cliff_drag_ms := (Time.get_ticks_usec() - cliff_drag_start) / 1000.0
	print("Total time for 10-step cliff drag stroke: %.2f ms (%.2f ms/step)" % [cliff_drag_ms, cliff_drag_ms / 10.0])
	check(cliff_drag_ms < 100.0, "10-step cliff drag completed in %.2f ms (< 100ms total, 100%% zero-delay)" % cliff_drag_ms)

	# Dense 4-level cliff map incremental stroke benchmark
	for lv in range(1, 5):
		app.brush["level"] = lv
		app.core.model.begin_stroke("cliff")
		var seg_d: Dictionary = app.core.model.paint_segment(Vector2(200 + lv * 24, 200), Vector2(360 + lv * 24, 340), app.brush, 0)
		var b_d := Builder.new()
		c_in = app.core.cache; app.core.cache = {}
		b_d.run(app.core.model.snapshot(false, false), c_in, app.core.atlas, {"rect": seg_d.rect, "geometry": true, "height_changed": true, "land": false, "water": false, "revision": 10 + lv})
		app.core.cache = b_d.result.cache; b_d = null; c_in = {}
	app.brush["level"] = 4
	app.core.model.begin_stroke("cliff")
	var seg_dense: Dictionary = app.core.model.paint_segment(Vector2(280, 260), Vector2(296, 272), app.brush, 0)
	var snap_dense: Dictionary = app.core.model.snapshot(false, false)
	var t_d0 := Time.get_ticks_usec()
	var b_dense := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_dense.run(snap_dense, c_in, app.core.atlas, {"rect": seg_dense.rect, "geom_rect": seg_dense.get("geom_rect", Rect2i()), "geometry": true, "height_changed": true, "land": false, "water": false, "revision": 20})
	var t_dense_ms := (Time.get_ticks_usec() - t_d0) / 1000.0
	app.core.cache = b_dense.result.cache; b_dense = null; c_in = {}
	print("Dense 4-level cliff Builder.run execution time: %.2f ms" % t_dense_ms)
	check(t_dense_ms < 25.0, "Dense 4-level cliff Builder.run executed in %.2f ms (< 25ms target, down from 162.5ms)" % t_dense_ms)

	# Water paint benchmark (single level, river water kind=1)
	app._select_tool("water")
	app.brush["water"] = 1
	app.core.model.begin_stroke("water")
	var seg_water: Dictionary = app.core.model.paint_segment(center, center + Vector2(20, 0), app.brush, 0)
	var snap_water: Dictionary = app.core.model.snapshot(seg_water.land, seg_water.water)
	var t_w0 := Time.get_ticks_usec()
	var b_water := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_water.run(snap_water, c_in, app.core.atlas, {
		"rect": seg_water.rect,
		"geometry": seg_water.geometry,
		"height_changed": seg_water.get("height_changed", false),
		"land": seg_water.land,
		"water": seg_water.water,
		"water_levels": seg_water.get("water_levels", 31),
		"revision": 21
	})
	var t_water_ms := (Time.get_ticks_usec() - t_w0) / 1000.0
	var water_shore_changed: bool = b_water.result.get("shore_changed", true)
	app.core.cache = b_water.result.cache; b_water = null; c_in = {}
	print("Water (kind=1) Builder.run execution time: %.2f ms" % t_water_ms)
	check(t_water_ms < 2.5 and not water_shore_changed, "Water (kind=1) Builder.run executed in %.2f ms (< 2.5ms target, shore_changed=false)" % t_water_ms)

	# Beach / Ocean Water SDF benchmark (water=5, bank=8 soft beach)
	app.brush["water"] = 5
	app.brush["bank"] = 8
	app.core.model.begin_stroke("water")
	var seg_beach: Dictionary = app.core.model.paint_segment(Vector2(140, 140), Vector2(180, 160), app.brush, 0)
	var snap_beach: Dictionary = app.core.model.snapshot(seg_beach.land, seg_beach.water)
	var t_bw0 := Time.get_ticks_usec()
	var b_beach := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_beach.run(snap_beach, c_in, app.core.atlas, {
		"rect": seg_beach.rect,
		"geometry": seg_beach.geometry,
		"height_changed": seg_beach.get("height_changed", false),
		"land": seg_beach.land,
		"water": seg_beach.water,
		"water_levels": seg_beach.get("water_levels", 31),
		"revision": 22
	})
	var t_beach_ms := (Time.get_ticks_usec() - t_bw0) / 1000.0
	var beach_shore_changed: bool = b_beach.result.get("shore_changed", false)
	app.core.cache = b_beach.result.cache; b_beach = null; c_in = {}
	print("Beach Water SDF (kind=5) Builder.run execution time: %.2f ms" % t_beach_ms)
	check(t_beach_ms < 25.0 and beach_shore_changed, "Beach Water SDF (kind=5) Builder.run executed in %.2f ms (< 25ms target, down from 177ms)" % t_beach_ms)

	# Soft Blend benchmark (21-layer blend mode)
	app._select_tool("blend")
	app.brush["land"] = 4
	app.core.model.begin_stroke("blend")
	var t_bl_seg0 := Time.get_ticks_usec()
	var seg_blend: Dictionary = app.core.model.paint_segment(Vector2(100, 300), Vector2(120, 312), app.brush, 0)
	var t_bl_seg_ms := (Time.get_ticks_usec() - t_bl_seg0) / 1000.0
	var snap_blend: Dictionary = app.core.model.snapshot(seg_blend.land, seg_blend.water)
	var t_bl0 := Time.get_ticks_usec()
	var b_blend := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_blend.run(snap_blend, c_in, app.core.atlas, {
		"rect": seg_blend.rect,
		"geometry": seg_blend.geometry,
		"height_changed": seg_blend.get("height_changed", false),
		"land": seg_blend.land,
		"water": seg_blend.water,
		"revision": 23
	})
	var t_blend_ms := (Time.get_ticks_usec() - t_bl0) / 1000.0
	app.core.cache = b_blend.result.cache; b_blend = null; c_in = {}
	print("Soft Blend paint_segment: %.2f ms, Builder.run: %.2f ms" % [t_bl_seg_ms, t_blend_ms])
	check(t_bl_seg_ms < 3.0 and t_blend_ms < 10.0, "Soft Blend executed in %.2f ms stamp + %.2f ms builder (< 3ms / < 10ms targets)" % [t_bl_seg_ms, t_blend_ms])

	# Grass Soft Blend benchmark (9-layer grass blend mode)
	app._select_tool("grass")
	app._select_tool("blend")
	check(bool(app.brush.get("blend_grass", false)), "Selecting blend from grass activates blend_grass mode")
	app.brush["grass"] = 3
	app.core.model.begin_stroke("blend")
	var t_gbl_seg0 := Time.get_ticks_usec()
	var seg_gblend: Dictionary = app.core.model.paint_segment(Vector2(100, 300), Vector2(120, 312), app.brush, 0)
	var t_gbl_seg_ms := (Time.get_ticks_usec() - t_gbl_seg0) / 1000.0
	var snap_gblend: Dictionary = app.core.model.snapshot(seg_gblend.land, seg_gblend.water)
	var t_gbl0 := Time.get_ticks_usec()
	var b_gblend := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_gblend.run(snap_gblend, c_in, app.core.atlas, {
		"rect": seg_gblend.rect,
		"geometry": seg_gblend.geometry,
		"height_changed": seg_gblend.get("height_changed", false),
		"land": seg_gblend.land,
		"water": seg_gblend.water,
		"revision": 24
	})
	var t_gblend_ms := (Time.get_ticks_usec() - t_gbl0) / 1000.0
	app.core.cache = b_gblend.result.cache; b_gblend = null; c_in = {}
	print("Grass Soft Blend paint_segment: %.2f ms, Builder.run: %.2f ms" % [t_gbl_seg_ms, t_gblend_ms])
	check(t_gbl_seg_ms < 3.0 and t_gblend_ms < 12.0, "Grass Soft Blend executed in %.2f ms stamp + %.2f ms builder (< 3ms / < 12ms targets)" % [t_gbl_seg_ms, t_gblend_ms])

	# Plateau Soil benchmark (painting soil on elevated cliff plateau height > 0)
	app._select_tool("soil")
	app.brush["land"] = 2
	app.core.model.begin_stroke("soil")
	var seg_plat: Dictionary = app.core.model.paint_segment(center + Vector2(40, 40), center + Vector2(56, 48), app.brush, 0)
	check(seg_plat.geometry and not seg_plat.get("height_changed", true), "Plateau soil sets geometry=true and height_changed=false")
	var snap_plat: Dictionary = app.core.model.snapshot(seg_plat.land, seg_plat.water)
	var t_pl0 := Time.get_ticks_usec()
	var b_plat := Builder.new()
	c_in = app.core.cache; app.core.cache = {}
	b_plat.run(snap_plat, c_in, app.core.atlas, {
		"rect": seg_plat.rect,
		"geom_rect": seg_plat.get("geom_rect", Rect2i()),
		"geometry": seg_plat.geometry,
		"height_changed": seg_plat.get("height_changed", false),
		"land": seg_plat.land,
		"water": seg_plat.water,
		"revision": 24
	})
	var t_plat_ms := (Time.get_ticks_usec() - t_pl0) / 1000.0
	app.core.cache = b_plat.result.cache; b_plat = null; c_in = {}
	print("Plateau Soil Builder.run execution time: %.2f ms" % t_plat_ms)
	check(t_plat_ms < 6.0, "Plateau Soil Builder.run executed in %.2f ms (< 6ms target, skipping _shadow)" % t_plat_ms)

	print("\n==========================================")
	print("PAINT PERFORMANCE CHECKS: %d passed, %d failed" % [passed, failed])
	print("==========================================\n")
	quit(1 if failed else 0)

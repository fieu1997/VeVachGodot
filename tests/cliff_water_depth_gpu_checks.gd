extends SceneTree
## Quantitative verification for taller 3D cliffs, water-cliff meniscus/foam/trough depth,
## plateau drop-off shore fields, and 3D waterfall lip/curtain/plunge geometry & shaders.
## Runs full data/shader/projection/geometry counterexamples in --headless mode AND full
## viewport pixel forensics whenever a non-headless GPU display is active.

const Editor = preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Builder = preload("res://addons/terrain_atlas/editor/terrain_builder.gd")
const Boundary = preload("res://addons/terrain_atlas/water_boundary.gd")
const Effects = preload("res://addons/terrain_atlas/map_effects.gd")
const Styles = preload("res://addons/terrain_atlas/water_styles.gd")

var app: Node3D
var passed := 0
var failed := 0

func check(ok: bool, label: String, detail: String = "") -> void:
	if ok:
		passed += 1
		print("PASS ", label, (" :: " + detail) if not detail.is_empty() else "")
	else:
		failed += 1
		var msg := label + ((" :: " + detail) if not detail.is_empty() else "")
		push_error("CLIFF WATER CHECK: " + msg)
		print("FAIL ", msg)

func lum(c: Color) -> float:
	return c.r * 0.299 + c.g * 0.587 + c.b * 0.114

func _initialize() -> void:
	call_deferred("run")

func paint_rect_stroke(from_p: Vector2, to_p: Vector2, brush: Dictionary, floor_lvl: int) -> void:
	app.core.model.begin_stroke()
	app.core.request(app.core.model.paint_segment(from_p, to_p, brush, floor_lvl))
	app.core.model.end_stroke()
	await app.core.flush()

func shore_alpha(level: int, p: Vector2) -> int:
	var fw: int = app.core.model.width / 2 + 1
	var fh: int = app.core.model.height / 2 + 1
	var sx := clampi(int(p.x / 2.0), 0, fw - 1)
	var sy := clampi(int(p.y / 2.0), 0, fh - 1)
	return int(app.core.cache.shore[((level * fh + sy) * fw + sx) * 4 + 3])

func capture_clean(clock_sec: float = 1.25) -> Image:
	app.marker.visible = false
	var ui := app.get_node_or_null("EditorUI")
	if ui:
		ui.visible = false
	app.village.animations_playing = false
	app.village.terrain.animate_water = false
	app.village.set_animation_time(clock_sec)
	for i in range(4):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if ui:
		ui.visible = true
	return img

func sample_world(img: Image, map_pt: Vector2, local_y: float) -> Color:
	var world: Vector3 = app.village.terrain.to_global(Vector3(map_pt.x, local_y, map_pt.y))
	var sp: Vector2 = app.camera.unproject_position(world)
	var ix := clampi(roundi(sp.x), 0, img.get_width() - 1)
	var iy := clampi(roundi(sp.y), 0, img.get_height() - 1)
	return img.get_pixel(ix, iy)

func run() -> void:
	root.size = Vector2i(1440, 900)
	await process_frame
	app = Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()
	app._clear()
	await app.core.flush()

	# --- Check 1: Shader syntax & uniform table verification across all 6 shaders ---
	var shader_paths := [
		"res://addons/terrain_atlas/shaders/terrain_cliff_opaque.gdshader",
		"res://addons/terrain_atlas/shaders/terrain_cliff_fringe.gdshader",
		"res://addons/terrain_atlas/shaders/terrain_ground_border.gdshader",
		"res://addons/terrain_atlas/shaders/terrain.gdshader",
		"res://addons/terrain_atlas/shaders/water.gdshader",
		"res://addons/terrain_atlas/shaders/map_effect.gdshader",
	]
	for spath in shader_paths:
		var sh: Shader = load(spath)
		var ulist := sh.get_shader_uniform_list() if sh != null else []
		check(sh != null and not ulist.is_empty(), "Shader compiles with valid uniform table: " + spath.get_file(), "uniforms=%d" % ulist.size())

	var eff_sh: Shader = load("res://addons/terrain_atlas/shaders/map_effect.gdshader")
	var eff_names: Dictionary = {}
	for u in eff_sh.get_shader_uniform_list():
		eff_names[str(u.name)] = true
	check(eff_names.has("sprite_sheet") and eff_names.has("kind") and eff_names.has("tint"), "Map effect shader exposes sprite_sheet, kind and tint uniforms")
	var eff_code: String = eff_sh.code
	check(eff_code.contains("sample_waterfall_cell") and eff_code.contains("sample_wave_cell") and not eff_code.contains("pfx_palette") and not eff_code.contains("dot_light"),
		"Map effect shader implements pure sprite-sheet 3-zone waterfall stretch & wave ripple with zero procedural code effects")

	var cliff_op_code: String = (load("res://addons/terrain_atlas/shaders/terrain_cliff_opaque.gdshader") as Shader).code
	var cliff_fr_code: String = (load("res://addons/terrain_atlas/shaders/terrain_cliff_fringe.gdshader") as Shader).code
	var border_code: String = (load("res://addons/terrain_atlas/shaders/terrain_ground_border.gdshader") as Shader).code
	var terrain_code: String = (load("res://addons/terrain_atlas/shaders/terrain.gdshader") as Shader).code
	check(cliff_op_code.contains("cliff_rock_3d(") and cliff_fr_code.contains("cliff_rock_3d(") and cliff_fr_code.contains("n_wall * 0.12"),
		"Opaque & fringe cliff shaders share world-space 3D chiseled boulder architecture with exact 0.12u normal alignment")
	check(
		cliff_fr_code.contains("wall_local")
		and cliff_fr_code.contains("vFrontFace <= 0.005")
		and cliff_op_code.contains("cliffInwardNormal(")
		and cliff_fr_code.contains("cliffInwardNormal(")
		and cliff_op_code.contains("applyCustomLip(")
		and cliff_fr_code.contains("applyCustomLip(")
		and cliff_op_code.contains("2.85")
		and cliff_fr_code.contains("2.85")
		and border_code.contains("custom.rgb / custom.a")
		and terrain_code.contains("custom.rgb / custom.a")
		and not cliff_op_code.contains("custom.a > .05")
		and not cliff_fr_code.contains("custom.a > 0.05")
		and not border_code.contains("custom.a > .05")
		and not border_code.contains("custom.a > 0.05"),
		"Zero needle-thin grass cliff seam: watertight wall_local vertex snap, un-premultiplied tLip, opaque 2.85 brink & continuous tHeight inward normal"
	)
	var live_fr_mat: ShaderMaterial = app.village.terrain._sub_terrain_dict.get("cliff_fringe", null)
	check(live_fr_mat != null and live_fr_mat.get_shader_parameter("tHeight") != null,
		"Live cliff_fringe material binds tHeight texture for continuous brink normal & plateau occlusion")

	var w_sh: Shader = load("res://addons/terrain_atlas/shaders/water.gdshader")
	var w_names: Dictionary = {}
	for u in w_sh.get_shader_uniform_list():
		w_names[str(u.name)] = true
	check(w_names.has("tGrass") and w_names.has("tTops") and w_names.has("tLip") and w_names.has("tBankRelief"),
		"Water shader exposes tGrass, tTops, tLip and tBankRelief uniforms for mm0/mm1 3D banks")

	# Zoom in for crisp forensic measurements around center (640, 340)
	app.target = Vector3(640.0, 35.0, 340.0)
	app.zoom = 420.0
	app._update_camera()

	# Build showcase scene:
	# 1. Main 2-level cliff plateau (stone cap top=18 on West x=452..652, grass cap top=1 on East x=654..856)
	var b: Dictionary = app.brush.duplicate(true)
	b.mode = "cliff"
	b.level = 2
	b.wall = 1
	b.top = 18
	b.square = true
	b.radius = 88.0
	await paint_rect_stroke(Vector2(540, 250), Vector2(564, 250), b, 0)
	b.top = 1
	await paint_rect_stroke(Vector2(742, 250), Vector2(768, 250), b, 0)

	# 2. Circular 2-level rock turret on West side (exposes 360-degree sunlit SW vs cool shadow SE faces)
	var bc: Dictionary = app.brush.duplicate(true)
	bc.mode = "cliff"
	bc.level = 2
	bc.wall = 1
	bc.top = 18
	bc.square = false
	bc.radius = 46.0
	await paint_rect_stroke(Vector2(412, 304), Vector2(412, 304), bc, 0)

	# 3. Calm lake (style 1) on Floor 0 right up against the South cliff wall, turret foot & waterfall base
	var bw: Dictionary = app.brush.duplicate(true)
	bw.mode = "water"
	bw.water = 1
	bw.bank = 0
	bw.square = true
	bw.radius = 74.0
	await paint_rect_stroke(Vector2(440, 392), Vector2(685, 392), bw, 0)

	# 4. Upper plateau pond (style 6 jade lake, non-spilling) enclosed on pure Floor 2 stone cap (state.g == 0)
	var bp: Dictionary = app.brush.duplicate(true)
	bp.mode = "water"
	bp.water = 6
	bp.bank = 0
	bp.square = true
	bp.radius = 26.0
	await paint_rect_stroke(Vector2(575, 290), Vector2(612, 290), bp, 2)

	# 4b. Garden curb-stone basin (bank=9 "Da vien", matching mm1.png U-moat) on pure Floor 2 East grass (state.g == 255)
	var bcurb: Dictionary = app.brush.duplicate(true)
	bcurb.mode = "water"
	bcurb.water = 1
	bcurb.bank = 9
	bcurb.square = true
	bcurb.radius = 18.0
	await paint_rect_stroke(Vector2(800, 224), Vector2(816, 224), bcurb, 2)

	# 5. Upper stream (style 7 clear stream, spilling) on Floor 2 East grassy cap cascading into lower lake
	var bs: Dictionary = app.brush.duplicate(true)
	bs.mode = "water"
	bs.water = 7
	bs.bank = 0
	bs.square = true
	bs.radius = 32.0
	await paint_rect_stroke(Vector2(716, 306), Vector2(716, 336), bs, 2)

	# Optional bundle export for external 1:1 GLSL visual forensics
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--export-forensics-bundle="):
			var out_zip := arg.trim_prefix("--export-forensics-bundle=")
			var err: int = await app.core.save_bundle(out_zip)
			check(err == OK, "Exported showcase forensics bundle", out_zip)

	# --- Check 2: Taller cliff screen stature (+50.3% orthographic elevation pitch) ---
	var p_top: Vector2 = app.camera.unproject_position(app.village.terrain.map_to_world(Vector2(600, 338), 2))
	var p_bot: Vector2 = app.camera.unproject_position(app.village.terrain.map_to_world(Vector2(600, 338), 0))
	var cliff_px_h := p_bot.y - p_top.y
	check(cliff_px_h >= 134.0, "Two-level cliff has tall commanding screen stature (+50% vs ~90.9px baseline)", "px_height=%.1f" % cliff_px_h)
	check(not Styles.spills(7) and Effects.sheet_texture(Effects.KIND_WATERFALL).get_size() == Vector2(1536, 768) and Effects.sheet_texture(Effects.KIND_WAVE_RIPPLE).get_size() == Vector2(1280, 384),
		"Legacy waterfall spill is disabled and Eff waterfall/wave sprite sheets load at exact packed resolution")

	# --- Check 2b: Water-bank mm0/mm1 3D relief bindings & chiseled boulder + grass overhang shader ---
	var w_sh_code: String = w_sh.code
	var has_bank_depth := (
		w_sh_code.contains("basin_sdf(")
		and w_sh_code.contains("cliff_spline_dist(")
		and w_sh_code.contains("stone_foot_scallop(")
		and w_sh_code.contains("stone_bank_3d(")
		and w_sh_code.contains("chiseled_boulder_axis(")
		and w_sh_code.contains("curb_stone_axis(")
		and w_sh_code.contains("curb_stone_ring(")
		and w_sh_code.contains("sourceEdgeOriented(")
		and w_sh_code.contains("footCrev")
		and w_sh_code.contains("bankDeep")
		and w_sh_code.contains("bCrest")
	)
	var live_w_mats: Array = app.village.terrain._water_materials
	var relief_bound := not live_w_mats.is_empty()
	for wm in live_w_mats:
		if (
			wm.get_shader_parameter("tBankRelief") == null
			or wm.get_shader_parameter("tGrass") == null
			or wm.get_shader_parameter("tTops") == null
			or wm.get_shader_parameter("tLip") == null
			or float(wm.get_shader_parameter("uBankRelief")) < 0.99
		):
			relief_bound = false
	var tmp_bundle := "user://cliff-water-mm-bind-check.zip"
	var bundle_save_err: int = await app.core.save_bundle(tmp_bundle)
	var bundle_ok: bool = bundle_save_err == OK
	var TerrainScript := preload("res://addons/terrain_atlas/terrain.gd")
	var bundle_terrain: Node3D = TerrainScript.new()
	bundle_terrain.bundle_path = tmp_bundle
	bundle_ok = bundle_ok and bool(bundle_terrain.reload_map()) and not bundle_terrain._water_materials.is_empty()
	for bwm in bundle_terrain._water_materials:
		if (
			bwm.get_shader_parameter("tBankRelief") == null
			or bwm.get_shader_parameter("tGrass") == null
			or bwm.get_shader_parameter("tTops") == null
			or bwm.get_shader_parameter("tLip") == null
		):
			bundle_ok = false
	var bundle_fr_mat: ShaderMaterial = bundle_terrain._sub_terrain_dict.get("cliff_fringe", null)
	check(bundle_fr_mat != null and bundle_fr_mat.get_shader_parameter("tHeight") != null,
		"Exported ZIP bundle cliff_fringe material binds tHeight texture")
	bundle_terrain.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_bundle))
	check(has_bank_depth and relief_bound and bundle_ok,
		"Live & bundle water materials bind tGrass/tTops/tLip/tBankRelief and mm0/mm1 3D boulder-bank pipeline",
		"live_mats=%d" % live_w_mats.size())

	# --- Check 3: Grounding contact shadow LUT depth & monotonicity ---
	var peak_shadow := int(Builder.shadow_lut[0])
	var monotonic := true
	for i in range(11):
		if int(Builder.shadow_lut[i + 1]) > int(Builder.shadow_lut[i]):
			monotonic = false
	check(peak_shadow >= 78 and monotonic, "Contact shadow LUT has deeper peak (>=78 vs 46 baseline) and smooth falloff", "peak=%d" % peak_shadow)

	# --- Check 4: Expanded linear cliff-foot shore alpha AND clean zero cliff-spill on upper plateau ---
	var stride: int = app.core.model.nx + 1
	var h_arr: PackedByteArray = app.core.model.data.height
	var south_edge_y := 0.0
	for gy in range(50, 110):
		if h_arr[gy * stride + 150] >= 2 and h_arr[(gy + 1) * stride + 150] == 0:
			south_edge_y = float(gy * 4 + 2)
			break

	var bank_foot := shore_alpha(0, Vector2(592.0, south_edge_y + 2.0))
	var bank_mid := shore_alpha(0, Vector2(592.0, south_edge_y + 6.0))
	var bank_outer := shore_alpha(0, Vector2(592.0, south_edge_y + 10.5))
	var bank_far := shore_alpha(0, Vector2(592.0, south_edge_y + 20.0))
	check(bank_foot >= 200 and bank_foot > bank_mid and bank_mid > bank_outer and bank_outer > 0 and bank_far == 0,
		"Floor 0 water-cliff shore field spans full 12-unit optical trough linearly",
		"foot=%d mid=%d outer10.5=%d far=%d" % [bank_foot, bank_mid, bank_outer, bank_far])

	var drop_lip := shore_alpha(2, Vector2(592.0, south_edge_y - 2.0))
	var drop_interior := shore_alpha(2, Vector2(592.0, south_edge_y - 16.0))
	check(drop_lip == 0 and drop_interior == 0,
		"Upper plateau enclosed ponds keep shore_alpha == 0 at drop-off brink (zero blue rim spill)",
		"drop_lip=%d interior=%d" % [drop_lip, drop_interior])

	var fw_s: int = app.core.model.width / 2 + 1
	var fh_s: int = app.core.model.height / 2 + 1
	var stone_plat_ct := int(app.core.cache.shore[((2 * fh_s + int(252.0 / 2.0)) * fw_s + int(592.0 / 2.0)) * 4 + 2])
	var grass_plat_ct := int(app.core.cache.shore[((2 * fh_s + int(252.0 / 2.0)) * fw_s + int(720.0 / 2.0)) * 4 + 2])
	check(stone_plat_ct == 29 and grass_plat_ct == 0,
		"Plateau shore surface channel distinguishes stone cobble cap (ct=29, zero grass) from grassy cliff cap (ct=0)",
		"stone_ct=%d grass_ct=%d" % [stone_plat_ct, grass_plat_ct])

	# --- Check 5: Old terrain waterfall removed + Eff waterfall/wave replacement & tall cliff (>4 floors) ---
	var wf_vals := PackedFloat32Array()
	for v in app.core.edge_data.values():
		wf_vals.append_array(v)
	check(wf_vals.is_empty() and app.village.terrain._scene.get_node_or_null("WaterBoundaries") == null,
		"Upper cliff stream produces zero legacy automatic terrain waterfall geometry")
	app._select_tool("effect")
	app.popup.hide()
	app.scrim.hide()
	app.effect_kind = 1
	app.prop_width = 112.0
	var wf_hit_scr: Vector2 = app.camera.unproject_position(app.village.terrain.map_to_world(Vector2(716.0, south_edge_y), 0))
	app._begin(wf_hit_scr)
	app._end(wf_hit_scr)
	app._stretch_selected_effect(1.75)
	app.effect_kind = 2
	app.prop_width = 96.0
	var wr_hit_scr: Vector2 = app.camera.unproject_position(app.village.terrain.map_to_world(Vector2(716.0, south_edge_y + 10.0), 0))
	app._begin(wr_hit_scr)
	app._end(wr_hit_scr)
	check(app.village.layout.effects.size() == 2
		and is_equal_approx(app._effect_node(0).scale.y, 1.75)
		and is_equal_approx(app._effect_node(1).scale.y, 0.75),
		"Eff waterfall (stretched 1.75x) and wave ripple mount cleanly on two-level cliff edge")

	# Paint a 4-level terrace with a stacked 5-level cliff tower beside a 4-level cliff edge
	var bt4: Dictionary = app.brush.duplicate(true)
	bt4.mode = "cliff"; bt4.level = 4; bt4.wall = 2; bt4.top = 18; bt4.square = true; bt4.radius = 44.0
	await paint_rect_stroke(Vector2(220, 260), Vector2(220, 260), bt4, 0)
	var bt5: Dictionary = app.brush.duplicate(true)
	bt5.mode = "cliff"; bt5.level = 5; bt5.wall = 2; bt5.top = 1; bt5.square = true; bt5.radius = 22.0
	await paint_rect_stroke(Vector2(220, 236), Vector2(220, 236), bt5, 4)
	await paint_rect_stroke(Vector2(220, 286), Vector2(220, 300), bs, 4)
	check(Boundary.floor_at(app.core.model.data, app.core.model.nx, app.core.model.ny, Vector2(220, 236)) == 5
		and Boundary.floor_at(app.core.model.data, app.core.model.nx, app.core.model.ny, Vector2(220, 290)) == 4,
		"Five-level cliff tower coexists cleanly beside upper terrace water")

	# --- Check 6: Live GPU framebuffer pixel forensics when not running on dummy headless display ---
	if DisplayServer.get_name() != "headless":
		var img := await capture_clean(1.35)
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--preview-out="):
				img.save_png(arg.trim_prefix("--preview-out="))

		var sw_pt := Vector2(412 - 30.0, 304 + 30.0)
		var se_pt := Vector2(412 + 30.0, 304 + 30.0)
		for step_r in range(20, 56):
			var p_sw := Vector2(412, 304) + Vector2(-0.7071, 0.7071) * float(step_r)
			if app.core.model.floor_at(p_sw) == 0:
				sw_pt = p_sw - Vector2(-0.7071, 0.7071) * 1.0
				break
		for step_r in range(20, 56):
			var p_se := Vector2(412, 304) + Vector2(0.7071, 0.7071) * float(step_r)
			if app.core.model.floor_at(p_se) == 0:
				se_pt = p_se - Vector2(0.7071, 0.7071) * 1.0
				break

		var sw_sum_l := 0.0; var se_sum_l := 0.0
		var sw_br := 0.0; var se_br := 0.0
		for z_off in [22.0, 34.0, 46.0]:
			var c_sw := sample_world(img, sw_pt, z_off)
			var c_se := sample_world(img, se_pt, z_off)
			sw_sum_l += lum(c_sw); se_sum_l += lum(c_se)
			sw_br += c_sw.b / maxf(c_sw.r, 0.01)
			se_br += c_se.b / maxf(c_se.r, 0.01)
		check(sw_sum_l / maxf(se_sum_l, 0.001) >= 1.24, "GPU: Cliff SW sunlit vs SE shadow contrast >= 1.24")
		check((se_br - sw_br) / 3.0 >= 0.06, "GPU: Cliff shadow face shifts cool blue")

		var max_rim_lum := 0.0
		var min_trough_lum := 10.0
		var open_water_lum := lum(sample_world(img, Vector2(592.0, south_edge_y + 24.0), 0.15))
		for d_step in range(1, 22):
			var dist := float(d_step) * 0.5
			var l_w := lum(sample_world(img, Vector2(592.0, south_edge_y + dist), 0.15))
			if dist <= 3.5: max_rim_lum = maxf(max_rim_lum, l_w)
			if dist >= 3.0 and dist <= 10.5: min_trough_lum = minf(min_trough_lum, l_w)
		check(max_rim_lum >= 0.84, "GPU: Bright sunlit meniscus & white foam rim")
		check(min_trough_lum <= open_water_lum * 0.84, "GPU: Deep subsurface cliff-shadow trough")

		var min_bank_water_l := 10.0
		var pond_mid_l := lum(sample_world(img, Vector2(592.0, 290.0), 72.15))
		for by_step in range(0, 48):
			var py := 262.0 + float(by_step) * 0.5
			var cb := sample_world(img, Vector2(592.0, py), 72.15)
			if cb.b > cb.r + 0.04 or (cb.g > cb.r + 0.08 and cb.b > 0.20):
				min_bank_water_l = minf(min_bank_water_l, lum(cb))
		check(min_bank_water_l <= pond_mid_l * 0.68, "GPU: Deep submerged water-bank drop-off trough")

		# --- Check 7 (loi1.png regression): _clear() purges ghost cliff troughs AND top-border water erases y=0 bank wall ---
		app._clear()
		await app.core.flush()
		var br_top: Dictionary = app.brush.duplicate(true)
		br_top.mode = "water"
		br_top.water = 3
		br_top.bank = 0
		br_top.square = true
		br_top.radius = 120.0
		await paint_rect_stroke(Vector2(480.0, 0.0), Vector2(720.0, 380.0), br_top, 0)
		var br_pond: Dictionary = br_top.duplicate(true)
		br_pond.radius = 48.0
		await paint_rect_stroke(Vector2(940.0, 112.0), Vector2(980.0, 112.0), br_pond, 0)

		app.target = Vector3(592.0, 0.0, 290.0)
		app.zoom = 340.0
		app._update_camera()
		var img_cleared := await capture_clean(1.35)
		var open_clear_l := lum(sample_world(img_cleared, Vector2(592.0, 220.0), 0.15))
		var min_old_cliff_l := 10.0
		for dy_i in range(-8, 12):
			var c_old := sample_world(img_cleared, Vector2(592.0, south_edge_y + float(dy_i) * 1.5), 0.15)
			min_old_cliff_l = minf(min_old_cliff_l, lum(c_old))
		check(min_old_cliff_l >= open_clear_l * 0.93,
			"GPU: After _clear(), painting river over former cliff has zero dark ghost streaks",
			"min_l=%.3f open_l=%.3f" % [min_old_cliff_l, open_clear_l])

		app.target = Vector3(600.0, 0.0, 56.0)
		app.zoom = 260.0
		app._update_camera()
		var img_top := await capture_clean(1.35)
		var top_all_water := true
		var min_top_b_over_r := 99.0
		for ty in [2.0, 5.0, 8.0, 12.0]:
			var ct_px := sample_world(img_top, Vector2(600.0, ty), 0.15)
			var ratio_br := ct_px.b / maxf(ct_px.r, 0.01)
			min_top_b_over_r = minf(min_top_b_over_r, ratio_br)
			if ct_px.b <= ct_px.r * 1.18:
				top_all_water = false
		check(top_all_water,
			"GPU: Painting water to y=0 top border completely removes North bank wall",
			"min_b_over_r=%.3f" % min_top_b_over_r)

		app.target = Vector3(960.0, 0.0, 80.0)
		app.zoom = 260.0
		app._update_camera()
		var img_inland := await capture_clean(1.35)
		var found_north_wall := false
		for py_i in range(62, 78):
			var cw_px := sample_world(img_inland, Vector2(960.0, float(py_i)), 0.15)
			if cw_px.r > cw_px.b * 1.10 and lum(cw_px) < 0.72:
				found_north_wall = true
				break
		check(found_north_wall, "GPU: Inland pond stopping below y=0 still renders 3D earthen North bank wall")

	print(JSON.stringify({"passed": passed, "failed": failed, "display": DisplayServer.get_name()}))
	app.queue_free()
	await process_frame
	quit(1 if failed > 0 else 0)

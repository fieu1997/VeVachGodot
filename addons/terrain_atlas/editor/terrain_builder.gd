extends RefCounted
## CPU-only worker: native marching squares, dirty ground bake and water fields.
const CHUNK := 32
const SUB := 8
const Styles = preload("../water_styles.gd")
const Banks = preload("../water_banks.gd")
const Boundary = preload("../water_boundary.gd")
const TerrainTextures = preload("../terrain_textures.gd")
const Terrain = preload("../terrain.gd")
const POLY = [[],[[0,4,7]],[[1,5,4]],[[0,1,5,7]],[[2,6,5]],[[0,4,7],[2,6,5]],[[4,1,2,6]],[[0,1,2,6,7]],[[3,7,6]],[[0,4,6,3]],[[1,5,4],[3,7,6]],[[0,1,5,6,3]],[[7,5,2,3]],[[0,4,5,2,3]],[[4,1,2,3,7]],[[0,1,2,3]]]
const EDGE_PAIRS = [[],[[4,7]],[[5,4]],[[5,7]],[[6,5]],[[4,7],[6,5]],[[6,4]],[[6,7]],[[7,6]],[[4,6]],[[5,4],[7,6]],[[5,6]],[[7,5]],[[4,5]],[[7,4]],[]]
const P = [Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1),Vector2(.5,0),Vector2(1,.5),Vector2(.5,1),Vector2(0,.5)]
const P4 = [Vector2(0,0),Vector2(4,0),Vector2(4,4),Vector2(0,4),Vector2(2,0),Vector2(4,2),Vector2(2,4),Vector2(0,2)]
const SMOOTH4 = [0.03515625, 0.31640625, 0.68359375, 0.96484375]
const SMOOTH4_256 = [9, 81, 175, 247]
var result: Dictionary = {}
var data: Dictionary
var nx: int
var ny: int
var w: int
var h: int
var cache: Dictionary
var atlas: Dictionary

static var soil_lut := PackedByteArray()
static var grass_lut := PackedByteArray()
static var grass_x_lut := PackedInt32Array()
static var grass_y_lut := PackedInt32Array()
static var soil_lut_sig := PackedByteArray()
static var gp_byte_lut := []
static var gp_mr := PackedFloat32Array([1.0, 0.364, 0.0, 0.85, 0.96, 1.0, 0.82, 0.62, 0.32])
static var gp_mg := PackedFloat32Array([1.0, 0.49, 0.0, 0.85, 0.96, 1.05, 0.82, 0.70, 0.43])
static var gp_mb := PackedFloat32Array([1.0, 0.462, 0.0, 0.85, 0.96, 1.0, 0.82, 0.62, 0.40])
static var gp_mlr := PackedFloat32Array([0.0, 0.054, 0.49, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
static var gp_mlg := PackedFloat32Array([0.0, 0.114, 0.371, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
static var gp_mlb := PackedFloat32Array([0.0, 0.051, 0.168, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
static var gp_cr := PackedFloat32Array([0.0, 0.0, 98.175, 70.0, 35.0, 8.0, 5.0, 0.0, 2.0])
static var gp_cg := PackedFloat32Array([0.0, 0.0, 74.3325, 65.0, 40.0, 18.0, 5.0, 0.0, 4.0])
static var gp_cb := PackedFloat32Array([0.0, 0.0, 33.66, 35.0, 15.0, 5.0, 3.0, 4.0, 5.0])
static var shadow_lut := PackedByteArray()
static var rim_stamps := []
static var edge_lut := []
static var poly_lut := []
static var shadow_full_stamps := []
static var shadow_int_stamps := []
static var shadow_sx_stamps := []
static var bank_stamps := []
static var bank_sx_stamps := []
static var shadow_fast_sw := -1
static var shadow_fast_int := []
static var shadow_fast_sx := []
static var bank_fast_int := []
static var bank_fast_sx := []
static var sqrt2_lut := PackedFloat32Array()
static var land_ox := PackedInt32Array()
static var land_oy := PackedInt32Array()
static var wall_inv_tw := PackedFloat32Array()
static var wall_inv_th := PackedFloat32Array()
static var beach_uv8 := PackedInt32Array([0, 12, 24, 36, 48, 59, 71, 83])
static var smooth4_i := PackedInt32Array([9, 81, 175, 247])
static var smooth4_f := PackedFloat32Array([0.03515625, 0.31640625, 0.68359375, 0.96484375])
static var p4_x := PackedFloat32Array([0.0, 4.0, 4.0, 0.0, 2.0, 4.0, 2.0, 0.0])
static var p4_y := PackedFloat32Array([0.0, 0.0, 4.0, 4.0, 0.0, 2.0, 4.0, 2.0])
static var surf_inv_sz := PackedFloat32Array()
static var surf_ct := PackedFloat32Array()
static var surf_is_grass := PackedByteArray()
static var surf_lip := PackedFloat32Array()
static var prof_x := PackedFloat32Array()
static var prof_y := PackedFloat32Array()
static var profile_lut_w := 0
static var profile_lut_h := 0

static func _ensure_profile_lut(sw: int, sh: int) -> void:
	if profile_lut_w == sw and profile_lut_h == sh and not prof_x.is_empty():
		return
	profile_lut_w = sw; profile_lut_h = sh
	prof_x.resize(sw * 8); prof_y.resize(sh * 8)
	for x in range(sw):
		var x8 := x * 8
		prof_x[x8] = sin(x * 0.03); prof_x[x8 + 1] = cos(x * 0.03)
		prof_x[x8 + 2] = sin(x * 0.019); prof_x[x8 + 3] = cos(x * 0.019)
		prof_x[x8 + 4] = sin(x * 0.05); prof_x[x8 + 5] = cos(x * 0.05)
		prof_x[x8 + 6] = sin(x * 0.06); prof_x[x8 + 7] = cos(x * 0.06)
	for y in range(sh):
		var y8 := y * 8
		prof_y[y8] = 25.5 * cos(y * 0.017); prof_y[y8 + 1] = 25.5 * sin(y * 0.017)
		prof_y[y8 + 2] = 51.0 * cos(y * 0.023); prof_y[y8 + 3] = -51.0 * sin(y * 0.023)
		prof_y[y8 + 4] = 10.2 * cos(y * 0.04); prof_y[y8 + 5] = 10.2 * sin(y * 0.04)
		prof_y[y8 + 6] = 76.5 * cos(y * 0.07); prof_y[y8 + 7] = -76.5 * sin(y * 0.07)

static func _ensure_shadow_lut() -> void:
	if not shadow_lut.is_empty():
		return
	var max_surf := 64
	surf_inv_sz.resize(max_surf); surf_ct.resize(max_surf); surf_is_grass.resize(max_surf); surf_lip.resize(max_surf)
	for s_raw in range(max_surf):
		var s := 1 if s_raw < 1 else s_raw
		var ig := (s <= 3 or (s >= 26 and s <= 31))
		surf_is_grass[s_raw] = 1 if ig else 0
		surf_inv_sz[s_raw] = 1.0 / (512.0 if ig else 128.0 if s == 4 else 192.0)
		var ct := 0.0
		var lip := 0.0
		if s in [1, 2, 3]:
			ct = float(3 + s)
			lip = float(8 + s)
		elif s == 4:
			ct = 7.0
			lip = 12.0
		elif s == 5:
			ct = 8.0
			lip = 13.0
		elif s >= 26 and s <= 31:
			ct = float(80 + s - 26)
			lip = float(90 + s - 26)
		elif s >= 6 and s <= 25:
			ct = float(16 + s - 5)
			lip = float(8 + s)
		else:
			ct = float(16 + s - 11)
			lip = float(8 + s)
		surf_ct[s_raw] = ct
		surf_lip[s_raw] = lip
	sqrt2_lut.resize(257)
	for i in range(257):
		sqrt2_lut[i] = sqrt(float(i)) * 2.0
	var max_g := maxi(36, TerrainTextures.ground_count() + 1)
	land_ox.resize(max_g); land_oy.resize(max_g)
	for id in range(1, max_g):
		var p := TerrainTextures.ground_offset(id)
		land_ox[id] = p.x
		land_oy[id] = p.y
	var max_w := 9
	wall_inv_tw.resize(max_w); wall_inv_th.resize(max_w)
	for wid in range(max_w):
		if wid == 3:
			wall_inv_tw[wid] = 0.003649635
			wall_inv_th[wid] = 0.013888889
		else:
			wall_inv_tw[wid] = 0.0025
			wall_inv_th[wid] = 0.0069444444
	shadow_lut.resize(577)
	for i in range(577):
		var d_sq := float(i) * 0.25
		if d_sq < 144.0:
			var dist := sqrt(d_sq)
			var falloff := 1.0 - dist / 12.0
			var tight := maxf(0.0, 1.0 - dist / 4.5)
			shadow_lut[i] = roundi(255.0 * (0.22 * pow(falloff, 1.55) + 0.10 * tight * tight))
		else:
			shadow_lut[i] = 0
	rim_stamps.resize(16)
	edge_lut.resize(16)
	poly_lut.resize(16)
	shadow_full_stamps.resize(16)
	shadow_int_stamps.resize(16)
	shadow_sx_stamps.resize(16)
	bank_stamps.resize(16)
	bank_sx_stamps.resize(16)
	for m in range(1, 16):
		var p_tris := PackedInt32Array()
		for poly in POLY[m]:
			var v0_id: int = poly[0]
			var p0_c: Vector2 = P4[v0_id]
			for k in range(1, poly.size() - 1):
				var v1_id: int = poly[k]; var v2_id: int = poly[k + 1]
				var p1_c: Vector2 = P4[v1_id]; var p2_c: Vector2 = P4[v2_id]
				var center: Vector2 = (p0_c + p1_c + p2_c) / 3.0
				var best_c := 0; var best_d := INF
				for c_idx in range(4):
					if (m & (1 << c_idx)) == 0: continue
					var p_c: Vector2 = P4[c_idx]
					var d_c: float = p_c.distance_squared_to(center)
					if d_c < best_d: best_d = d_c; best_c = c_idx
				p_tris.append_array(PackedInt32Array([v0_id, v1_id, v2_id, best_c]))
		poly_lut[m] = p_tris
	for m in range(1, 15):
		var ox_arr := PackedInt32Array()
		var oy_arr := PackedInt32Array()
		var rv_arr := PackedFloat32Array()
		for oy in range(-1, 3):
			for ox in range(-1, 3):
				if ox == 0 and oy == 0 and (m & 1) == 0: continue
				if ox == 1 and oy == 0 and (m & 2) == 0: continue
				if ox == 1 and oy == 1 and (m & 4) == 0: continue
				if ox == 0 and oy == 1 and (m & 8) == 0: continue
				var best_d := 64.0
				for pair in EDGE_PAIRS[m]:
					var p0: Vector2 = P4[pair[0]]; var p1: Vector2 = P4[pair[1]]
					var dx := p1.x - p0.x; var dy := p1.y - p0.y; var inv_len := 1.0 / (dx * dx + dy * dy)
					var px := float(ox * 4) - p0.x; var py := float(oy * 4) - p0.y
					var t := clampf((px * dx + py * dy) * inv_len, 0.0, 1.0)
					var ex := px - dx * t; var ey := py - dy * t
					var d := ex * ex + ey * ey
					if d < best_d: best_d = d
				if best_d < 64.0:
					ox_arr.append(ox + 1); oy_arr.append(oy + 1); rv_arr.append(sqrt(best_d))
		rim_stamps[m] = [ox_arr, oy_arr, rv_arr]

		var e_data := PackedFloat32Array()
		for pair in EDGE_PAIRS[m]:
			var p0: Vector2 = P4[pair[0]]; var p1: Vector2 = P4[pair[1]]
			var n := Vector2(p1.y - p0.y, p0.x - p1.x).normalized()
			var mx_l := (p0.x + p1.x) * 0.5; var my_l := (p0.y + p1.y) * 0.5
			var ox_own := roundi((mx_l - n.x * 1.52) * 0.25)
			var oy_own := roundi((my_l - n.y * 1.52) * 0.25)
			var da0 := p0.x * 0.78 + p0.y * 0.62; var db0 := p1.x * 0.78 + p1.y * 0.62
			e_data.append_array(PackedFloat32Array([p0.x, p0.y, p1.x, p1.y, n.x, n.y, da0, db0, float(ox_own), float(oy_own)]))
		edge_lut[m] = e_data

		var packed := PackedInt32Array()
		var int_packed := PackedInt32Array()
		var grid_vals := PackedInt32Array(); grid_vals.resize(15 * 15); grid_vals.fill(0)
		var touches_7 := ((m & 1) != 0) != ((m & 8) != 0)
		var touches_4 := ((m & 1) != 0) != ((m & 2) != 0)
		for oy in range(-6, 9):
			for ox in range(-6, 9):
				var best_val := 0
				for pair in EDGE_PAIRS[m]:
					var p0: Vector2 = P4[pair[0]]; var p1: Vector2 = P4[pair[1]]
					var dx := p1.x - p0.x; var dy := p1.y - p0.y; var inv_len := 1.0 / (dx * dx + dy * dy)
					var px := float(ox * 2) - p0.x; var py := float(oy * 2) - p0.y
					var t := clampf((px * dx + py * dy) * inv_len, 0.0, 1.0)
					var ex := px - dx * t; var ey := py - dy * t
					var d_sq := ex * ex + ey * ey
					if d_sq < 144.0:
						var v: int = shadow_lut[int(d_sq * 4.0)]
						if v > best_val: best_val = v
				grid_vals[(oy + 6) * 15 + (ox + 6)] = best_val
				if best_val > 0:
					packed.append(oy); packed.append(ox); packed.append(best_val)
					var covered_val := 0
					if touches_7:
						var dx7 := float(ox * 2); var dy7 := float(oy * 2) - 2.0
						var d7 := dx7 * dx7 + dy7 * dy7
						if d7 < 144.0:
							var v7: int = shadow_lut[int(d7 * 4.0)]
							if v7 > covered_val: covered_val = v7
					if touches_4:
						var dx4 := float(ox * 2) - 2.0; var dy4 := float(oy * 2)
						var d4 := dx4 * dx4 + dy4 * dy4
						if d4 < 144.0:
							var v4: int = shadow_lut[int(d4 * 4.0)]
							if v4 > covered_val: covered_val = v4
					if best_val > covered_val:
						int_packed.append(oy); int_packed.append(ox); int_packed.append(best_val)
		shadow_full_stamps[m] = packed
		shadow_int_stamps[m] = int_packed
		var sx_packed := PackedInt32Array()
		for k in range(0, int_packed.size(), 3):
			var oy := int_packed[k]; var ox := int_packed[k + 1]; var v_cur := int_packed[k + 2]
			var prev_ox := ox + 2
			var v_prev := grid_vals[(oy + 6) * 15 + (prev_ox + 6)] if prev_ox <= 8 else 0
			if v_cur > v_prev:
				sx_packed.append(oy); sx_packed.append(ox); sx_packed.append(v_cur)
		shadow_sx_stamps[m] = sx_packed
		var b_grid := PackedInt32Array(); b_grid.resize(15 * 15)
		var b_packed := PackedInt32Array()
		for oy in range(-6, 9):
			for ox in range(-6, 9):
				var best_b := 0
				for pair in EDGE_PAIRS[m]:
					var p0: Vector2 = P4[pair[0]]; var p1: Vector2 = P4[pair[1]]
					var dx := p1.x - p0.x; var dy := p1.y - p0.y; var inv_len := 1.0 / (dx * dx + dy * dy)
					var px := float(ox * 2) - p0.x; var py := float(oy * 2) - p0.y
					var t := clampf((px * dx + py * dy) * inv_len, 0.0, 1.0)
					var ex := px - dx * t; var ey := py - dy * t
					var d_sq := ex * ex + ey * ey
					if d_sq < 144.0:
						var dist_b := sqrt(d_sq)
						var vb := roundi(254.0 * (1.0 - dist_b / 12.0))
						if vb > best_b: best_b = vb
				b_grid[(oy + 6) * 15 + (ox + 6)] = best_b
				if best_b > 0:
					b_packed.append(oy); b_packed.append(ox); b_packed.append(best_b)
		bank_stamps[m] = b_packed
		var bsx_packed := PackedInt32Array()
		for k in range(0, b_packed.size(), 3):
			var oy := b_packed[k]; var ox := b_packed[k + 1]; var v_cur := b_packed[k + 2]
			var prev_ox := ox + 2
			var v_prev := b_grid[(oy + 6) * 15 + (prev_ox + 6)] if prev_ox <= 8 else 0
			if v_cur > v_prev:
				bsx_packed.append(oy); bsx_packed.append(ox); bsx_packed.append(v_cur)
		bank_sx_stamps[m] = bsx_packed

static func _pack_shadow_sw(st: PackedInt32Array, sw: int, stride_mul: int = 1) -> Array:
	var n := st.size() / 3
	var off := PackedInt32Array(); var val := PackedByteArray()
	off.resize(n); val.resize(n)
	for i in range(n):
		var k := i * 3
		off[i] = (st[k] * sw + st[k + 1]) * stride_mul
		val[i] = st[k + 2]
	return [off, val]

static func _ensure_fast_shadow(sw: int) -> void:
	if shadow_fast_sw == sw:
		return
	shadow_fast_sw = sw
	shadow_fast_int.resize(16); shadow_fast_sx.resize(16)
	bank_fast_int.resize(16); bank_fast_sx.resize(16)
	for m in range(1, 15):
		shadow_fast_int[m] = _pack_shadow_sw(shadow_int_stamps[m], sw, 1)
		shadow_fast_sx[m] = _pack_shadow_sw(shadow_sx_stamps[m], sw, 1)
		bank_fast_int[m] = _pack_shadow_sw(bank_stamps[m], sw, 4)
		bank_fast_sx[m] = _pack_shadow_sw(bank_sx_stamps[m], sw, 4)

static func _ensure_soil_lut(atlas: Dictionary) -> void:
	if not atlas.has("grass") or atlas.grass.size() < 2048:
		return
	var sig: PackedByteArray = atlas.grass.slice(1024, 1088)
	if not soil_lut.is_empty() and soil_lut_sig == sig:
		return
	soil_lut_sig = sig
	soil_lut.resize(256 * 256 * 3)
	grass_lut.resize(256 * 256 * 4)
	grass_x_lut.resize(512); grass_y_lut.resize(512)
	for i in range(512):
		var m := i if i < 256 else 511 - i
		grass_x_lut[i] = m * 4
		grass_y_lut[i] = m * 1024
	if gp_byte_lut.is_empty():
		gp_byte_lut.resize(9)
		for k in range(9):
			var r_t := PackedInt32Array(); r_t.resize(256)
			var g_t := PackedInt32Array(); g_t.resize(256)
			var b_t := PackedInt32Array(); b_t.resize(256)
			var lr_t := PackedInt32Array(); lr_t.resize(256)
			var lg_t := PackedInt32Array(); lg_t.resize(256)
			var lb_t := PackedInt32Array(); lb_t.resize(256)
			var mr := gp_mr[k]; var mg := gp_mg[k]; var mb := gp_mb[k]
			var mlr := gp_mlr[k]; var mlg := gp_mlg[k]; var mlb := gp_mlb[k]
			var cr := gp_cr[k]; var cg := gp_cg[k]; var cb := gp_cb[k]
			for v in range(256):
				r_t[v] = clampi(roundi(mr * v + cr), 0, 255)
				g_t[v] = clampi(roundi(mg * v + cg), 0, 255)
				b_t[v] = clampi(roundi(mb * v + cb), 0, 255)
				lr_t[v] = roundi(mlr * v)
				lg_t[v] = roundi(mlg * v)
				lb_t[v] = roundi(mlb * v)
			gp_byte_lut[k] = [r_t, g_t, b_t, lr_t, lg_t, lb_t]
	var ix_arr := PackedInt32Array(); ix_arr.resize(256)
	var ix_next_arr := PackedInt32Array(); ix_next_arr.resize(256)
	var fx_arr := PackedFloat32Array(); fx_arr.resize(256)
	var g_ix_arr := PackedInt32Array(); g_ix_arr.resize(256)
	var g_ix_next_arr := PackedInt32Array(); g_ix_next_arr.resize(256)
	var g_fx_arr := PackedFloat32Array(); g_fx_arr.resize(256)
	for i in range(256):
		var s: float = (1.0 - absf(fmod((i + 0.5) / 128.0, 2.0) - 1.0)) * 127.0
		var iv := int(s)
		ix_arr[i] = iv
		ix_next_arr[i] = mini(127, iv + 1)
		fx_arr[i] = s - iv
		var gs: float = ((i + 0.5) / 256.0) * 255.0
		var giv := int(gs)
		g_ix_arr[i] = giv
		g_ix_next_arr[i] = mini(255, giv + 1)
		g_fx_arr[i] = gs - giv
	var grass: PackedByteArray = atlas.grass
	for y in range(256):
		var iy := ix_arr[y]; var iy_next := ix_next_arr[y]; var fy := fx_arr[y]
		var row_a := iy * 1024 + 256; var row_c := iy_next * 1024 + 256
		var giy := g_ix_arr[y]; var giy_next := g_ix_next_arr[y]; var gfy := g_fx_arr[y]
		var grow_a := giy * 1024; var grow_c := giy_next * 1024
		var row_offset := y * 256 * 3
		var grow_offset := y * 256 * 4
		for x in range(256):
			var ix := ix_arr[x]; var ix_next := ix_next_arr[x]; var fx := fx_arr[x]
			var i_a := (row_a + ix) * 4; var i_b := (row_a + ix_next) * 4
			var i_c := (row_c + ix) * 4; var i_d := (row_c + ix_next) * 4
			var a := Vector3(grass[i_a], grass[i_a + 1], grass[i_a + 2])
			var b := Vector3(grass[i_b], grass[i_b + 1], grass[i_b + 2])
			var c := Vector3(grass[i_c], grass[i_c + 1], grass[i_c + 2])
			var d := Vector3(grass[i_d], grass[i_d + 1], grass[i_d + 2])
			var color := a.lerp(b, fx).lerp(c.lerp(d, fx), fy)
			var lut_idx := row_offset + x * 3
			soil_lut[lut_idx] = roundi(color.x)
			soil_lut[lut_idx + 1] = roundi(color.y)
			soil_lut[lut_idx + 2] = roundi(color.z)
			var gix := g_ix_arr[x]; var gix_next := g_ix_next_arr[x]; var gfx := g_fx_arr[x]
			var gi_a := (grow_a + gix) * 4; var gi_b := (grow_a + gix_next) * 4
			var gi_c := (grow_c + gix) * 4; var gi_d := (grow_c + gix_next) * 4
			var ga := Vector3(grass[gi_a], grass[gi_a + 1], grass[gi_a + 2])
			var gb := Vector3(grass[gi_b], grass[gi_b + 1], grass[gi_b + 2])
			var gc := Vector3(grass[gi_c], grass[gi_c + 1], grass[gi_c + 2])
			var gd := Vector3(grass[gi_d], grass[gi_d + 1], grass[gi_d + 2])
			var gcolor := ga.lerp(gb, gfx).lerp(gc.lerp(gd, gfx), gfy)
			var glut_idx := grow_offset + x * 4
			var gr_i := roundi(gcolor.x); var gg_i := roundi(gcolor.y); var gb_i := roundi(gcolor.z)
			grass_lut[glut_idx] = gr_i
			grass_lut[glut_idx + 1] = gg_i
			grass_lut[glut_idx + 2] = gb_i
			grass_lut[glut_idx + 3] = roundi(0.299 * gr_i + 0.587 * gg_i + 0.114 * gb_i)

static func pack_mesh_arrays(values: PackedFloat32Array) -> Array:
	var n := values.size() / 10
	if n == 0:
		return []
	var positions := PackedVector3Array(); var uv := PackedVector2Array()
	var c0 := PackedFloat32Array(); var c1 := PackedFloat32Array()
	positions.resize(n); uv.resize(n); c0.resize(n * 4); c1.resize(n * 4)
	for i in range(n):
		var k := i * 10; var i4 := i * 4
		positions[i] = Vector3(values[k], values[k + 2], values[k + 1])
		uv[i] = Vector2(values[k + 3], values[k + 4])
		c0[i4] = values[k + 5]; c0[i4 + 1] = values[k + 6]; c0[i4 + 2] = values[k + 7]; c0[i4 + 3] = values[k + 8]
		c1[i4] = values[k + 9]
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions; arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_CUSTOM0] = c0; arrays[Mesh.ARRAY_CUSTOM1] = c1
	return arrays

static func unpack_mesh_arrays(arrays: Array) -> PackedFloat32Array:
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_VERTEX].is_empty():
		return PackedFloat32Array()
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv_arr: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var c0: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var c1: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM1]
	var n := pos.size()
	var out := PackedFloat32Array()
	out.resize(n * 10)
	for i in range(n):
		var k := i * 10
		var i4 := i * 4
		var p := pos[i]
		var u := uv_arr[i]
		out[k] = p.x; out[k + 1] = p.z; out[k + 2] = p.y
		out[k + 3] = u.x; out[k + 4] = u.y
		out[k + 5] = c0[i4]; out[k + 6] = c0[i4 + 1]; out[k + 7] = c0[i4 + 2]; out[k + 8] = c0[i4 + 3]
		out[k + 9] = c1[i4]
	return out

func run(snapshot: Dictionary,previous: Dictionary,art: Dictionary,request: Dictionary) -> void:
	var started:=Time.get_ticks_usec()
	data=snapshot.data;nx=snapshot.grid.nx;ny=snapshot.grid.ny;w=nx*4;h=ny*4;cache=previous;atlas=art
	_ensure_soil_lut(atlas)
	_ensure_shadow_lut()
	_ensure_fast_shadow(w / 2 + 1)
	var rect:Rect2i=request.rect.intersection(Rect2i(0,0,w,h))
	var chunks:={}
	var chunk_arrays:={}
	var chunk_split_arrays:={}
	var height_changed:bool=request.geometry and request.get("height_changed",true)
	var need_geom:bool=request.geometry or (request.water and (int(request.get("water_levels", 31)) & 30) != 0)
	if need_geom:
		var sub_arrays: Dictionary = cache.get("sub_arrays", {})
		var sub_surf: Dictionary = cache.get("sub_surf", {})
		var sub_rim: Dictionary = cache.get("sub_rim", {})
		cache["sub_arrays"] = {}
		cache["sub_surf"] = {}
		cache["sub_rim"] = {}
		var g_rect:Rect2i=request.get("geom_rect",Rect2i()).intersection(Rect2i(0,0,w,h))
		if not g_rect.has_area():g_rect=rect
		var sub_dirty:=(g_rect.grow(8) if height_changed else g_rect).intersection(Rect2i(0,0,w,h))
		var sx0:=sub_dirty.position.x/(SUB*4);var sx1:=ceili(float(sub_dirty.end.x)/(SUB*4))
		var sy0:=sub_dirty.position.y/(SUB*4);var sy1:=ceili(float(sub_dirty.end.y)/(SUB*4))
		var touched_chunks:={}
		var dirty_subs:=PackedInt32Array()
		var ds_sx0:=sx1;var ds_sx1:=sx0;var ds_sy0:=sy1;var ds_sy1:=sy0
		var need_new_rim:=height_changed
		for sy in range(sy0,sy1):
			for sx in range(sx0,sx1):
				var skey:=(sy<<16)|sx
				if not height_changed:
					if sub_arrays.has(skey):
						if sub_arrays[skey].is_empty():continue
						var sh:=_subchunk_surf_hash(sx,sy)
						if int(sub_surf.get(skey,-1))==sh:continue
						sub_surf[skey]=sh
					elif not _subchunk_has_height(sx,sy):
						sub_arrays[skey]=[]
						touched_chunks[Vector2i(sx/4,sy/4)]=true
						continue
					else:
						sub_surf[skey]=_subchunk_surf_hash(sx,sy)
					if not sub_rim.has(skey):need_new_rim=true
				else:
					if not _subchunk_has_height(sx,sy):
						if not sub_arrays.has(skey) or not sub_arrays[skey].is_empty():
							sub_arrays[skey]=[]
							touched_chunks[Vector2i(sx/4,sy/4)]=true
						continue
					sub_surf[skey]=_subchunk_surf_hash(sx,sy)
				dirty_subs.append(skey)
				if sx<ds_sx0:ds_sx0=sx
				if sx+1>ds_sx1:ds_sx1=sx+1
				if sy<ds_sy0:ds_sy0=sy
				if sy+1>ds_sy1:ds_sy1=sy+1
		if not dirty_subs.is_empty():
			var shared:Dictionary={}
			if need_new_rim:
				var union_box:=Rect2i(ds_sx0*SUB,ds_sy0*SUB,mini(nx,ds_sx1*SUB)-ds_sx0*SUB,mini(ny,ds_sy1*SUB)-ds_sy0*SUB)
				shared=_build_shared_rim(union_box)
			for i_ds in range(dirty_subs.size()):
				var skey:=dirty_subs[i_ds]
				var sx:=skey&0xffff;var sy:=skey>>16
				var sr:Dictionary=shared if need_new_rim else sub_rim[skey]
				if need_new_rim:sub_rim[skey]=shared
				sub_arrays[skey]=_subchunk_direct(sx,sy,sr.rim,sr.has,sr.ex0,sr.ey0,sr.rw)
				touched_chunks[Vector2i(sx/4,sy/4)]=true
		var max_sx:=nx/SUB;var max_sy:=ny/SUB
		for ckey in touched_chunks:
			var cx:int=ckey.x;var cy:int=ckey.y
			var pos:=PackedVector3Array();var uv:=PackedVector2Array()
			var c0:=PackedFloat32Array();var c1:=PackedFloat32Array()
			var c_shared:Dictionary={}
			for sy in range(cy*4,mini(max_sy,cy*4+4)):
				for sx in range(cx*4,mini(max_sx,cx*4+4)):
					var skey:=(sy<<16)|sx
					if not sub_arrays.has(skey):
						if not _subchunk_has_height(sx,sy):
							sub_arrays[skey]=[]
						else:
							if c_shared.is_empty():
								c_shared=_build_shared_rim(Rect2i(cx*CHUNK,cy*CHUNK,mini(CHUNK,nx-cx*CHUNK),mini(CHUNK,ny-cy*CHUNK)))
							sub_rim[skey]=c_shared
							sub_arrays[skey]=_subchunk_direct(sx,sy,c_shared.rim,c_shared.has,c_shared.ex0,c_shared.ey0,c_shared.rw)
							sub_surf[skey]=_subchunk_surf_hash(sx,sy)
					var sa:Array=sub_arrays[skey]
					if not sa.is_empty():
						pos.append_array(sa[0]);uv.append_array(sa[1]);c0.append_array(sa[2]);c1.append_array(sa[3])
			if pos.is_empty():
				chunk_arrays[ckey]=[]
			else:
				var arr:=[];arr.resize(Mesh.ARRAY_MAX)
				arr[Mesh.ARRAY_VERTEX]=pos;arr[Mesh.ARRAY_TEX_UV]=uv
				arr[Mesh.ARRAY_CUSTOM0]=c0;arr[Mesh.ARRAY_CUSTOM1]=c1
				chunk_arrays[ckey]=arr
			chunk_split_arrays[ckey]=Terrain.split_chunk_arrays(chunk_arrays[ckey])
			chunks[ckey]=chunk_arrays[ckey]
		cache["sub_arrays"]=sub_arrays
		cache["sub_surf"]=sub_surf
		cache["sub_rim"]=sub_rim
		if height_changed:_shadow(sub_dirty)
	var tops_changed:=false
	if request.land:tops_changed=_ground(rect)
	var shore_changed:=false
	var profile_changed:=false
	if request.water:
		var w_res:=_water(rect, int(request.get("water_levels", 31)))
		shore_changed=bool(w_res["shore"])
		profile_changed=bool(w_res["profile"])
	var water_edges:={}
	var has_nearby_water: bool = bool(request.water)
	if request.geometry or request.water:
		var b_base:Rect2i=request.get("geom_rect",rect) if request.geometry else rect
		var b_area:Rect2i=b_base.grow(8).intersection(Rect2i(0,0,w,h))
		if not b_area.has_area():b_area=rect.grow(8).intersection(Rect2i(0,0,w,h))
		if not has_nearby_water:
			has_nearby_water=_has_water_near(b_area.grow(32))
		if height_changed or not cache.get("banks_init",false):
			if _banks(b_area):shore_changed=true
		if _plateau_shore_surface(b_area):shore_changed=true
	var expected_state_bytes:=(nx + 1) * (ny + 1) * 4
	var had_valid_state: bool = ((cache.get("state", PackedByteArray()) as PackedByteArray).size() == expected_state_bytes)
	var req_state: bool = bool(request.get("state", request.geometry or request.land or request.get("grass", false) or not request.water))
	var state_changed: bool = (not had_valid_state) or (rect.has_area() and req_state)
	if state_changed:
		var state: PackedByteArray
		var h_arr:PackedByteArray=data.height;var g_arr:PackedByteArray=data.ground;var gm_arr:PackedByteArray=data.groundMaterial;var gt_arr:PackedByteArray=data.grassTint
		var sg_arr:PackedByteArray=data.get("softGrass",PackedByteArray());var has_sg:=sg_arr.size()==(nx+1)*(ny+1)
		var gr_blend:PackedByteArray=data.get("grassBlend",PackedByteArray());var has_gb:=gr_blend.size()==(nx+1)*(ny+1)*9
		if had_valid_state:
			state = cache.state
			cache.state = PackedByteArray()
			if rect.has_area():
				var gx0 := maxi(0, (rect.position.x - 4) / 4)
				var gy0 := maxi(0, (rect.position.y - 4) / 4)
				var gx1 := mini(nx, ceili(float(rect.end.x + 4) / 4))
				var gy1 := mini(ny, ceili(float(rect.end.y + 4) / 4))
				var stride: int = (nx + 1) * 4
				for gy in range(gy0, gy1 + 1):
					var row_start := gy * stride
					var model_row := gy * (nx + 1)
					for gx in range(gx0, gx1 + 1):
						var i := model_row + gx
						var base := row_start + gx * 4
						state[base] = h_arr[i]
						state[base + 1] = g_arr[i]
						if has_sg and sg_arr[i] > 0:
							var gt_v := int(gt_arr[i])
							var i9 := i * 9
							var dga := clampi(gt_v - 1, 0, 8)
							if not has_gb or gr_blend[i9 + dga] == 255:
								state[base + 2] = 128
								state[base + 3] = gt_v
							else:
								var g0 := -1; var w0 := -1
								var g1 := -1; var w1 := -1
								for gk in range(9):
									var gw := int(gr_blend[i9 + gk])
									if gw > w0:
										g1 = g0; w1 = w0
										g0 = gk; w0 = gw
									elif gw > w1:
										g1 = gk; w1 = gw
								if w1 <= 0 or g1 < 0:
									state[base + 2] = 128
									state[base + 3] = (g0 + 1) if g0 >= 0 else gt_v
								else:
									if g0 > g1:
										var tg := g0; g0 = g1; g1 = tg
										var tw := w0; w0 = w1; w1 = tw
									var w1_7 := clampi(roundi(float(w1) * 127.0 / float(maxi(1, w0 + w1))), 1, 127)
									state[base + 2] = 128 | w1_7
									state[base + 3] = (g0 + 1) | ((g1 + 1) << 4)
						else:
							state[base + 2] = gm_arr[i]
							state[base + 3] = gt_arr[i]
		else:
			state = PackedByteArray()
			state.resize(expected_state_bytes)
			for i in range((nx + 1) * (ny + 1)):
				var base := i * 4
				state[base] = h_arr[i]
				state[base + 1] = g_arr[i]
				if has_sg and sg_arr[i] > 0:
					var gt_v := int(gt_arr[i])
					var i9 := i * 9
					var dga := clampi(gt_v - 1, 0, 8)
					if not has_gb or gr_blend[i9 + dga] == 255:
						state[base + 2] = 128
						state[base + 3] = gt_v
					else:
						var g0 := -1; var w0 := -1
						var g1 := -1; var w1 := -1
						for gk in range(9):
							var gw := int(gr_blend[i9 + gk])
							if gw > w0:
								g1 = g0; w1 = w0
								g0 = gk; w0 = gw
							elif gw > w1:
								g1 = gk; w1 = gw
						if w1 <= 0 or g1 < 0:
							state[base + 2] = 128
							state[base + 3] = (g0 + 1) if g0 >= 0 else gt_v
						else:
							if g0 > g1:
								var tg := g0; g0 = g1; g1 = tg
								var tw := w0; w0 = w1; w1 = tw
							var w1_7 := clampi(roundi(float(w1) * 127.0 / float(maxi(1, w0 + w1))), 1, 127)
							state[base + 2] = 128 | w1_7
							state[base + 3] = (g0 + 1) | ((g1 + 1) << 4)
				else:
					state[base + 2] = gm_arr[i]
					state[base + 3] = gt_arr[i]
		cache.state=state
	var had_valid_lip: bool = ((cache.get("lip", PackedByteArray()) as PackedByteArray).size() == expected_state_bytes)
	var lip_changed: bool = false
	if data.has("grassColor") and data.grassColor.size() == expected_state_bytes:
		cache.lip = data.grassColor
		lip_changed = bool(request.get("grass", false)) or not had_valid_lip
	elif not had_valid_lip:
		var blank_lip := PackedByteArray(); blank_lip.resize(expected_state_bytes); blank_lip.fill(0)
		cache.lip = blank_lip
		lip_changed = true
	var mx_b := maxi(1, w / 16)
	var my_b := maxi(1, h / 16)
	var prev_gp: PackedByteArray = cache.get("ground_part", PackedByteArray())
	cache["ground_part"] = PackedByteArray()
	var ground_arrays: Dictionary = {}
	if state_changed or lip_changed or prev_gp.size() != mx_b * my_b:
		var gp_rect: Rect2i = Rect2i(0, 0, w, h) if (not had_valid_state or not had_valid_lip) else rect
		var gp_upd: Dictionary = Terrain.update_partitioned_ground_arrays(w, h, cache.state, cache.lip, prev_gp, gp_rect)
		cache["ground_part"] = gp_upd["part"]
		if bool(gp_upd["changed"]):
			ground_arrays = {"meadow": gp_upd["meadow"], "land": gp_upd["land"], "border": gp_upd["border"]}
	else:
		cache["ground_part"] = prev_gp
	var water_meshes: Dictionary = {}
	var had_water_display := bool(cache.get("water_display_init", false))
	var water_levels_built := 0
	if request.water or not had_water_display:
		water_levels_built = 31 if not had_water_display else int(request.get("water_levels", 31))
		if water_levels_built == 0: water_levels_built = 31
		var w_bytes: PackedByteArray = cache.get("water", PackedByteArray())
		if w_bytes.size() >= mx_b * my_b * 20:
			for lvl in range(5):
				if (water_levels_built & (1 << lvl)) == 0: continue
				var occ := false
				for wi in range(lvl * mx_b * my_b * 4, (lvl + 1) * mx_b * my_b * 4, 4):
					if w_bytes[wi] > 0: occ = true; break
				if not occ:
					water_meshes[lvl] = {"occupied": false}
				else:
					water_meshes[lvl] = {
						"occupied": true,
						"wet": Terrain.build_sparse_water_positions(w, h, lvl, w_bytes, mx_b, my_b, true),
						"water": Terrain.build_sparse_water_positions(w, h, lvl, w_bytes, mx_b, my_b, false),
					}
			cache["water_display_init"] = true
	var shore_pending_prev: bool = bool(cache.get("shore_gpu_pending", false))
	var shore_gpu_sync: bool = false
	if shore_changed or shore_pending_prev:
		if bool(request.water) or has_nearby_water:
			shore_gpu_sync = true
			cache["shore_gpu_pending"] = false
		else:
			cache["shore_gpu_pending"] = true
	var tex_dirty := {
		"state": state_changed,
		"contact": height_changed,
		"tops": tops_changed,
		"water": bool(request.water),
		"shore": shore_gpu_sync,
		"profile": profile_changed,
		"lip": lip_changed,
	}
	var dims_map := {
		"state": Vector3i(nx + 1, ny + 1, 4),
		"contact": Vector3i(w / 2 + 1, h / 2 + 1, 1),
		"water": Vector3i(w / 16, h / 16 * 5, 4),
		"shore": Vector3i(w / 2 + 1, (h / 2 + 1) * 5, 4),
		"profile": Vector3i(w / 2 + 1, (h / 2 + 1) * 5, 4),
		"tops": Vector3i(maxi(1024, w), 512 + h, 4),
		"lip": Vector3i(nx + 1, ny + 1, 4),
	}
	var built_images: Dictionary = {}
	for tkey in tex_dirty:
		if tex_dirty[tkey] and cache.has(tkey):
			var td: Vector3i = dims_map[tkey]
			var bytes_ref: PackedByteArray = cache[tkey]
			if bytes_ref.size() == td.x * td.y * td.z:
				built_images[tkey] = Image.create_from_data(td.x, td.y, false, Image.FORMAT_R8 if td.z == 1 else Image.FORMAT_RGBA8, bytes_ref)
	var t_end:=Time.get_ticks_usec()
	var out_cache:=cache;cache={}
	result={
		"cache":out_cache,
		"chunks":chunks,
		"chunk_arrays":chunk_arrays,
		"chunk_split_arrays":chunk_split_arrays,
		"ground_arrays":ground_arrays,
		"water_meshes":water_meshes,
		"water_levels_built":water_levels_built,
		"water_edges":water_edges,
		"tex_dirty":tex_dirty,
		"images":built_images,
		"shore_changed":shore_changed,
		"profile_changed":profile_changed,
		"revision":request.revision,
		"request":request,
		"milliseconds":(t_end-started)/1000.0
	}

func _has_water_near(area: Rect2i) -> bool:
	var cl := area.intersection(Rect2i(0, 0, w, h))
	if not cl.has_area():
		return false
	var mx_w := w / 16
	var my_w := h / 16
	var wx0 := maxi(0, cl.position.x / 16)
	var wx1 := mini(mx_w, ceili(float(cl.end.x) / 16.0))
	var wy0 := maxi(0, cl.position.y / 16)
	var wy1 := mini(my_w, ceili(float(cl.end.y) / 16.0))
	if data.has("water"):
		var w_field: PackedByteArray = data.water
		var ws := mx_w + 1
		var wn := ws * (my_w + 1)
		if w_field.size() >= wn * 5:
			for lvl in range(5):
				var lbase := lvl * wn
				for wy in range(wy0, wy1 + 1):
					var wrow := lbase + wy * ws
					for wx in range(wx0, wx1 + 1):
						if w_field[wrow + wx] > 0:
							return true
	var w_cache: PackedByteArray = cache.get("water", PackedByteArray())
	if w_cache.size() >= mx_w * my_w * 20:
		var cx1 := mini(mx_w - 1, wx1)
		var cy1 := mini(my_w - 1, wy1)
		for lvl in range(5):
			var lbase_c := lvl * mx_w * my_w * 4
			for cy in range(wy0, cy1 + 1):
				var crow := lbase_c + cy * mx_w * 4
				for cx in range(wx0, cx1 + 1):
					if w_cache[crow + cx * 4] > 0:
						return true
	return false

func _mask(x:int,y:int,level:int,water:bool=false)->int:
	var stride: int=nx/4+1 if water else nx+1
	var i:int=level*(nx/4+1)*(ny/4+1)+y*stride+x if water else y*stride+x
	var field:PackedByteArray=data.water if water else data.height
	return (1 if (field[i]>0 if water else field[i]>=level) else 0)|(2 if (field[i+1]>0 if water else field[i+1]>=level) else 0)|(4 if (field[i+stride+1]>0 if water else field[i+stride+1]>=level) else 0)|(8 if (field[i+stride]>0 if water else field[i+stride]>=level) else 0)

static func is_grass(surface:int)->bool:
	return surface in [1, 2, 3] or (surface >= 26 and surface <= 31)

static func cap_type(surface:int)->int:
	if surface >= 26 and surface <= 31:
		return 80 + surface - 26
	if surface in [1, 2, 3, 4, 5]:
		return 3 + surface
	if surface >= 6 and surface <= 25:
		return 16 + surface - 5
	return 16 + surface - 11

static func vertex(out:PackedFloat32Array,p:Vector2,z:float,uv:Vector2,type:float,normal:Vector2=Vector2.ZERO,rim:float=0,head:float=0)->void:
	var idx:=out.size();out.resize(idx+10)
	out[idx]=p.x;out[idx+1]=p.y;out[idx+2]=z
	out[idx+3]=uv.x;out[idx+4]=uv.y;out[idx+5]=type
	out[idx+6]=normal.x;out[idx+7]=normal.y
	out[idx+8]=rim;out[idx+9]=head

func _owner(x:int,y:int,level:int,center:Vector2)->int:
	var owner:=0;var best:=INF
	for k in range(4):
		var p:Vector2=Vector2(x*4.0,y*4.0)+P4[k];var i:=int(p.y*.25)*(nx+1)+int(p.x*.25)
		if data.height[i]<level:continue
		var d:=p.distance_squared_to(center)
		if d<best:best=d;owner=i
	return owner

func _subchunk_has_height(sx:int,sy:int)->bool:
	var x0:=sx*SUB;var y0:=sy*SUB
	var x1:=mini(nx,x0+SUB);var y1:=mini(ny,y0+SUB)
	var h_field:PackedByteArray=data.height;var stride:=nx+1
	for y in range(y0,y1+1):
		var row:=y*stride
		for x in range(x0,x1+1):
			if h_field[row+x]>0:return true
	return false

func _subchunk_surf_hash(sx:int,sy:int)->int:
	var x0:=sx*SUB;var y0:=sy*SUB
	var x1:=mini(nx,x0+SUB);var y1:=mini(ny,y0+SUB)
	var s_field:PackedByteArray=data.surface;var m_field:PackedByteArray=data.material
	var stride:=nx+1;var hv:=2166136261
	for y in range(y0,y1+1):
		var row:=y*stride
		for x in range(x0,x1+1):
			var i:=row+x
			hv=((hv^((s_field[i]<<8)|m_field[i]))*16777619)&0x7fffffff
	if data.has("water"):
		var w_field:PackedByteArray=data.water;var mx:=nx/4;var my:=ny/4;var wn:=(mx+1)*(my+1);var ws:=mx+1
		var wx0:=maxi(0,x0/4-1);var wx1:=mini(mx,x1/4+1)
		var wy0:=maxi(0,y0/4-1);var wy1:=mini(my,y1/4+1)
		for lvl in range(1,5):
			var lbase:=lvl*wn
			for wy in range(wy0,wy1+1):
				var wrow:=lbase+wy*ws
				for wx in range(wx0,wx1+1):
					hv=((hv^w_field[wrow+wx])*16777619)&0x7fffffff
	return hv

func _build_shared_rim(cell_box:Rect2i)->Dictionary:
	var edge_area:=cell_box.grow(2).intersection(Rect2i(0,0,nx,ny))
	var ex0:=edge_area.position.x;var ey0:=edge_area.position.y
	var ex1:=edge_area.end.x;var ey1:=edge_area.end.y
	var ew:=ex1-ex0;var eh:=ey1-ey0
	var rw:=ew+3;var rh:=eh+3
	var h_field:PackedByteArray=data.height
	var stride:=nx+1
	var max_h:=0
	for y in range(ey0,ey1+1):
		var row:=y*stride
		for x in range(ex0,ex1+1):
			var hv:int=h_field[row+x]
			if hv>max_h:max_h=hv
	var rim_levels:=[]
	rim_levels.resize(max_h+1)
	var has_rim_levels:=[]
	has_rim_levels.resize(max_h+1)
	if max_h==0:
		return {"rim":rim_levels,"has":has_rim_levels,"ex0":ex0,"ey0":ey0,"rw":rw}
	var rw_stamps:=[]
	rw_stamps.resize(16)
	for m in range(1,15):
		var st:Array=rim_stamps[m]
		var st_ox:PackedInt32Array=st[0];var st_oy:PackedInt32Array=st[1]
		var offs:=PackedInt32Array();offs.resize(st_ox.size())
		for k in range(st_ox.size()):offs[k]=st_oy[k]*rw+st_ox[k]
		rw_stamps[m]=[offs,st[2]]
	for level in range(1,max_h+1):
		var rim:=PackedFloat32Array()
		var has_rim:=false
		for cy in range(ey0,ey1):
			var row:=cy*stride;var row_next:=row+stride
			var r_base:=(cy-ey0)*rw-ex0
			var cx:=ex0
			while cx<ex1:
				var i:=row+cx
				var m:=(1 if h_field[i]>=level else 0)|(2 if h_field[i+1]>=level else 0)|(4 if h_field[row_next+cx+1]>=level else 0)|(8 if h_field[row_next+cx]>=level else 0)
				if m!=0 and m!=15:
					if not has_rim:
						has_rim=true;rim.resize(rw*rh);rim.fill(8.0)
					var pair_st:Array=rw_stamps[m]
					var offs:PackedInt32Array=pair_st[0];var st_rv:PackedFloat32Array=pair_st[1]
					var cell_base:=r_base+cx
					for k in range(offs.size()):
						var r_idx:=cell_base+offs[k]
						var rv:=st_rv[k]
						if rv<rim[r_idx]:rim[r_idx]=rv
				cx+=1
		rim_levels[level]=rim
		has_rim_levels[level]=has_rim
	return {"rim":rim_levels,"has":has_rim_levels,"ex0":ex0,"ey0":ey0,"rw":rw}

func _subchunk_direct(sx:int,sy:int,rim_levels:Array,has_rim_levels:Array,ex0:int,ey0:int,rw:int)->Array:
	var area:=Rect2i(sx*SUB,sy*SUB,mini(SUB,nx-sx*SUB),mini(SUB,ny-sy*SUB))
	var h_field:PackedByteArray=data.height;var s_field:PackedByteArray=data.surface;var m_field:PackedByteArray=data.material
	var stride:=nx+1
	var max_h:=0;var min_h:=255
	for y in range(area.position.y,area.end.y+1):
		var row:=y*stride
		for x in range(area.position.x,area.end.x+1):
			var hv:int=h_field[row+x]
			if hv>max_h:max_h=hv
			if hv<min_h:min_h=hv
	if max_h==0:return []
	var has_lvl:=PackedByteArray();has_lvl.resize(max_h+1)
	for y in range(area.position.y,area.end.y+1):
		var row:=y*stride
		for x in range(area.position.x,area.end.x+1):
			has_lvl[h_field[row+x]]=1
	var v_cap:=128
	var pos:=PackedVector3Array();pos.resize(v_cap)
	var uv:=PackedVector2Array();uv.resize(v_cap)
	var c0:=PackedFloat32Array();c0.resize(v_cap*4)
	var c1:=PackedFloat32Array();c1.resize(v_cap*4)
	var vi:=0
	var cy0:=area.position.y;var cy1:=area.end.y
	var cx0:=area.position.x;var cx1:=area.end.x
	var px4:=p4_x;var py4:=p4_y
	var s_inv:=surf_inv_sz;var s_ct:=surf_ct;var s_ig:=surf_is_grass;var s_lip:=surf_lip
	for level in range(1,max_h+1):
		if min_h>level or has_lvl[level]==0:continue
		var rim:PackedFloat32Array=rim_levels[level]
		var has_rim:bool=has_rim_levels[level]
		var z_lvl:=level*36.0
		for y in range(cy0,cy1):
			var row:=y*stride;var r_row:=(y-ey0+1)*rw-ex0+1;var x:=cx0
			var by:=y*4.0;var by_d:=by*0.62
			while x<cx1:
				var i:=row+x
				var h0:int=h_field[i];var h1:int=h_field[i+1];var h2:int=h_field[i+stride+1];var h3:int=h_field[i+stride]
				if h0!=level and h1!=level and h2!=level and h3!=level:x+=1;continue
				var mask:=(1 if h0>=level else 0)|(2 if h1>=level else 0)|(4 if h2>=level else 0)|(8 if h3>=level else 0)
				var right:=x+1
				var s1:int=s_field[i+1];if s1<1:s1=1
				var s3:int=s_field[i+stride];if s3<1:s3=1
				if mask==15:
					if h0!=level or h1!=level or h2!=level or h3!=level:
						var s_lvl:=s1
						if h1==level:s_lvl=s1
						elif h3==level:s_lvl=s3
						elif h0==level:
							s_lvl=s_field[i];if s_lvl<1:s_lvl=1
						elif h2==level:
							s_lvl=s_field[i+stride+1];if s_lvl<1:s_lvl=1
						s1=s_lvl;s3=s_lvl
					var r0:=r_row+x
					var rv0:=rim[r0] if has_rim else 8.0
					var rv1:=rim[r0+1] if has_rim else 8.0
					var rv2:=rim[r0+rw+1] if has_rim else 8.0
					var rv3:=rim[r0+rw] if has_rim else 8.0
					if s1==s3:
						var surf_grass:bool=(s_ig[s1]!=0)
						if h0==level and h1==level and h2==level and h3==level and (not surf_grass or not has_rim or (rv0>=8.0 and rv1>=8.0 and rv2>=8.0 and rv3>=8.0)):
							while right<cx1:
								var ir:=row+right
								if h_field[ir]!=level or h_field[ir+1]!=level or h_field[ir+stride]!=level or h_field[ir+stride+1]!=level:break
								var sr1:int=s_field[ir+1];var sr3:int=s_field[ir+stride]
								if (1 if sr1<1 else sr1)!=s1 or (1 if sr3<1 else sr3)!=s1:break
								if surf_grass and has_rim:
									var rr:=r_row+right
									if rim[rr]<8.0 or rim[rr+1]<8.0 or rim[rr+rw]<8.0 or rim[rr+rw+1]<8.0:break
								right+=1
							rv0=8.0;rv1=8.0;rv2=8.0;rv3=8.0
						if vi+6>v_cap:
							v_cap*=2;pos.resize(v_cap);uv.resize(v_cap);c0.resize(v_cap*4);c1.resize(v_cap*4)
						var x0:=x*4.0;var x1:=right*4.0;var y0:=by;var y1:=(y+1)*4.0
						var inv_sz:=s_inv[s1]
						var u0:=x0*inv_sz;var u1:=x1*inv_sz;var v0:=y0*inv_sz;var v1:=y1*inv_sz
						var ct:=s_ct[s1]
						pos[vi]=Vector3(x0,z_lvl,y0);pos[vi+1]=Vector3(x1,z_lvl,y0);pos[vi+2]=Vector3(x1,z_lvl,y1)
						pos[vi+3]=Vector3(x0,z_lvl,y0);pos[vi+4]=Vector3(x1,z_lvl,y1);pos[vi+5]=Vector3(x0,z_lvl,y1)
						uv[vi]=Vector2(u0,v0);uv[vi+1]=Vector2(u1,v0);uv[vi+2]=Vector2(u1,v1)
						uv[vi+3]=Vector2(u0,v0);uv[vi+4]=Vector2(u1,v1);uv[vi+5]=Vector2(u0,v1)
						var c4:=vi*4
						c0[c4]=ct;c0[c4+3]=rv0;c0[c4+4]=ct;c0[c4+7]=rv1;c0[c4+8]=ct;c0[c4+11]=rv2
						c0[c4+12]=ct;c0[c4+15]=rv0;c0[c4+16]=ct;c0[c4+19]=rv2;c0[c4+20]=ct;c0[c4+23]=rv3
						vi+=6
					else:
						if vi+6>v_cap:
							v_cap*=2;pos.resize(v_cap);uv.resize(v_cap);c0.resize(v_cap*4);c1.resize(v_cap*4)
						var x0:=x*4.0;var x1:=x0+4.0;var y0:=by;var y1:=by+4.0
						var inv_sz1:=s_inv[s1];var inv_sz3:=s_inv[s3]
						var ct1:=s_ct[s1];var ct3:=s_ct[s3]
						pos[vi]=Vector3(x0,z_lvl,y0);pos[vi+1]=Vector3(x1,z_lvl,y0);pos[vi+2]=Vector3(x1,z_lvl,y1)
						pos[vi+3]=Vector3(x0,z_lvl,y0);pos[vi+4]=Vector3(x1,z_lvl,y1);pos[vi+5]=Vector3(x0,z_lvl,y1)
						uv[vi]=Vector2(x0*inv_sz1,y0*inv_sz1);uv[vi+1]=Vector2(x1*inv_sz1,y0*inv_sz1);uv[vi+2]=Vector2(x1*inv_sz1,y1*inv_sz1)
						uv[vi+3]=Vector2(x0*inv_sz3,y0*inv_sz3);uv[vi+4]=Vector2(x1*inv_sz3,y1*inv_sz3);uv[vi+5]=Vector2(x0*inv_sz3,y1*inv_sz3)
						var c4:=vi*4
						c0[c4]=ct1;c0[c4+3]=rv0;c0[c4+4]=ct1;c0[c4+7]=rv1;c0[c4+8]=ct1;c0[c4+11]=rv2
						c0[c4+12]=ct3;c0[c4+15]=rv0;c0[c4+16]=ct3;c0[c4+19]=rv2;c0[c4+20]=ct3;c0[c4+23]=rv3
						vi+=6
				else:
					var s0:int=s_field[i];var s2:int=s_field[i+stride+1]
					var r0:=r_row+x
					var rv0:=rim[r0] if has_rim else 8.0
					var rv1:=rim[r0+1] if has_rim else 8.0
					var rv2:=rim[r0+rw+1] if has_rim else 8.0
					var rv3:=rim[r0+rw] if has_rim else 8.0
					var bx:=x*4.0
					var p_tris:PackedInt32Array=poly_lut[mask]
					var n_pt:=p_tris.size()
					var pk:=0
					while pk<n_pt:
						if vi+3>v_cap:
							v_cap*=2;pos.resize(v_cap);uv.resize(v_cap);c0.resize(v_cap*4);c1.resize(v_cap*4)
						var v0_id:=p_tris[pk];var v1_id:=p_tris[pk+1];var v2_id:=p_tris[pk+2];var own_c:=p_tris[pk+3]
						var t0x:=bx+px4[v0_id];var t0y:=by+py4[v0_id]
						var t1x:=bx+px4[v1_id];var t1y:=by+py4[v1_id]
						var t2x:=bx+px4[v2_id];var t2y:=by+py4[v2_id]
						var kind:int=s0 if own_c==0 else (s1 if own_c==1 else (s2 if own_c==2 else s3))
						var inv_size:=s_inv[kind]
						var ct:=s_ct[kind]
						var rv_a:=0.0 if v0_id>=4 else (rv0 if v0_id==0 else rv1 if v0_id==1 else rv2 if v0_id==2 else rv3)
						var rv_b:=0.0 if v1_id>=4 else (rv0 if v1_id==0 else rv1 if v1_id==1 else rv2 if v1_id==2 else rv3)
						var rv_c:=0.0 if v2_id>=4 else (rv0 if v2_id==0 else rv1 if v2_id==1 else rv2 if v2_id==2 else rv3)
						pos[vi]=Vector3(t0x,z_lvl,t0y);pos[vi+1]=Vector3(t1x,z_lvl,t1y);pos[vi+2]=Vector3(t2x,z_lvl,t2y)
						uv[vi]=Vector2(t0x*inv_size,t0y*inv_size);uv[vi+1]=Vector2(t1x*inv_size,t1y*inv_size);uv[vi+2]=Vector2(t2x*inv_size,t2y*inv_size)
						var c4:=vi*4
						c0[c4]=ct;c0[c4+3]=rv_a;c0[c4+4]=ct;c0[c4+7]=rv_b;c0[c4+8]=ct;c0[c4+11]=rv_c
						vi+=3
						pk+=4
					var low_h:=0
					if h0<level and h0>low_h:low_h=h0
					if h1<level and h1>low_h:low_h=h1
					if h2<level and h2>low_h:low_h=h2
					if h3<level and h3>low_h:low_h=h3
					var z_prev:=low_h*36.0
					var bx_d:=bx*0.78+by_d
					var e_data:PackedFloat32Array=edge_lut[mask]
					var ne:=e_data.size()
					var ek:=0
					while ek<ne:
						var ax:=bx+e_data[ek];var ay:=by+e_data[ek+1]
						var ex_p:=bx+e_data[ek+2];var ey_p:=by+e_data[ek+3]
						var enx:=e_data[ek+4];var eny:=e_data[ek+5]
						var da:=bx_d+e_data[ek+6];var db:=bx_d+e_data[ek+7]
						var oi:=i+(stride if e_data[ek+9]>0.5 else 0)+(1 if e_data[ek+8]>0.5 else 0)
						var wall:int=m_field[oi];if wall<1:wall=1
						var surface:int=s_field[oi]
						var head:=float(h_field[oi]*36)
						var inv_th: float = wall_inv_th[wall] if (wall < wall_inv_th.size() and wall_inv_th[wall] > 0.0) else (0.013888889 if wall == 3 else 0.0069444444)
						var inv_tw: float = wall_inv_tw[wall] if (wall < wall_inv_tw.size() and wall_inv_tw[wall] > 0.0) else (0.003649635 if wall == 3 else 0.0025)
						var ua:=da*inv_tw;var ub:=db*inv_tw;var v_top:=-z_lvl*inv_th;var v_bot:=-z_prev*inv_th
						var h_top:=head-z_lvl;var h_bot:=head-z_prev
						var wf: float = (70.0 + float(clampi(wall, 4, 8) - 4)) if wall >= 4 else float(wall)
						if vi+12>v_cap:
							v_cap*=2;pos.resize(v_cap);uv.resize(v_cap);c0.resize(v_cap*4);c1.resize(v_cap*4)
						pos[vi]=Vector3(ax,z_lvl,ay);pos[vi+1]=Vector3(ex_p,z_lvl,ey_p);pos[vi+2]=Vector3(ex_p,z_prev,ey_p)
						pos[vi+3]=Vector3(ax,z_lvl,ay);pos[vi+4]=Vector3(ex_p,z_prev,ey_p);pos[vi+5]=Vector3(ax,z_prev,ay)
						uv[vi]=Vector2(ua,v_top);uv[vi+1]=Vector2(ub,v_top);uv[vi+2]=Vector2(ub,v_bot)
						uv[vi+3]=Vector2(ua,v_top);uv[vi+4]=Vector2(ub,v_bot);uv[vi+5]=Vector2(ua,v_bot)
						var c4:=vi*4
						c0[c4]=wf;c0[c4+1]=enx;c0[c4+2]=eny;c0[c4+4]=wf;c0[c4+5]=enx;c0[c4+6]=eny
						c0[c4+8]=wf;c0[c4+9]=enx;c0[c4+10]=eny;c0[c4+12]=wf;c0[c4+13]=enx;c0[c4+14]=eny
						c0[c4+16]=wf;c0[c4+17]=enx;c0[c4+18]=eny;c0[c4+20]=wf;c0[c4+21]=enx;c0[c4+22]=eny
						c1[c4]=h_top;c1[c4+4]=h_top;c1[c4+8]=h_bot;c1[c4+12]=h_top;c1[c4+16]=h_bot;c1[c4+20]=h_bot
						vi+=6
						if h_field[oi]==level and s_ig[surface]!=0:
							var lip_type:=s_lip[surface]
							var ax_l:=ax+enx*.12;var ay_l:=ay+eny*.12;var bx_l:=ex_p+enx*.12;var by_l:=ey_p+eny*.12
							var z_lu:=z_lvl+.08;var z_ld:=z_lvl-12.0;var ua_l:=da*0.0049261084;var ub_l:=db*0.0049261084
							pos[vi]=Vector3(ax_l,z_lu,ay_l);pos[vi+1]=Vector3(bx_l,z_lu,by_l);pos[vi+2]=Vector3(bx_l,z_ld,by_l)
							pos[vi+3]=Vector3(ax_l,z_lu,ay_l);pos[vi+4]=Vector3(bx_l,z_ld,by_l);pos[vi+5]=Vector3(ax_l,z_ld,ay_l)
							uv[vi]=Vector2(ua_l,0.0);uv[vi+1]=Vector2(ub_l,0.0);uv[vi+2]=Vector2(ub_l,1.0)
							uv[vi+3]=Vector2(ua_l,0.0);uv[vi+4]=Vector2(ub_l,1.0);uv[vi+5]=Vector2(ua_l,1.0)
							var lc4:=vi*4
							c0[lc4]=lip_type;c0[lc4+1]=enx;c0[lc4+2]=eny;c0[lc4+3]=ua;c1[lc4]=wf
							c0[lc4+4]=lip_type;c0[lc4+5]=enx;c0[lc4+6]=eny;c0[lc4+7]=ub;c1[lc4+4]=wf
							c0[lc4+8]=lip_type;c0[lc4+9]=enx;c0[lc4+10]=eny;c0[lc4+11]=ub;c1[lc4+8]=wf
							c0[lc4+12]=lip_type;c0[lc4+13]=enx;c0[lc4+14]=eny;c0[lc4+15]=ua;c1[lc4+12]=wf
							c0[lc4+16]=lip_type;c0[lc4+17]=enx;c0[lc4+18]=eny;c0[lc4+19]=ub;c1[lc4+16]=wf
							c0[lc4+20]=lip_type;c0[lc4+21]=enx;c0[lc4+22]=eny;c0[lc4+23]=ua;c1[lc4+20]=wf
							vi+=6
						ek+=10
				x=right
	if vi==0:return []
	pos.resize(vi);uv.resize(vi);c0.resize(vi*4);c1.resize(vi*4)
	return [pos,uv,c0,c1]

func _shadow(rect:Rect2i)->void:
	if not rect.has_area():return
	var sw:=w/2+1;var contact:PackedByteArray=cache.contact;cache.contact=PackedByteArray()
	var ry0:=maxi(0,rect.position.y/2);var ry_end:=mini(h/2+1,ceili(float(rect.end.y)/2))
	var rx0:=maxi(0,rect.position.x/2);var rx_end:=mini(sw,ceili(float(rect.end.x)/2))
	for y in range(ry0,ry_end):
		var row:=y*sw
		for x in range(rx0,rx_end):contact[row+x]=0
	var area:=Rect2i(rect.position/4,Vector2i(ceili(float(rect.size.x)/4),ceili(float(rect.size.y)/4))).grow(3).intersection(Rect2i(0,0,nx,ny))
	var h_field:PackedByteArray=data.height
	var stride:=nx+1
	var map_max_y:=h/2;var map_max_x:=sw-1
	var ax0:=area.position.x;var ax1:=area.end.x;var ay0:=area.position.y
	var safe_x0:=maxi(ax0+1,3);var safe_x1:=mini(ax1,nx-3)
	for cy in range(ay0,area.end.y):
		var row:=cy*stride;var row_next:=row+stride
		var cy2:=cy*2
		var y_safe:=(cy>ay0 and cy>=3 and cy<=ny-4)
		var cx:=ax0
		var prev_m:=-1
		while cx<ax1:
			var i:=row+cx
			var m:=(1 if h_field[i]>=1 else 0)|(2 if h_field[i+1]>=1 else 0)|(4 if h_field[row_next+cx+1]>=1 else 0)|(8 if h_field[row_next+cx]>=1 else 0)
			if m!=0 and m!=15:
				var cx2:=cx*2
				if y_safe and cx>=safe_x0 and cx<safe_x1:
					var base:=cy2*sw+cx2
					var pair_fs:Array=shadow_fast_sx[m] if m==prev_m else shadow_fast_int[m]
					var fs_off:PackedInt32Array=pair_fs[0]
					var fs_val:PackedByteArray=pair_fs[1]
					for k in range(fs_off.size()):
						var c_idx:=base+fs_off[k]
						var val:int=fs_val[k]
						if val>contact[c_idx]:contact[c_idx]=val
					prev_m=m
				else:
					var st:PackedInt32Array=shadow_full_stamps[m]
					var n_st:=st.size()
					var k:=0
					while k<n_st:
						var py:=cy2+st[k];var px:=cx2+st[k+1]
						if py>=0 and py<=map_max_y and px>=0 and px<=map_max_x:
							var c_idx:=py*sw+px;var val:=st[k+2]
							if val>contact[c_idx]:contact[c_idx]=val
						k+=3
					prev_m=m
			else:
				prev_m=-1
			cx+=1
	cache.contact=contact

func _land_color(id:int,x:int,y:int)->Vector3:
	if id>0:
		var px: int=((id-1)%5)*98+1+x%96;var py:int=((id-1)/5)*98+1+y%96;var i: int=(py*atlas.bank_width+px)*4
		return Vector3(atlas.bank[i],atlas.bank[i+1],atlas.bank[i+2])
	if not soil_lut.is_empty():
		var li:=((y&255)*256+(x&255))*3
		return Vector3(soil_lut[li],soil_lut[li+1],soil_lut[li+2])
	var sx:float=(1-absf(fmod((x+.5)/128,2)-1))*127;var sy:float=(1-absf(fmod((y+.5)/128,2)-1))*127
	var ix:=int(sx);var iy:=int(sy);var fx:=sx-ix;var fy:=sy-iy
	var a:Vector3=_soil_pixel(ix,iy);var b:Vector3=_soil_pixel(mini(127,ix+1),iy);var c:Vector3=_soil_pixel(ix,mini(127,iy+1));var d:Vector3=_soil_pixel(mini(127,ix+1),mini(127,iy+1))
	return a.lerp(b,fx).lerp(c.lerp(d,fx),fy)

func _soil_pixel(x:int,y:int)->Vector3:
	var i:=(y*1024+256+x)*4;return Vector3(atlas.grass[i],atlas.grass[i+1],atlas.grass[i+2])

func _ground(rect:Rect2i)->bool:
	if not rect.has_area():return false
	var bank:PackedByteArray=cache.tops;cache.tops=PackedByteArray();var bw:int=maxi(1024,w)
	var wrote:=false
	var g_mat:PackedByteArray=data.groundMaterial;var g_blend:PackedByteArray=data.groundBlend
	var g_arr:PackedByteArray=data.ground;var h_arr:PackedByteArray=data.height
	var a_bank:PackedByteArray=atlas.bank;var bank_w:int=atlas.bank_width
	var lut:PackedByteArray=soil_lut;var has_lut:=not lut.is_empty()
	var stride:=nx+1
	var l_ox:=land_ox;var l_oy:=land_oy
	var sm4_i:=smooth4_i;var sm4_f:=smooth4_f
	var active_layers:=PackedInt32Array();active_layers.resize(21)
	var inv255:=1.0/255.0
	var gy0:=rect.position.y>>2;var gy1:=(rect.end.y-1)>>2
	var gx0:=rect.position.x>>2;var gx1:=(rect.end.x-1)>>2
	var rx0:=rect.position.x;var rx1:=rect.end.x
	var ry0:=rect.position.y;var ry1:=rect.end.y
	for gy in range(gy0,gy1+1):
		var y_start:=maxi(ry0,gy<<2);var y_end:=mini(ry1,(gy+1)<<2)
		var gy_row:=gy*stride
		for gx in range(gx0,gx1+1):
			var a:=gy_row+gx;var b_idx:=a+1;var c:=a+stride;var d:=c+1
			var ga_w:=g_arr[a];var gb_w:=g_arr[b_idx];var gc_w:=g_arr[c];var gd_w:=g_arr[d]
			if (ga_w&gb_w&gc_w&gd_w)==255:continue
			if h_arr[a]>0 and h_arr[b_idx]>0 and h_arr[c]>0 and h_arr[d]>0:continue
			var x_start:=maxi(rx0,gx<<2);var x_end:=mini(rx1,(gx+1)<<2)
			if x_start>=x_end or y_start>=y_end:continue
			wrote=true
			var src_a:=a if ga_w<255 else (b_idx if gb_w<255 else (c if gc_w<255 else d))
			var src_b:=b_idx if gb_w<255 else (a if ga_w<255 else (d if gd_w<255 else c))
			var src_c:=c if gc_w<255 else (a if ga_w<255 else (d if gd_w<255 else b_idx))
			var src_d:=d if gd_w<255 else (b_idx if gb_w<255 else (c if gc_w<255 else a))
			var a21:=src_a*21;var b21:=src_b*21;var c21:=src_c*21;var d21:=src_d*21
			var id_a:int=g_mat[src_a];var id_b:int=g_mat[src_b];var id_c:int=g_mat[src_c];var id_d:int=g_mat[src_d]
			if id_a==id_b and id_a==id_c and id_a==id_d and (id_a >= 21 or (g_blend[a21+id_a]==255 and g_blend[b21+id_a]==255 and g_blend[c21+id_a]==255 and g_blend[d21+id_a]==255)):
				if id_a==0 and has_lut:
					for y in range(y_start,y_end):
						var out_row:=(512+y)*bw;var lut_row:=(y&255)*768
						for x in range(x_start,x_end):
							var li:=lut_row+(x&255)*3;var i:=(out_row+x)*4
							bank[i]=lut[li];bank[i+1]=lut[li+1];bank[i+2]=lut[li+2];bank[i+3]=255
				elif id_a>0:
					var ox:=l_ox[id_a];var oy:=l_oy[id_a]
					for y in range(y_start,y_end):
						var out_row:=(512+y)*bw;var oy_row:=(oy+y%96)*bank_w+ox
						for x in range(x_start,x_end):
							var bi:=(oy_row+x%96)*4;var i:=(out_row+x)*4
							bank[i]=a_bank[bi];bank[i+1]=a_bank[bi+1];bank[i+2]=a_bank[bi+2];bank[i+3]=255
				else:
					for y in range(y_start,y_end):
						var out_row:=(512+y)*bw
						for x in range(x_start,x_end):
							var color:=_land_color(0,x,y);var i:=(out_row+x)*4
							bank[i]=roundi(color.x);bank[i+1]=roundi(color.y);bank[i+2]=roundi(color.z);bank[i+3]=255
				continue
			var l0:=id_a
			var l1:=id_b if id_b!=l0 else (id_c if id_c!=l0 else (id_d if id_d!=l0 else (0 if l0!=0 else -1)))
			if l1<0:
				for layer in range(1,21):
					if (g_blend[a21+layer]|g_blend[b21+layer]|g_blend[c21+layer]|g_blend[d21+layer])!=0:
						l1=layer;break
			if l1>=0 and has_lut:
				if l0>l1:
					var tmp:=l0;l0=l1;l1=tmp
				var wa0 := g_blend[a21+l0] if l0 < 21 else (255 if id_a == l0 else 0)
				var wa1 := g_blend[a21+l1] if l1 < 21 else (255 if id_a == l1 else 0)
				var wb0 := g_blend[b21+l0] if l0 < 21 else (255 if id_b == l0 else 0)
				var wb1 := g_blend[b21+l1] if l1 < 21 else (255 if id_b == l1 else 0)
				var wc0 := g_blend[c21+l0] if l0 < 21 else (255 if id_c == l0 else 0)
				var wc1 := g_blend[c21+l1] if l1 < 21 else (255 if id_c == l1 else 0)
				var wd0 := g_blend[d21+l0] if l0 < 21 else (255 if id_d == l0 else 0)
				var wd1 := g_blend[d21+l1] if l1 < 21 else (255 if id_d == l1 else 0)
				if wa0+wa1==255 and wb0+wb1==255 and wc0+wc1==255 and wd0+wd1==255:
					var ox1:=l_ox[l1];var oy1:=l_oy[l1]
					if l0==0:
						for y in range(y_start,y_end):
							var fy256:=sm4_i[y&3]
							var wl1:=wa1+(((wc1-wa1)*fy256)>>8)
							var wr1:=wb1+(((wd1-wb1)*fy256)>>8)
							var out_row:=(512+y)*bw;var lut_row:=(y&255)*768;var oy_row1:=(oy1+y%96)*bank_w+ox1
							for x in range(x_start,x_end):
								var w1:=wl1+(((wr1-wl1)*sm4_i[x&3])>>8)
								var w0:=255-w1
								var li:=lut_row+(x&255)*3;var bi1:=(oy_row1+x%96)*4;var i:=(out_row+x)*4
								bank[i]=(lut[li]*w0+a_bank[bi1]*w1+127)>>8
								bank[i+1]=(lut[li+1]*w0+a_bank[bi1+1]*w1+127)>>8
								bank[i+2]=(lut[li+2]*w0+a_bank[bi1+2]*w1+127)>>8
								bank[i+3]=255
					else:
						var ox0:=l_ox[l0];var oy0:=l_oy[l0]
						for y in range(y_start,y_end):
							var fy256:=sm4_i[y&3]
							var wl1:=wa1+(((wc1-wa1)*fy256)>>8)
							var wr1:=wb1+(((wd1-wb1)*fy256)>>8)
							var out_row:=(512+y)*bw;var y_mod:=y%96
							var oy_row0:=(oy0+y_mod)*bank_w+ox0;var oy_row1:=(oy1+y_mod)*bank_w+ox1
							for x in range(x_start,x_end):
								var w1:=wl1+(((wr1-wl1)*sm4_i[x&3])>>8)
								var w0:=255-w1
								var x_mod:=x%96;var bi0:=(oy_row0+x_mod)*4;var bi1:=(oy_row1+x_mod)*4;var i:=(out_row+x)*4
								bank[i]=(a_bank[bi0]*w0+a_bank[bi1]*w1+127)>>8
								bank[i+1]=(a_bank[bi0+1]*w0+a_bank[bi1+1]*w1+127)>>8
								bank[i+2]=(a_bank[bi0+2]*w0+a_bank[bi1+2]*w1+127)>>8
								bank[i+3]=255
					continue
			var n_active:=0
			for layer in range(21):
				if (g_blend[a21+layer]|g_blend[b21+layer]|g_blend[c21+layer]|g_blend[d21+layer])!=0:
					active_layers[n_active]=layer;n_active+=1
			if n_active == 0:
				var dom_id := id_a if id_a > 0 else (id_b if id_b > 0 else (id_c if id_c > 0 else id_d))
				if dom_id > 0 and dom_id < l_ox.size():
					var ox := l_ox[dom_id]; var oy := l_oy[dom_id]
					for y in range(y_start, y_end):
						var out_row := (512 + y) * bw
						var oy_row := (oy + y % 96) * bank_w + ox
						for x in range(x_start, x_end):
							var bi := (oy_row + x % 96) * 4
							var i := (out_row + x) * 4
							bank[i] = a_bank[bi]; bank[i+1] = a_bank[bi+1]; bank[i+2] = a_bank[bi+2]; bank[i+3] = 255
				elif has_lut:
					for y in range(y_start, y_end):
						var out_row := (512 + y) * bw; var lut_row := (y & 255) * 768
						for x in range(x_start, x_end):
							var li := lut_row + (x & 255) * 3; var i := (out_row + x) * 4
							bank[i] = lut[li]; bank[i+1] = lut[li+1]; bank[i+2] = lut[li+2]; bank[i+3] = 255
				continue
			for y in range(y_start,y_end):
				var fy:=sm4_f[y&3];var out_row:=(512+y)*bw;var lut_row:=(y&255)*768;var y_mod96:=y%96
				for x in range(x_start,x_end):
					var fx:=sm4_f[x&3];var cr:=0.0;var cg:=0.0;var cb:=0.0;var x_mod96:=x%96;var li0:=lut_row+(x&255)*3
					for k in range(n_active):
						var layer:=active_layers[k]
						var wa:=float(g_blend[a21+layer]);var wb:=float(g_blend[b21+layer])
						var wc:=float(g_blend[c21+layer]);var wd:=float(g_blend[d21+layer])
						var w_top:=wa+(wb-wa)*fx;var w_bot:=wc+(wd-wc)*fx
						var weight:=(w_top+(w_bot-w_top)*fy)*inv255
						if weight>0.0:
							if layer==0 and has_lut:
								cr+=lut[li0]*weight;cg+=lut[li0+1]*weight;cb+=lut[li0+2]*weight
							elif layer>0:
								var bi:=((l_oy[layer]+y_mod96)*bank_w+l_ox[layer]+x_mod96)*4
								cr+=a_bank[bi]*weight;cg+=a_bank[bi+1]*weight;cb+=a_bank[bi+2]*weight
							else:
								var col:=_land_color(0,x,y);cr+=col.x*weight;cg+=col.y*weight;cb+=col.z*weight
					var i:=(out_row+x)*4
					bank[i]=roundi(cr);bank[i+1]=roundi(cg);bank[i+2]=roundi(cb);bank[i+3]=255
	cache.tops=bank
	return wrote

func _water(rect:Rect2i,water_levels:int=31)->Dictionary:
	if water_levels==0:return {"shore":false,"profile":false}
	var field:PackedByteArray=cache.water;var shore:PackedByteArray=cache.shore;var profile:PackedByteArray=cache.profile
	cache.water=PackedByteArray();cache.shore=PackedByteArray();cache.profile=PackedByteArray()
	var mx:=nx/4;var my:=ny/4;var wn:=(mx+1)*(my+1);var sw:=w/2+1;var sh:=h/2+1
	var dirty:=rect.grow(48).intersection(Rect2i(0,0,w,h))
	var w_data:PackedByteArray=data.water;var f_data:PackedByteArray=data.flow;var b_data:PackedByteArray=data.waterBank;var a_water:PackedByteArray=atlas.water
	var sampling:=dirty.grow(36).intersection(Rect2i(0,0,w,h));var x0:=sampling.position.x/2;var y0:=sampling.position.y/2
	var rw:=ceili(float(sampling.size.x)/2.0)+1;var rh:=ceili(float(sampling.size.y)/2.0)+1
	var scx0:=maxi(0,sampling.position.x/16);var scy0:=maxi(0,sampling.position.y/16)
	var scx1:=mini(mx-1,sampling.end.x/16);var scy1:=mini(my-1,sampling.end.y/16)
	var full_init:=not bool(cache.get("water_init",false))
	var wy0:=0 if full_init else scy0;var wy1:=(my-1) if full_init else scy1
	var wx0:=0 if full_init else scx0;var wx1:=(mx-1) if full_init else scx1
	var shore_nonempty:int=int(cache.get("shore_nonempty",31))
	var shore_changed:=false
	var profile_changed:=false
	var s:=mx+1
	var uv8:=beach_uv8
	var n_styles:=Styles.NAMES.size();var n_banks:=Banks.NAMES.size()
	var votes:=PackedInt32Array();votes.resize(n_styles+1)
	var bank_votes:=PackedInt32Array();bank_votes.resize(n_banks+1)
	for level in range(5):
		if (water_levels & (1<<level))==0:continue
		for y in range(wy0,wy1+1):
			var row_base:=level*wn+y*s
			var out_row:=(level*mx*my+y*mx)*4
			for x in range(wx0,wx1+1):
				var i:=row_base+x
				var w0:int=w_data[i];var w1:int=w_data[i+1];var w2:int=w_data[i+s+1];var w3:int=w_data[i+s]
				var mask:=(1 if w0>0 else 0)|(2 if w1>0 else 0)|(4 if w2>0 else 0)|(8 if w3>0 else 0)
				var out:=out_row+x*4
				if mask==0:
					field[out]=0;field[out+1]=0;field[out+2]=1;field[out+3]=0;continue
				var b0:int=b_data[i];var b1:int=b_data[i+1];var b2:int=b_data[i+s+1];var b3:int=b_data[i+s]
				var kind:=1;var flow:=1;var selected_bank:=0
				if w0==w1 and w0==w2 and w0==w3 and b0==b1 and b0==b2 and b0==b3:
					kind=w0
					if f_data[i]>0:flow=f_data[i]
					elif f_data[i+1]>0:flow=f_data[i+1]
					elif f_data[i+s]>0:flow=f_data[i+s]
					elif f_data[i+s+1]>0:flow=f_data[i+s+1]
					selected_bank=n_banks if b0==Banks.LEGACY else b0
				else:
					votes.fill(0)
					votes[w0]+=1;votes[w1]+=1;votes[w3]+=1;votes[w2]+=1
					for k in range(2,n_styles+1):
						if votes[k]>votes[kind]:kind=k
					if w0==kind and f_data[i]>0:flow=f_data[i]
					elif w1==kind and f_data[i+1]>0:flow=f_data[i+1]
					elif w3==kind and f_data[i+s]>0:flow=f_data[i+s]
					elif w2==kind and f_data[i+s+1]>0:flow=f_data[i+s+1]
					bank_votes.fill(0)
					if w0>0:bank_votes[n_banks if b0==Banks.LEGACY else b0]+=1
					if w1>0:bank_votes[n_banks if b1==Banks.LEGACY else b1]+=1
					if w3>0:bank_votes[n_banks if b3==Banks.LEGACY else b3]+=1
					if w2>0:bank_votes[n_banks if b2==Banks.LEGACY else b2]+=1
					for k in range(1,n_banks+1):
						if bank_votes[k]>bank_votes[selected_bank]:selected_bank=k
				field[out]=mask;field[out+1]=kind;field[out+2]=flow;field[out+3]=255 if selected_bank==n_banks else selected_bank+1
		var has_beach_cell:=false
		for cy in range(scy0,scy1+1):
			var crow:=(level*mx*my+cy*mx)*4
			for cx in range(scx0,scx1+1):
				var fi:=crow+cx*4
				if field[fi]!=0 and Banks.is_beach(field[fi+1],Banks.LEGACY if field[fi+3]==255 else field[fi+3]-1):has_beach_cell=true;break
			if has_beach_cell:break
		var beach:=false
		var cover:=PackedByteArray()
		var min_wx:=rw;var max_wx:=-1;var min_wy:=rh;var max_wy:=-1
		var row_has_wet:=PackedByteArray()
		if has_beach_cell:
			cover.resize(rw*rh);row_has_wet.resize(rh)
			for cy in range(scy0,scy1+1):
				var crow:=(level*mx*my+cy*mx)*4
				var ty0:=maxi(0,cy*8-y0);var ty1:=mini(rh-1,(cy+1)*8-1-y0 if cy<my-1 else rh-1)
				if ty0>ty1:continue
				for cx in range(scx0,scx1+1):
					var fi:=crow+cx*4;var mask:int=field[fi]
					if mask==0 or not Banks.is_beach(field[fi+1],Banks.LEGACY if field[fi+3]==255 else field[fi+3]-1):continue
					var tx0:=maxi(0,cx*8-x0);var tx1:=mini(rw-1,(cx+1)*8-1-x0 if cx<mx-1 else rw-1)
					if tx0>tx1:continue
					beach=true
					var m_row_base:=384+(mask>>3)*96;var m_col_base:=(mask&7)*96
					for y in range(ty0,ty1+1):
						var py:=(y0+y)*2
						var v:=clampi(roundi(float(py-cy*16)/16.0*95.0),0,95) if cy==my-1 else uv8[(y0+y)&7]
						var a_row:=(m_row_base+v)*768+m_col_base;var y_rw:=y*rw;var row_w:=false
						for x in range(tx0,tx1+1):
							var px:=(x0+x)*2
							var u:=clampi(roundi(float(px-cx*16)/16.0*95.0),0,95) if cx==mx-1 else uv8[(x0+x)&7]
							var val:int=a_water[(a_row+u)*4];cover[y_rw+x]=val
							if val>=128:
								row_w=true
								if x<min_wx:min_wx=x
								if x>max_wx:max_wx=x
						if row_w:
							row_has_wet[y]=1
							if y<min_wy:min_wy=y
							if y>max_wy:max_wy=y
		var dy0:=dirty.position.y/2;var dx0:=dirty.position.x/2
		var dy_end:=mini(sh,ceili(float(dirty.end.y)/2.0));var dx_end:=mini(sw,ceili(float(dirty.end.x)/2.0))
		var was_shore_nonempty:=(shore_nonempty & (1<<level))!=0
		if not beach:
			if was_shore_nonempty:
				shore_changed=true
				for y in range(dy0,dy_end):
					var row_shore:=(level*sw*sh+y*sw)*4
					for x in range(dx0,dx_end):
						var i:=row_shore+x*4
						shore[i]=0;shore[i+1]=0;shore[i+2]=0
				var any_beach_lvl:=false
				var lvl_base:=level*mx*my*4
				for ci in range(mx*my):
					var fi:=lvl_base+ci*4
					if field[fi]!=0 and Banks.is_beach(field[fi+1],Banks.LEGACY if field[fi+3]==255 else field[fi+3]-1):any_beach_lvl=true;break
				if not any_beach_lvl:shore_nonempty&=~(1<<level)
		else:
			shore_changed=true;shore_nonempty|=(1<<level)
			_ensure_profile_lut(sw,sh)
			var px_lut:=prof_x;var py_lut:=prof_y
			var distance:=_fast_beach_sdf(cover,rw,rh,min_wx,min_wy,max_wx,max_wy,row_has_wet)
			var wy_start:=dy0 if was_shore_nonempty else maxi(dy0,y0+maxi(0,min_wy-9))
			var wy_stop:=dy_end if was_shore_nonempty else mini(dy_end,y0+mini(rh,max_wy+10))
			var wx_start:=dx0 if was_shore_nonempty else maxi(dx0,x0+maxi(0,min_wx-9))
			var wx_stop:=dx_end if was_shore_nonempty else mini(dx_end,x0+mini(rw,max_wx+10))
			for y in range(wy_start,wy_stop):
				var ly:=y-y0;var ly_up:=maxi(0,ly-1)*rw;var ly_dn:=mini(rh-1,ly+1)*rw;var ly_mid:=ly*rw
				var row_shore:=(level*sw*sh+y*sw)*4;var y8:=y*8
				var yc0:=py_lut[y8];var ys0:=py_lut[y8+1];var yc1:=py_lut[y8+2];var ys1:=py_lut[y8+3]
				var yc2:=py_lut[y8+4];var ys2:=py_lut[y8+5];var yc3:=py_lut[y8+6];var ys3:=py_lut[y8+7]
				for x in range(wx_start,wx_stop):
					var lx:=x-x0
					var d:float=distance[ly_mid+lx]
					var i:=row_shore+x*4
					if d<=-15.0:
						if was_shore_nonempty and (shore[i]!=0 or shore[i+1]!=0):
							shore[i]=0;shore[i+1]=0;shore[i+2]=0
						continue
					var smooth:=(d+distance[ly_mid+maxi(0,lx-1)]+distance[ly_mid+mini(rw-1,lx+1)]+distance[ly_up+lx]+distance[ly_dn+lx])*0.2
					shore[i]=clampi(int(128.5+d*4.0),0,255);shore[i+1]=255 if d>-14.0 else 0;shore[i+2]=clampi(int(128.5+smooth*4.0),0,255)
					if profile[i+3]==0:
						profile_changed=true
						var x8:=x*8
						profile[i]=int(153.5+px_lut[x8]*yc0+px_lut[x8+1]*ys0)
						profile[i+1]=int(128.0+px_lut[x8+2]*yc1+px_lut[x8+3]*ys1)
						profile[i+2]=int(102.5+px_lut[x8+4]*yc2+px_lut[x8+5]*ys2)
						profile[i+3]=int(128.0+px_lut[x8+6]*yc3+px_lut[x8+7]*ys3)
	cache["water_init"]=true
	cache["shore_nonempty"]=shore_nonempty
	cache.water=field;cache.shore=shore;cache.profile=profile
	return {"shore":shore_changed,"profile":profile_changed}

func _banks(rect:Rect2i)->bool:
	if not rect.has_area():return false
	var shore:PackedByteArray=cache.shore;cache.shore=PackedByteArray()
	var sw:=w/2+1;var sh:=h/2+1
	var area:=Rect2i(Vector2i(rect.position/4),Vector2i(ceili(float(rect.size.x)/4),ceili(float(rect.size.y)/4))).grow(3).intersection(Rect2i(0,0,nx,ny))
	var h_arr:PackedByteArray=data.height;var stride:=nx+1
	var max_h:=0;var min_h:=4
	for y in range(area.position.y,area.end.y+1):
		var row:=y*stride
		for x in range(area.position.x,area.end.x+1):
			var hv:int=h_arr[row+x]
			if hv>max_h:max_h=hv
			if hv<min_h:min_h=hv
	var ry0:=maxi(0,rect.position.y/2);var ry1:=mini(sh,ceili(float(rect.end.y)/2))
	var rx0:=maxi(0,rect.position.x/2);var rx1:=mini(sw,ceili(float(rect.end.x)/2))
	var prev_max_h:=int(cache.get("banks_max_h",4)) if cache.get("banks_init",false) else 4
	var clear_levels:=mini(5,maxi(max_h+1,prev_max_h+1))
	var changed:=false
	var ax0:=area.position.x;var ax1:=area.end.x;var ay0:=area.position.y;var ay1:=area.end.y
	var safe_x0:=maxi(ax0+1,3);var safe_x1:=mini(ax1,nx-3)
	var map_max_y:=sh-1;var map_max_x:=sw-1
	for level in range(clear_levels):
		var lvl_base:=level*sw*sh
		for y in range(ry0,ry1):
			var row_base:=(lvl_base+y*sw)*4+3
			for x in range(rx0,rx1):
				var idx:=row_base+x*4
				if shore[idx]!=0:shore[idx]=0;changed=true
		var tgt_lvl:=level+1
		if level>=max_h or min_h>=tgt_lvl:continue
		for cy in range(ay0,ay1):
			var row:=cy*stride;var row_next:=row+stride;var cy2:=cy*2
			var y_safe:=(cy>ay0 and cy>=3 and cy<=ny-4)
			var cx:=ax0;var prev_m:=-1
			while cx<ax1:
				var i:=row+cx
				var m:=(1 if h_arr[i]>=tgt_lvl else 0)|(2 if h_arr[i+1]>=tgt_lvl else 0)|(4 if h_arr[row_next+cx+1]>=tgt_lvl else 0)|(8 if h_arr[row_next+cx]>=tgt_lvl else 0)
				if m!=0 and m!=15:
					var cx2:=cx*2
					if y_safe and cx>=safe_x0 and cx<safe_x1:
						var base:=(lvl_base+cy2*sw+cx2)*4+3
						var pair_fs:Array=bank_fast_sx[m] if m==prev_m else bank_fast_int[m]
						var fs_off:PackedInt32Array=pair_fs[0]
						var fs_val:PackedByteArray=pair_fs[1]
						for k in range(fs_off.size()):
							var idx:=base+fs_off[k]
							var val:int=fs_val[k]
							if val>shore[idx]:shore[idx]=val;changed=true
						prev_m=m
					else:
						var st:PackedInt32Array=bank_stamps[m]
						var n_st:=st.size();var sk:=0
						while sk<n_st:
							var sy:=cy2+st[sk];var sx:=cx2+st[sk+1]
							if sy>=0 and sy<=map_max_y and sx>=0 and sx<=map_max_x:
								var val:=st[sk+2]
								var idx:=(lvl_base+sy*sw+sx)*4+3
								if val>shore[idx]:shore[idx]=val;changed=true
							sk+=3
						prev_m=m
				else:
					prev_m=-1
				cx+=1
	cache["banks_init"]=true
	if max_h>prev_max_h or (rect.position==Vector2i.ZERO and rect.size==Vector2i(w,h)):
		cache["banks_max_h"]=max_h
	cache.shore=shore
	return changed

func _plateau_shore_surface(rect:Rect2i)->bool:
	if not rect.has_area() or not data.has("surface") or not cache.has("shore"):return false
	var sw:=w/2+1;var sh:=h/2+1
	var shore:PackedByteArray=cache.shore
	if shore.size()<sw*sh*20:return false
	cache.shore=PackedByteArray()
	var h_arr:PackedByteArray=data.height;var s_arr:PackedByteArray=data.surface;var stride:=nx+1
	var ry0:=maxi(0,rect.position.y/2);var ry1:=mini(sh,ceili(float(rect.end.y)/2.0))
	var rx0:=maxi(0,rect.position.x/2);var rx1:=mini(sw,ceili(float(rect.end.x)/2.0))
	var gy0:=maxi(0,ry0>>1);var gy1:=mini(ny,(ry1+1)>>1)
	var gx0:=maxi(0,rx0>>1);var gx1:=mini(nx,(rx1+1)>>1)
	var max_h:=0
	for gy in range(gy0,gy1+1):
		var row:=gy*stride
		for gx in range(gx0,gx1+1):
			var hv:int=h_arr[row+gx]
			if hv>max_h:max_h=hv
	var prev_max:=int(cache.get("plat_surf_max_h",max_h))
	var top_lvl:=mini(4,maxi(max_h,prev_max))
	var changed:=false
	var ct_lut:=surf_ct
	var max_ct:=ct_lut.size()-1
	for level in range(1,top_lvl+1):
		var lvl_base:=level*sw*sh
		for sy in range(ry0,ry1):
			var gy:=mini(ny,(sy+1)>>1)
			var g_row:=gy*stride
			var s_row:=(lvl_base+sy*sw)*4
			for sx in range(rx0,rx1):
				var idx:=s_row+sx*4
				if shore[idx]!=0 or shore[idx+1]!=0:continue
				var gx:=mini(nx,(sx+1)>>1)
				var gi:=g_row+gx
				var code:=0
				if h_arr[gi]>=level:
					var s_raw:=mini(max_ct,int(s_arr[gi]))
					var ct:=int(ct_lut[s_raw])
					code=0 if ct==4 else ct
				if shore[idx+2]!=code:
					shore[idx+2]=code
					changed=true
	cache["plat_surf_init"]=true
	if max_h>prev_max or (rect.position==Vector2i.ZERO and rect.size==Vector2i(w,h)):
		cache["plat_surf_max_h"]=max_h
	cache.shore=shore
	return changed


static func _fast_beach_sdf(cover:PackedByteArray,width:int,height:int,min_wx:int,min_wy:int,max_wx:int,max_wy:int,row_has_wet:PackedByteArray,dry_margin:int=9)->PackedFloat32Array:
	_ensure_shadow_lut()
	var n_total:=width*height
	var out:=PackedFloat32Array();out.resize(n_total);out.fill(-32.0)
	if max_wy<0:return out
	var y_start:=maxi(0,min_wy-dry_margin);var y_end:=mini(height-1,max_wy+dry_margin)
	var x_start:=maxi(0,min_wx-dry_margin);var x_end:=mini(width-1,max_wx+dry_margin)
	var sub_w:=x_end-x_start+1;var sub_h:=y_end-y_start+1;var sub_n:=sub_w*sub_h
	var dry_sq:=dry_margin*dry_margin
	var wet_margin:=12 if dry_margin<=9 else 16
	var wet_sq:=wet_margin*wet_margin
	var w_h:=PackedInt32Array();w_h.resize(sub_n);w_h.fill(dry_sq)
	var d_h:=PackedInt32Array();d_h.resize(sub_n)
	for sy in range(sub_h):
		var y:=y_start+sy
		if not row_has_wet[y]:continue
		var srow:=sy*sub_w;var row:=y*width+x_start
		var dw:=dry_margin;var dd:=wet_margin if x_start==0 else 0
		for sx in range(sub_w):
			if cover[row+sx]>=128:
				dw=0;if dd<wet_margin:dd+=1
			else:
				dd=0;if dw<dry_margin:dw+=1
			w_h[srow+sx]=dw;d_h[srow+sx]=dd
		dw=dry_margin;dd=wet_margin if x_end==width-1 else 0
		for sx in range(sub_w-1,-1,-1):
			var s_idx:=srow+sx;var cw:=w_h[s_idx]
			if cw==0:dw=0
			else:
				if dw<dry_margin:dw+=1
				if dw<cw:cw=dw
			w_h[s_idx]=cw*cw
			var cd:=d_h[s_idx]
			if cd==0:dd=0
			else:
				if dd<wet_margin:dd+=1
				if dd<cd:cd=dd
			d_h[s_idx]=cd*cd
	var w_d2:=w_h.duplicate();var d_d2:=d_h.duplicate()
	var has_top_dry:=(y_start>0);var has_bot_dry:=(y_end<height-1)
	var wy_min_s:=min_wy-y_start;var wy_max_s:=max_wy-y_start
	var wx_min_s:=min_wx-x_start;var wx_max_s:=max_wx-x_start
	var max_dr:=dry_margin-1;var max_wr:=wet_margin-1
	for sy in range(sub_h):
		var srow:=sy*sub_w;var srow_up:=(sy-1)*sub_w;var srow_dn:=(sy+1)*sub_w
		if row_has_wet[y_start+sy]:
			for sx in range(sub_w):
				var s_idx:=srow+sx;var vw:=w_h[s_idx]
				if vw<dry_sq:
					if sy>0:
						var max_r:=mini(mini(sy,max_dr),(w_h[srow_up+sx]-vw)>>1)
						var r:=1
						while r<=max_r:
							var cand:=vw+r*r
							if cand>=dry_sq:break
							var dst:=(sy-r)*sub_w+sx
							if cand<w_d2[dst]:w_d2[dst]=cand
							r+=1
					if sy<sub_h-1:
						var max_r:=mini(mini(sub_h-1-sy,max_dr),(w_h[srow_dn+sx]-vw)>>1)
						var r:=1
						while r<=max_r:
							var cand:=vw+r*r
							if cand>=dry_sq:break
							var dst:=(sy+r)*sub_w+sx
							if cand<w_d2[dst]:w_d2[dst]=cand
							r+=1
		if sy>=wy_min_s-1 and sy<=wy_max_s+1:
			for sx in range(wx_min_s,wx_max_s+1):
				var s_idx:=srow+sx;var vd:=d_h[s_idx]
				if vd<wet_sq:
					if sy>wy_min_s and sy>0:
						var max_r:=mini(mini(sy-wy_min_s,max_wr),(d_h[srow_up+sx]-vd)>>1)
						var r:=1
						while r<=max_r:
							var cand:=vd+r*r
							if cand>=wet_sq:break
							var dst:=(sy-r)*sub_w+sx
							if cand<d_d2[dst]:d_d2[dst]=cand
							r+=1
					if sy<wy_max_s and sy<sub_h-1:
						var max_r:=mini(mini(wy_max_s-sy,max_wr),(d_h[srow_dn+sx]-vd)>>1)
						var r:=1
						while r<=max_r:
							var cand:=vd+r*r
							if cand>=wet_sq:break
							var dst:=(sy+r)*sub_w+sx
							if cand<d_d2[dst]:d_d2[dst]=cand
							r+=1
		if sy==0 and has_top_dry:
			for sx in range(wx_min_s,wx_max_s+1):
				if d_h[sx]>0:
					var r:=1;var max_r:=mini(sub_h-1,max_wr)
					while r<=max_r:
						var cand:=r*r;var dst:=(r-1)*sub_w+sx
						if cand<d_d2[dst]:d_d2[dst]=cand
						r+=1
		if sy==sub_h-1 and has_bot_dry:
			for sx in range(wx_min_s,wx_max_s+1):
				if d_h[srow+sx]>0:
					var r:=1;var max_r:=mini(sub_h-1,max_wr)
					while r<=max_r:
						var cand:=r*r;var dst:=(sub_h-r)*sub_w+sx
						if cand<d_d2[dst]:d_d2[dst]=cand
						r+=1
	var lut:=sqrt2_lut;var inv255:=2.0/255.0
	for sy in range(sub_h):
		var row:=(y_start+sy)*width+x_start;var srow:=sy*sub_w
		for sx in range(sub_w):
			var idx:=row+sx;var s_idx:=srow+sx;var c:=cover[idx]
			if c<128:
				var best:=w_d2[s_idx]
				if best<dry_sq:out[idx]=clampf(-lut[best]+float(c)*inv255-1.0,-32.0,31.75)
			else:
				var best:=d_d2[s_idx]
				if best>=wet_sq:out[idx]=31.75
				else:out[idx]=clampf(lut[best]+float(c)*inv255-1.0,-32.0,31.75)
	return out

static func signed_distance(cover:PackedByteArray,width:int,height:int)->PackedFloat32Array:
	var min_wx:=width;var max_wx:=-1;var min_wy:=height;var max_wy:=-1
	var row_has_wet:=PackedByteArray();row_has_wet.resize(height)
	for y in range(height):
		var row:=y*width;var rw_flag:=false
		for x in range(width):
			if cover[row+x]>=128:
				rw_flag=true
				if x<min_wx:min_wx=x
				if x>max_wx:max_wx=x
		if rw_flag:
			row_has_wet[y]=1
			if y<min_wy:min_wy=y
			if y>max_wy:max_wy=y
	return _fast_beach_sdf(cover,width,height,min_wx,min_wy,max_wx,max_wy,row_has_wet)


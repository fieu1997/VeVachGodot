@tool
extends Node3D
## Baked terrain loader. Coordinates: Android (x,y,height) -> Godot (x,height,z).
## Static game loader; the GDScript editor/live_terrain.gd provides mutable painting.

signal map_loaded(size: Vector2i)
signal load_failed(message: String)

const TERRAIN_SHADER = preload("res://addons/terrain_atlas/shaders/terrain.gdshader")
const MEADOW_FAST_SHADER = preload("res://addons/terrain_atlas/shaders/terrain_fast_meadow.gdshader")
const LAND_FAST_SHADER = preload("res://addons/terrain_atlas/shaders/terrain_fast_land.gdshader")
const GROUND_BORDER_SHADER = preload("res://addons/terrain_atlas/shaders/terrain_ground_border.gdshader")
const CLIFF_OPAQUE_SHADER = preload("res://addons/terrain_atlas/shaders/terrain_cliff_opaque.gdshader")
const CLIFF_FRINGE_SHADER = preload("res://addons/terrain_atlas/shaders/terrain_cliff_fringe.gdshader")
const WATER_SHADER = preload("res://addons/terrain_atlas/shaders/water.gdshader")
const WET_SHADER = preload("res://addons/terrain_atlas/shaders/wet_sand.gdshader")
const WATERFALL_SHADER = preload("res://addons/terrain_atlas/shaders/waterfall.gdshader")
const BankRelief = preload("res://addons/terrain_atlas/bank_relief.gd")
const WaterBoundary = preload("res://addons/terrain_atlas/water_boundary.gd")
const WaterStyles = preload("res://addons/terrain_atlas/water_styles.gd")
const WaterBanks = preload("res://addons/terrain_atlas/water_banks.gd")
const Effects = preload("res://addons/terrain_atlas/map_effects.gd")
const MAX_FILE_BYTES = 32 * 1024 * 1024
const MAX_TOTAL_BYTES = 128 * 1024 * 1024

@export_file("*.zip") var bundle_path: String = "":
	set(value):
		if bundle_path == value: return
		bundle_path = value
		if is_inside_tree() and not editor_shell_only: call_deferred("reload_map")
@export var collision_enabled: bool = true:
	set(value):
		if collision_enabled == value: return
		collision_enabled = value
		if is_inside_tree() and not editor_shell_only: call_deferred("reload_map")
@export_flags_3d_physics var collision_layer: int = 1
@export var animate_water: bool = true
@export_range(0.0, 4.0, 0.05) var water_speed: float = 1.0
@export var water_tint: Color = Color.WHITE
@export_range(0.0, 2.5, 0.05) var water_detail: float = 1.0:
	set(value):
		water_detail = value
		for m in _water_materials: m.set_shader_parameter("uRippleGain", value)
@export_range(0.0, 3.0, 0.05) var bank_relief: float = 1.0:
	set(value):
		bank_relief = value
		for m in _water_materials: m.set_shader_parameter("uBankRelief", value)
@export var plan_view: bool = false:
	set(value):
		plan_view = value
		for m in _materials: m.set_shader_parameter("uPlan", value)
		for m in _sub_terrain_materials: m.set_shader_parameter("uPlan", value)

var map_size := Vector2i.ZERO
var last_error := ""
var editor_shell_only := false
var _map: Dictionary = {}
var _materials: Array[ShaderMaterial] = []
var _sub_terrain_materials: Array[ShaderMaterial] = []
var _sub_terrain_dict: Dictionary = {}
var _water_materials: Array[ShaderMaterial] = []
var _water_edge_materials: Array[ShaderMaterial] = []
var _scene: Node3D
var _clock := 0.0
var _zip: ZIPReader
var _manifest: Dictionary
var _files: Dictionary
var _terrain_bytes := PackedByteArray()
var _water_bytes := PackedByteArray()

func _ready() -> void:
	if _scene == null and not editor_shell_only and not bundle_path.is_empty(): reload_map()

func init_editor_shell(width: int = 1280, height: int = 720) -> void:
	editor_shell_only = true
	if is_instance_valid(_scene):
		remove_child(_scene)
		_scene.queue_free()
	var staged := Node3D.new()
	staged.name = "GeneratedTerrain"
	var root_mesh := MeshInstance3D.new()
	root_mesh.name = "Terrain"
	root_mesh.hide()
	staged.add_child(root_mesh)
	var terrain_mat := ShaderMaterial.new()
	terrain_mat.shader = TERRAIN_SHADER
	_setup_material(terrain_mat, {}, width, height)
	_scene = staged
	add_child(_scene)
	_materials = [terrain_mat]
	_sub_terrain_dict = {}
	_sub_terrain_materials = []
	_water_materials = []
	_water_edge_materials = []
	_map = {}
	map_size = Vector2i(width, height)
	last_error = ""

func _process(delta: float) -> void:
	if animate_water:
		_clock = fmod(_clock + delta * 1000.0 * water_speed, 2560000.0)
		for m in _water_materials: m.set_shader_parameter("uTime", _clock)
		for m in _water_edge_materials: m.set_shader_parameter("uTime", _clock)

func _fail(message: String) -> bool:
	last_error = message
	load_failed.emit(message)
	push_warning("Terrain Atlas: " + message)
	return false

func reload_map() -> bool:
	if bundle_path.is_empty(): return false
	_zip = ZIPReader.new()
	if _zip.open(bundle_path) != OK: return _fail("Không mở được gói map: " + bundle_path)
	var result := _load_bundle()
	_zip.close()
	_zip = null
	return result

func _read(name: String) -> PackedByteArray:
	if name != "manifest.json" and _manifest.get("external_images", {}) is Dictionary and _manifest.get("external_images", {}).has(name):
		return preload("editor/shared_assets.gd").read_image(bundle_path, _manifest, name)
	return _zip.read_file("terrain_map/" + name)

func _checked_file(name: String) -> PackedByteArray:
	return _files.get(name, PackedByteArray())

func _create_sub_terrain_materials(textures: Dictionary, width: int, height: int) -> Dictionary:
	var blank_lip_tex: Texture2D = textures.get("lip", null)
	if blank_lip_tex == null:
		var bimg := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		bimg.fill(Color(0, 0, 0, 0))
		blank_lip_tex = ImageTexture.create_from_image(bimg)

	var meadow_mat := ShaderMaterial.new()
	meadow_mat.shader = MEADOW_FAST_SHADER
	_setup_material(meadow_mat, textures, width, height)
	if textures.has("grass-source-atlas.png"):
		meadow_mat.set_shader_parameter("tGrass", textures["grass-source-atlas.png"])
	if textures.has("contact"):
		meadow_mat.set_shader_parameter("tContact", textures["contact"])

	var land_mat := ShaderMaterial.new()
	land_mat.shader = LAND_FAST_SHADER
	_setup_material(land_mat, textures, width, height)
	if textures.has("tops"):
		land_mat.set_shader_parameter("tTops", textures["tops"])
	if textures.has("contact"):
		land_mat.set_shader_parameter("tContact", textures["contact"])

	var border_mat := ShaderMaterial.new()
	border_mat.shader = GROUND_BORDER_SHADER
	_setup_material(border_mat, textures, width, height)
	if textures.has("grass-source-atlas.png"):
		border_mat.set_shader_parameter("tGrass", textures["grass-source-atlas.png"])
	if textures.has("tops"):
		border_mat.set_shader_parameter("tTops", textures["tops"])
	if textures.has("state"):
		border_mat.set_shader_parameter("tHeight", textures["state"])
	if textures.has("contact"):
		border_mat.set_shader_parameter("tContact", textures["contact"])
	border_mat.set_shader_parameter("tLip", blank_lip_tex)

	var cliff_mat := ShaderMaterial.new()
	cliff_mat.shader = CLIFF_OPAQUE_SHADER
	_setup_material(cliff_mat, textures, width, height)
	for pair in [
		["tGrass", "grass-source-atlas.png"],
		["tGray", "rock-gray.png"],
		["tWarm", "rock-warm.png"],
		["tBrick", "brick.png"],
		["tTops", "tops"],
		["tHeight", "state"],
	]:
		if textures.has(pair[1]):
			cliff_mat.set_shader_parameter(pair[0], textures[pair[1]])
	cliff_mat.set_shader_parameter("tLip", blank_lip_tex)
	for wid in range(4, 9):
		var wkey: String = "wall_%d.png" % wid
		var param: String = "tWall%d" % wid
		if textures.has(wkey):
			cliff_mat.set_shader_parameter(param, textures[wkey])
		elif textures.has("rock-gray.png"):
			cliff_mat.set_shader_parameter(param, textures["rock-gray.png"])

	var fringe_mat := ShaderMaterial.new()
	fringe_mat.shader = CLIFF_FRINGE_SHADER
	_setup_material(fringe_mat, textures, width, height)
	for pair in [
		["tGrass", "grass-source-atlas.png"],
		["tGray", "rock-gray.png"],
		["tWarm", "rock-warm.png"],
		["tBrick", "brick.png"],
		["tHeight", "state"],
	]:
		if textures.has(pair[1]):
			fringe_mat.set_shader_parameter(pair[0], textures[pair[1]])
	fringe_mat.set_shader_parameter("tLip", blank_lip_tex)
	for wid in range(4, 9):
		var wkey_f: String = "wall_%d.png" % wid
		var param_f: String = "tWall%d" % wid
		if textures.has(wkey_f):
			fringe_mat.set_shader_parameter(param_f, textures[wkey_f])
		elif textures.has("rock-gray.png"):
			fringe_mat.set_shader_parameter(param_f, textures["rock-gray.png"])

	var arr: Array[ShaderMaterial] = [meadow_mat, land_mat, border_mat, cliff_mat, fringe_mat]
	return {
		"meadow": meadow_mat,
		"land": land_mat,
		"border": border_mat,
		"cliff_opaque": cliff_mat,
		"cliff_fringe": fringe_mat,
		"lip_tex": blank_lip_tex,
		"list": arr,
	}

static func make_mesh_vertex_only(pos: PackedVector3Array) -> ArrayMesh:
	if pos.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func _make_quad_mesh_vertex_only(verts_xz: PackedFloat32Array) -> ArrayMesh:
	var n_quads: int = verts_xz.size() / 4
	if n_quads == 0:
		return null
	var pos := PackedVector3Array()
	pos.resize(n_quads * 6)
	for q in range(n_quads):
		var q4: int = q * 4
		var x0: float = verts_xz[q4]
		var z0: float = verts_xz[q4 + 1]
		var x1: float = verts_xz[q4 + 2]
		var z1: float = verts_xz[q4 + 3]
		var vi: int = q * 6
		pos[vi] = Vector3(x0, 0.0, z0)
		pos[vi + 1] = Vector3(x1, 0.0, z0)
		pos[vi + 2] = Vector3(x1, 0.0, z1)
		pos[vi + 3] = Vector3(x0, 0.0, z0)
		pos[vi + 4] = Vector3(x1, 0.0, z1)
		pos[vi + 5] = Vector3(x0, 0.0, z1)
	return make_mesh_vertex_only(pos)

static func update_partitioned_ground_arrays(
	w: int,
	h: int,
	state_bytes: PackedByteArray,
	lip_bytes: PackedByteArray,
	prev_part: PackedByteArray = PackedByteArray(),
	dirty_rect: Rect2i = Rect2i()
) -> Dictionary:
	var nx: int = w / 4
	var ny: int = h / 4
	var stride: int = nx + 1
	var mx: int = maxi(1, w / 16)
	var my: int = maxi(1, h / 16)
	var n_blocks: int = mx * my
	var has_lip: bool = lip_bytes.size() >= stride * (ny + 1) * 4
	var full: bool = (
		prev_part.size() != n_blocks
		or not dirty_rect.has_area()
		or (dirty_rect.position.x <= 0 and dirty_rect.position.y <= 0 and dirty_rect.end.x >= w and dirty_rect.end.y >= h)
	)
	var part: PackedByteArray
	var changed: bool = false
	if full:
		part = PackedByteArray()
		part.resize(n_blocks)
		changed = true
		var sat_w: int = nx + 2
		var sat_h: int = ny + 2
		var sat_nm := PackedInt32Array()
		var sat_nl := PackedInt32Array()
		sat_nm.resize(sat_w * sat_h)
		sat_nl.resize(sat_w * sat_h)
		for iy in range(ny + 1):
			var row_sum_nm: int = 0
			var row_sum_nl: int = 0
			var prev_row: int = iy * sat_w
			var cur_row: int = (iy + 1) * sat_w
			var st_row: int = iy * stride * 4
			for ix in range(nx + 1):
				var k4: int = st_row + ix * 4
				var sg: int = state_bytes[k4 + 1]
				var sb: int = state_bytes[k4 + 2]
				var sa: int = state_bytes[k4 + 3]
				var la: int = lip_bytes[k4 + 3] if has_lip else 0
				if sg != 255 or sb >= 128 or sa > 1 or la > 12:
					row_sum_nm += 1
				if sg != 0 or sb >= 128:
					row_sum_nl += 1
				sat_nm[cur_row + ix + 1] = sat_nm[prev_row + ix + 1] + row_sum_nm
				sat_nl[cur_row + ix + 1] = sat_nl[prev_row + ix + 1] + row_sum_nl
		for by in range(my):
			var iy0: int = maxi(0, by * 4 - 2)
			var iy1: int = mini(ny, by * 4 + 6)
			var r_top: int = iy0 * sat_w
			var r_bot: int = (iy1 + 1) * sat_w
			var b_row: int = by * mx
			for bx in range(mx):
				var ix0: int = maxi(0, bx * 4 - 2)
				var ix1: int = mini(nx, bx * 4 + 6) + 1
				var sum_nl: int = sat_nl[r_bot + ix1] - sat_nl[r_top + ix1] - sat_nl[r_bot + ix0] + sat_nl[r_top + ix0]
				if sum_nl == 0:
					part[b_row + bx] = 0
				else:
					var sum_nm: int = sat_nm[r_bot + ix1] - sat_nm[r_top + ix1] - sat_nm[r_bot + ix0] + sat_nm[r_top + ix0]
					part[b_row + bx] = 1 if sum_nm == 0 else 2
	else:
		part = prev_part
		var gx0: int = maxi(0, (dirty_rect.position.x - 4) / 4)
		var gy0: int = maxi(0, (dirty_rect.position.y - 4) / 4)
		var gx1: int = mini(nx, ceili(float(dirty_rect.end.x + 4) / 4.0))
		var gy1: int = mini(ny, ceili(float(dirty_rect.end.y + 4) / 4.0))
		var bx0: int = maxi(0, floori(float(gx0 - 6) / 4.0))
		var bx1: int = mini(mx - 1, floori(float(gx1 + 2) / 4.0))
		var by0: int = maxi(0, floori(float(gy0 - 6) / 4.0))
		var by1: int = mini(my - 1, floori(float(gy1 + 2) / 4.0))
		for by in range(by0, by1 + 1):
			var iy0: int = maxi(0, by * 4 - 2)
			var iy1: int = mini(ny, by * 4 + 6)
			var b_row: int = by * mx
			for bx in range(bx0, bx1 + 1):
				var ix0: int = maxi(0, bx * 4 - 2)
				var ix1: int = mini(nx, bx * 4 + 6)
				var has_nl: bool = false
				var has_nm: bool = false
				for iy in range(iy0, iy1 + 1):
					var st_row: int = iy * stride * 4
					for ix in range(ix0, ix1 + 1):
						var k4: int = st_row + ix * 4
						var sg: int = state_bytes[k4 + 1]
						var sb: int = state_bytes[k4 + 2]
						if not has_nl and (sg != 0 or sb >= 128):
							has_nl = true
						if not has_nm and (sg != 255 or sb >= 128 or state_bytes[k4 + 3] > 1 or (has_lip and lip_bytes[k4 + 3] > 12)):
							has_nm = true
						if has_nl and has_nm:
							break
					if has_nl and has_nm:
						break
				var cls: int = 0 if not has_nl else (1 if not has_nm else 2)
				var bi: int = b_row + bx
				if part[bi] != cls:
					part[bi] = cls
					changed = true

	if not changed:
		return {"changed": false, "part": part}

	var cnt_land: int = 0
	var cnt_meadow: int = 0
	var cnt_border: int = 0
	for bi in range(n_blocks):
		var c: int = part[bi]
		if c == 0: cnt_land += 1
		elif c == 1: cnt_meadow += 1
		else: cnt_border += 1

	var pos_land := PackedVector3Array(); pos_land.resize(cnt_land * 6)
	var pos_meadow := PackedVector3Array(); pos_meadow.resize(cnt_meadow * 6)
	var pos_border := PackedVector3Array(); pos_border.resize(cnt_border * 6)
	var vl: int = 0
	var vm: int = 0
	var vb: int = 0
	for by in range(my):
		var z0: float = float(by * 16)
		var z1: float = float(h) if by == my - 1 else float((by + 1) * 16)
		var b_row: int = by * mx
		for bx in range(mx):
			var x0: float = float(bx * 16)
			var x1: float = float(w) if bx == mx - 1 else float((bx + 1) * 16)
			var c: int = part[b_row + bx]
			if c == 0:
				pos_land[vl] = Vector3(x0, 0.0, z0); pos_land[vl + 1] = Vector3(x1, 0.0, z0); pos_land[vl + 2] = Vector3(x1, 0.0, z1)
				pos_land[vl + 3] = Vector3(x0, 0.0, z0); pos_land[vl + 4] = Vector3(x1, 0.0, z1); pos_land[vl + 5] = Vector3(x0, 0.0, z1)
				vl += 6
			elif c == 1:
				pos_meadow[vm] = Vector3(x0, 0.0, z0); pos_meadow[vm + 1] = Vector3(x1, 0.0, z0); pos_meadow[vm + 2] = Vector3(x1, 0.0, z1)
				pos_meadow[vm + 3] = Vector3(x0, 0.0, z0); pos_meadow[vm + 4] = Vector3(x1, 0.0, z1); pos_meadow[vm + 5] = Vector3(x0, 0.0, z1)
				vm += 6
			else:
				pos_border[vb] = Vector3(x0, 0.0, z0); pos_border[vb + 1] = Vector3(x1, 0.0, z0); pos_border[vb + 2] = Vector3(x1, 0.0, z1)
				pos_border[vb + 3] = Vector3(x0, 0.0, z0); pos_border[vb + 4] = Vector3(x1, 0.0, z1); pos_border[vb + 5] = Vector3(x0, 0.0, z1)
				vb += 6

	return {
		"changed": true,
		"part": part,
		"meadow": pos_meadow,
		"land": pos_land,
		"border": pos_border,
	}

static func build_partitioned_ground_meshes(
	w: int,
	h: int,
	state_bytes: PackedByteArray,
	lip_bytes: PackedByteArray
) -> Dictionary:
	var upd := update_partitioned_ground_arrays(w, h, state_bytes, lip_bytes)
	return {
		"meadow": make_mesh_vertex_only(upd["meadow"]),
		"land": make_mesh_vertex_only(upd["land"]),
		"border": make_mesh_vertex_only(upd["border"]),
	}

static func split_chunk_arrays(arrays: Array) -> Dictionary:
	var empty_out := {"opaque": [], "fringe": []}
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_VERTEX].is_empty():
		return empty_out
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var c0: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var c1: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM1]
	var n_verts: int = pos.size()
	var n_tris: int = n_verts / 3
	if n_tris == 0:
		return empty_out
	var fringe_tris: int = 0
	for t in range(n_tris):
		var vt: float = c0[t * 12]
		if (vt > 8.5 and vt < 11.5) or (vt > 89.5 and vt < 99.5):
			fringe_tris += 1
	if fringe_tris == 0:
		return {"opaque": arrays, "fringe": []}
	if fringe_tris == n_tris:
		return {"opaque": [], "fringe": arrays}

	var op_verts: int = (n_tris - fringe_tris) * 3
	var fr_verts: int = fringe_tris * 3
	var op_pos := PackedVector3Array(); op_pos.resize(op_verts)
	var op_uv := PackedVector2Array(); op_uv.resize(op_verts)
	var op_c0 := PackedFloat32Array(); op_c0.resize(op_verts * 4)
	var op_c1 := PackedFloat32Array(); op_c1.resize(op_verts * 4)
	var fr_pos := PackedVector3Array(); fr_pos.resize(fr_verts)
	var fr_uv := PackedVector2Array(); fr_uv.resize(fr_verts)
	var fr_c0 := PackedFloat32Array(); fr_c0.resize(fr_verts * 4)
	var fr_c1 := PackedFloat32Array(); fr_c1.resize(fr_verts * 4)
	var oi: int = 0
	var fi: int = 0
	for t in range(n_tris):
		var vi: int = t * 3
		var sc: int = vi * 4
		var vt: float = c0[sc]
		if (vt > 8.5 and vt < 11.5) or (vt > 89.5 and vt < 99.5):
			fr_pos[fi] = pos[vi]; fr_pos[fi + 1] = pos[vi + 1]; fr_pos[fi + 2] = pos[vi + 2]
			fr_uv[fi] = uv[vi]; fr_uv[fi + 1] = uv[vi + 1]; fr_uv[fi + 2] = uv[vi + 2]
			var dc: int = fi * 4
			fr_c0[dc] = c0[sc]; fr_c0[dc + 1] = c0[sc + 1]; fr_c0[dc + 2] = c0[sc + 2]; fr_c0[dc + 3] = c0[sc + 3]
			fr_c0[dc + 4] = c0[sc + 4]; fr_c0[dc + 5] = c0[sc + 5]; fr_c0[dc + 6] = c0[sc + 6]; fr_c0[dc + 7] = c0[sc + 7]
			fr_c0[dc + 8] = c0[sc + 8]; fr_c0[dc + 9] = c0[sc + 9]; fr_c0[dc + 10] = c0[sc + 10]; fr_c0[dc + 11] = c0[sc + 11]
			fr_c1[dc] = c1[sc]; fr_c1[dc + 4] = c1[sc + 4]; fr_c1[dc + 8] = c1[sc + 8]
			fi += 3
		else:
			op_pos[oi] = pos[vi]; op_pos[oi + 1] = pos[vi + 1]; op_pos[oi + 2] = pos[vi + 2]
			op_uv[oi] = uv[vi]; op_uv[oi + 1] = uv[vi + 1]; op_uv[oi + 2] = uv[vi + 2]
			var dc: int = oi * 4
			op_c0[dc] = c0[sc]; op_c0[dc + 1] = c0[sc + 1]; op_c0[dc + 2] = c0[sc + 2]; op_c0[dc + 3] = c0[sc + 3]
			op_c0[dc + 4] = c0[sc + 4]; op_c0[dc + 5] = c0[sc + 5]; op_c0[dc + 6] = c0[sc + 6]; op_c0[dc + 7] = c0[sc + 7]
			op_c0[dc + 8] = c0[sc + 8]; op_c0[dc + 9] = c0[sc + 9]; op_c0[dc + 10] = c0[sc + 10]; op_c0[dc + 11] = c0[sc + 11]
			op_c1[dc] = c1[sc]; op_c1[dc + 4] = c1[sc + 4]; op_c1[dc + 8] = c1[sc + 8]
			oi += 3

	var op_arr: Array = []; op_arr.resize(Mesh.ARRAY_MAX)
	op_arr[Mesh.ARRAY_VERTEX] = op_pos; op_arr[Mesh.ARRAY_TEX_UV] = op_uv
	op_arr[Mesh.ARRAY_CUSTOM0] = op_c0; op_arr[Mesh.ARRAY_CUSTOM1] = op_c1
	var fr_arr: Array = []; fr_arr.resize(Mesh.ARRAY_MAX)
	fr_arr[Mesh.ARRAY_VERTEX] = fr_pos; fr_arr[Mesh.ARRAY_TEX_UV] = fr_uv
	fr_arr[Mesh.ARRAY_CUSTOM0] = fr_c0; fr_arr[Mesh.ARRAY_CUSTOM1] = fr_c1
	return {"opaque": op_arr, "fringe": fr_arr}

static func make_chunk_mesh_from_arrays(arrays: Array) -> ArrayMesh:
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_VERTEX].is_empty():
		return null
	var flags: int = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh

static func split_chunk_meshes_from_arrays(arrays: Array) -> Dictionary:
	var split := split_chunk_arrays(arrays)
	return {
		"opaque": make_chunk_mesh_from_arrays(split["opaque"]),
		"fringe": make_chunk_mesh_from_arrays(split["fringe"]),
	}

static func build_sparse_water_positions(
	w: int,
	h: int,
	level: int,
	water_cache: PackedByteArray,
	mx: int,
	my: int,
	wet_only: bool
) -> PackedVector3Array:
	if mx <= 0 or my <= 0 or water_cache.size() < (level + 1) * mx * my * 4:
		return PackedVector3Array()
	var active := PackedByteArray()
	active.resize(mx * my)
	active.fill(0)
	var active_count: int = 0
	var base_off: int = level * mx * my * 4

	for ty in range(my):
		var row_off: int = base_off + ty * mx * 4
		for tx in range(mx):
			var fi: int = row_off + tx * 4
			var mask_r: int = water_cache[fi]
			if mask_r == 0:
				continue
			var style_g: int = water_cache[fi + 1]
			var raw_a: int = water_cache[fi + 3]
			var bank_id: int = WaterBanks.LEGACY if raw_a == 255 else raw_a - 1
			var is_b: bool = WaterBanks.is_beach(style_g, bank_id)
			if wet_only and not is_b:
				continue
			var halo: int = 2 if is_b else 1
			var x0: int = maxi(0, tx - halo)
			var x1: int = mini(mx - 1, tx + halo)
			var y0: int = maxi(0, ty - halo)
			var y1: int = mini(my - 1, ty + halo)
			for ny_i in range(y0, y1 + 1):
				var a_row: int = ny_i * mx
				for nx_i in range(x0, x1 + 1):
					if active[a_row + nx_i] == 0:
						active[a_row + nx_i] = 1
						active_count += 1

	if active_count == 0:
		return PackedVector3Array()

	var y_pos: float = float(level) * 36.0 + 0.15
	var positions := PackedVector3Array()
	positions.resize(active_count * 6)
	var vi: int = 0
	for ty in range(my):
		var z0: float = float(ty * 16)
		var z1: float = float(h) if ty == my - 1 else float((ty + 1) * 16)
		var a_row: int = ty * mx
		for tx in range(mx):
			if active[a_row + tx] == 0:
				continue
			var x0: float = float(tx * 16)
			var x1: float = float(w) if tx == mx - 1 else float((tx + 1) * 16)
			positions[vi] = Vector3(x0, y_pos, z0)
			positions[vi + 1] = Vector3(x1, y_pos, z0)
			positions[vi + 2] = Vector3(x1, y_pos, z1)
			positions[vi + 3] = Vector3(x0, y_pos, z0)
			positions[vi + 4] = Vector3(x1, y_pos, z1)
			positions[vi + 5] = Vector3(x0, y_pos, z1)
			vi += 6
	return positions

static func build_sparse_water_mesh(
	w: int,
	h: int,
	level: int,
	water_cache: PackedByteArray,
	_shore_cache: PackedByteArray,
	mx: int,
	my: int,
	wet_only: bool
) -> ArrayMesh:
	return make_mesh_vertex_only(build_sparse_water_positions(w, h, level, water_cache, mx, my, wet_only))

func _load_bundle() -> bool:
	var index := _read("manifest.json")
	if index.size() > 256 * 1024: return _fail("Manifest quá lớn")
	var parsed = JSON.parse_string(index.get_string_from_utf8())
	if not parsed is Dictionary: return _fail("Manifest không hợp lệ")
	_manifest = parsed
	if _manifest.get("format") != "terrain-atlas-godot" or _manifest.get("version") != 1:
		return _fail("Phiên bản gói map chưa được hỗ trợ")
	var width := int(_manifest.get("width", 0))
	var height := int(_manifest.get("height", 0))
	if width < 768 or width > 1536 or height < 512 or height > 768 or width % 16 != 0 or height % 16 != 0:
		return _fail("Kích thước map không hợp lệ")
	if _manifest.get("terrainStride") != 10: return _fail("Sai định dạng đỉnh mesh")
	var entries = _manifest.get("files")
	if not entries is Dictionary: return _fail("Thiếu chỉ mục tệp")
	_files = {}
	var total := 0
	for name in entries:
		if not name is String or "/" in name or "\\" in name or name.begins_with("."):
			return _fail("Tên tệp không hợp lệ")
		var info = entries[name]
		if not info is Dictionary: return _fail("Sai chỉ mục tệp")
		var length := int(info.get("bytes", -1))
		total += length
		if length < 0 or length > MAX_FILE_BYTES or total > MAX_TOTAL_BYTES: return _fail("Gói map quá lớn")
		var data := _read(name)
		if data.size() != length: return _fail("Tệp bị thiếu hoặc hỏng: " + name)
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		if not data.is_empty(): hash.update(data)
		if hash.finish().hex_encode() != info.get("sha256"): return _fail("Checksum không khớp: " + name)
		_files[name] = data
	var map_data = JSON.parse_string(_checked_file("map.json").get_string_from_utf8())
	if not map_data is Dictionary or map_data.get("version") != 8: return _fail("Dữ liệu map v8 không hợp lệ")
	var heights = map_data.get("height")
	if not heights is Array or heights.size() != (width / 4 + 1) * (height / 4 + 1): return _fail("Sai lưới độ cao")
	var grid = map_data.get("grid", {})
	if not grid is Dictionary or grid.get("nx") != width / 4 or grid.get("ny") != height / 4:
		return _fail("Lưới và kích thước không khớp")
	for h in heights:
		if not h is float and not h is int: return _fail("Độ cao không phải số")
		if h < 0 or h > 255 or int(h) != h: return _fail("Độ cao ngoài phạm vi")
	_terrain_bytes = _checked_file("terrain.bin")
	_water_bytes = _checked_file("water.bin")
	var terrain_count := int(_manifest.get("terrainVertices", 0))
	var water_count := int(_manifest.get("waterVertices", 0))
	if terrain_count < 6 or terrain_count % 3 != 0 or _terrain_bytes.size() != terrain_count * 40:
		return _fail("Mesh địa hình bị hỏng")
	if water_count < 0 or water_count % 3 != 0 or _water_bytes.size() != water_count * 12:
		return _fail("Mesh nước bị hỏng")
	var starts = _manifest.get("waterStarts")
	var counts = _manifest.get("waterCounts")
	if not starts is Array or not counts is Array or starts.size() != 5 or counts.size() != 5:
		return _fail("Chỉ mục tầng nước không hợp lệ")
	var end := 0
	for l in range(5):
		if int(starts[l]) != end or int(counts[l]) < 0 or int(counts[l]) % 3 != 0: return _fail("Phạm vi mesh nước không hợp lệ")
		end += int(counts[l])
	if end != water_count: return _fail("Tổng đỉnh nước không khớp")
	var edge_values := PackedFloat32Array()
	if _files.has("water_edges.bin"):
		var edge_bytes: PackedByteArray = _checked_file("water_edges.bin")
		var edge_count: int = int(_manifest.get("waterEdgeVertices", -1))
		if _manifest.get("waterEdgeStride") != WaterBoundary.STRIDE or edge_count < 0 or edge_count % 3 != 0 or edge_bytes.size() != edge_count * WaterBoundary.STRIDE * 4:
			return _fail("Mesh thác bị hỏng")
		edge_values = edge_bytes.to_float32_array()
	var textures := {}
	var raw_cache := {}
	var expected := {"state": Vector3i(width / 4 + 1, height / 4 + 1, 4),
		"contact": Vector3i(width / 2 + 1, height / 2 + 1, 1),
		"water": Vector3i(width / 16, height / 16 * 5, 4),
		"shore": Vector3i(width / 2 + 1, (height / 2 + 1) * 5, 4),
		"profile": Vector3i(width / 2 + 1, (height / 2 + 1) * 5, 4),
		"tops": Vector3i(maxi(1024, width), 512 + height, 4)}
	var descriptors = _manifest.get("textures")
	if not descriptors is Dictionary: return _fail("Thiếu texture cache")
	for key in expected:
		var spec = descriptors.get(key)
		if not spec is Dictionary: return _fail("Thiếu texture: " + key)
		var dim: Vector3i = expected[key]
		if spec.get("width") != dim.x or spec.get("height") != dim.y or spec.get("channels") != dim.z:
			return _fail("Kích thước texture không đúng: " + key)
		var raw := _checked_file(str(spec.get("path", "")))
		if raw.size() != dim.x * dim.y * dim.z: return _fail("Texture bị hỏng: " + key)
		raw_cache[key] = raw
		textures[key] = ImageTexture.create_from_image(Image.create_from_data(dim.x, dim.y, false, Image.FORMAT_R8 if dim.z == 1 else Image.FORMAT_RGBA8, raw))
	if descriptors.has("lip") and descriptors["lip"] is Dictionary:
		var lspec: Dictionary = descriptors["lip"]
		var ldim := Vector3i(width / 4 + 1, height / 4 + 1, 4)
		var lraw := _checked_file(str(lspec.get("path", "")))
		if lspec.get("width") == ldim.x and lspec.get("height") == ldim.y and lspec.get("channels") == 4 and lraw.size() == ldim.x * ldim.y * 4:
			raw_cache["lip"] = lraw
			textures["lip"] = ImageTexture.create_from_image(Image.create_from_data(ldim.x, ldim.y, false, Image.FORMAT_RGBA8, lraw))
	for name in ["grass-source-atlas.png", "rock-gray.png", "rock-warm.png", "brick.png", "water-packed.png"]:
		var image := Image.new()
		if image.load_png_from_buffer(_checked_file(name)) != OK: return _fail("Không đọc được atlas: " + name)
		textures[name] = ImageTexture.create_from_image(image)
	for wid in range(4, 9):
		var wname := "wall_%d.png" % wid
		if _files.has(wname):
			var wimg := Image.new()
			if wimg.load_png_from_buffer(_checked_file(wname)) == OK:
				textures[wname] = ImageTexture.create_from_image(wimg)
	var staged := Node3D.new()
	staged.name = "GeneratedTerrain"
	var mats: Array[ShaderMaterial] = []
	var water_mats: Array[ShaderMaterial] = []
	var edge_mats: Array[ShaderMaterial] = []
	var sub_mats: Dictionary = _create_sub_terrain_materials(textures, width, height)
	var terrain_mat := ShaderMaterial.new()
	terrain_mat.shader = TERRAIN_SHADER
	_setup_material(terrain_mat, textures, width, height)
	for pair in [["tGrass", "grass-source-atlas.png"], ["tGray", "rock-gray.png"], ["tWarm", "rock-warm.png"], ["tBrick", "brick.png"], ["tTops", "tops"], ["tHeight", "state"], ["tContact", "contact"]]:
		if textures.has(pair[1]):
			terrain_mat.set_shader_parameter(pair[0], textures[pair[1]])
	terrain_mat.set_shader_parameter("tLip", sub_mats["lip_tex"])
	for wid in range(4, 9):
		var wkey := "wall_%d.png" % wid
		var param := "tWall%d" % wid
		if textures.has(wkey):
			terrain_mat.set_shader_parameter(param, textures[wkey])
		elif textures.has("rock-gray.png"):
			terrain_mat.set_shader_parameter(param, textures["rock-gray.png"])
	mats.append(terrain_mat)
	var terrain_floats := _terrain_bytes.to_float32_array()
	var terrain_root := _build_bundle_terrain_root(
		terrain_floats,
		width,
		height,
		raw_cache.get("state", PackedByteArray()),
		raw_cache.get("lip", PackedByteArray()),
		sub_mats,
		terrain_mat
	)
	if terrain_root == null:
		staged.free()
		return _fail("Mesh chứa tọa độ không hữu hạn")
	staged.add_child(terrain_root)
	if collision_enabled:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(_collision_faces(terrain_floats))
		shape.backface_collision = true
		var collider := CollisionShape3D.new()
		collider.shape = shape
		var body := StaticBody3D.new()
		body.name = "TerrainCollision"
		body.collision_layer = collision_layer
		body.add_child(collider)
		staged.add_child(body)
	var mx_w: int = width / 16
	var my_w: int = height / 16
	var water_raw: PackedByteArray = raw_cache.get("water", PackedByteArray())
	var shore_raw: PackedByteArray = raw_cache.get("shore", PackedByteArray())
	for l in range(5):
		if int(counts[l]) == 0: continue
		var valid_mesh := _water_mesh(int(starts[l]), int(counts[l]))
		if valid_mesh == null:
			staged.free()
			return _fail("Mesh nước chứa tọa độ không hữu hạn")
		for wet in [true, false]:
			var sparse_mesh: ArrayMesh = build_sparse_water_mesh(width, height, l, water_raw, shore_raw, mx_w, my_w, wet)
			if sparse_mesh == null:
				continue
			var material := ShaderMaterial.new()
			material.shader = WET_SHADER if wet else WATER_SHADER
			material.render_priority = -2 if wet else -1
			_setup_material(material, textures, width, height)
			for pair in [["tAtlas", "water-packed.png"], ["tWater", "water"], ["tTerrain", "state"], ["tContact", "contact"], ["tBeach", "shore"], ["tProfile", "profile"], ["tBankGray", "rock-gray.png"], ["tBankWarm", "rock-warm.png"], ["tBankBrick", "brick.png"], ["tGrass", "grass-source-atlas.png"], ["tTops", "tops"]]:
				if textures.has(pair[1]):
					material.set_shader_parameter(pair[0], textures[pair[1]])
			material.set_shader_parameter("tLip", sub_mats["lip_tex"])
			material.set_shader_parameter("tBankRelief", BankRelief.texture())
			material.set_shader_parameter("uBankRelief", bank_relief)
			material.set_shader_parameter("uLevel", float(l))
			WaterStyles.apply(material)
			material.set_shader_parameter("uWaterTint", Vector3(water_tint.r,water_tint.g,water_tint.b))
			material.set_shader_parameter("uRippleGain", water_detail)
			if not wet:
				material.set_shader_parameter("tSurfSheet", Effects.sheet_texture(Effects.KIND_SEA_SURF))
				material.set_shader_parameter("uHasSurfSheet", true)
			material.set_shader_parameter("uTime", _clock)
			var instance := MeshInstance3D.new()
			instance.name = ("WetSand" if wet else "Water") + str(l)
			instance.mesh = sparse_mesh
			instance.material_override = material
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			staged.add_child(instance)
			mats.append(material)
			water_mats.append(material)
	if not edge_values.is_empty():
		var edge_mesh := WaterBoundary.make_mesh(edge_values)
		if edge_mesh == null:
			staged.free()
			return _fail("Mesh thác chứa tọa độ không hữu hạn")
	# Publish only after the complete bundle has been validated and staged.
	if is_instance_valid(_scene):
		remove_child(_scene)
		_scene.queue_free()
	_scene = staged
	add_child(_scene)
	_materials = mats
	_sub_terrain_dict = sub_mats
	_sub_terrain_materials = sub_mats["list"]
	_water_materials = water_mats
	_water_edge_materials = edge_mats
	_map = map_data
	map_size = Vector2i(width, height)
	last_error = ""
	_files.clear()
	_terrain_bytes.clear()
	_water_bytes.clear()
	map_loaded.emit(map_size)
	return true

func _build_bundle_terrain_root(
	data: PackedFloat32Array,
	width: int,
	height: int,
	state_bytes: PackedByteArray,
	lip_bytes: PackedByteArray,
	sub_mats: Dictionary,
	fallback_mat: ShaderMaterial
) -> Node3D:
	var n := data.size() / 10
	if n < 3 or n % 3 != 0:
		return null
	for i in range(n):
		var k := i * 10
		if not Vector3(data[k], data[k + 2], data[k + 1]).is_finite():
			return null
	var has_ground := false
	var cliff_tris := 0
	var n_tris := n / 3
	for t in range(n_tris):
		var vt: float = data[t * 30 + 5]
		if vt < 0.5:
			has_ground = true
		else:
			cliff_tris += 1
	var fb_mesh := _terrain_mesh(data)
	if fb_mesh == null:
		return null
	var root := MeshInstance3D.new()
	root.name = "Terrain"
	root.mesh = fb_mesh
	root.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if has_ground and state_bytes.size() == (width / 4 + 1) * (height / 4 + 1) * 4:
		var g_meshes: Dictionary = build_partitioned_ground_meshes(width, height, state_bytes, lip_bytes)
		for pair in [["Ground", "meadow"], ["GroundLand", "land"], ["GroundBorder", "border"]]:
			var gm: ArrayMesh = g_meshes[pair[1]]
			if gm != null:
				var gnode := MeshInstance3D.new()
				gnode.name = pair[0]
				gnode.mesh = gm
				gnode.material_override = sub_mats[pair[1]]
				gnode.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(gnode)
	if cliff_tris > 0:
		var cv: int = cliff_tris * 3
		var pos := PackedVector3Array(); pos.resize(cv)
		var uv := PackedVector2Array(); uv.resize(cv)
		var c0 := PackedFloat32Array(); c0.resize(cv * 4)
		var c1 := PackedFloat32Array(); c1.resize(cv * 4)
		var vi := 0
		for t in range(n_tris):
			var tk := t * 30
			if data[tk + 5] < 0.5 and has_ground:
				continue
			for j in range(3):
				var k := tk + j * 10
				pos[vi] = Vector3(data[k], data[k + 2], data[k + 1])
				uv[vi] = Vector2(data[k + 3], data[k + 4])
				var i4 := vi * 4
				c0[i4] = data[k + 5]; c0[i4 + 1] = data[k + 6]; c0[i4 + 2] = data[k + 7]; c0[i4 + 3] = data[k + 8]
				c1[i4] = data[k + 9]
				vi += 1
		pos.resize(vi); uv.resize(vi); c0.resize(vi * 4); c1.resize(vi * 4)
		var carr: Array = []; carr.resize(Mesh.ARRAY_MAX)
		carr[Mesh.ARRAY_VERTEX] = pos; carr[Mesh.ARRAY_TEX_UV] = uv
		carr[Mesh.ARRAY_CUSTOM0] = c0; carr[Mesh.ARRAY_CUSTOM1] = c1
		var split_cliff: Dictionary = split_chunk_meshes_from_arrays(carr)
		if split_cliff["opaque"] != null:
			var op_node := MeshInstance3D.new()
			op_node.name = "CliffOpaque"
			op_node.mesh = split_cliff["opaque"]
			op_node.material_override = sub_mats["cliff_opaque"]
			op_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(op_node)
		if split_cliff["fringe"] != null:
			var fr_node := MeshInstance3D.new()
			fr_node.name = "CliffFringe"
			fr_node.mesh = split_cliff["fringe"]
			fr_node.material_override = sub_mats["cliff_fringe"]
			fr_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(fr_node)
	if root.get_child_count() == 0:
		root.material_override = fallback_mat
	else:
		root.visibility_range_begin = 1000000.0
		root.visibility_range_end = 1000001.0
	return root

func _setup_material(material: ShaderMaterial, _textures: Dictionary, width: int, height: int) -> void:
	material.set_shader_parameter("uGrid", Vector4(width / 4 + 1, height / 4 + 1, width, height))
	material.set_shader_parameter("uFields", Vector4(width / 2 + 1, height / 2 + 1, width / 16, height / 16))
	material.set_shader_parameter("uLandSize", Vector2(maxi(1024, width), 512 + height))
	material.set_shader_parameter("uPlan", plan_view)

func _terrain_mesh(data: PackedFloat32Array = PackedFloat32Array()) -> ArrayMesh:
	if data.is_empty(): data = _terrain_bytes.to_float32_array()
	var n := data.size() / 10
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	positions.resize(n); normals.resize(n); uv.resize(n); c0.resize(n * 4); c1.resize(n * 4)
	for i in range(n):
		var k := i * 10
		var p := Vector3(data[k], data[k + 2], data[k + 1])
		if not p.is_finite(): return null
		positions[i] = p
		normals[i] = Vector3(data[k + 6], 0, data[k + 7]) if data[k + 6] != 0 or data[k + 7] != 0 else Vector3.UP
		uv[i] = Vector2(data[k + 3], data[k + 4])
		c0[i * 4] = data[k + 5]; c0[i * 4 + 1] = data[k + 6]; c0[i * 4 + 2] = data[k + 7]; c0[i * 4 + 3] = data[k + 8]
		c1[i * 4] = data[k + 9]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions; arrays[Mesh.ARRAY_NORMAL] = normals; arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_CUSTOM0] = c0; arrays[Mesh.ARRAY_CUSTOM1] = c1
	var mesh := ArrayMesh.new()
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	if mesh.get_surface_count() != 1: return null
	return mesh

func _collision_faces(data: PackedFloat32Array = PackedFloat32Array()) -> PackedVector3Array:
	if data.is_empty(): data = _terrain_bytes.to_float32_array()
	var faces := PackedVector3Array()
	for i in range(0, data.size(), 30):
		var kind := data[i + 5]
		if (kind >= 9 and kind <= 11) or (kind >= 50 and kind <= 55): continue
		faces.append(Vector3(data[i], data[i + 2], data[i + 1]))
		faces.append(Vector3(data[i + 10], data[i + 12], data[i + 11]))
		faces.append(Vector3(data[i + 20], data[i + 22], data[i + 21]))
	return faces

func _water_mesh(start: int, count: int) -> ArrayMesh:
	var data := _water_bytes.slice(start * 12, (start + count) * 12).to_float32_array()
	var positions := PackedVector3Array()
	positions.resize(count)
	for i in range(count):
		var p := Vector3(data[i * 3], data[i * 3 + 2], data[i * 3 + 1])
		if not p.is_finite(): return null
		positions[i] = p
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX); arrays[Mesh.ARRAY_VERTEX] = positions
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func map_to_world(point: Vector2, floor_level: int = 0) -> Vector3:
	return to_global(Vector3(point.x, floor_level * 36, point.y))

func world_to_map(point: Vector3) -> Vector2:
	var local := to_local(point)
	return Vector2(local.x, local.z)

func contains_map_point(point: Vector2) -> bool:
	return point.x >= 0 and point.y >= 0 and point.x < map_size.x and point.y < map_size.y

func get_floor_level(point: Vector2) -> int:
	if _map.is_empty() or not contains_map_point(point): return -1
	var p := point / 4.0
	var x := int(floor(p.x)); var y := int(floor(p.y)); var f := p - Vector2(x, y)
	var stride := map_size.x / 4 + 1
	var i := y * stride + x
	var h = _map["height"]
	var c0 := int(h[i]); var c1 := int(h[i + 1]); var c2 := int(h[i + stride + 1]); var c3 := int(h[i + stride])
	var max_c := maxi(maxi(c0, c1), maxi(c2, c3))
	for l in range(max_c, 0, -1):
		var mask := (1 if c0 >= l else 0) | (2 if c1 >= l else 0) | (4 if c2 >= l else 0) | (8 if c3 >= l else 0)
		if _shape(mask, f): return l
	return 0

func _shape(mask: int, p: Vector2) -> bool:
	match mask:
		0: return false
		1: return p.x + p.y <= 0.5
		2: return p.x - p.y >= 0.5
		3: return p.y <= 0.5
		4: return p.x + p.y >= 1.5
		5: return p.x + p.y <= 0.5 or p.x + p.y >= 1.5
		6: return p.x >= 0.5
		7: return p.y - p.x <= 0.5
		8: return p.y - p.x >= 0.5
		9: return p.x <= 0.5
		10: return absf(p.x - p.y) >= 0.5
		11: return p.x + p.y <= 1.5
		12: return p.y >= 0.5
		13: return p.x - p.y <= 0.5
		14: return p.x + p.y >= 0.5
		_: return true

func get_map_data() -> Dictionary:
	var copy := _map.duplicate(true)
	if copy.get("height") is PackedByteArray:
		copy["height"] = Array(copy["height"])
	return copy

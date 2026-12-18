@tool
extends RefCounted
## Terrain materials kept as visible PNGs in res://assets/terrain/ (see README.md there).
## catalog() validates terrain_catalog.json; compose() rebuilds the exact native v8 atlases
## (grass-source-atlas, walls, water-packed and the 512-row tops header) so shaders,
## bundles and saved maps keep their format. Any error returns {"error": ...} and callers
## fall back to the images embedded in the map bundle.
const ResourceBytes = preload("resource_bytes.gd")
const DEFAULT_ROOT := "res://assets/terrain"
const CATALOG_FILE := "terrain_catalog.json"
const FORMAT := "terrain-atlas-materials"
const TILE := 96
const PITCH := 98
const FILL := Color(0, 0, 0, 1)
const HEADER_SIZE := Vector2i(1024, 512)
## Native v8 capacity; raising these needs a new map format (see README).
const GROUND_COUNT := 21
const GRASS_COUNT := 9
const WALL_COUNT := 3
const WATER_MAX := 32
const ATLAS_NAMES := ["grass-source-atlas.png", "rock-gray.png", "rock-warm.png", "brick.png", "water-packed.png"]
const WALL_ATLAS := ["rock-gray.png", "rock-warm.png", "brick.png"]
const WATER_PARTS := [["shore_bank", 0, 2], ["shore_sea", 2, 2], ["shore_field", 4, 2], ["waves", 6, 6]]
const RUNTIME_CACHE_VERSION := "v279_tex_rt_1"

## Tests may point this at another folder (e.g. user://) and call clear_cache().
static var root := DEFAULT_ROOT
static var _catalog_cache := {}
static var _compose_cache := {}
static var _runtime_cache := {}
static var _names_cache := {}

static func clear_cache() -> void:
	_catalog_cache.clear()
	_compose_cache.clear()
	_runtime_cache.clear()
	_names_cache.clear()

static func is_valid(value: Dictionary) -> bool:
	return not value.is_empty() and not value.has("error")

static func catalog(folder: String = "") -> Dictionary:
	if folder.is_empty(): folder = root
	if not _catalog_cache.has(folder): _catalog_cache[folder] = _load_catalog(folder)
	return _catalog_cache[folder]

static func compose(folder: String = "") -> Dictionary:
	if folder.is_empty(): folder = root
	if not _compose_cache.has(folder):
		var rt := compose_runtime(folder)
		if not is_valid(rt):
			_compose_cache[folder] = rt
		else:
			var out: Dictionary = (rt.get("raw_files", {}) as Dictionary).duplicate()
			out["grass-source-atlas.png"] = (rt["grass_image"] as Image).save_png_to_buffer()
			out["water-packed.png"] = (rt["water_image"] as Image).save_png_to_buffer()
			out["tops_header"] = rt["tops_header"]
			_compose_cache[folder] = out
	return _compose_cache[folder]

static func compose_runtime(folder: String = "") -> Dictionary:
	if folder.is_empty(): folder = root
	if not _runtime_cache.has(folder): _runtime_cache[folder] = _compose(folder, false)
	return _runtime_cache[folder]

## Copies the 1024-wide header into a tops texture row pitch (bundle width >= 1024).
static func header_for_width(header: PackedByteArray, width: int) -> PackedByteArray:
	if width == HEADER_SIZE.x: return header.duplicate()
	var out := PackedByteArray()
	var pad := PackedByteArray()
	pad.resize(maxi(0, width - HEADER_SIZE.x) * 4)
	var row_bytes := mini(width, HEADER_SIZE.x) * 4
	for y in range(HEADER_SIZE.y):
		out.append_array(header.slice(y * HEADER_SIZE.x * 4, y * HEADER_SIZE.x * 4 + row_bytes))
		out.append_array(pad)
	return out

## id -> name for "grass", "grass_types", "ground", "wall", "water" or "bank"; {} without a valid catalog.
static func names(kind: String, folder: String = "") -> Dictionary:
	var eff_folder := root if folder.is_empty() else folder
	var cache_key := eff_folder + "|" + kind
	if _names_cache.has(cache_key):
		return _names_cache[cache_key]
	var cat := catalog(eff_folder)
	var out := {}
	if not is_valid(cat): return out
	var list: Array = []
	if kind == "grass": list = cat.grass.tints
	elif kind == "grass_types": list = cat.grass.get("types", [])
	elif kind == "water": list = cat.water.styles
	else: list = cat.get(kind, [])
	for entry in list: out[int(entry.id)] = str(entry.name)
	_names_cache[cache_key] = out
	return out

## Display order of grass tint ids as listed in the catalog.
static func grass_order(folder: String = "") -> Array:
	var cat := catalog(folder)
	var out := []
	if is_valid(cat):
		for entry in cat.grass.tints: out.append(int(entry.id))
	return out

static func _fail(message: String) -> Dictionary:
	return {"error": message}

static func _path_ok(value) -> bool:
	return value is String and value.ends_with(".png") and not value.begins_with("/") and not ".." in value and not "\\" in value and not ":" in value

static func _ids(list, min_count: int, first: int, label: String, needs_file: bool, exact: bool = true) -> String:
	if not list is Array: return "%s không phải danh sách" % label
	if exact and list.size() != min_count: return "%s phải có đúng %d mục" % [label, min_count]
	if not exact and list.size() < min_count: return "%s phải có ít nhất %d mục" % [label, min_count]
	var seen := {}
	for entry in list:
		if not entry is Dictionary or not entry.get("name") is String or str(entry.name).strip_edges().is_empty():
			return "%s: mỗi mục cần \"name\"" % label
		var id = entry.get("id")
		if not (id is int or id is float) or float(id) != floorf(float(id)) or int(id) < first or seen.has(int(id)):
			return "%s: id phải >= %d, không trùng" % [label, first]
		if exact and int(id) >= first + min_count:
			return "%s: id phải từ %d đến %d" % [label, first, first + min_count - 1]
		seen[int(id)] = true
		if needs_file and not _path_ok(entry.get("file")): return "%s %d: đường dẫn PNG không hợp lệ" % [label, int(id)]
	return ""

static func _scan_numbered_files(sub_dir: String, folder: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir_path := folder.path_join(sub_dir)
	var files := DirAccess.get_files_at(dir_path)
	if files.is_empty():
		return out
	var regex := RegEx.new()
	regex.compile("^(\\d+)")
	var by_id: Dictionary = {}
	for raw_filename in files:
		var filename: String = str(raw_filename)
		if filename.ends_with(".import"):
			filename = filename.trim_suffix(".import")
		elif filename.ends_with(".remap"):
			filename = filename.trim_suffix(".remap")
		if not filename.ends_with(".png"):
			continue
		var m := regex.search(filename)
		if m:
			var id := int(m.get_string(1))
			var entry := {
				"id": id,
				"file": sub_dir + "/" + filename,
				"filename": filename
			}
			if not by_id.has(id):
				by_id[id] = entry
			else:
				var prev: Dictionary = by_id[id]
				if prev.file == entry.file:
					continue
				var prev_path: String = folder.path_join(prev.file)
				var curr_path: String = folder.path_join(entry.file)
				var prev_time: int = FileAccess.get_modified_time(prev_path) if FileAccess.file_exists(prev_path) else 0
				var curr_time: int = FileAccess.get_modified_time(curr_path) if FileAccess.file_exists(curr_path) else 0
				if curr_time >= prev_time:
					by_id[id] = entry
	var ids: Array = by_id.keys()
	ids.sort()
	for id in ids:
		out.append(by_id[id])
	return out

static func ground_padded_origin(id: int) -> Vector2i:
	var safe_id := ((id - 1) % 35) + 1 if id > 35 else id
	if safe_id <= 25:
		return Vector2i(((safe_id - 1) % 5) * PITCH, ((safe_id - 1) / 5) * PITCH)
	var sub := safe_id - 26
	return Vector2i(512 + (sub % 5) * PITCH, 256 + (sub / 5) * PITCH)

static func ground_offset(id: int) -> Vector2i:
	if id <= 0: return Vector2i(256, 0)
	var p := ground_padded_origin(id)
	return Vector2i(p.x + 1, p.y + 1)

static func ground_ids(folder: String = "") -> Array[int]:
	var cat := catalog(folder)
	var res: Array[int] = []
	if is_valid(cat) and cat.has("ground"):
		for entry in cat.ground:
			res.append(int(entry.id))
	else:
		for i in range(GROUND_COUNT): res.append(i)
	return res

static func wall_ids(folder: String = "") -> Array[int]:
	var cat := catalog(folder)
	var res: Array[int] = []
	if is_valid(cat) and cat.has("wall"):
		for entry in cat.wall:
			res.append(int(entry.id))
	else:
		for i in range(1, WALL_COUNT + 1): res.append(i)
	return res

static func grass_offset(id: int) -> Vector2i:
	if id <= 1: return Vector2i(0, 0)
	match id:
		2: return Vector2i(0, 640)
		3: return Vector2i(256, 640)
		4: return Vector2i(512, 640)
		5: return Vector2i(768, 640)
		6: return Vector2i(384, 0)
		7: return Vector2i(640, 0)
		_: return Vector2i(0, 0)

static func grass_type_ids(folder: String = "") -> Array[int]:
	var cat := catalog(folder)
	var res: Array[int] = []
	if is_valid(cat) and cat.has("grass") and cat.grass.has("types"):
		for entry in cat.grass.types:
			res.append(int(entry.id))
	if res.is_empty():
		res.append(1)
	return res

static func ground_count(folder: String = "") -> int:
	return ground_ids(folder).size()

static func wall_count(folder: String = "") -> int:
	return wall_ids(folder).size()

static func _load_catalog(folder: String) -> Dictionary:
	var path := folder.path_join(CATALOG_FILE)
	if not FileAccess.file_exists(path): return _fail("Không có " + path)
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary: return _fail(CATALOG_FILE + " không phải JSON hợp lệ")
	if parsed.get("format") != FORMAT or int(parsed.get("version", 0)) != 1: return _fail(CATALOG_FILE + ": sai format/version")
	var grass = parsed.get("grass")
	if not grass is Dictionary: return _fail("Thiếu mục grass")
	for key in ["texture", "edge", "shadow"]:
		if not _path_ok(grass.get(key)): return _fail("grass.%s không hợp lệ" % key)

	var error := _ids(grass.get("tints"), GRASS_COUNT, 1, "grass.tints", false, true)
	if error.is_empty(): error = _ids(parsed.get("ground"), 1, 0, "ground", true, false)
	if error.is_empty(): error = _ids(parsed.get("wall"), 1, 1, "wall", true, false)
	if not error.is_empty(): return _fail(error)

	# Dynamic filesystem scan overlay for ground:
	var scanned_ground := _scan_numbered_files("ground", folder)
	if not scanned_ground.is_empty():
		var cat_ground_names := {}
		if parsed.get("ground") is Array:
			for item in parsed.ground:
				if item is Dictionary and item.has("id") and item.has("name"):
					cat_ground_names[int(item.id)] = str(item.name)
		var merged_ground: Array = []
		for item in scanned_ground:
			var gid: int = int(item.id)
			var gname: String = cat_ground_names.get(gid, "Đất %d" % gid)
			merged_ground.append({"id": gid, "name": gname, "file": str(item.file)})
		parsed["ground"] = merged_ground

	# Dynamic filesystem scan overlay for wall:
	var scanned_wall := _scan_numbered_files("wall", folder)
	if not scanned_wall.is_empty():
		var cat_wall_names := {}
		if parsed.get("wall") is Array:
			for item in parsed.wall:
				if item is Dictionary and item.has("id") and item.has("name"):
					cat_wall_names[int(item.id)] = str(item.name)
		var merged_wall: Array = []
		for item in scanned_wall:
			var wid: int = int(item.id)
			var wname: String = cat_wall_names.get(wid, "Vách %d" % wid)
			merged_wall.append({"id": wid, "name": wname, "file": str(item.file)})
		parsed["wall"] = merged_wall

	# Dynamic filesystem scan overlay for grass types:
	var scanned_grass := _scan_numbered_files("grass", folder)
	if not scanned_grass.is_empty():
		var cat_grass_names := {}
		if grass.get("types") is Array:
			for item in grass.types:
				if item is Dictionary and item.has("id") and item.has("name"):
					cat_grass_names[int(item.id)] = str(item.name)
		var merged_grass_types: Array = []
		for item in scanned_grass:
			var gid: int = int(item.id)
			var gname: String = cat_grass_names.get(gid, "Cỏ %d" % gid)
			merged_grass_types.append({"id": gid, "name": gname, "file": str(item.file)})
		grass["types"] = merged_grass_types
		if not merged_grass_types.is_empty():
			grass["texture"] = merged_grass_types[0].file
	var special = parsed.get("ground_special")
	if not special is Dictionary or not _path_ok(special.get("sand")) or not _path_ok(special.get("brick_top")):
		return _fail("ground_special cần sand và brick_top")
	var water = parsed.get("water")
	if not water is Dictionary or not water.get("atlas") is Dictionary: return _fail("Thiếu water.atlas")
	for part in WATER_PARTS:
		if not _path_ok(water.atlas.get(part[0])): return _fail("water.atlas.%s không hợp lệ" % part[0])
	var styles = water.get("styles")
	if not styles is Array or styles.size() < 5 or styles.size() > WATER_MAX: return _fail("water.styles cần 5–%d kiểu" % WATER_MAX)
	for i in range(styles.size()):
		var style = styles[i]
		if not style is Dictionary or int(style.get("id", -1)) != i + 1: return _fail("water.styles: id phải liên tiếp 1, 2, 3… (lỗi ở mục %d)" % (i + 1))
		if not style.get("name") is String or str(style.name).strip_edges().is_empty(): return _fail("water.styles %d: thiếu name" % (i + 1))
		var base := int(style.get("base", 0))
		if base < 1 or base > 5 or (i < 5 and base != i + 1): return _fail("water.styles %d: base phải 1–5 (kiểu 1–5 giữ base gốc)" % (i + 1))
		if not style.get("color") is String or not Color.html_is_valid(style.color): return _fail("water.styles %d: color phải là mã hex" % (i + 1))
		var speed = style.get("speed", 1.0)
		if not (speed is int or speed is float) or float(speed) <= 0.0 or float(speed) > 4.0: return _fail("water.styles %d: speed phải trong (0, 4]" % (i + 1))
	if parsed.has("bank"):
		var banks = parsed.bank
		if not banks is Array or banks.is_empty(): return _fail("bank phải là danh sách tên")
		error = _ids(banks, banks.size(), 0, "bank", false, true)
		if not error.is_empty(): return _fail(error)
	return parsed

static func _image(folder: String, rel: String, size: Vector2i, errors: Array, allow_resize: bool = false, preloaded: Dictionary = {}) -> Image:
	var bytes: PackedByteArray = preloaded[rel] if preloaded.has(rel) else ResourceBytes.read(folder.path_join(rel))
	var image := Image.new()
	if bytes.is_empty() or image.load_png_from_buffer(bytes) != OK:
		errors.append("Không đọc được " + rel)
		return null
	if size != Vector2i.ZERO and image.get_size() != size:
		if allow_resize:
			image.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
		else:
			errors.append("%s phải là %dx%d (đang %dx%d)" % [rel, size.x, size.y, image.get_width(), image.get_height()])
			return null
	image.convert(Image.FORMAT_RGBA8)
	return image

static func _canvas(size: Vector2i) -> Image:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(FILL)
	return image

static func _paste(target: Image, source: Image, at: Vector2i) -> void:
	if source: target.blit_rect(source, Rect2i(Vector2i.ZERO, source.get_size()), at)

## 96x96 tile -> 98x98 with the native 1 px wrap-around gutter.
static func _padded(tile: Image) -> Image:
	var out := Image.create_empty(PITCH, PITCH, false, Image.FORMAT_RGBA8)
	out.blit_rect(tile, Rect2i(0, 0, TILE, TILE), Vector2i(1, 1))
	out.blit_rect(tile, Rect2i(TILE - 1, 0, 1, TILE), Vector2i(0, 1))
	out.blit_rect(tile, Rect2i(0, 0, 1, TILE), Vector2i(PITCH - 1, 1))
	out.blit_rect(out, Rect2i(0, TILE, PITCH, 1), Vector2i(0, 0))
	out.blit_rect(out, Rect2i(0, 1, PITCH, 1), Vector2i(0, PITCH - 1))
	return out

static func _compose(folder: String, encode_png: bool = true) -> Dictionary:
	var cat := catalog(folder)
	if not is_valid(cat): return cat
	var preloaded := {}
	var cache_path := ""
	if not encode_png:
		var rel_list: Array[String] = [str(cat.grass.texture), str(cat.grass.edge), str(cat.grass.shadow), str(cat.ground_special.sand), str(cat.ground_special.brick_top)]
		if cat.grass.has("types"):
			for gtype in cat.grass.types:
				rel_list.append(str(gtype.file))
		for entry in cat.ground:
			rel_list.append(str(entry.file))
		for part in WATER_PARTS:
			rel_list.append(str(cat.water.atlas[part[0]]))
		for entry in cat.wall:
			rel_list.append(str(entry.file))
		var hc := HashingContext.new()
		hc.start(HashingContext.HASH_SHA256)
		hc.update(RUNTIME_CACHE_VERSION.to_utf8_buffer())
		var all_ok := true
		for rel in rel_list:
			if not preloaded.has(rel):
				preloaded[rel] = ResourceBytes.read(folder.path_join(rel))
			var b: PackedByteArray = preloaded[rel]
			if b.is_empty():
				all_ok = false
				break
			hc.update((rel + "\n").to_utf8_buffer())
			hc.update(b)
		if all_ok:
			cache_path = "user://bundle_cache/tex_" + hc.finish().hex_encode() + ".bin"
			if FileAccess.file_exists(cache_path):
				var cached_raw := FileAccess.get_file_as_bytes(cache_path)
				if not cached_raw.is_empty():
					var blob = bytes_to_var(cached_raw)
					if blob is Dictionary and blob.get("v") == RUNTIME_CACHE_VERSION:
						var c_raw_files := {}
						if cat.grass.has("types"):
							for gtype in cat.grass.types:
								c_raw_files["grass_%d.png" % int(gtype.id)] = preloaded[str(gtype.file)]
						var c_wall_imgs := {}
						var blob_walls: Dictionary = blob.get("walls", {})
						for entry in cat.wall:
							var wid_c := int(entry.id)
							var wrel_c := str(entry.file)
							var wb_c: PackedByteArray = preloaded[wrel_c]
							c_raw_files["wall_%d.png" % wid_c] = wb_c
							if wid_c >= 1 and wid_c <= WALL_ATLAS.size():
								c_raw_files[WALL_ATLAS[wid_c - 1]] = wb_c
							if blob_walls.has(wid_c):
								var ws: Dictionary = blob_walls[wid_c]
								var wi := Image.create_from_data(int(ws.w), int(ws.h), false, Image.FORMAT_RGBA8, ws.d)
								c_wall_imgs["wall_%d.png" % wid_c] = wi
								if wid_c >= 1 and wid_c <= WALL_ATLAS.size():
									c_wall_imgs[WALL_ATLAS[wid_c - 1]] = wi
						var c_gtypes := {}
						var blob_gt: Dictionary = blob.get("gtypes", {})
						for gid_k in blob_gt:
							c_gtypes[int(gid_k)] = Image.create_from_data(256, 256, false, Image.FORMAT_RGBA8, blob_gt[gid_k])
						return {
							"grass_image": Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBA8, blob["grass"]),
							"water_image": Image.create_from_data(768, 1152, false, Image.FORMAT_RGBA8, blob["water"]),
							"wall_images": c_wall_imgs,
							"grass_type_images": c_gtypes,
							"raw_files": c_raw_files,
							"tops_header": blob["tops_header"],
						}
	var errors := []
	var grass := _canvas(Vector2i(1024, 1024))
	var base_grass := _image(folder, cat.grass.texture, Vector2i(256, 256), errors, false, preloaded)
	_paste(grass, base_grass, Vector2i(0, 0))
	for fallback_gid in range(2, 8):
		_paste(grass, base_grass, grass_offset(fallback_gid))
	var grass_type_images := {}
	var raw_files := {}
	if base_grass != null:
		grass_type_images[1] = base_grass
	if cat.grass.has("types"):
		for gtype in cat.grass.types:
			var gid := int(gtype.id)
			var g_rel := str(gtype.file)
			var gbytes: PackedByteArray = preloaded[g_rel] if preloaded.has(g_rel) else ResourceBytes.read(folder.path_join(g_rel))
			if not gbytes.is_empty():
				raw_files["grass_%d.png" % gid] = gbytes
			if gid > 1:
				var gimg := Image.new()
				if gbytes.is_empty() or gimg.load_png_from_buffer(gbytes) != OK:
					errors.append("Không đọc được " + g_rel)
				else:
					if gimg.get_size() != Vector2i(256, 256):
						gimg.resize(256, 256, Image.INTERPOLATE_LANCZOS)
					gimg.convert(Image.FORMAT_RGBA8)
					grass_type_images[gid] = gimg
					_paste(grass, gimg, grass_offset(gid))
	_paste(grass, _image(folder, cat.grass.edge, Vector2i(1024, 256), errors, false, preloaded), Vector2i(0, 256))
	_paste(grass, _image(folder, cat.grass.shadow, Vector2i(1024, 128), errors, false, preloaded), Vector2i(0, 512))
	var header := _canvas(HEADER_SIZE)
	for entry in cat.ground:
		var id := int(entry.id)
		if id == 0:
			_paste(grass, _image(folder, entry.file, Vector2i(128, 128), errors, false, preloaded), Vector2i(256, 0))
			continue
		var allow_resize: bool = (id >= 21)
		var tile := _image(folder, entry.file, Vector2i(TILE, TILE), errors, allow_resize, preloaded)
		if tile: _paste(header, _padded(tile), ground_padded_origin(id))
	_paste(header, _image(folder, cat.ground_special.sand, Vector2i(256, 256), errors, false, preloaded), Vector2i(512, 0))
	_paste(header, _image(folder, cat.ground_special.brick_top, Vector2i(256, 256), errors, false, preloaded), Vector2i(768, 0))
	var water := _canvas(Vector2i(768, 1152))
	for part in WATER_PARTS:
		_paste(water, _image(folder, cat.water.atlas[part[0]], Vector2i(768, int(part[2]) * 96), errors, false, preloaded), Vector2i(0, int(part[1]) * 96))
	if not encode_png:
		var wall_images := {}
		var ser_walls := {}
		for entry in cat.wall:
			var rel_rt: String = entry.file
			var wid_rt := int(entry.id)
			var wbytes_rt: PackedByteArray = preloaded[rel_rt] if preloaded.has(rel_rt) else ResourceBytes.read(folder.path_join(rel_rt))
			var wimg_rt := Image.new()
			if wbytes_rt.is_empty() or wimg_rt.load_png_from_buffer(wbytes_rt) != OK:
				errors.append("Không đọc được " + rel_rt)
			elif wimg_rt.get_width() > 4096 or wimg_rt.get_height() > 4096:
				errors.append(rel_rt + " quá lớn (tối đa 4096)")
			else:
				raw_files["wall_%d.png" % wid_rt] = wbytes_rt
				if wid_rt >= 1 and wid_rt <= WALL_ATLAS.size():
					raw_files[WALL_ATLAS[wid_rt - 1]] = wbytes_rt
				wimg_rt.convert(Image.FORMAT_RGBA8)
				wall_images["wall_%d.png" % wid_rt] = wimg_rt
				if wid_rt >= 1 and wid_rt <= WALL_ATLAS.size():
					wall_images[WALL_ATLAS[wid_rt - 1]] = wimg_rt
				ser_walls[wid_rt] = {"w": wimg_rt.get_width(), "h": wimg_rt.get_height(), "d": wimg_rt.get_data()}
		if not errors.is_empty(): return _fail("; ".join(PackedStringArray(errors)))
		var tops_hdr_bytes := header.get_data()
		if not cache_path.is_empty():
			var ser_gt := {}
			for gk in grass_type_images:
				ser_gt[gk] = (grass_type_images[gk] as Image).get_data()
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://bundle_cache"))
			var f_tex := FileAccess.open(cache_path + ".tmp", FileAccess.WRITE)
			if f_tex != null:
				f_tex.store_buffer(var_to_bytes({"v": RUNTIME_CACHE_VERSION, "grass": grass.get_data(), "water": water.get_data(), "tops_header": tops_hdr_bytes, "walls": ser_walls, "gtypes": ser_gt}))
				f_tex.close()
				DirAccess.rename_absolute(ProjectSettings.globalize_path(cache_path + ".tmp"), ProjectSettings.globalize_path(cache_path))
		return {
			"grass_image": grass,
			"water_image": water,
			"wall_images": wall_images,
			"grass_type_images": grass_type_images,
			"raw_files": raw_files,
			"tops_header": tops_hdr_bytes,
		}
	var out := {}
	for entry in cat.wall:
		var rel: String = entry.file
		var id := int(entry.id)
		var bytes := ResourceBytes.read(folder.path_join(rel))
		var image := Image.new()
		if bytes.is_empty() or image.load_png_from_buffer(bytes) != OK:
			errors.append("Không đọc được " + rel)
		elif image.get_width() > 4096 or image.get_height() > 4096:
			errors.append(rel + " quá lớn (tối đa 4096)")
		else:
			# Original bytes: no re-encode for wall art.
			out["wall_%d.png" % id] = bytes
			if id >= 1 and id <= WALL_ATLAS.size():
				out[WALL_ATLAS[id - 1]] = bytes
	if cat.grass.has("types"):
		for gtype in cat.grass.types:
			var gid := int(gtype.id)
			var gbytes := ResourceBytes.read(folder.path_join(gtype.file))
			if not gbytes.is_empty():
				out["grass_%d.png" % gid] = gbytes
	if not errors.is_empty(): return _fail("; ".join(PackedStringArray(errors)))
	out["grass-source-atlas.png"] = grass.save_png_to_buffer()
	out["water-packed.png"] = water.save_png_to_buffer()
	out["tops_header"] = header.get_data()
	return out

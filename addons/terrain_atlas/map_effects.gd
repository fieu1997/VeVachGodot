extends RefCounted
## Reusable GPU map effects (Terrain Atlas 3.0):
## 1: Thác nước, 2: Sóng lan, 3: Bọt sóng biển, 4: Sương mù biển,
## 5: Lửa trại, 6: Khói tự nhiên, 7: Hào quang đèn.
const SHADER = preload("shaders/map_effect.gdshader")
const Bytes = preload("resource_bytes.gd")
const KIND_WATERFALL := 1
const KIND_WAVE_RIPPLE := 2
const KIND_SEA_SURF := 3
const KIND_SEA_MIST := 4
const KIND_CAMPFIRE := 5
const KIND_SMOKE := 6
const KIND_LANTERN_GLOW := 7
const MIN_LENGTH := 0.25
const MAX_LENGTH := 5.0
const NAMES := [
	"Thác nước",
	"Sóng lan",
	"Bọt sóng biển",
	"Sương mù biển",
	"Lửa trại",
	"Khói tự nhiên",
	"Hào quang đèn"
]
const COLORS := [
	Color("f8fbff"),
	Color("67e8f9"),
	Color("38bdf8"),
	Color("6ee7b7"),
	Color("fde047"),
	Color("c4b5fd"),
	Color("ff922b"),
	Color("22d3ee")
]
static var white: Texture2D
static var _sheets: Dictionary = {}

static func default_tint(kind: int) -> int:
	match kind:
		KIND_CAMPFIRE:
			return 6
		KIND_LANTERN_GLOW:
			return 7
		KIND_SEA_SURF, KIND_SEA_MIST:
			return 0
		_:
			return 0

static func is_ground(kind: int) -> bool:
	return kind in [KIND_SEA_SURF, KIND_SEA_MIST, KIND_LANTERN_GLOW]

static func is_horizontal_stretch(kind: int) -> bool:
	return kind in [KIND_WAVE_RIPPLE, KIND_SEA_SURF, KIND_SEA_MIST]

static func scale_for(kind: int, length_val: float) -> Vector3:
	var lv := clampf(length_val, MIN_LENGTH, MAX_LENGTH)
	match kind:
		KIND_WAVE_RIPPLE:
			return Vector3(lv, 0.75, 1.0)
		KIND_SEA_SURF:
			return Vector3(1.0, 1.0, lv)
		KIND_SEA_MIST:
			return Vector3(1.15, 1.0, lv)
		KIND_LANTERN_GLOW:
			return Vector3(lv, 1.0, lv)
		_:
			return Vector3(1.0, lv, 1.0)

static func _ensure_white() -> void:
	if not white:
		var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
		white = ImageTexture.create_from_image(image)

static func sheet_texture(kind: int) -> Texture2D:
	_ensure_white()
	if kind not in [KIND_WATERFALL, KIND_WAVE_RIPPLE, KIND_SEA_SURF]:
		return white
	var rel := "res://assets/effects/waterfall_sheet.png"
	if kind == KIND_WAVE_RIPPLE:
		rel = "res://assets/effects/rock_splash_sheet.png"
	elif kind == KIND_SEA_SURF:
		rel = "res://assets/effects/seafoam_erosion_tile.png"
	if _sheets.has(rel):
		return _sheets[rel]
	var buf := Bytes.read(rel)
	if not buf.is_empty():
		var img := Image.new()
		if img.load_png_from_buffer(buf) == OK and not img.is_empty():
			var tex := ImageTexture.create_from_image(img)
			_sheets[rel] = tex
			return tex
	if ResourceLoader.exists(rel, "Texture2D"):
		var loaded := load(rel) as Texture2D
		if loaded != null:
			_sheets[rel] = loaded
			return loaded
	return white

static func migrate_legacy_list(raw_list: Variant) -> Variant:
	if not raw_list is Array:
		return raw_list
	var cleaned := []
	for item in raw_list:
		if not item is Dictionary:
			cleaned.append(item)
			continue
		var kv = item.get("kind")
		if not (kv is int or kv is float) or not is_finite(float(kv)) or float(kv) != floorf(float(kv)):
			cleaned.append(item)
			continue
		var k := int(kv)
		if k >= 1 and k <= NAMES.size():
			var copy: Dictionary = item.duplicate(true)
			if copy.has("tint") and (copy.tint is int or copy.tint is float):
				copy["tint"] = clampi(int(copy.tint), 0, COLORS.size() - 1)
			cleaned.append(copy)
		elif k == 8:
			var copy2: Dictionary = item.duplicate(true)
			copy2["kind"] = KIND_WAVE_RIPPLE
			copy2["tint"] = 0
			cleaned.append(copy2)
	return cleaned

static func settings(spec: Dictionary) -> Dictionary:
	var k := clampi(int(spec.get("kind", KIND_WATERFALL)), 1, NAMES.size())
	return {
		"speed": clampf(float(spec.get("speed", 1.0)), 0.25, 3.0),
		"strength": clampf(float(spec.get("strength", 1.0)), 0.25, 2.0),
		"tint": clampi(int(spec.get("tint", default_tint(k))), 0, COLORS.size() - 1),
		"length": clampf(float(spec.get("length", 1.0)), MIN_LENGTH, MAX_LENGTH),
		"enabled": bool(spec.get("enabled", true))
	}

static func create(spec: Dictionary, height_scale: float, clock: float, materials: Dictionary) -> Sprite3D:
	_ensure_white()
	var k := clampi(int(spec.get("kind", KIND_WATERFALL)), 1, NAMES.size())
	var ground_mode := is_ground(k)
	var node := Sprite3D.new()
	node.name = str(spec.instance)
	node.texture = white
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ground_mode:
		node.axis = Vector3.AXIS_Y
		node.offset = Vector2.ZERO
		node.set_meta("editor_anchor", Vector2(0.5, 0.5))
	else:
		node.axis = Vector3.AXIS_Z
		if k == KIND_WAVE_RIPPLE:
			node.offset = Vector2(0.0, 0.12)
			node.set_meta("editor_anchor", Vector2(0.5, 0.62))
		elif k == KIND_CAMPFIRE:
			node.offset = Vector2(0.0, 0.35)
			node.set_meta("editor_anchor", Vector2(0.5, 0.85))
		else:
			node.offset = Vector2(0.0, 0.5)
			node.set_meta("editor_anchor", Vector2(0.5, 1.0))
	var config := settings(spec)
	var key := "effect:%d:%.2f:%.2f:%d" % [k, config.speed, config.strength, config.tint]
	if not materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.render_priority = 2
		material.set_shader_parameter("kind", k)
		material.set_shader_parameter("effect_speed", config.speed)
		material.set_shader_parameter("strength", config.strength)
		material.set_shader_parameter("tint", Vector3(COLORS[config.tint].r, COLORS[config.tint].g, COLORS[config.tint].b))
		material.set_shader_parameter("ground", ground_mode)
		material.set_shader_parameter("effect_time", clock)
		material.set_shader_parameter("sprite_sheet", sheet_texture(k))
		materials[key] = material
	node.material_override = materials[key]
	node.visible = config.enabled
	apply_transform(node, spec, height_scale)
	return node

static func apply_transform(node: Sprite3D, spec: Dictionary, height_scale: float) -> void:
	if not node:
		return
	var k := clampi(int(spec.get("kind", KIND_WATERFALL)), 1, NAMES.size())
	node.pixel_size = float(spec.width)
	node.scale = scale_for(k, float(spec.get("length", 1.0)))
	position(node, spec, height_scale)

static func position(node: Node3D, spec: Dictionary, height_scale: float) -> void:
	if not node:
		return
	var elev := float(spec.get("elevation", 0.0))
	node.position = Vector3(float(spec.point[0]), float(spec.floor) * 36.0 * height_scale + 0.5 + elev, float(spec.point[1]))

static func validate(spec: Variant) -> bool:
	if not spec is Dictionary:
		return false
	if not spec.get("instance") is String or str(spec.instance).is_empty():
		return false
	if str(spec.instance) != str(spec.instance).validate_node_name():
		return false
	if not spec.get("point") is Array or spec.point.size() != 2:
		return false
	for value in spec.point:
		if not (value is int or value is float) or not is_finite(float(value)):
			return false
	for key in ["floor", "kind"]:
		var v = spec.get(key, -1)
		if not (v is int or v is float) or not is_finite(float(v)) or float(v) != floorf(float(v)):
			return false
	var k := int(spec.kind)
	if k < 1 or k > NAMES.size():
		return false
	if spec.has("tint"):
		var tv = spec.get("tint")
		if not (tv is int or tv is float) or not is_finite(float(tv)) or float(tv) != floorf(float(tv)):
			return false
	for key in ["width", "speed", "strength"]:
		var v = spec.get(key, 1.0)
		if not (v is int or v is float) or not is_finite(float(v)):
			return false
	if spec.has("length"):
		var lv = spec.get("length")
		if not (lv is int or lv is float) or not is_finite(float(lv)) or float(lv) < MIN_LENGTH or float(lv) > MAX_LENGTH:
			return false
	if spec.has("elevation"):
		var ev = spec.get("elevation")
		if not (ev is int or ev is float) or not is_finite(float(ev)) or float(ev) < -5000.0 or float(ev) > 5000.0:
			return false
	if float(spec.get("width", 0)) < 12.0 or float(spec.width) > 1024.0:
		return false
	if int(spec.get("floor", -1)) < 0 or int(spec.floor) > 255:
		return false
	var raw_speed := float(spec.get("speed", 1.0))
	var raw_strength := float(spec.get("strength", 1.0))
	var raw_tint := int(spec.get("tint", default_tint(k)))
	return raw_speed >= 0.25 and raw_speed <= 3.0 and raw_strength >= 0.25 and raw_strength <= 2.0 and raw_tint >= 0 and raw_tint < COLORS.size() and (not spec.has("enabled") or spec.enabled is bool)

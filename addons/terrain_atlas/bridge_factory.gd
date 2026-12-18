@tool
extends RefCounted
## Repeat the middle, preserve the two end caps. Never stretch rail posts/planks.

const ResourceBytes = preload("resource_bytes.gd")
static var _part_images: Dictionary = {}
static var _bridge_textures: Dictionary = {}

static func _part_image(path: String) -> Image:
	if _part_images.has(path) and _part_images[path] != null:
		return _part_images[path]
	var full := "res://" + path.trim_prefix("res://")
	var raw := ResourceBytes.read(full)
	if not raw.is_empty():
		var img := Image.new()
		if img.load_png_from_buffer(raw) == OK and not img.is_empty():
			_part_images[path] = img
			return img
	if ResourceLoader.exists(full, "Texture2D"):
		var tex := load(full) as Texture2D
		if tex != null:
			_part_images[path] = tex.get_image()
			return _part_images[path]
	var fallback := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	return fallback

static func make_texture(parts: Dictionary, length: float, width: float) -> ImageTexture:
	var left: Image = _part_image(str(parts.left))
	var middle: Image = _part_image(str(parts.middle))
	var right: Image = _part_image(str(parts.right))
	var height := left.get_height()
	var pixels := maxi(left.get_width() + right.get_width() + 8, roundi(length / width * height))
	var key := "%s:%dx%d" % [str(parts.left), pixels, height]
	if _bridge_textures.has(key):
		return _bridge_textures[key]
	var image := Image.create(pixels, height, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	image.blit_rect(left, Rect2i(0,0,left.get_width(),height), Vector2i.ZERO)
	var x := left.get_width()
	var end := pixels - right.get_width()
	while x < end:
		var span := mini(middle.get_width(), end-x)
		image.blit_rect(middle, Rect2i(0,0,span,height), Vector2i(x,0))
		x += span
	image.blit_rect(right,Rect2i(0,0,right.get_width(),height),Vector2i(end,0))
	var tex := ImageTexture.create_from_image(image)
	_bridge_textures[key] = tex
	return tex

static func create(spec: Dictionary, catalog: Dictionary, height_scale: float, include_collision: bool = true) -> Node3D:
	var style: Dictionary = catalog.bridge[int(spec.get("style",1))-1]
	var a := Vector2(float(spec.start[0]),float(spec.start[1]))
	var b := Vector2(float(spec.end[0]),float(spec.end[1]))
	var length := a.distance_to(b)
	var width := float(spec.width)
	var root := Node3D.new()
	root.name = str(spec.instance)
	root.position = Vector3((a.x+b.x)*.5, float(spec.floor)*36*height_scale+1.5,(a.y+b.y)*.5)
	root.rotation.y = -atan2(b.y-a.y,b.x-a.x)
	root.set_meta("start",a); root.set_meta("end",b)
	root.set_meta("width",width); root.set_meta("walkable",true)
	var plane := PlaneMesh.new()
	plane.size = Vector2(length,width)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.albedo_texture = make_texture(style.parts,length,width)
	mat.render_priority = 1
	var visual := MeshInstance3D.new()
	visual.name = "DeckVisual"
	visual.mesh = plane; visual.material_override = mat
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(visual)
	if include_collision:
		var body := StaticBody3D.new()
		body.name = "DeckCollision"
		var shape := BoxShape3D.new()
		shape.size = Vector3(length,1.0,width*.46)
		var collision := CollisionShape3D.new()
		collision.position.y = -.5
		collision.shape = shape; body.add_child(collision); root.add_child(body)
	return root

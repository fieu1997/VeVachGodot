@tool
extends Node3D
## Layout and art are separate from the terrain bake. Copy assets/catalog.json and
## assets/{icon,bridge,stairs} once; any number of maps can reference the same IDs.

signal village_loaded(object_count: int)
signal load_failed(message: String)
const Terrain = preload("terrain.gd")
const BridgeFactory = preload("bridge_factory.gd")
const PropAnimation = preload("prop_animation.gd")
const Effects=preload("map_effects.gd")
const ResourceBytes = preload("resource_bytes.gd")
const UprightSprite = preload("shaders/upright_sprite.gdshader")
@export_file("*.json") var layout_path := "":
	set(value):
		layout_path = value
		if is_inside_tree(): call_deferred("reload_map")
@export var decoration_collision := true
@export var editor_live_mode := false
var terrain: Node3D
var layout: Dictionary = {}
var catalog: Dictionary = {}
var last_error := ""
var _scene: Node3D
static var _shared_textures := {}
var _textures := {}
var _sprite_materials := {}
var _anim_prop_mats: Array[ShaderMaterial] = []
var _anim_effect_mats: Array[ShaderMaterial] = []
var _anim_cache_dirty := true
var _anim_cache_size := -1
var layers := {}
var animation_time:=0.0
var animations_playing:=true
var animation_speed:=1.0
var water_contact_provider:Callable

func _process(delta:float)->void:
	if Engine.is_editor_hint():return
	if not animations_playing:return
	animation_time+=delta*animation_speed
	_update_animation_materials()

func _rebuild_animation_cache()->void:
	_anim_prop_mats.clear()
	_anim_effect_mats.clear()
	for material in _sprite_materials.values():
		if not material is ShaderMaterial:continue
		if material.shader==PropAnimation.SHADER:_anim_prop_mats.append(material)
		elif material.shader==Effects.SHADER:_anim_effect_mats.append(material)
	_anim_cache_size=_sprite_materials.size()
	_anim_cache_dirty=false

func _update_animation_materials()->void:
	if _anim_cache_dirty or _anim_cache_size!=_sprite_materials.size():
		_rebuild_animation_cache()
	for material in _anim_prop_mats:material.set_shader_parameter("animation_time",animation_time)
	for material in _anim_effect_mats:material.set_shader_parameter("effect_time",animation_time)

func set_animation_time(seconds:float)->void:
	animation_time=maxf(0,seconds);_update_animation_materials()
	if terrain:
		terrain._clock=animation_time*1000.0
		for material in terrain._water_materials:material.set_shader_parameter("uTime",terrain._clock)
		for material in terrain._water_edge_materials:material.set_shader_parameter("uTime",terrain._clock)

func sync_animation_settings()->void:
	var config:Dictionary=layout.get("animation_settings",{})
	animations_playing=bool(config.get("playing",true));animation_speed=clampf(float(config.get("speed",1.0)),.25,3)
	if terrain:terrain.animate_water=animations_playing;terrain.water_speed=animation_speed

func _ready() -> void:
	if not layout_path.is_empty(): reload_map()

func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var value = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}

func reload_map() -> bool:
	var parsed := _json(layout_path)
	if parsed.get("version") != 1:
		last_error = "Không đọc được layout map v1"; load_failed.emit(last_error); return false
	var base := layout_path.get_base_dir()
	var cat := _json(base.path_join(str(parsed.catalog)).simplify_path())
	if cat.get("version") != 1:
		last_error = "Không đọc được catalog"; load_failed.emit(last_error); return false
	if parsed.has("effects"):
		parsed["effects"] = Effects.migrate_legacy_list(parsed["effects"])
	var validation := _validate_layout(parsed, cat)
	if not validation.is_empty():
		last_error = validation; load_failed.emit(last_error); return false
	var staged := Node3D.new()
	staged.name = "VillageLayers"
	var model := Terrain.new()
	model.name = "Terrain"
	model.scale.y = float(parsed.get("height_scale",2.0))
	model.bundle_path = base.path_join(str(parsed.terrain)).simplify_path()
	model.water_tint = Color.WHITE
	model.water_detail = clampf(float(parsed.get("water_detail", 1.0)), 0.2, 2.5)
	model.bank_relief = clampf(float(parsed.get("bank_relief", 1.0)), 0.0, 3.0)
	if not decoration_collision:
		model.collision_enabled = false
	staged.add_child(model)
	# Explicit loading before adding staged nodes permits atomic replacement.
	if editor_live_mode:
		model.init_editor_shell()
	elif not model.reload_map():
		last_error = model.last_error; staged.free(); load_failed.emit(last_error); return false
	if is_instance_valid(_scene): remove_child(_scene); _scene.queue_free()
	_scene = staged; terrain = model; layout = parsed; catalog = cat
	layers = {}; _sprite_materials = {}; _anim_cache_dirty = true; _anim_cache_size = -1
	for name in ["Trees","Decorations","Farm","Fences","Flowers","Bridges","Stairs","Effects"]:
		var layer := Node3D.new(); layer.name = name; staged.add_child(layer); layers[name] = layer
	for object in layout.objects: _object(object)
	for effect in layout.get("effects",[]):_effect(effect)
	for bridge in layout.bridges: layers.Bridges.add_child(BridgeFactory.create(bridge,catalog,terrain.scale.y,decoration_collision))
	for stair in layout.stairs: _stair(stair)
	add_child(staged)
	refresh_waterwheel_contacts()
	# Terrain's _ready may load again; shaders are initialized there as well.
	sync_animation_settings()
	village_loaded.emit(layout.objects.size())
	last_error = ""
	return true

func _effect(spec:Dictionary)->void:
	layers.Effects.add_child(Effects.create(spec,terrain.scale.y,animation_time,_sprite_materials))

func _texture(path: String) -> Texture2D:
	if _textures.has(path) and _textures[path] != null:
		return _textures[path]
	if _shared_textures.has(path) and _shared_textures[path] != null:
		_textures[path] = _shared_textures[path]
		return _textures[path]
	var full := "res://" + path.trim_prefix("res://")
	var tex: Texture2D = null
	var raw := ResourceBytes.read(full)
	if not raw.is_empty():
		var img := Image.new()
		if img.load_png_from_buffer(raw) == OK and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	if tex == null and ResourceLoader.exists(full, "Texture2D"):
		tex = load(full) as Texture2D
	if tex != null:
		_shared_textures[path] = tex
		_textures[path] = tex
	return tex

func _object(object: Dictionary) -> void:
	var id := int(str(object.asset).split(":")[1])
	var entry: Dictionary = catalog.icon[id-1]
	var texture := _texture(entry.file)
	if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0:
		push_warning("Village: Không đọc được texture " + str(entry.file))
		return
	var sprite := Sprite3D.new()
	sprite.name = str(object.instance)
	sprite.texture = texture
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.shaded = false
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	sprite.pixel_size = float(object.width)/texture.get_width()
	sprite.offset = Vector2((.5-float(entry.anchor[0]))*texture.get_width(),(float(entry.anchor[1])-.5)*texture.get_height())
	# Projection belongs to the asset, not its numeric ID; appended trees stay upright.
	var ground_projection: bool = entry.get("projection", "ground" if id>=19 and id<=24 else "billboard") == "ground"
	if ground_projection:
		sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		sprite.axis = Vector3.AXIS_Y
		sprite.offset = Vector2.ZERO
		if object.has("height"): sprite.scale.z = float(object.height)/(texture.get_height()*sprite.pixel_size)
	elif object.has("height"): sprite.scale.y = float(object.height)/(texture.get_height()*sprite.pixel_size)
	if not ground_projection:
		if not _sprite_materials.has(entry.file):
			var material := ShaderMaterial.new(); material.shader = UprightSprite
			material.set_shader_parameter("sprite_texture",texture)
			_sprite_materials[entry.file] = material
		sprite.material_override = _sprite_materials[entry.file]
	sprite.set_meta("editor_anchor",Vector2(entry.anchor[0],entry.anchor[1]))
	var part_texture:Texture2D=null
	if entry.get("animation",{}).has("file"):part_texture=_texture(str(entry.animation.file))
	if PropAnimation.configure(sprite,entry,object,texture,_sprite_materials,part_texture,animation_time,ground_projection,wheel_has_water(object) if id==32 else false):
		if object.has("height"):
			if ground_projection:sprite.scale.z=float(object.height)/(sprite.texture.get_height()*sprite.pixel_size)
			else:sprite.scale.y=float(object.height)/(sprite.texture.get_height()*sprite.pixel_size)
	sprite.position = Vector3(float(object.point[0]),float(object.floor)*36*terrain.scale.y+float(object.get("elevation",1.1 if id == 22 else .3)),float(object.point[1]))
	sprite.set_meta("asset_id",id); sprite.set_meta("instance_id",object.instance)
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers[object.layer].add_child(sprite)
	if id==32:_bind_wheel_terrain(sprite)
	if decoration_collision and bool(entry.get("solid",false)):
		var body := StaticBody3D.new()
		body.name = str(object.instance)+"_Collision"
		body.position = sprite.position
		var shape := CylinderShape3D.new()
		shape.radius = maxf(3,float(object.width)*.16)
		shape.height = 12
		var collision := CollisionShape3D.new(); collision.shape = shape; collision.position.y = 6
		body.add_child(collision); layers[object.layer].add_child(body)

func wheel_has_water(object:Dictionary)->bool:
	if water_contact_provider.is_valid():return bool(water_contact_provider.call(object))
	if not terrain:return false
	var grid:Dictionary=terrain._map.get("waterGrid",{})
	return PropAnimation.WheelWater.touches_water(terrain._map.get("water",[]),int(grid.get("nx",0)),int(grid.get("ny",0)),object)

func refresh_single_waterwheel_contact(object:Dictionary)->void:
	if object.get("asset","")!="icon:32":return
	var sprite:Sprite3D=layers[object.layer].get_node_or_null(str(object.instance))
	if not sprite:return
	var wet:=wheel_has_water(object)
	if bool(sprite.get_meta("wheel_water",false))!=wet:
		var entry:Dictionary=catalog.icon[31]
		PropAnimation.configure(sprite,entry,object,_texture(entry.file),_sprite_materials,_texture(entry.animation.file),animation_time,false,wet)
		if object.has("height"):sprite.scale.y=float(object.height)/(sprite.texture.get_height()*sprite.pixel_size)
	_bind_wheel_terrain(sprite)

func refresh_waterwheel_contacts()->void:
	# Called on layout/terrain edits, never from _process or per-frame physics.
	var has_terrain: bool = false
	var transforms_ready: bool = false
	var field: ShaderMaterial = null
	var water_field: ShaderMaterial = null
	var map_transform: Transform3D = Transform3D.IDENTITY
	var map_transform_inv: Transform3D = Transform3D.IDENTITY
	for object in layout.get("objects",[]):
		if object.asset!="icon:32":continue
		var sprite:Sprite3D=layers[object.layer].get_node_or_null(str(object.instance))
		if not sprite:continue
		if not transforms_ready:
			transforms_ready = true
			has_terrain = terrain != null and not terrain._materials.is_empty()
			if has_terrain:
				field = terrain._materials[0]
				water_field = terrain._water_materials[0] if not terrain._water_materials.is_empty() else null
				map_transform = terrain.global_transform if terrain.is_inside_tree() else global_transform * terrain.transform
				map_transform_inv = map_transform.affine_inverse()
		var wet:=wheel_has_water(object)
		if bool(sprite.get_meta("wheel_water",false))!=wet:
			var entry:Dictionary=catalog.icon[31]
			PropAnimation.configure(sprite,entry,object,_texture(entry.file),_sprite_materials,_texture(entry.animation.file),animation_time,false,wet)
			if object.has("height"):sprite.scale.y=float(object.height)/(sprite.texture.get_height()*sprite.pixel_size)
		if has_terrain:
			_bind_wheel_terrain_fast(sprite, field, water_field, map_transform, map_transform_inv)

func _bind_wheel_terrain(sprite:Sprite3D)->void:
	if not terrain or terrain._materials.is_empty():return
	var field:ShaderMaterial=terrain._materials[0]
	var water_field:ShaderMaterial=terrain._water_materials[0] if not terrain._water_materials.is_empty() else null
	var map_transform:Transform3D=terrain.global_transform if terrain.is_inside_tree() else global_transform*terrain.transform
	_bind_wheel_terrain_fast(sprite, field, water_field, map_transform, map_transform.affine_inverse())

func _bind_wheel_terrain_fast(sprite:Sprite3D, field:ShaderMaterial, water_field:ShaderMaterial, map_transform:Transform3D, map_transform_inv:Transform3D)->void:
	var targets:=[sprite]
	var effects:=sprite.get_node_or_null("WaterDischarge")
	if effects:targets.append(effects)
	var t_height = field.get_shader_parameter("tHeight")
	var t_water = water_field.get_shader_parameter("tWater") if water_field else null
	var u_grid = field.get_shader_parameter("uGrid")
	var u_fields = field.get_shader_parameter("uFields")
	for target in targets:
		var material:ShaderMaterial=target.material_override
		material.set_shader_parameter("landing_height",t_height)
		material.set_shader_parameter("landing_water",t_water)
		material.set_shader_parameter("landing_has_water",water_field!=null)
		material.set_shader_parameter("landing_grid",u_grid)
		material.set_shader_parameter("landing_fields",u_fields)
		material.set_shader_parameter("landing_to_world",map_transform)
		material.set_shader_parameter("landing_from_world",map_transform_inv)
		material.set_shader_parameter("landing_enabled",true)

func _stair(spec: Dictionary) -> void:
	var id := int(str(spec.asset).split(":")[1])
	var entry: Dictionary = catalog.stairs[id-1]
	var a := Vector2(float(spec.start[0]),float(spec.start[1]))
	var b := Vector2(float(spec.end[0]),float(spec.end[1]))
	var width := float(spec.width)
	var length := a.distance_to(b)
	var direction := (b-a).normalized()
	var side := Vector2(-direction.y,direction.x)*width*.5
	var lo := float(spec.from_floor)*36*terrain.scale.y+.8
	var hi := float(spec.to_floor)*36*terrain.scale.y+.8
	var root := Node3D.new(); root.name = str(spec.instance)
	var vertices := PackedVector3Array([
		Vector3(a.x-side.x,lo,a.y-side.y),Vector3(a.x+side.x,lo,a.y+side.y),
		Vector3(b.x+side.x,hi,b.y+side.y),Vector3(b.x-side.x,hi,b.y-side.y)])
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,0)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0,1,2,0,2,3])
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var mat_key := "stair:" + str(entry.file)
	var mat: StandardMaterial3D
	if _sprite_materials.has(mat_key):
		mat = _sprite_materials[mat_key]
	else:
		mat = StandardMaterial3D.new(); mat.albedo_texture = _texture(entry.file)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.render_priority = 1
		_sprite_materials[mat_key] = mat
	var visual := MeshInstance3D.new(); visual.name = "StairVisual"; visual.mesh = mesh; visual.material_override = mat
	root.add_child(visual)
	# Closed convex ramp for physics, separate from painted alpha silhouette.
	if decoration_collision:
		var points := vertices.duplicate()
		for p in vertices: points.append(Vector3(p.x,lo-3,p.z))
		var ramp := ConvexPolygonShape3D.new(); ramp.points = points
		var body := StaticBody3D.new(); body.name = "StairRamp"
		var collision := CollisionShape3D.new(); collision.shape = ramp
		body.add_child(collision); root.add_child(body)
	root.set_meta("start",a); root.set_meta("end",b); root.set_meta("width",width); root.set_meta("run",length)
	layers.Stairs.add_child(root)

func set_layer_visible(layer_name: String, shown: bool) -> void:
	if layers.has(layer_name): layers[layer_name].visible = shown

func set_water_visible(shown: bool) -> void:
	if terrain and terrain._scene:
		for node in terrain._scene.get_children():
			if node.name.begins_with("Water") or node.name.begins_with("WetSand") or node.name == "EditableWater": node.visible = shown

func set_terrain_visible(shown: bool) -> void:
	if terrain and terrain._scene:
		if terrain._scene.has_node("Terrain"): terrain._scene.get_node("Terrain").visible = shown
		if terrain._scene.has_node("EditableChunks"): terrain._scene.get_node("EditableChunks").visible = shown

func walk_height(point: Vector2) -> float:
	if terrain == null: return -1
	var level: int = terrain.get_floor_level(point)
	if level < 0: return -1
	var result := level*36*terrain.scale.y
	for spec in layout.bridges:
		var a := Vector2(spec.start[0],spec.start[1]); var b := Vector2(spec.end[0],spec.end[1])
		var t := (point-a).dot(b-a)/(b-a).length_squared()
		if t>=-0.04 and t<=1.04 and point.distance_to(a.lerp(b,clampf(t,0.0,1.0))) < float(spec.width)*.25:
			result = maxf(result,float(spec.floor)*36*terrain.scale.y+1.5)
	for spec in layout.stairs:
		var a := Vector2(spec.start[0],spec.start[1]); var b := Vector2(spec.end[0],spec.end[1])
		var t := (point-a).dot(b-a)/(b-a).length_squared()
		if t>=-0.02 and t<=1.02 and point.distance_to(a.lerp(b,clampf(t,0.0,1.0))) < float(spec.width)*.35:
			return lerpf(float(spec.from_floor),float(spec.to_floor),clampf(t,0.0,1.0))*36*terrain.scale.y+.8
	return result

func walk_point_to_world(point: Vector2) -> Vector3:
	return to_global(Vector3(point.x,walk_height(point),point.y))

func world_to_map(point: Vector3) -> Vector2:
	var p := to_local(point)
	return Vector2(p.x,p.z)

func _validate_layout(data: Dictionary, cat: Dictionary) -> String:
	if not data.get("effects",[]) is Array or data.get("effects",[]).size()>256:return "Danh sách hiệu ứng không hợp lệ"
	var effect_ids:={}
	for effect in data.get("effects",[]):
		if not Effects.validate(effect) or effect_ids.has(effect.instance):return "Hiệu ứng hoặc ID hiệu ứng không hợp lệ"
		effect_ids[effect.instance]=true
	for key in ["objects","bridges","stairs"]:
		if not data.get(key) is Array: return "Thiếu danh sách " + key
	for key in ["icon","bridge","stairs"]:
		if not cat.get(key) is Array: return "Catalog không có " + key
	var global_anim = data.get("animation_settings",{})
	if not global_anim is Dictionary or not _valid_animation(global_anim):return "Cấu hình chuyển động map không hợp lệ"
	if data.has("water_detail"):
		var wd = data["water_detail"]
		if not (wd is int or wd is float) or not is_finite(float(wd)) or float(wd) < 0.0 or float(wd) > 4.0:
			return "Độ nét sóng nước không hợp lệ"
	if data.has("bank_relief"):
		var br = data["bank_relief"]
		if not (br is int or br is float) or not is_finite(float(br)) or float(br) < 0.0 or float(br) > 3.5:
			return "Chiều cao vách nước không hợp lệ"
	for object in data.objects:
		if not object is Dictionary: return "Đối tượng không hợp lệ"
		if not object.get("animation",{}) is Dictionary or not _valid_animation(object.get("animation",{})):return "Chuyển động icon không hợp lệ"
		var parts := str(object.get("asset","")).split(":")
		if parts.size()!=2 or parts[0]!="icon" or int(parts[1])<1 or int(parts[1])>cat.icon.size(): return "ID trang trí không tồn tại"
		if not object.get("point") is Array or object.point.size()!=2: return "Tọa độ trang trí không hợp lệ"
		if float(object.get("width",0))<=0 or int(object.get("floor",-1))<0 or int(object.floor)>4: return "Kích thước/tầng trang trí không hợp lệ"
		if object.get("layer") not in ["Trees","Decorations","Farm","Fences","Flowers"]: return "Layer trang trí không tồn tại"
	for spec in data.bridges:
		if not spec is Dictionary or int(spec.get("style",0))<1 or int(spec.style)>cat.bridge.size(): return "Style cầu không tồn tại"
		if int(spec.get("floor",-1))<0 or int(spec.floor)>4: return "Tầng cầu không hợp lệ"
		if not _valid_span(spec): return "Hai đầu cầu hoặc bề rộng không hợp lệ"
	for spec in data.stairs:
		if not spec is Dictionary or not _valid_span(spec): return "Cầu thang không hợp lệ"
		if int(spec.get("from_floor",-1))<0 or int(spec.from_floor)>4 or int(spec.get("to_floor",-1))<0 or int(spec.to_floor)>4: return "Tầng cầu thang không hợp lệ"
		var parts := str(spec.get("asset","")).split(":")
		if parts.size()!=2 or parts[0]!="stairs" or int(parts[1])<1 or int(parts[1])>cat.stairs.size(): return "ID cầu thang không tồn tại"
	return ""

func _valid_span(spec: Dictionary) -> bool:
	if not spec.get("start") is Array or not spec.get("end") is Array: return false
	if spec.start.size()!=2 or spec.end.size()!=2 or float(spec.get("width",0))<=0: return false
	return Vector2(spec.start[0],spec.start[1]).distance_to(Vector2(spec.end[0],spec.end[1]))>1

func _valid_animation(config:Dictionary)->bool:
	for key in ["enabled","playing"]:
		if config.has(key) and not config[key] is bool:return false
	if config.has("speed"):
		var speed=config.speed
		if not (speed is int or speed is float) or not is_finite(float(speed)) or float(speed)<.25 or float(speed)>3:return false
	return true

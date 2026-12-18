extends Node
## Editable renderer attached to an existing AtlasTerrain. CPU jobs are immutable;
## outdated jobs never overwrite the model or an undo/load/new-map operation.
const Model = preload("terrain_model.gd")
const Builder = preload("terrain_builder.gd")
const Boundary = preload("../water_boundary.gd")
const TerrainTextures = preload("../terrain_textures.gd")
const WaterStyles = preload("../water_styles.gd")
const Effects = preload("../map_effects.gd")
const BUNDLE_CACHE_VERSION := "v401_live_cache_1"
signal updated(revision: int)
## Non-empty when res://assets/terrain could not be used; the bundle's own images are used instead.
var material_error := ""
## True when the visible assets/terrain materials replaced the bundle atlases.
var external_materials := false
var atlas_textures: Dictionary = {}
var runtime_images: Dictionary = {}
var _source_pngs_dirty := false
var _pending_cache_key := ""
var model = Model.new()
var terrain: Node3D
var cache: Dictionary = {}
var atlas: Dictionary = {}
var _source_files: Dictionary = {}
var source_files: Dictionary:
	get:
		if _source_pngs_dirty:
			ensure_encoded_source_files()
		return _source_files
	set(value):
		_source_files = value
var bank_textures: Dictionary = {}
var base_bundle := ""
var chunks: Dictionary = {}
var fringe_chunks: Dictionary = {}
var chunk_data: Dictionary = {}
var edge_data: Dictionary = {}
var edge_nodes: Dictionary = {}
var edge_root: Node3D
var edge_material: ShaderMaterial
var chunks_root: Node3D
var ground_display: MeshInstance3D
var ground_nodes: Dictionary = {}
var pending := {"rect":Rect2i(),"geom_rect":Rect2i(),"geometry":false,"height_changed":false,"land":false,"grass":false,"state":false,"water":false,"water_levels":0}
var textures: Dictionary = {}
var water_atlas_tex: ImageTexture
var active_water_mask := -1
var task := -1
var job: RefCounted
var barrier := 0
var generation := 0
var applied_revision := -1
var last_job_ms := 0.0
var last_changed_chunks := 0
var jobs_completed := 0
var dirty := false
var last_apply_water_or_height := false
var last_tex_dirty: Dictionary = {}
var tex_sync_seq: Dictionary = {}
var _tex_recreated := false
var _skipped_unapplied_cache := false
var _bound_dims := Vector2i(-1, -1)
var _orig_scene_mats: Array[ShaderMaterial] = []

static func _sha256_hex(parts: Array) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	for part in parts:
		if part is String:
			var sb: PackedByteArray = (part as String).to_utf8_buffer()
			if not sb.is_empty(): hc.update(sb)
		elif part is PackedByteArray:
			var pb: PackedByteArray = part
			if not pb.is_empty(): hc.update(pb)
	return hc.finish().hex_encode()

func ensure_encoded_source_files() -> void:
	if not _source_pngs_dirty: return
	_source_pngs_dirty = false
	if runtime_images.has("grass") and runtime_images["grass"] is Image:
		_source_files["grass-source-atlas.png"] = (runtime_images["grass"] as Image).save_png_to_buffer()
	if runtime_images.has("water") and runtime_images["water"] is Image:
		_source_files["water-packed.png"] = (runtime_images["water"] as Image).save_png_to_buffer()

func _save_bundle_cache(cache_key: String, built: Dictionary) -> void:
	if cache_key.is_empty(): return
	var cache_dir := ProjectSettings.globalize_path("user://bundle_cache")
	DirAccess.make_dir_recursive_absolute(cache_dir)
	var src_cache: Dictionary = built.get("cache", cache)
	var ser_cache: Dictionary = {}
	for k in ["state", "contact", "tops", "water", "shore", "profile", "lip", "sub_arrays", "sub_surf", "ground_part", "water_display_init", "water_init", "shore_nonempty", "banks_init", "banks_max_h", "plat_surf_init", "plat_surf_max_h"]:
		if src_cache.has(k):
			ser_cache[k] = src_cache[k]
	var payload := {
		"version": BUNDLE_CACHE_VERSION,
		"model": model.export_binary_dict(),
		"cache": ser_cache,
		"chunk_arrays": built.get("chunk_arrays", {}),
		"chunk_split_arrays": built.get("chunk_split_arrays", {}),
		"ground_arrays": built.get("ground_arrays", {}),
		"water_meshes": built.get("water_meshes", {}),
		"water_levels_built": int(built.get("water_levels_built", 31)),
		"water_edges": built.get("water_edges", {}),
		"shore_changed": bool(built.get("shore_changed", false)),
	}
	var out_path := "user://bundle_cache/" + cache_key + ".bin"
	var tmp_path := out_path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null: return
	f.store_buffer(var_to_bytes(payload))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp_path), ProjectSettings.globalize_path(out_path))

func initialize(node: Node3D,bundle: String,native: Dictionary={}) -> bool:
	var z:=ZIPReader.new()
	if z.open(bundle)!=OK:return false
	var staged_files:Dictionary={}
	for name in z.get_files():staged_files[name.trim_prefix("terrain_map/")]=z.read_file(name)
	z.close()
	for name in ["map.json","manifest.json"]:
		if not staged_files.has(name):return false
	var meta=JSON.parse_string(staged_files["manifest.json"].get_string_from_utf8())
	if not meta is Dictionary or not meta.get("textures") is Dictionary:return false
	for name in ["grass-source-atlas.png","rock-gray.png","rock-warm.png","brick.png","water-packed.png"]:
		if meta.get("external_images",{}).has(name):
			var bytes:=preload("shared_assets.gd").read_image(bundle,meta,name)
			if bytes.is_empty() or bytes.size()!=int(meta.files.get(name,{}).get("bytes",-1)) or preload("shared_export.gd").digest(bytes)!=meta.files.get(name,{}).get("sha256",""):return false
			staged_files[name]=bytes
		if not staged_files.has(name):return false
	for key in ["state","contact","tops","water","shore","profile"]:
		if not meta.textures.has(key) or not staged_files.has(str(meta.textures[key].get("path",""))):return false
	var materials:Dictionary=TerrainTextures.compose_runtime()
	var mat_err:=str(materials.get("error",""))
	var ext_mat:=mat_err.is_empty()
	var cache_key := ""
	var cached_payload: Dictionary = {}
	if native.is_empty():
		var header_sig: PackedByteArray = materials.get("tops_header", PackedByteArray()) if ext_mat else PackedByteArray()
		cache_key = _sha256_hex([
			BUNDLE_CACHE_VERSION,
			"%d:%d:%d:%d" % [WaterStyles.NAMES.size(), TerrainTextures.wall_count(), TerrainTextures.ground_count(), TerrainTextures.grass_type_ids().size()],
			staged_files["manifest.json"],
			staged_files["map.json"],
			header_sig,
		])
		var cache_path := "user://bundle_cache/" + cache_key + ".bin"
		if FileAccess.file_exists(cache_path):
			var raw_blob := FileAccess.get_file_as_bytes(cache_path)
			if not raw_blob.is_empty():
				var decoded = bytes_to_var(raw_blob)
				if decoded is Dictionary and decoded.get("version") == BUNDLE_CACHE_VERSION:
					cached_payload = decoded
	var staged_model=Model.new()
	if not cached_payload.is_empty():
		if not staged_model.import_binary_dict(cached_payload.get("model", {})):
			cached_payload = {}
	if cached_payload.is_empty():
		var parsed=JSON.parse_string(staged_files["map.json"].get_string_from_utf8())
		if not parsed is Dictionary or not staged_model.import_native(parsed if native.is_empty() else native):return false
	if task>=0:WorkerThreadPool.wait_for_task_completion(task);task=-1
	job=null;_skipped_unapplied_cache=false
	generation+=1;terrain=node;base_bundle=bundle;_pending_cache_key=""
	if is_instance_valid(chunks_root):
		chunks_root.get_parent().remove_child(chunks_root);chunks_root.queue_free()
	if is_instance_valid(terrain._scene):
		var previous_edges:Node=terrain._scene.get_node_or_null("WaterBoundaries")
		if previous_edges:terrain._scene.remove_child(previous_edges);previous_edges.queue_free()
		var previous_water:Node=terrain._scene.get_node_or_null("EditableWater")
		if previous_water:terrain._scene.remove_child(previous_water);previous_water.queue_free()
	chunks.clear();fringe_chunks.clear();ground_nodes.clear();chunk_data.clear();edge_data.clear();edge_nodes.clear();edge_root=null;edge_material=null;terrain._water_edge_materials.clear()
	chunks_root=null;ground_display=null;textures.clear();active_water_mask=-1;_bound_dims=Vector2i(-1,-1);_orig_scene_mats.clear();last_apply_water_or_height=false
	staged_model.revision=model.revision+1;model=staged_model
	var manifest:Dictionary=meta
	cache={}
	for key in manifest.textures:cache[key]=staged_files[manifest.textures[key].path]
	_source_files={}
	for png_name in ["grass-source-atlas.png","rock-gray.png","rock-warm.png","brick.png","water-packed.png"]:
		if staged_files.has(png_name):_source_files[png_name]=staged_files[png_name]
	# Visible materials in res://assets/terrain are the editing source; bundle images are the fallback.
	material_error=mat_err
	external_materials=ext_mat
	runtime_images.clear()
	var grass:Image
	var water:Image
	if external_materials:
		var raw_files:Dictionary=materials.get("raw_files",{})
		for png_name in raw_files:
			_source_files[png_name]=raw_files[png_name]
		_source_pngs_dirty=true
		grass=materials["grass_image"]
		water=materials["water_image"]
		var wall_imgs:Dictionary=materials.get("wall_images",{})
		runtime_images={"grass":grass,"water":water,"walls":wall_imgs,"grass_types":materials.get("grass_type_images",{})}
		bank_textures.clear()
		for pair in [["tBankGray","rock-gray.png"],["tBankWarm","rock-warm.png"],["tBankBrick","brick.png"]]:
			var w_art:Image=wall_imgs.get(pair[1],null)
			if w_art==null:
				w_art=Image.new();w_art.load_png_from_buffer(_source_files[pair[1]])
			bank_textures[pair[0]]=ImageTexture.create_from_image(w_art)
		water_atlas_tex=ImageTexture.create_from_image(water)
		atlas_textures={"tGrass":ImageTexture.create_from_image(grass),"tGray":bank_textures.tBankGray,"tWarm":bank_textures.tBankWarm,"tBrick":bank_textures.tBankBrick}
		for wid in range(4, 9):
			var wkey := "wall_%d.png" % wid
			var param := "tWall%d" % wid
			if wall_imgs.has(wkey):
				atlas_textures[param] = ImageTexture.create_from_image(wall_imgs[wkey])
			else:
				atlas_textures[param] = bank_textures.tBankGray
	else:
		_source_pngs_dirty=false
		push_warning("Terrain materials: "+material_error)
		bank_textures.clear()
		var fb_walls:Dictionary={}
		for pair in [["tBankGray","rock-gray.png"],["tBankWarm","rock-warm.png"],["tBankBrick","brick.png"]]:
			var art:=Image.new();art.load_png_from_buffer(_source_files[pair[1]]);fb_walls[pair[1]]=art;bank_textures[pair[0]]=ImageTexture.create_from_image(art)
		grass=Image.new();grass.load_png_from_buffer(_source_files["grass-source-atlas.png"]);grass.convert(Image.FORMAT_RGBA8)
		water=Image.new();water.load_png_from_buffer(_source_files["water-packed.png"]);water.convert(Image.FORMAT_RGBA8)
		runtime_images={"grass":grass,"water":water,"walls":fb_walls,"grass_types":{}}
		water_atlas_tex=ImageTexture.create_from_image(water)
		atlas_textures={"tGrass":ImageTexture.create_from_image(grass),"tGray":bank_textures.tBankGray,"tWarm":bank_textures.tBankWarm,"tBrick":bank_textures.tBankBrick}
		for wid in range(4, 9):
			var wkey := "wall_%d.png" % wid
			var param := "tWall%d" % wid
			if _source_files.has(wkey):
				var wimg := Image.new()
				if wimg.load_png_from_buffer(_source_files[wkey]) == OK:
					wimg.convert(Image.FORMAT_RGBA8)
					fb_walls[wkey] = wimg
					atlas_textures[param] = ImageTexture.create_from_image(wimg)
					continue
			atlas_textures[param] = bank_textures.tBankGray
	var bank_w:=int(manifest.textures.tops.width)
	var bank_header_bytes:=mini(cache.tops.size(),512*bank_w*4)
	var header_changed:=false
	if external_materials and bank_header_bytes==512*bank_w*4:
		var header:=TerrainTextures.header_for_width(materials.tops_header,bank_w)
		if header!=cache.tops.slice(0,bank_header_bytes):
			# Edited ground tiles: swap the atlas header and re-bake the blended ground below it.
			header_changed=true
			var baked:PackedByteArray=cache.tops.slice(bank_header_bytes);cache.tops=header;cache.tops.append_array(baked)
	atlas={"grass":grass.get_data(),"water":water.get_data(),"bank":cache.tops.slice(0,bank_header_bytes),"bank_width":bank_w}
	_resize_cache();barrier=model.revision;applied_revision=-1;pending={"rect":Rect2i(),"geom_rect":Rect2i(),"geometry":false,"height_changed":false,"land":false,"grass":false,"state":false,"water":false,"water_levels":0}
	if not cached_payload.is_empty() and cached_payload.get("cache") is Dictionary and cached_payload.get("chunk_arrays") is Dictionary:
		var restored_cache: Dictionary = (cached_payload["cache"] as Dictionary).duplicate(false)
		restored_cache["sub_rim"] = {}
		var cached_chunks: Dictionary = cached_payload["chunk_arrays"]
		var req_stub := {"rect":Rect2i(0,0,model.width,model.height),"geometry":true,"height_changed":false,"land":header_changed,"grass":true,"state":true,"water":false,"water_levels":31,"revision":model.revision,"generation":generation}
		_apply({
			"cache": restored_cache,
			"chunks": cached_chunks,
			"chunk_arrays": cached_chunks,
			"chunk_split_arrays": cached_payload.get("chunk_split_arrays", {}),
			"ground_arrays": cached_payload.get("ground_arrays", {}),
			"water_meshes": cached_payload.get("water_meshes", {}),
			"water_levels_built": int(cached_payload.get("water_levels_built", 31)),
			"water_edges": cached_payload.get("water_edges", {}),
			"shore_changed": bool(cached_payload.get("shore_changed", false)),
			"revision": model.revision,
			"request": req_stub,
			"milliseconds": 0.0,
		})
	else:
		_pending_cache_key = cache_key if native.is_empty() else ""
		var has_bundle_edges := int(manifest.get("waterEdgeVertices", 0)) > 0
		request({"rect":Rect2i(0,0,model.width,model.height),"geometry":true,"height_changed":not native.is_empty(),"land":not native.is_empty() or header_changed,"grass":true,"water":not native.is_empty() or has_bundle_edges,"water_levels":31})
	dirty=false;return true

func _resize_cache() -> void:
	var bw: int = maxi(1024, int(model.width)); var tops: PackedByteArray = cache.get("tops", PackedByteArray())
	var target_tops: int = bw * (512 + int(model.height)) * 4
	if tops.size()!=target_tops:
		var bank_w:=int(atlas.bank_width)
		var bank_bytes:PackedByteArray=atlas.bank
		if bw==bank_w and bank_bytes.size()>=512*bw*4:
			tops=bank_bytes.slice(0,512*bw*4)
			tops.resize(target_tops)
		else:
			tops=PackedByteArray()
			var copy_w:=mini(1024,bank_w)*4
			var pad_b:=(bw*4)-copy_w
			var pad:=PackedByteArray();if pad_b>0:pad.resize(pad_b)
			for y in range(512):
				var row_start:=y*bank_w*4
				tops.append_array(bank_bytes.slice(row_start,row_start+copy_w))
				if pad_b>0:tops.append_array(pad)
			tops.resize(target_tops)
		cache.tops=tops
	var dims:=_dimensions()
	for key in dims:
		var dim:Vector3i=dims[key]
		if cache.get(key,PackedByteArray()).size()!=dim.x*dim.y*dim.z:
			var bytes:=PackedByteArray();bytes.resize(dim.x*dim.y*dim.z);cache[key]=bytes

func _dimensions() -> Dictionary:
	var w:int=model.width;var h:int=model.height
	return {"state":Vector3i(w/4+1,h/4+1,4),"contact":Vector3i(w/2+1,h/2+1,1),"water":Vector3i(w/16,h/16*5,4),"shore":Vector3i(w/2+1,(h/2+1)*5,4),"profile":Vector3i(w/2+1,(h/2+1)*5,4),"tops":Vector3i(maxi(1024,w),512+h,4),"lip":Vector3i(w/4+1,h/4+1,4)}

func _sync_texture(key: String, dims: Dictionary, prebuilt_img: Image = null) -> ImageTexture:
	var d: Vector3i = dims[key]
	var img: Image = prebuilt_img if prebuilt_img != null else Image.create_from_data(d.x, d.y, false, Image.FORMAT_R8 if d.z == 1 else Image.FORMAT_RGBA8, cache[key])
	var tex = textures.get(key)
	if tex is ImageTexture and tex.get_width() == d.x and tex.get_height() == d.y:
		tex.update(img)
	else:
		tex = ImageTexture.create_from_image(img)
		textures[key] = tex
		_tex_recreated = true
	tex_sync_seq[key] = int(tex_sync_seq.get(key, 0)) + 1
	return tex

func _sync_sub_materials(dims: Dictionary) -> Dictionary:
	if terrain._sub_terrain_dict.is_empty():
		var init_sub: Dictionary = terrain._create_sub_terrain_materials({}, model.width, model.height)
		terrain._sub_terrain_dict = init_sub
		terrain._sub_terrain_materials = init_sub["list"]
	for key in ["state", "contact", "tops", "lip"]:
		if not textures.has(key):
			_sync_texture(key, dims)
	var sub: Dictionary = terrain._sub_terrain_dict
	var meadow: ShaderMaterial = sub["meadow"]
	var land: ShaderMaterial = sub["land"]
	var border: ShaderMaterial = sub["border"]
	var cliff_op: ShaderMaterial = sub["cliff_opaque"]
	var cliff_fr: ShaderMaterial = sub["cliff_fringe"]
	if atlas_textures.has("tGrass"):
		if meadow.get_shader_parameter("tGrass") != atlas_textures["tGrass"]:
			meadow.set_shader_parameter("tGrass", atlas_textures["tGrass"])
		if border.get_shader_parameter("tGrass") != atlas_textures["tGrass"]:
			border.set_shader_parameter("tGrass", atlas_textures["tGrass"])
		if cliff_op.get_shader_parameter("tGrass") != atlas_textures["tGrass"]:
			cliff_op.set_shader_parameter("tGrass", atlas_textures["tGrass"])
		if cliff_fr.get_shader_parameter("tGrass") != atlas_textures["tGrass"]:
			cliff_fr.set_shader_parameter("tGrass", atlas_textures["tGrass"])
	for param_name in atlas_textures:
		if cliff_op.get_shader_parameter(param_name) != atlas_textures[param_name]:
			cliff_op.set_shader_parameter(param_name, atlas_textures[param_name])
		if cliff_fr.get_shader_parameter(param_name) != atlas_textures[param_name]:
			cliff_fr.set_shader_parameter(param_name, atlas_textures[param_name])
	for pair in [[meadow, "tContact", "contact"], [land, "tTops", "tops"], [land, "tContact", "contact"], [border, "tTops", "tops"], [border, "tHeight", "state"], [border, "tContact", "contact"], [border, "tLip", "lip"], [cliff_op, "tTops", "tops"], [cliff_op, "tHeight", "state"], [cliff_op, "tLip", "lip"], [cliff_fr, "tHeight", "state"], [cliff_fr, "tLip", "lip"]]:
		var m: ShaderMaterial = pair[0]
		var pname: String = pair[1]
		var tkey: String = pair[2]
		if m.get_shader_parameter(pname) != textures[tkey]:
			m.set_shader_parameter(pname, textures[tkey])
	for m in terrain._sub_terrain_materials:
		terrain._setup_material(m, {}, model.width, model.height)
	return sub

func _update_ground_nodes(sub_mats: Dictionary, ground_arrays: Dictionary = {}, force_rebuild: bool = false) -> void:
	var g_meshes: Dictionary = {}
	if not ground_arrays.is_empty():
		g_meshes = {
			"meadow": terrain.make_mesh_vertex_only(ground_arrays.get("meadow", PackedVector3Array())),
			"land": terrain.make_mesh_vertex_only(ground_arrays.get("land", PackedVector3Array())),
			"border": terrain.make_mesh_vertex_only(ground_arrays.get("border", PackedVector3Array())),
		}
	elif ground_nodes.is_empty() or force_rebuild:
		g_meshes = terrain.build_partitioned_ground_meshes(model.width, model.height, cache.state, cache.lip)
	else:
		return
	for g_pair in [["Ground", "meadow"], ["GroundLand", "land"], ["GroundBorder", "border"]]:
		var n_name: String = g_pair[0]
		var k_name: String = g_pair[1]
		var gnode: MeshInstance3D = ground_nodes.get(k_name, null)
		if gnode == null:
			gnode = MeshInstance3D.new()
			gnode.name = n_name
			gnode.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunks_root.add_child(gnode)
			ground_nodes[k_name] = gnode
		if gnode.material_override != sub_mats[k_name]:
			gnode.material_override = sub_mats[k_name]
		gnode.mesh = g_meshes[k_name]
		gnode.visible = g_meshes[k_name] != null
	ground_display = ground_nodes["meadow"]

func _bind_materials(dims: Dictionary) -> void:
	var terrain_material: ShaderMaterial = terrain._materials[0]
	for key in ["state", "contact", "tops", "water", "shore", "profile", "lip"]:
		if not textures.has(key):
			_sync_texture(key, dims)
	for param_name in atlas_textures:
		if terrain_material.get_shader_parameter(param_name) != atlas_textures[param_name]:
			terrain_material.set_shader_parameter(param_name, atlas_textures[param_name])
	var texture_parameters := {"state": "tHeight", "contact": "tContact", "tops": "tTops", "water": "tWater", "shore": "tBeach", "profile": "tProfile", "lip": "tLip"}
	for material in terrain._materials:
		if atlas_textures.has("tGrass") and material.get_shader_parameter("tGrass") != atlas_textures["tGrass"]:
			material.set_shader_parameter("tGrass", atlas_textures["tGrass"])
		for key in texture_parameters:
			var param_name: String = "tTerrain" if key == "state" and material != terrain_material else texture_parameters[key]
			if material.get_shader_parameter(param_name) != textures[key]:
				material.set_shader_parameter(param_name, textures[key])
		terrain._setup_material(material, {}, model.width, model.height)
	_sync_sub_materials(dims)

func request(change: Dictionary) -> void:
	if not change.rect.has_area():return
	pending.rect=change.rect if not pending.rect.has_area() else pending.rect.merge(change.rect)
	if change.get("geometry",false):
		var gr:Rect2i=change.get("geom_rect",change.rect)
		if not gr.has_area():gr=change.rect
		var cur_gr:Rect2i=pending.get("geom_rect",Rect2i())
		pending["geom_rect"]=gr if not cur_gr.has_area() else cur_gr.merge(gr)
	for flag in ["geometry","land","water"]:pending[flag]=pending[flag] or bool(change.get(flag,false))
	pending["grass"]=bool(pending.get("grass",false)) or bool(change.get("grass",false))
	var ch_state := bool(change.get("state", change.get("geometry", false) or change.get("land", false) or change.get("grass", false) or not change.get("water", false)))
	pending["state"]=bool(pending.get("state",false)) or ch_state
	pending["height_changed"]=bool(pending.get("height_changed",false)) or bool(change.get("height_changed",change.get("geometry",false)))
	if change.get("water",false):
		var wl:=int(change.get("water_levels",31))
		pending.water_levels=int(pending.get("water_levels",0))|(wl if wl>0 else 31)
	dirty=true

func full_rebuild() -> void:
	barrier=model.revision
	request({"rect":Rect2i(0,0,model.width,model.height),"geometry":true,"height_changed":true,"land":true,"grass":true,"water":true,"water_levels":31})

func instant_clear() -> void:
	if task >= 0:
		WorkerThreadPool.wait_for_task_completion(task)
		if cache.is_empty() and job != null and job.result is Dictionary:
			cache = job.result.get("cache", {})
		task = -1
		job = null
	_pending_cache_key = ""
	_skipped_unapplied_cache = false
	_resize_cache()
	generation+=1
	barrier=model.revision
	applied_revision=model.revision
	pending={"rect":Rect2i(),"geom_rect":Rect2i(),"geometry":false,"height_changed":false,"land":false,"grass":false,"state":false,"water":false,"water_levels":0}
	dirty=false
	for key in chunks:
		chunks[key].mesh=null
	for key in fringe_chunks:
		fringe_chunks[key].mesh=null
	chunk_data.clear()
	edge_data.clear()
	for key in edge_nodes:
		if is_instance_valid(edge_nodes[key]):
			edge_nodes[key].queue_free()
	edge_nodes.clear()
	cache["sub_arrays"]={}
	cache["sub_surf"]={}
	cache["sub_rim"]={}
	cache.erase("ground_part")
	cache["water_display_init"]=true
	cache["water_init"]=true
	cache["shore_nonempty"]=0
	cache["shore_gpu_pending"]=false
	cache["banks_init"]=true
	cache["banks_max_h"]=0
	cache["plat_surf_init"]=true
	cache["plat_surf_max_h"]=0
	var root_water:Node=terrain._scene.get_node_or_null("EditableWater")
	if root_water==null:
		root_water=Node3D.new();root_water.name="EditableWater";terrain._scene.add_child(root_water)
	else:
		for child in root_water.get_children():
			root_water.remove_child(child)
			child.queue_free()
	active_water_mask=0
	_orig_scene_mats.clear()
	_bound_dims=Vector2i(-1,-1)
	terrain._water_materials.clear()
	var originals: Array[ShaderMaterial]=[terrain._materials[0]]
	for node in terrain._scene.get_children():
		if node is MeshInstance3D and node.name!="WaterBoundaries" and (node.name.begins_with("Water") or node.name.begins_with("WetSand")):
			node.hide()
			originals.append(node.material_override)
	terrain._materials=originals
	var orig_terrain:Node=terrain._scene.get_node_or_null("Terrain")
	if orig_terrain:orig_terrain.hide()
	var dims:Dictionary=_dimensions()
	var target_state_size:int=dims.state.x*dims.state.y*4
	var state_bytes:=PackedByteArray([0,255,0,7])
	while state_bytes.size()*2<=target_state_size:
		state_bytes.append_array(state_bytes)
	var rem:int=target_state_size-state_bytes.size()
	if rem>0:
		state_bytes.append_array(state_bytes.slice(0,rem))
	cache.state=state_bytes
	var contact_bytes:=PackedByteArray();contact_bytes.resize(dims.contact.x*dims.contact.y*dims.contact.z);contact_bytes.fill(0)
	cache.contact=contact_bytes
	var water_bytes:=PackedByteArray();water_bytes.resize(dims.water.x*dims.water.y*dims.water.z);water_bytes.fill(0)
	cache.water=water_bytes
	var shore_bytes:=PackedByteArray();shore_bytes.resize(dims.shore.x*dims.shore.y*dims.shore.z);shore_bytes.fill(0)
	cache.shore=shore_bytes
	var profile_bytes:=PackedByteArray();profile_bytes.resize(dims.profile.x*dims.profile.y*dims.profile.z);profile_bytes.fill(0)
	cache.profile=profile_bytes
	var bw_clear:int=dims.tops.x
	var header_len:int=512*bw_clear*4
	var target_tops_len:int=dims.tops.x*dims.tops.y*dims.tops.z
	var tops_cur:PackedByteArray=cache.get("tops",PackedByteArray())
	if tops_cur.size()>=header_len:
		var tops_clean:PackedByteArray=tops_cur.slice(0,header_len)
		tops_clean.resize(target_tops_len)
		cache.tops=tops_clean
	var lip_bytes:=PackedByteArray();lip_bytes.resize(dims.lip.x*dims.lip.y*4);lip_bytes.fill(0)
	cache.lip=lip_bytes
	for key in ["state","contact","tops","water","shore","profile","lip"]:
		_sync_texture(key, dims)
	_bind_materials(dims)
	_bound_dims=Vector2i(model.width,model.height)
	var sub_mats: Dictionary = terrain._sub_terrain_dict
	if chunks_root==null:
		chunks_root=Node3D.new();chunks_root.name="EditableChunks";terrain._scene.add_child(chunks_root)
	var clear_quad: ArrayMesh = terrain._make_quad_mesh_vertex_only(PackedFloat32Array([0.0, 0.0, float(model.width), float(model.height)]))
	for g_pair in [["Ground", "meadow"], ["GroundLand", "land"], ["GroundBorder", "border"]]:
		var n_name: String = g_pair[0]
		var k_name: String = g_pair[1]
		var gnode: MeshInstance3D = ground_nodes.get(k_name, null)
		if gnode == null:
			gnode = MeshInstance3D.new()
			gnode.name = n_name
			gnode.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunks_root.add_child(gnode)
			ground_nodes[k_name] = gnode
		gnode.material_override = sub_mats[k_name]
		var use_mesh: ArrayMesh = clear_quad if k_name == "border" else null
		gnode.mesh = use_mesh
		gnode.visible = use_mesh != null
	ground_display = ground_nodes["meadow"]
	terrain._map["height"]=model.data.height
	terrain.map_size=Vector2i(model.width,model.height)
	updated.emit(applied_revision)

func _reap_task() -> bool:
	if task<0:return false
	WorkerThreadPool.wait_for_task_completion(task);task=-1
	var built:Dictionary=job.result
	job=null
	var should_apply:bool=(built.request.generation==generation and built.revision>=barrier and built.revision>applied_revision)
	if cache.is_empty():
		cache=built.cache
		if not should_apply and built.request.generation==generation:
			_skipped_unapplied_cache=true
			cache.erase("sub_arrays")
			cache.erase("sub_surf")
			cache.erase("sub_rim")
			cache.erase("ground_part")
			cache["water_display_init"]=false
			cache["shore_gpu_pending"]=true
	if should_apply:
		_apply(built)
		if not _pending_cache_key.is_empty() and built.revision==barrier and model.revision==barrier:
			var key_to_save := _pending_cache_key
			_pending_cache_key = ""
			_save_bundle_cache(key_to_save, built)
		return true
	return false

func _process(_delta: float) -> void:
	if task>=0 and WorkerThreadPool.is_task_completed(task):
		if _reap_task() and pending.rect.has_area():
			return
	if task<0 and pending.rect.has_area():
		var request_data:=pending.duplicate();request_data.revision=model.revision;request_data.generation=generation
		pending={"rect":Rect2i(),"geom_rect":Rect2i(),"geometry":false,"height_changed":false,"land":false,"grass":false,"state":false,"water":false,"water_levels":0};job=Builder.new()
		var worker_cache:=cache;cache={}
		var need_state:=bool(request_data.get("state",true)) or not worker_cache.has("state")
		var need_lip:=bool(request_data.get("grass",false)) or not worker_cache.has("lip")
		task=WorkerThreadPool.add_task(job.run.bind(model.snapshot(request_data.land,request_data.water or request_data.geometry,need_state,need_lip),worker_cache,atlas.duplicate(false),request_data),true,"Terrain dirty chunks")

func _exit_tree() -> void:
	if task>=0:WorkerThreadPool.wait_for_task_completion(task)

func flush() -> void:
	while task>=0 or pending.rect.has_area():await get_tree().process_frame

static func make_mesh_from_arrays(arrays:Array)->ArrayMesh:
	if arrays.is_empty():return null
	var mesh:=ArrayMesh.new();var flags:=(Mesh.ARRAY_CUSTOM_RGBA_FLOAT<<Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)|(Mesh.ARRAY_CUSTOM_RGBA_FLOAT<<Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},flags);return mesh

static func make_mesh(values:PackedFloat32Array)->ArrayMesh:
	return make_mesh_from_arrays(Builder.pack_mesh_arrays(values))

func _ground_values() -> PackedFloat32Array:
	var out:=PackedFloat32Array();var w:float=model.width;var h:float=model.height
	for p in [Vector2(0,0),Vector2(w,0),Vector2(w,h),Vector2(0,0),Vector2(w,h),Vector2(0,h)]:Builder.vertex(out,p,0,Vector2(p.x/w,p.y/h),0)
	return out

func _apply(built:Dictionary)->void:
	var first_apply := applied_revision < 0
	var force_resync: bool = _skipped_unapplied_cache
	_skipped_unapplied_cache = false
	cache=built.cache;last_job_ms=built.milliseconds;last_changed_chunks=built.chunks.size();jobs_completed+=1
	last_apply_water_or_height = first_apply or force_resync or bool(built.request.water) or bool(built.request.get("height_changed",built.request.geometry))
	var dimensions:=_dimensions()
	_tex_recreated=false
	var prebuilt_images:Dictionary=built.get("images",{})
	var tex_dirty:Dictionary=built.get("tex_dirty",{})
	last_tex_dirty=tex_dirty
	for key in dimensions:
		var should_sync:bool = first_apply or force_resync or not textures.has(key)
		if not should_sync:
			if not tex_dirty.is_empty():
				should_sync = bool(tex_dirty.get(key, false))
			else:
				if key=="tops":should_sync=bool(built.request.land)
				elif key=="contact":should_sync=bool(built.request.get("height_changed",built.request.geometry))
				elif key=="water":should_sync=bool(built.request.water)
				elif key=="shore":should_sync=bool(built.get("shore_changed",built.request.water))
				elif key=="profile":should_sync=bool(built.get("profile_changed",built.get("shore_changed",built.request.water)))
				elif key=="lip":should_sync=bool(built.request.get("grass",false))
				else:should_sync=true
		if should_sync:
			_sync_texture(key, dimensions, prebuilt_images.get(key, null))
	var cur_dims_2d := Vector2i(model.width, model.height)
	var need_rebind: bool = first_apply or _tex_recreated or _bound_dims != cur_dims_2d or terrain._sub_terrain_dict.is_empty()
	if need_rebind:
		_bind_materials(dimensions)
		_bound_dims = cur_dims_2d
	var sub_mats: Dictionary = terrain._sub_terrain_dict
	if chunks_root==null:
		chunks_root=Node3D.new();chunks_root.name="EditableChunks";terrain._scene.add_child(chunks_root)
		var orig_t: Node = terrain._scene.get_node_or_null("Terrain")
		if orig_t:orig_t.hide()
		var collision=terrain._scene.get_node_or_null("TerrainCollision")
		if collision:collision.collision_layer=0
	var g_arrs:Dictionary=built.get("ground_arrays",{})
	if first_apply or force_resync or not g_arrs.is_empty() or ground_nodes.is_empty():
		_update_ground_nodes(sub_mats, g_arrs, force_resync)
	var req_rect: Rect2i = built.request.get("rect", Rect2i())
	var is_full_geom: bool = bool(built.request.geometry) and req_rect.position == Vector2i.ZERO and req_rect.size == cur_dims_2d
	if force_resync or is_full_geom:
		var max_cx := ceili(float(cur_dims_2d.x) / 128.0)
		var max_cy := ceili(float(cur_dims_2d.y) / 128.0)
		var stale_ckeys: Array = []
		for existing_k in chunk_data:
			if not built.chunks.has(existing_k):
				stale_ckeys.append(existing_k)
		for sk in stale_ckeys:
			if sk.x >= 0 and sk.y >= 0 and sk.x < max_cx and sk.y < max_cy:
				chunk_data[sk] = PackedFloat32Array()
			else:
				chunk_data.erase(sk)
		for existing_k in chunks:
			if not built.chunks.has(existing_k):
				chunks[existing_k].mesh = null
		for existing_k in fringe_chunks:
			if not built.chunks.has(existing_k):
				fringe_chunks[existing_k].mesh = null
	var built_arrays:Dictionary=built.get("chunk_arrays",{})
	var built_splits:Dictionary=built.get("chunk_split_arrays",{})
	for key in built.chunks:
		chunk_data[key]=built.chunks[key]
		var op_mesh:ArrayMesh=null
		var fr_mesh:ArrayMesh=null
		if built_splits.has(key):
			var sp:Dictionary=built_splits[key]
			op_mesh=terrain.make_chunk_mesh_from_arrays(sp["opaque"])
			fr_mesh=terrain.make_chunk_mesh_from_arrays(sp["fringe"])
		else:
			var carr:Array=built_arrays[key] if built_arrays.has(key) else (built.chunks[key] if built.chunks[key] is Array else Builder.pack_mesh_arrays(built.chunks[key]))
			var split_c:Dictionary=terrain.split_chunk_meshes_from_arrays(carr)
			op_mesh=split_c["opaque"]
			fr_mesh=split_c["fringe"]
		if op_mesh!=null:
			if not chunks.has(key):
				var node:=MeshInstance3D.new();node.name="Chunk_%d_%d"%[key.x,key.y];node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;chunks_root.add_child(node);chunks[key]=node
			if chunks[key].material_override!=sub_mats["cliff_opaque"]:
				chunks[key].material_override=sub_mats["cliff_opaque"]
			chunks[key].mesh=op_mesh
		elif chunks.has(key):
			chunks[key].mesh=null
		if fr_mesh!=null:
			if not fringe_chunks.has(key):
				var fnode:=MeshInstance3D.new();fnode.name="ChunkFringe_%d_%d"%[key.x,key.y];fnode.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;chunks_root.add_child(fnode);fringe_chunks[key]=fnode
			if fringe_chunks[key].material_override!=sub_mats["cliff_fringe"]:
				fringe_chunks[key].material_override=sub_mats["cliff_fringe"]
			fringe_chunks[key].mesh=fr_mesh
		elif fringe_chunks.has(key):
			fringe_chunks[key].mesh=null
	var built_water:Dictionary=built.get("water_meshes",{})
	var built_wl:int=int(built.get("water_levels_built",31 if (first_apply or force_resync) else int(built.request.get("water_levels",31))))
	if built.request.water or first_apply or force_resync or not built_water.is_empty():
		_water_display(dimensions, built_water, built_wl if built_wl!=0 else 31, need_rebind)
	var built_edges:Dictionary=built.get("water_edges",{})
	if force_resync or (is_full_geom and bool(built.request.water)):
		var stale_ekeys: Array = []
		for ek in edge_nodes:
			if not built_edges.has(ek):
				stale_ekeys.append(ek)
		for ek in stale_ekeys:
			edge_data.erase(ek)
			if is_instance_valid(edge_nodes[ek]):
				edge_nodes[ek].queue_free()
			edge_nodes.erase(ek)
	_apply_water_edges(built_edges, dimensions, need_rebind)
	if built.request.geometry or first_apply:
		terrain._map["height"]=model.data.height
	terrain.map_size=cur_dims_2d
	applied_revision=built.revision;updated.emit(applied_revision)

func _apply_water_edges(_changed:Dictionary, _dims:Dictionary={}, _force_rebind:bool=false)->void:
	edge_data.clear()
	for key in edge_nodes:
		if is_instance_valid(edge_nodes[key]):
			edge_nodes[key].queue_free()
	edge_nodes.clear()
	if is_instance_valid(edge_root):
		if edge_root.get_parent():
			edge_root.get_parent().remove_child(edge_root)
		edge_root.queue_free()
	edge_root=null
	edge_material=null
	if is_instance_valid(terrain):
		terrain._water_edge_materials.clear()

func _water_display(dims:Dictionary={}, prebuilt_water:Dictionary={}, dirty_levels:int=31, force_rebind:bool=false)->void:
	if dims.is_empty():dims=_dimensions()
	if _orig_scene_mats.is_empty():
		_orig_scene_mats=[terrain._materials[0]]
		for node in terrain._scene.get_children():
			if node is MeshInstance3D and node.name!="WaterBoundaries" and (node.name.begins_with("Water") or node.name.begins_with("WetSand")):
				node.hide()
				_orig_scene_mats.append(node.material_override)
	var root:Node=terrain._scene.get_node_or_null("EditableWater")
	if root==null:
		root=Node3D.new();root.name="EditableWater";terrain._scene.add_child(root)
		dirty_levels=31
	for key in ["water","state","contact","shore","profile","tops","lip"]:
		if not textures.has(key):_sync_texture(key, dims)
	var mx:int=model.width/16;var my:int=model.height/16
	var texture_names:={"state":"tTerrain","contact":"tContact","tops":"tTops","water":"tWater","shore":"tBeach","profile":"tProfile","lip":"tLip"}
	var live:Array[ShaderMaterial]=[];var pooled:Array[ShaderMaterial]=[]
	var new_mask:int=0 if active_water_mask<0 else active_water_mask
	for level in range(5):
		var lvl_dirty:bool=(dirty_levels & (1<<level))!=0
		if lvl_dirty:
			var occupied:=false
			var has_pb:bool=prebuilt_water.has(level)
			var pb_entry:Dictionary=prebuilt_water[level] if has_pb else {}
			if has_pb:
				occupied=bool(pb_entry.get("occupied",false))
			else:
				for i in range(level*mx*my*4,(level+1)*mx*my*4,4):
					if cache.water[i]>0:occupied=true;break
			if occupied:new_mask|=(1<<level)
			else:new_mask&=~(1<<level)
			for wet in [true,false]:
				var key:String="wet" if wet else "water";var node:MeshInstance3D=root.get_node_or_null(key+str(level))
				if not occupied:
					if node:node.hide()
					continue
				var wmesh:ArrayMesh
				if has_pb:
					var pos_arr:PackedVector3Array=pb_entry.get(key,PackedVector3Array())
					wmesh=terrain.make_mesh_vertex_only(pos_arr)
				else:
					wmesh=terrain.build_sparse_water_mesh(model.width,model.height,level,cache.water,cache.shore,mx,my,wet)
				if wmesh==null:
					if node:node.hide()
					continue
				var newly_created:=(node==null)
				if newly_created:
					var material:=ShaderMaterial.new();material.shader=terrain.WET_SHADER if wet else terrain.WATER_SHADER
					material.set_shader_parameter("tAtlas",water_atlas_tex)
					if not wet:
						material.set_shader_parameter("tSurfSheet",Effects.sheet_texture(Effects.KIND_SEA_SURF))
						material.set_shader_parameter("uHasSurfSheet",true)
					material.set_shader_parameter("tBankRelief",terrain.BankRelief.texture())
					for parameter in bank_textures:material.set_shader_parameter(parameter,bank_textures[parameter])
					WaterStyles.apply(material)
					material.set_shader_parameter("uWaterTint",Vector3.ONE);material.set_shader_parameter("uRippleGain",terrain.water_detail)
					material.set_shader_parameter("uLevel",float(level));material.render_priority=-2 if wet else -1
					node=MeshInstance3D.new();node.name=key+str(level);node.material_override=material;node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;root.add_child(node)
				node.mesh=wmesh
				var material:ShaderMaterial=node.material_override
				if newly_created or force_rebind:
					if atlas_textures.has("tGrass"):material.set_shader_parameter("tGrass",atlas_textures["tGrass"])
					for field in texture_names:material.set_shader_parameter(texture_names[field],textures[field])
					terrain._setup_material(material,{},model.width,model.height)
				material.set_shader_parameter("uBankRelief",terrain.bank_relief)
				material.set_shader_parameter("uRippleGain",terrain.water_detail)
				material.set_shader_parameter("uTime",terrain._clock)
				node.show()
		elif force_rebind:
			for wet in [true,false]:
				var key:String="wet" if wet else "water";var node:MeshInstance3D=root.get_node_or_null(key+str(level))
				if node!=null:
					var material:ShaderMaterial=node.material_override
					if atlas_textures.has("tGrass"):material.set_shader_parameter("tGrass",atlas_textures["tGrass"])
					for field in texture_names:material.set_shader_parameter(texture_names[field],textures[field])
					terrain._setup_material(material,{},model.width,model.height)
					material.set_shader_parameter("uBankRelief",terrain.bank_relief)
		for wet in [true,false]:
			var key:String="wet" if wet else "water";var node:MeshInstance3D=root.get_node_or_null(key+str(level))
			if node!=null:
				pooled.append(node.material_override)
				if node.visible:live.append(node.material_override)
	active_water_mask=new_mask
	terrain._water_materials=live
	terrain._materials=_orig_scene_mats+pooled

func _water_values(level:int)->PackedFloat32Array:
	var out:=PackedFloat32Array();var w:float=model.width;var h:float=model.height
	for p in [Vector2(0,0),Vector2(w,0),Vector2(w,h),Vector2(0,0),Vector2(w,h),Vector2(0,h)]:out.append_array(PackedFloat32Array([p.x,p.y,level*36+.15]))
	return out

func _water_mesh(level:int)->ArrayMesh:
	var bytes:=_water_values(level);var positions:=PackedVector3Array()
	for i in range(0,bytes.size(),3):positions.append(Vector3(bytes[i],bytes[i+2],bytes[i+1]))
	var arrays:=[];arrays.resize(Mesh.ARRAY_MAX);arrays[Mesh.ARRAY_VERTEX]=positions
	var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays);return mesh

func save_bundle(path:String,external_images:Dictionary={})->Error:
	await flush()
	ensure_encoded_source_files()
	var files:={"map.json":JSON.stringify(model.native_json()).to_utf8_buffer()}
	var mesh_data:=_ground_values()
	for key in chunk_data:
		var cd=chunk_data[key]
		mesh_data.append_array(Builder.unpack_mesh_arrays(cd) if cd is Array else cd)
	files["terrain.bin"]=mesh_data.to_byte_array();var water_data:=PackedFloat32Array();var starts:=[];var counts:=[]
	var mx:int=model.width/16;var my:int=model.height/16
	for level in range(5):
		starts.append(water_data.size()/3);var occupied:=false
		for i in range(level*mx*my*4,(level+1)*mx*my*4,4):
			if cache.water[i]>0:occupied=true;break
		counts.append(6 if occupied else 0)
		if occupied:water_data.append_array(_water_values(level))
	files["water.bin"]=water_data.to_byte_array()
	var edges:=PackedFloat32Array()
	for key in edge_data:edges.append_array(edge_data[key])
	files["water_edges.bin"]=edges.to_byte_array()
	var manifest:={"format":"terrain-atlas-godot","version":1,"mapVersion":8,"cell":4,"step":36,"width":model.width,"height":model.height,"coordinates":"native-x-y-height_to_godot-x-height-z","terrainStride":10,"terrainVertices":mesh_data.size()/10,"waterVertices":water_data.size()/3,"waterStarts":starts,"waterCounts":counts,"files":{},"textures":{}}
	manifest.waterEdgeStride=Boundary.STRIDE;manifest.waterEdgeVertices=edges.size()/Boundary.STRIDE
	for key in _dimensions():
		var d:Vector3i=_dimensions()[key];var name:String=key+".rgba";files[name]=cache[key];manifest.textures[key]={"path":name,"width":d.x,"height":d.y,"channels":d.z}
	for name in _source_files:files[name]=_source_files[name]
	for name in files:
		var hash:=HashingContext.new();hash.start(HashingContext.HASH_SHA256)
		if not files[name].is_empty():hash.update(files[name])
		manifest.files[name]={"bytes":files[name].size(),"sha256":hash.finish().hex_encode()}
	if not external_images.is_empty():
		manifest.external_images=external_images.duplicate(true)
		for name in external_images:files.erase(name)
	files["manifest.json"]=JSON.stringify(manifest).to_utf8_buffer()
	var writer:=ZIPPacker.new();var error:=writer.open(path+".tmp")
	if error!=OK:return error
	for name in files:
		if writer.start_file("terrain_map/"+name)!=OK or writer.write_file(files[name])!=OK:writer.close();return ERR_CANT_CREATE
		writer.close_file()
	writer.close();return DirAccess.rename_absolute(path+".tmp",path)

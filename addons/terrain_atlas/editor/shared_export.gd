extends RefCounted
const Bytes=preload("../resource_bytes.gd")
const Effects=preload("../map_effects.gd")
const IMAGE_NAMES=["grass-source-atlas.png","rock-gray.png","rock-warm.png","brick.png","water-packed.png"]
const EFFECT_SHEETS=["assets/effects/waterfall_sheet.png","assets/effects/wave_ripple_sheet.png","assets/effects/rock_splash_sheet.png","assets/effects/seafoam_erosion_tile.png"]
static func digest(bytes:PackedByteArray)->String:
 var hash:=HashingContext.new();hash.start(HashingContext.HASH_SHA256)
 if not bytes.is_empty():hash.update(bytes)
 return hash.finish().hex_encode()
static func write(path:String,bytes:PackedByteArray,immutable:bool=false)->Error:
 if FileAccess.file_exists(path):
  var existing:=FileAccess.get_file_as_bytes(path)
  if existing==bytes:return OK
  if immutable:return ERR_ALREADY_EXISTS
 var error:=DirAccess.make_dir_recursive_absolute(path.get_base_dir())
 if error!=OK:return error
 var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
 if not file:return FileAccess.get_open_error()
 file.store_buffer(bytes);file.flush();file.close()
 return DirAccess.rename_absolute(path+".tmp",path)
static func json_bytes(value:Variant)->PackedByteArray:return JSON.stringify(value,"\t",true,true).to_utf8_buffer()
static func canonical_path(path:String)->String:
 if path.begins_with("icon/"):
  var parts:=path.split("/");return "/".join(parts.slice(2))
 return path.trim_prefix("assets/").trim_prefix("icon/")
static func collect_art(catalog:Dictionary,asset_root:String="res://")->Dictionary:
 var files:={}
 for category in ["icon","bridge","stairs"]:
  for entry in catalog[category]:
   files[entry.file]=Bytes.read(asset_root.path_join(str(entry.file)))
   if entry.get("animation",{}).has("file"):files[entry.animation.file]=Bytes.read(asset_root.path_join(str(entry.animation.file)));files[str(entry.animation.file).get_base_dir()+"/metadata.json"]=Bytes.read(asset_root.path_join(str(entry.animation.file).get_base_dir()+"/metadata.json"))
   for path in entry.get("parts",{}).values():files[path]=Bytes.read(asset_root.path_join(str(path)))
 return files
static func export_map(app,root:String,name:String)->Error:
 name=name.strip_edges().validate_filename()
 if name.is_empty() or name in [".",".."]:return ERR_INVALID_PARAMETER
 var art:=collect_art(app.village.catalog,app.village.asset_root);var hash_index:={}
 for path in art:hash_index[canonical_path(path)]=digest(art[path])
 var normalized:Dictionary=app.village.catalog.duplicate(true)
 for category in ["icon","bridge","stairs"]:
  for entry in normalized[category]:
   entry.file=canonical_path(str(entry.file))
   if entry.get("animation",{}).has("file"):entry.animation.file=canonical_path(str(entry.animation.file))
   for key in entry.get("parts",{}):entry.parts[key]=canonical_path(str(entry.parts[key]))
 var library:=digest(json_bytes({"files":hash_index,"catalog":normalized})).left(16)
 var library_root:="icon/"+library
 var paths:={};var library_files:={}
 for source in art:
  var target:String=library_root+"/"+canonical_path(str(source))
  var error:=write(root.path_join(target),art[source],true)
  if error!=OK:return error
  paths[source]=target;library_files[target]={"bytes":art[source].size(),"sha256":hash_index[canonical_path(str(source))]}
 var catalog:Dictionary=app.village.catalog.duplicate(true)
 for category in ["icon","bridge","stairs"]:
  for entry in catalog[category]:
   entry.file=paths[entry.file]
   if entry.get("animation",{}).has("file"):entry.animation.file=paths[entry.animation.file]
   for key in entry.get("parts",{}):entry.parts[key]=paths[entry.parts[key]]
 var error:=write(root.path_join(library_root+"/catalog.json"),json_bytes(catalog),true)
 if error!=OK:return error
 error=write(root.path_join(library_root+"/library.json"),json_bytes({"version":1,"library":library,"files":library_files}),true)
 if error!=OK:return error
 var images:={}
 for filename in IMAGE_NAMES:
  var bytes:PackedByteArray=app.core.source_files[filename]
  var relative:String="image/"+digest(bytes).left(16)+"-"+filename
  error=write(root.path_join(relative),bytes,true)
  if error!=OK:return error
  images[filename]="../../"+relative
 var folder:=root.path_join("data/"+name);DirAccess.make_dir_recursive_absolute(folder)
 error=await app.core.save_bundle(folder+"/terrain.zip",images)
 if error!=OK:return error
 var layout:Dictionary=app.village.layout.duplicate(true);layout.terrain="terrain.zip";layout.catalog="../../"+library_root+"/catalog.json"
 error=write(folder+"/layout.json",json_bytes(layout))
 if error!=OK:return error
 var editable:={"format":"terrain-atlas-editor","version":1,"base_bundle":"terrain.zip","base_layout":"layout.json","asset_library":library,"model":app.core.model.native_json(),"layout":layout}
 error=write(folder+"/map.atlasmap",json_bytes(editable))
 if error!=OK:return error
 error=write(folder+"/assets.json",json_bytes({"version":1,"icon_library":library_root,"image":images}))
 if error!=OK:return error
 if DisplayServer.get_name()!="headless":
  var marker_visible:bool=app.marker.visible;var selection_visible:bool=app.selection_overlay.visible
  app.marker.hide();app.selection_overlay.hide()
  await app.get_tree().process_frame
  await RenderingServer.frame_post_draw
  var preview:Image=app.get_viewport().get_texture().get_image()
  app.marker.visible=marker_visible;app.selection_overlay.visible=selection_visible
  var top:int=roundi(app.top_height);var height:int=preview.get_height()-top-roundi(app.bottom_height)
  if height>0:preview=preview.get_region(Rect2i(0,top,preview.get_width(),height));preview.resize(720,maxi(1,roundi(preview.get_height()*720.0/preview.get_width())),Image.INTERPOLATE_BILINEAR)
  error=write(folder+"/preview.png",preview.save_png_to_buffer())
  if error!=OK:return error
 # Never replace code in an existing user-owned Godot project.
 var install_runtime:bool=not FileAccess.file_exists(root+"/project.godot") or root=="user://map_library"
 for sheet_path in EFFECT_SHEETS:
  var s_bytes:=Bytes.read("res://"+sheet_path)
  if not s_bytes.is_empty():
   error=write(root.path_join(sheet_path),s_bytes)
   if error!=OK:return error
 for filename in app._folder_files("res://addons/terrain_atlas"):
  if install_runtime and (filename.ends_with(".gd") or filename.ends_with(".gdshader")):
   error=write(root.path_join(filename.trim_prefix("res://")),FileAccess.get_file_as_bytes(filename))
   if error!=OK:return error
 var index_path:=root+"/maps.json";var index:Dictionary={"version":1,"maps":[]}
 if FileAccess.file_exists(index_path):
  var old=JSON.parse_string(FileAccess.get_file_as_string(index_path))
  if old is Dictionary and old.get("maps") is Array:index=old
 var found:=false
 for map in index.maps:
  if map.name==name:map.layout="data/"+name+"/layout.json";found=true
 if not found:index.maps.append({"name":name,"layout":"data/"+name+"/layout.json"})
 error=write(index_path,json_bytes(index))
 if error!=OK:return error
 if not install_runtime:return OK
 # Preview is a separate entrypoint; the full editor remains in the source project.
 error=write(root+"/project.godot",'config_version=5\n[application]\nconfig/name="Atlas Map Library"\nrun/main_scene="res://map.tscn"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n'.to_utf8_buffer())
 if error!=OK:return error
 var scene:='[gd_scene load_steps=3 format=3]\n[ext_resource type="Script" path="res://addons/terrain_atlas/village.gd" id="1"]\n[ext_resource type="Script" path="res://preview.gd" id="2"]\n[node name="Map" type="Node3D"]\nscript=ExtResource("2")\n[node name="Village" type="Node3D" parent="."]\nscript=ExtResource("1")\nlayout_path="res://data/%s/layout.json"\n'%name
 error=write(root+"/map.tscn",scene.to_utf8_buffer())
 if error!=OK:return error
 var preview_script:='extends Node3D\nfunc _ready():\n\tvar camera=Camera3D.new()\n\tcamera.projection=Camera3D.PROJECTION_ORTHOGONAL\n\tcamera.far=5000\n\tcamera.size=%f\n\tadd_child(camera)\n\tcamera.position=Vector3(%f,2100,%f)\n\tcamera.look_at(Vector3(%f,0,%f))\n\tcamera.current=true\n'%[maxf(app.core.model.height*1.2,app.core.model.width*.8),app.core.model.width*.5,app.core.model.height*.5+700,app.core.model.width*.5,app.core.model.height*.5]
 return write(root+"/preview.gd",preview_script.to_utf8_buffer())

static func get_download_map_dir() -> String:
 var primary := "/storage/emulated/0/Download/map"
 if DirAccess.dir_exists_absolute(primary) or DirAccess.make_dir_recursive_absolute(primary) == OK:
  return primary
 var sys_down := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
 if not sys_down.is_empty():
  var sys_path := sys_down.path_join("map")
  if DirAccess.dir_exists_absolute(sys_path) or DirAccess.make_dir_recursive_absolute(sys_path) == OK:
   return sys_path
 return "user://download_map"

static func get_next_map_index(download_dir: String = "") -> int:
 if download_dir.is_empty():
  download_dir = get_download_map_dir()
 var data_dir := download_dir.path_join("data")
 if not DirAccess.dir_exists_absolute(data_dir):
  return 0
 var used_indices := {}
 for fname in DirAccess.get_files_at(data_dir):
  if fname.ends_with(".json"):
   var base := fname.get_basename()
   if base.is_valid_int():
    used_indices[int(base)] = true
 var idx := 0
 while used_indices.has(idx):
  idx += 1
 return idx

static func copy_clean_directory(src: String, dst: String) -> void:
 DirAccess.make_dir_recursive_absolute(dst)
 for fname in DirAccess.get_files_at(src):
  if fname.ends_with(".import") or fname.ends_with(".uid") or fname == ".DS_Store":
   continue
  var src_file := src.path_join(fname)
  var dst_file := dst.path_join(fname)
  var bytes := Bytes.read(src_file)
  if bytes.is_empty() and FileAccess.file_exists(src_file):
   bytes = FileAccess.get_file_as_bytes(src_file)
  if not bytes.is_empty():
   if not FileAccess.file_exists(dst_file) or FileAccess.get_file_as_bytes(dst_file) != bytes:
    var f := FileAccess.open(dst_file, FileAccess.WRITE)
    if f:
     f.store_buffer(bytes)
     f.close()
 for dname in DirAccess.get_directories_at(src):
  if dname.begins_with("."):
   continue
  copy_clean_directory(src.path_join(dname), dst.path_join(dname))

static func export_download_json(app, target_filename: String = "", title_override: String = "", base_dir_override: String = "") -> Dictionary:
 var download_dir := get_download_map_dir() if base_dir_override.is_empty() else base_dir_override
 var data_dir := download_dir.path_join("data")
 var image_dir := download_dir.path_join("image")
 DirAccess.make_dir_recursive_absolute(data_dir)
 DirAccess.make_dir_recursive_absolute(image_dir)

 for category in ["icon", "bridge", "stairs", "animation", "terrain", "effects"]:
  copy_clean_directory("res://assets/" + category, image_dir.path_join(category))
 var cat_bytes := Bytes.read("res://assets/catalog.json")
 if not cat_bytes.is_empty():
  var cat_file := FileAccess.open(image_dir.path_join("catalog.json"), FileAccess.WRITE)
  if cat_file:
   cat_file.store_buffer(cat_bytes)
   cat_file.close()

 var clean_name := target_filename.strip_edges()
 if clean_name.ends_with(".json"):
  clean_name = clean_name.left(-5)
 if clean_name.is_empty():
  clean_name = str(app.village.layout.get("name", "")).strip_edges()
  if clean_name.ends_with(".json"):
   clean_name = clean_name.left(-5)
 if clean_name.is_empty():
  clean_name = str(get_next_map_index(download_dir))

 var file_id = int(clean_name) if clean_name.is_valid_int() else clean_name

 var title := title_override.strip_edges()
 if title.is_empty():
  title = str(app.village.layout.get("title", "")).strip_edges()
 if title.is_empty():
  title = "Map " + clean_name

 app.village.layout["title"] = title
 app.village.layout["name"] = clean_name

 var icon_lookup := {}
 if app.village.catalog.has("icon"):
  for item in app.village.catalog.icon:
   icon_lookup[int(item.get("id", 0))] = item

 var native_model: Dictionary = app.core.model.native_json()
 var grid: Dictionary = native_model.get("grid", {"nx": 320, "ny": 180, "cell": 4, "step": 36})
 var nx: int = int(grid.get("nx", 320))
 var ny: int = int(grid.get("ny", 180))
 var cell_size: int = int(grid.get("cell", 4))
 var floor_step: int = int(grid.get("step", 36))
 var map_width: int = nx * cell_size
 var map_height: int = ny * cell_size
 var height_scale: float = float(app.village.layout.get("height_scale", 2.0))

 var processed_objects := []
 var raw_objects: Array = app.village.layout.get("objects", [])
 for obj in raw_objects:
  var asset_str := str(obj.get("asset", ""))
  var icon_id: int = 0
  if asset_str.begins_with("icon:"):
   var split_parts := asset_str.split(":")
   if split_parts.size() > 1 and split_parts[1].is_valid_int():
    icon_id = int(split_parts[1])
  elif obj.has("id"):
   icon_id = int(obj.id)

  var icon_meta: Dictionary = icon_lookup.get(icon_id, {})
  var obj_name: String = str(icon_meta.get("name", "Icon %d" % icon_id if icon_id > 0 else "Object"))
  var size_arr: Array = icon_meta.get("size", [96, 96])
  var anchor_arr: Array = icon_meta.get("anchor", [0.5, 0.9])
  var solid: bool = bool(icon_meta.get("solid", true))
  var w: float = float(obj.get("width", 96.0))
  var h: float = float(obj.height) if obj.has("height") else (roundf(w * float(size_arr[1]) / float(size_arr[0])) if size_arr.size() > 1 and float(size_arr[0]) > 0 else w)
  var anim = obj.get("animation", icon_meta.get("animation", null))
  var proj_str: String = str(obj.get("projection", icon_meta.get("projection", "ground" if icon_id >= 19 and icon_id <= 24 else "billboard")))

  var inst_name := str(obj.get("instance", "obj_%d" % (processed_objects.size() + 1)))
  var out_obj := {
   "instance": inst_name,
   "asset": ("icon:%d" % icon_id) if icon_id > 0 else asset_str,
   "icon_id": icon_id,
   "name": obj_name,
   "image": ("image/icon/%d.png" % icon_id) if icon_id > 0 else "",
   "point": obj.get("point", [0, 0]),
   "floor": int(obj.get("floor", 0)),
   "elevation": float(obj.get("elevation", 1.1 if icon_id == 22 else 0.3)),
   "width": w,
   "height": h,
   "anchor": anchor_arr,
   "projection": proj_str,
   "flip": bool(obj.get("flip", false)),
   "rotation": float(obj.get("rotation", 0.0)),
   "layer": str(obj.get("layer", "Decorations")),
   "solid": solid,
   "animation": anim
  }
  processed_objects.append(out_obj)

 var processed_bridges := []
 for b in app.village.layout.get("bridges", []):
  var b_style: int = int(b.get("style", 1))
  processed_bridges.append({
   "instance": str(b.get("instance", "bridge_%d" % (processed_bridges.size() + 1))),
   "style": b_style,
   "image": "image/bridge/%d.png" % b_style,
   "start": b.get("start", [0, 0]),
   "end": b.get("end", [0, 0]),
   "width": float(b.get("width", 70.0)),
   "bank_overlap": float(b.get("bank_overlap", 15.0)),
   "floor": int(b.get("floor", 0))
  })

 var processed_stairs := []
 for s in app.village.layout.get("stairs", []):
  var s_style: int = int(s.get("style", 0))
  if s_style <= 0:
   var s_asset := str(s.get("asset", ""))
   if s_asset.begins_with("stairs:"):
    var sp := s_asset.split(":")
    if sp.size() > 1 and sp[1].is_valid_int():
     s_style = int(sp[1])
  if s_style <= 0:
   s_style = 1
  var s_start: Array = s.get("start", s.get("point", [0, 0]))
  var s_end: Array = s.get("end", s.get("point", [0, 0]))
  var s_pt: Array = s.get("point", [(float(s_start[0]) + float(s_end[0])) * 0.5, (float(s_start[1]) + float(s_end[1])) * 0.5])
  processed_stairs.append({
   "instance": str(s.get("instance", "stair_%d" % (processed_stairs.size() + 1))),
   "asset": "stairs:%d" % s_style,
   "style": s_style,
   "image": "image/stairs/%d.png" % s_style,
   "start": s_start,
   "end": s_end,
   "width": float(s.get("width", 48.0)),
   "point": s_pt,
   "from_floor": int(s.get("from_floor", 0)),
   "to_floor": int(s.get("to_floor", 1))
  })

 var processed_effects := []
 for eff in app.village.layout.get("effects", []):
  var kind: int = int(eff.get("kind", 1))
  var k_name: String = Effects.NAMES[kind - 1] if (kind >= 1 and kind <= Effects.NAMES.size()) else "Eff %d" % kind
  var out_eff := {
   "instance": str(eff.get("instance", "eff_%d" % (processed_effects.size() + 1))),
   "kind": kind,
   "name": k_name,
   "point": eff.get("point", [0, 0]),
   "floor": int(eff.get("floor", 0)),
   "elevation": float(eff.get("elevation", 0.0)),
   "width": float(eff.get("width", 32.0)),
   "length": float(eff.get("length", 1.0)),
   "speed": float(eff.get("speed", 1.0)),
   "strength": float(eff.get("strength", 1.0)),
   "tint": int(eff.get("tint", Effects.default_tint(kind))),
   "enabled": bool(eff.get("enabled", true))
  }
  if kind == 1:
   out_eff["image"] = "image/effects/waterfall_sheet.png"
  elif kind == 2:
   out_eff["image"] = "image/effects/rock_splash_sheet.png"
  elif kind == 3:
   out_eff["image"] = "image/effects/seafoam_erosion_tile.png"
  processed_effects.append(out_eff)

 var terrain_data := {
  "height": native_model.get("height", []),
  "ground_coverage": native_model.get("ground", []),
  "ground_material": native_model.get("groundMaterial", []),
  "cliff_wall": native_model.get("material", []),
  "cliff_top": native_model.get("surface", []),
  "grass_tint": native_model.get("grassTint", []),
  "water": native_model.get("water", []),
  "flow": native_model.get("flow", []),
  "water_bank": native_model.get("waterBank", []),
  "water_detail": float(app.village.layout.get("water_detail", 1.0)),
  "bank_relief": float(app.village.layout.get("bank_relief", 1.0))
 }
 if native_model.has("waterGrid"):
  terrain_data["waterGrid"] = native_model.waterGrid
 if native_model.has("groundBlend"):
  terrain_data["groundBlend"] = native_model.groundBlend
 if native_model.has("grassBlend"):
  terrain_data["grassBlend"] = native_model.grassBlend
 if native_model.has("softGrass"):
  terrain_data["softGrass"] = native_model.softGrass
 if native_model.has("grassColor"):
  terrain_data["grassColor"] = native_model.grassColor

 var map_json := {
  "id": file_id,
  "key": clean_name,
  "title": title,
  "description": app.village.layout.get("description", "Bản đồ xuất từ VeVachGodot"),
  "width": map_width,
  "height": map_height,
  "floor_step": floor_step,
  "height_scale": height_scale,
  "grid": {
   "cell_size": cell_size,
   "nx": nx,
   "ny": ny,
   "vertices_count": (nx + 1) * (ny + 1)
  },
  "layers": [
   "Terrain", "Water", "Trees", "Decorations",
   "Farm", "Fences", "Flowers", "Bridges", "Stairs", "Effects"
  ],
  "terrain": terrain_data,
  "objects": processed_objects,
  "bridges": processed_bridges,
  "stairs": processed_stairs,
  "effects": processed_effects,
  "resources": {
   "icons": "image/icon/",
   "bridges": "image/bridge/",
   "stairs": "image/stairs/",
   "animation": "image/animation/",
   "terrain": "image/terrain/",
   "effects": "image/effects/",
   "catalog": "image/catalog.json"
  }
 }

 var target_file := data_dir.path_join(clean_name + ".json")
 var file := FileAccess.open(target_file, FileAccess.WRITE)
 if not file:
  return {"success": false, "error": "Không mở được file để ghi: %s" % target_file}

 file.store_string(JSON.stringify(map_json, "", true, false))
 file.flush()
 file.close()

 return {
  "success": true,
  "path": target_file,
  "filename": clean_name + ".json",
  "key": clean_name,
  "title": title
 }

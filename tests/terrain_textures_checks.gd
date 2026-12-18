extends SceneTree
## Visible terrain materials (res://assets/terrain): catalog, exact re-composition of the
## bundle atlases, editor override + re-bake, export, validation fallback and data-driven water styles.
const TerrainTextures=preload("res://addons/terrain_atlas/terrain_textures.gd")
const WaterStyles=preload("res://addons/terrain_atlas/water_styles.gd")
const WaterBanks=preload("res://addons/terrain_atlas/water_banks.gd")
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Terrain=preload("res://addons/terrain_atlas/terrain.gd")
const Model=preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const COPY:="user://terrain_textures_checks/terrain"
var passed:=0
var failed:=0

func check(condition:bool,message:String)->void:
	if condition:passed+=1
	else:failed+=1;push_error("TERRAIN TEXTURE CHECK: "+message)

func _initialize():call_deferred("run")

func bundle_files(path:String)->Dictionary:
	var zip:=ZIPReader.new();zip.open(path)
	var out:={}
	for name in zip.get_files():out[name.trim_prefix("terrain_map/")]=zip.read_file(name)
	zip.close();return out

func rgba(png:PackedByteArray)->PackedByteArray:
	var image:=Image.new()
	if image.load_png_from_buffer(png)!=OK:return PackedByteArray()
	image.convert(Image.FORMAT_RGBA8);return image.get_data()

func copy_folder(from:String,to:String)->void:
	DirAccess.make_dir_recursive_absolute(to)
	for name in DirAccess.get_files_at(from):
		if name.ends_with(".png") or name.ends_with(".json"):
			var out:=FileAccess.open(to.path_join(name),FileAccess.WRITE);out.store_buffer(FileAccess.get_file_as_bytes(from.path_join(name)));out.close()
	for name in DirAccess.get_directories_at(from):copy_folder(from.path_join(name),to.path_join(name))

func remove_folder(path:String)->void:
	if not DirAccess.dir_exists_absolute(path):return
	for name in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(name))
	for name in DirAccess.get_directories_at(path):remove_folder(path.path_join(name))
	DirAccess.remove_absolute(path)

func edit_catalog(change:Callable)->void:
	var path:=COPY.path_join("terrain_catalog.json")
	var value:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	change.call(value)
	var file:=FileAccess.open(path,FileAccess.WRITE);file.store_string(JSON.stringify(value,"\t"));file.close()

func use_root(folder:String)->void:
	TerrainTextures.root=folder;TerrainTextures.clear_cache();WaterStyles.reload()

func run():
	root.size=Vector2i(1440,900)
	await process_frame
	# 1. Catalog shipped in the project.
	var cat:=TerrainTextures.catalog()
	check(TerrainTextures.is_valid(cat),"Shipped catalog is valid: "+str(cat.get("error","")))
	check(cat.get("ground",[]).size()>=21 and cat.get("wall",[]).size()>=3 and cat.get("grass",{}).get("tints",[]).size()==9,"Catalog lists at least 21 ground, 3 walls, 9 grass tints")
	check(TerrainTextures.names("ground")[5]=="Đất vàng nâu" and TerrainTextures.names("wall")[3]=="Gạch xám","Names come from the catalog")
	check(TerrainTextures.grass_order()==[4,5,6,1,7,8,2,9,3],"Grass display order preserved")
	check(WaterStyles.NAMES.size()==12 and WaterStyles.base_kind(7)==3 and WaterStyles.color(6)==Color("369e82") and is_equal_approx(WaterStyles.speed(12),1.9),"Water styles loaded from catalog match legacy values")
	check(WaterBanks.NAMES.size()==12 and WaterBanks.NAMES[8]=="Bãi cát mềm","Bank names loaded from catalog")
	# 2. Exact re-composition of every bundle atlas.
	var composed:=TerrainTextures.compose()
	check(TerrainTextures.is_valid(composed),"Compose succeeds: "+str(composed.get("error","")))
	for bundle in ["res://demo/demo-map.zip","res://maps/village/terrain.zip"]:
		var files:=bundle_files(bundle)
		for name in TerrainTextures.ATLAS_NAMES:
			if name == "grass-source-atlas.png":
				check(rgba(composed[name]).slice(0, 1024 * 640 * 4) == rgba(files[name]).slice(0, 1024 * 640 * 4), "grass-source-atlas.png top 640 rows identical to %s" % bundle)
			else:
				check(rgba(composed[name])==rgba(files[name]),"%s pixels identical to %s"%[name,bundle])
		var manifest:Dictionary=JSON.parse_string(files["manifest.json"].get_string_from_utf8())
		var width:=int(manifest.textures.tops.width)
		var header:=TerrainTextures.header_for_width(composed.tops_header,width)
		var check_rows := 392 if TerrainTextures.catalog().ground.size() > 21 else 512
		check(header.slice(0, check_rows * width * 4) == files["tops.rgba"].slice(0, check_rows * width * 4), "Ground header matches (%d wide) in %s" % [width, bundle])
	# 3. Editor uses the external materials; unchanged art means no re-bake and identical output.
	var app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
	check(app.core.external_materials and app.core.material_error.is_empty(),"Editor reads materials from assets/terrain")
	check(app._land_name(5)=="Đất vàng nâu" and app._wall_name(2)=="Đá nâu" and app._grass_name(4)=="Cỏ chanh sáng","Editor popups use catalog names")
	var water_mat:ShaderMaterial=null
	for node in app.village.terrain._scene.find_children("*","MeshInstance3D",true,false):
		if node.material_override is ShaderMaterial and node.material_override.shader==Terrain.WATER_SHADER and node.visible:water_mat=node.material_override;break
	check(water_mat!=null and int(water_mat.get_shader_parameter("uStyleCount"))==12,"Water materials receive the style table")
	app.queue_free();await process_frame
	# 4. Edit a ground tile in a copy: editor swaps the header, re-bakes and exports new SHA-256.
	remove_folder("user://terrain_textures_checks");copy_folder("res://assets/terrain",COPY)
	var red:=Image.create_empty(96,96,false,Image.FORMAT_RGBA8);red.fill(Color(1,0,0,1))
	red.save_png(COPY.path_join("ground/5.png"))
	use_root(COPY)
	app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
	var bw:int=app.core.atlas.bank_width
	var px:=((5-1)%5)*98+10;var py:=((5-1)/5)*98+10;var i:int=(py*bw+px)*4
	check(app.core.external_materials and app.core.atlas.bank[i]==255 and app.core.atlas.bank[i+1]==0,"Edited ground tile 5 is in the live atlas header")
	check(app.core.cache.tops[i]==255 and app.core.cache.tops[i+1]==0,"Edited tile reaches the tops texture used by the shader")
	var m=app.core.model;var painted:=Vector2i(200,200)
	app.brush.mode="soil";app.brush.land=5;m.begin_stroke("soil");app.core.request(m.paint_segment(Vector2(painted),Vector2(painted),app.brush,0));m.end_stroke();await app.core.flush()
	var t:int=((512+painted.y)*bw+painted.x)*4
	check(app.core.cache.tops[t]>200 and app.core.cache.tops[t+1]<40,"Ground painted with tile 5 bakes the new red art")
	var exported:="user://terrain_textures_checks/export/terrain.zip"
	DirAccess.make_dir_recursive_absolute(exported.get_base_dir())
	check(await app.export_game(exported)==OK,"Export with edited materials succeeds")
	var out:=bundle_files(exported)
	var out_manifest:Dictionary=JSON.parse_string(out["manifest.json"].get_string_from_utf8())
	var hc:=HashingContext.new();hc.start(HashingContext.HASH_SHA256);hc.update(out["tops.rgba"])
	check(out_manifest.files["tops.rgba"].sha256==hc.finish().hex_encode() and out["tops.rgba"][i]==255,"Exported bundle carries the edited header with a matching SHA-256")
	check(FileAccess.file_exists(exported.get_base_dir().path_join("assets/terrain/terrain_catalog.json")),"Export ships terrain_catalog.json for water styles")
	var loader=Terrain.new();loader.collision_enabled=false;loader.bundle_path=exported;root.add_child(loader)
	check(loader.reload_map(),"Game loader accepts the exported bundle: "+str(loader.last_error))
	loader.queue_free();app.queue_free();await process_frame
	# 5. Invalid catalogs fall back to the bundle images without crashing.
	edit_catalog(func(v):v.ground[3].id=4)
	use_root(COPY)
	check(TerrainTextures.catalog().has("error"),"Duplicate ground id rejected")
	copy_folder("res://assets/terrain",COPY)
	var small:=Image.create_empty(64,64,false,Image.FORMAT_RGBA8);small.save_png(COPY.path_join("ground/7.png"))
	use_root(COPY)
	var bad:=TerrainTextures.compose()
	check(bad.has("error") and ("7.png" in str(bad.error) or "07-dat-nau-sang.png" in str(bad.error)),"Wrong tile size reported: "+str(bad.get("error","")))
	app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
	check(not app.core.external_materials and not app.core.material_error.is_empty(),"Editor falls back to bundle images on catalog error")
	check(app.core.source_files["water-packed.png"].size()>0 and app.core.cache.tops.size()>0,"Fallback editor still has atlases")
	app.queue_free();await process_frame
	# 6. A new water style added only in JSON.
	copy_folder("res://assets/terrain",COPY)
	edit_catalog(func(v):v.water.styles.append({"id":13,"name":"Hồ dung nham","base":1,"color":"ff5a1f","speed":0.5}))
	use_root(COPY)
	check(WaterStyles.NAMES.size()==13 and WaterStyles.NAMES[12]=="Hồ dung nham" and WaterStyles.color(13)==Color("ff5a1f"),"Water style 13 added from JSON")
	var probe=Model.new();probe.new_map();var native:Dictionary=probe.native_json();native.water[0]=13
	check(Model.new().import_native(native),"Map model accepts water style 13")
	var material:=ShaderMaterial.new();material.shader=Terrain.WATER_SHADER;WaterStyles.apply(material)
	var table:PackedVector4Array=material.get_shader_parameter("uStyle")
	check(int(material.get_shader_parameter("uStyleCount"))==13 and table.size()==32 and is_equal_approx(table[12].x,1.0) and is_equal_approx(table[12].w,0.5),"Shader style table carries style 13")
	edit_catalog(func(v):v.water.styles[13-1].id=14)
	use_root(COPY)
	check(TerrainTextures.catalog().has("error") and WaterStyles.NAMES.size()==12,"Non-contiguous water ids rejected, legacy styles kept")
	# Restore the shipped folder for anything running after us.
	use_root(TerrainTextures.DEFAULT_ROOT);remove_folder("user://terrain_textures_checks")
	print(JSON.stringify({"checks":"visible terrain materials: catalog, exact atlas re-composition, editor override/re-bake/export, fallback, data-driven water styles","engine":Engine.get_version_info().string,"passed":passed,"failed":failed}))
	quit(1 if failed>0 else 0)

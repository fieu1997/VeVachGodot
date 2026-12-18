extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Model=preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const Styles=preload("res://addons/terrain_atlas/water_styles.gd")
const Boundary=preload("res://addons/terrain_atlas/water_boundary.gd")
const Terrain=preload("res://addons/terrain_atlas/terrain.gd")
var app
var passed:=0
var failed:=0
func check(value:bool,label:String):
	if value:passed+=1;print("PASS ",label)
	else:failed+=1;push_error("WATER BOUNDARY: "+label)
func _initialize():call_deferred("run")
func paint(mode:String,point:Vector2,radius:float,level:int,kind:int=7):
	var brush:Dictionary=app.brush.duplicate();brush.mode=mode;brush.radius=radius;brush.water=kind;brush.level=2;brush.square=mode=="cliff"
	app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(point,point,brush,level));app.core.model.end_stroke();await app.core.flush()
func geometry()->PackedFloat32Array:
	var out:=PackedFloat32Array()
	for values in app.core.edge_data.values():out.append_array(values)
	return out
func run():
	root.size=Vector2i(1280,900);await process_frame
	app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await app.core.flush()
	check(Styles.NAMES.size()==12,"Twelve water styles have stable IDs")
	for id in range(1,6):check(Styles.base_kind(id)==id,"Legacy water kind %d keeps atlas semantics"%id)
	var any_spills:=false
	for id in range(1,13):
		if Styles.spills(id):any_spills=true
	check(not any_spills,"Legacy automatic terrain waterfall spill flag is completely disabled across all 12 water styles")
	app._select_tool("water");app._material_popup();await process_frame
	var water_grid:GridContainer=app.popup.get_child(0).get_child(1).get_child(0)
	check(water_grid.get_child_count()==12,"Editor water palette exposes all twelve styles")
	app.popup.hide();app.scrim.hide()
	var hashes:={}
	for id in range(6,13):hashes[app._swatch(id,"water").get_image().get_data().hex_encode().sha256_text()]=true
	check(hashes.size()==7,"New styles have seven visibly distinct colored previews")
	await paint("cliff",Vector2(384,256),96,0)
	await paint("water",Vector2(384,327),58,2,7)
	check(geometry().is_empty() and app.village.terrain._scene.get_node_or_null("WaterBoundaries")==null,"Upper cliff water no longer spawns legacy automatic terrain waterfall geometry")
	await paint("water",Vector2(384,409),55,0,8)
	check(geometry().is_empty(),"Lower pool + upper stream keeps zero legacy terrain waterfall geometry")
	app._select_tool("effect");app.popup.hide();app.scrim.hide()
	app.effect_kind=1;app.prop_width=110.0
	var wf_scr:Vector2=app.camera.unproject_position(Vector3(384,20,352))
	app._begin(wf_scr);app._end(wf_scr)
	app._stretch_selected_effect(1.5)
	app.effect_kind=2;app.prop_width=96.0
	var wr_scr:Vector2=app.camera.unproject_position(Vector3(384,0,368))
	app._begin(wr_scr);app._end(wr_scr)
	check(app.village.layout.effects.size()==2 and int(app.village.layout.effects[0].kind)==1 and is_equal_approx(float(app.village.layout.effects[0].length),1.5) and int(app.village.layout.effects[1].kind)==2,"Waterfall and wave ripple are now placed and stretched cleanly as Eff instances")
	var banks:PackedByteArray=app.core.cache.shore;var max_bank:=0
	for y in range(352,364,2):
		for x in range(352,416,2):max_bank=maxi(max_bank,banks[((y/2)*(app.core.model.width/2+1)+x/2)*4+3])
	check(max_bank>0 and max_bank<255,"Cliff proximity is baked independently of beach distance")
	var path:="user://water-boundary-%d.zip"%Time.get_ticks_usec()
	check(await app.core.save_bundle(path)==OK,"Water styles export in a normal terrain bundle")
	var loaded:=Terrain.new();loaded.bundle_path=path
	check(loaded.reload_map() and loaded._scene.get_node_or_null("WaterBoundaries")==null,"Game loader loads terrain bundle cleanly with zero legacy WaterBoundaries")
	check(loaded._map.water.any(func(v):return int(v)==7) and loaded._map.water.any(func(v):return int(v)==8),"Export preserves distinct upper and lower water kinds")
	loaded.animate_water=false;var clock:float=loaded._clock;loaded._process(.4)
	check(loaded._clock==clock,"Global water pause freezes water animation")
	loaded.free()
	var copied:=Model.new();check(copied.import_native(app.core.model.native_json()),"New styles reopen through editable native data")
	var bad:Dictionary=app.core.model.native_json();bad.water[0]=13;check(not Model.new().import_native(bad),"Unknown water IDs are rejected before replacing a map")
	var jobs:int=app.core.jobs_completed;var nodes:int=get_node_count()
	for i in range(12):await process_frame
	check(app.core.jobs_completed==jobs and get_node_count()==nodes,"Idle animated scene never grows nodes or rebuilds terrain")
	await paint("water_erase",Vector2(384,327),80,2)
	check(geometry().is_empty(),"Erasing upper water keeps empty edge geometry")
	app._undo();await app.core.flush()
	check(app.core.model.data.water.has(7),"Undo restores upper water cleanly")
	var lake:Dictionary=app.core.model.snapshot().data
	var lake_edges:=PackedFloat32Array()
	for cy in range(1,3):
		for cx in range(2,4):lake_edges.append_array(Boundary.build_chunk(lake,app.core.model.nx,app.core.model.ny,cx,cy,app.core.atlas.water))
	check(lake_edges.is_empty(),"Boundary.build_chunk produces zero legacy waterfall geometry")
	var corrupt:=PackedFloat32Array();corrupt.resize(Boundary.STRIDE*3);corrupt[0]=NAN
	check(Boundary.make_mesh(corrupt)==null,"Nonfinite waterfall geometry is rejected before rendering")
	var m:=Model.new();m.new_map();var b:Dictionary=app.brush.duplicate();b.radius=40.;b.mode="water";b.water=12
	m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),b,0);m.end_stroke();var wi:=8*(m.nx/4+1)+8
	b.mode="cliff";b.level=2;m.begin_stroke();var changed:Dictionary=m.paint_segment(Vector2(128,128),Vector2(128,128),b,0);m.end_stroke()
	check(m.data.water[wi]==0 and changed.water,"Raising a cliff clears buried water and invalidates water fields")
	b.mode="erase";m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),b,2);m.end_stroke()
	check(m.data.water[wi]==0,"Lowering the cliff does not resurrect hidden old water")
	var report:={"version":"3.0.0","passed":passed,"failed":failed,"checks":"legacy IDs, 12 styles, old terrain waterfall removed, Eff waterfall/ripple replacement, bundle loading, native reload, undo, idle bounds and buried water cleanup"}
	print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Effects=preload("res://addons/terrain_atlas/map_effects.gd")
const SharedExport=preload("res://addons/terrain_atlas/editor/shared_export.gd")
var app:Node3D
var passed:=0
var failed:=0
func check(value:bool,label:String):
	if value:passed+=1;print("PASS ",label)
	else:failed+=1;push_error("EFFECT: "+label)
func _initialize():call_deferred("run")
func touch(index:int,position:Vector2,pressed:bool):
	var event:=InputEventScreenTouch.new();event.index=index;event.position=position;event.pressed=pressed
	Input.parse_input_event(event);await process_frame
func run():
	root.size=Vector2i(1440,900);await process_frame
	app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await process_frame;await app.core.flush()
	var jobs:int=app.core.jobs_completed
	var screen:Vector2=app.camera.unproject_position(Vector3(630,0,460))
	app._tool_clicked("effect");await process_frame
	var grid:GridContainer=app.popup.get_child(0).get_child(1).get_child(0)
	check(Effects.NAMES==["Thác nước","Sóng lan"] and grid.get_child_count()==2,"Eff popup exposes ONLY the 2 sprite-sheet presets: Thác nước and Sóng lan")
	var all_icons_loaded:=true
	for idx in range(grid.get_child_count()):
		var btn:Button=grid.get_child(idx)
		if btn.icon==null:all_icons_loaded=false
	check(all_icons_loaded,"Both Thác nước and Sóng lan popup buttons load crisp SVG icons")
	check(Effects.sheet_texture(1).get_size()==Vector2(1536,768) and Effects.sheet_texture(2).get_size()==Vector2(1280,384),"Thác nước (4x2) and Sóng lan (5x2) RGBA8 sprite sheets load cleanly")
	grid.get_child(1).pressed.emit();await process_frame
	check(app.effect_kind==2,"Choosing second popup button selects Sóng lan (kind=2)")
	grid.get_child(0).pressed.emit();await process_frame
	check(app.effect_kind==1,"Choosing first popup button selects Thác nước (kind=1)")
	await touch(0,screen,true)
	check(app.village.layout.effects.is_empty(),"Touch stamp waits for release so a pinch cannot add an accidental effect")
	await touch(1,screen+Vector2(80,0),true);await touch(1,screen+Vector2(80,0),false);await touch(0,screen,false)
	check(app.village.layout.effects.is_empty(),"Two-finger gesture never adds an effect")
	await touch(0,screen,true);await touch(0,screen,false)
	check(app.village.layout.effects.size()==1 and app.village.layout.effects[0].kind==1,"One-finger touch adds Thác nước")
	check(app.core.jobs_completed==jobs,"Adding effects does not rebuild terrain")
	app._select_tool("effect_move")
	var q:PackedVector2Array=app._effect_quad(0);var grab:Vector2=(q[0]+q[2])*.5
	app._begin(grab);var point:Vector2=Vector2(app.village.layout.effects[0].point[0],app.village.layout.effects[0].point[1]);app._drag(grab)
	check(point.distance_to(Vector2(app.village.layout.effects[0].point[0],app.village.layout.effects[0].point[1]))<.01,"Effect drag preserves grab offset without jumping")
	app._drag(grab+Vector2(55,20));app._end(grab+Vector2(55,20))
	check(point.distance_to(Vector2(app.village.layout.effects[0].point[0],app.village.layout.effects[0].point[1]))>10,"Dragging moves effect data and its existing sprite")
	app._set_effect_value("tint",2);app._set_effect_value("speed",2.0);app._set_effect_value("width",150);app._set_effect_value("length",2.2)
	check(app.village.layout.effects[0].tint==2 and app.village.layout.effects[0].speed==2 and app._effect_node(0).pixel_size==150 and is_equal_approx(app._effect_node(0).scale.y,2.2),"Tint, speed, size and length controls update the selected waterfall")
	app._set_effect_value("enabled",false);check(not app._effect_node(0).visible,"Disabling an effect hides its visual")
	app._set_effect_value("enabled",true)
	app._set_effect_value("tint",0);app._set_effect_value("speed",1.0)

	# Place Sóng lan (2) and a second Thác nước (1) with different width & length, verifying material sharing
	app._select_tool("effect");app.popup.hide();app.scrim.hide()
	app.effect_kind=2;app.prop_width=96.0
	var wr_scr:Vector2=app.camera.unproject_position(Vector3(360,0,320))
	app._begin(wr_scr);app._end(wr_scr)
	var mat_count_before:int=app.village._sprite_materials.size()
	app.effect_kind=1;app.prop_width=180.0
	var wf2_scr:Vector2=app.camera.unproject_position(Vector3(520,0,540))
	app._begin(wf2_scr);app._end(wf2_scr)
	app._stretch_selected_effect(2.5)
	check(app.village.layout.effects.size()==3 and app.village._sprite_materials.size()==mat_count_before,"Multiple waterfalls of different widths and lengths share 1 GPU ShaderMaterial")
	check(is_equal_approx(app._effect_node(1).scale.y,0.75),"Sóng lan preserves 4:3 splash aspect ratio")

	var save_path:="user://effects-test.atlasmap"
	check(app.save_editable(save_path)==OK,"Map with Thác nước and Sóng lan saves")
	var saved=JSON.parse_string(FileAccess.get_file_as_string(save_path))
	check(saved.layout.effects.size()==3 and is_equal_approx(float(saved.layout.effects[2].length),2.5),"Editable save preserves independent effect settings and length")
	app._clear();await app.core.flush();app.dialog_action="open";await app._file_selected(save_path);await app.core.flush()
	check(app.village.layout.effects.size()==3 and is_equal_approx(app._effect_node(2).scale.y,2.5),"Saved map reopens with reusable effect nodes and stretched waterfall scale")
	var game_path:="user://effects-game/terrain.zip";DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(game_path.get_base_dir()))
	check(await app.export_game(game_path)==OK,"Native game export with effects succeeds")
	var exported=JSON.parse_string(FileAccess.get_file_as_string(game_path.get_basename()+"-layout.json"))
	check(exported.effects.size()==3 and exported.effects[0].kind==1 and exported.effects[1].kind==2,"Game layout keeps Thác nước (1) and Sóng lan (2)")
	check(FileAccess.file_exists("user://effects-game/assets/effects/waterfall_sheet.png") and FileAccess.file_exists("user://effects-game/assets/effects/wave_ripple_sheet.png"),"Game export copies waterfall and wave ripple sprite sheets")
	check(await app.export_mobile_bundle("user://effects-game-bundle.zip")==OK,"Phone export creates one portable bundle")
	var zip:=ZIPReader.new();zip.open("user://effects-game-bundle.zip")
	check(zip.file_exists("terrain.zip") and zip.file_exists("terrain-layout.json") and zip.file_exists("assets/effects/waterfall_sheet.png") and zip.file_exists("assets/effects/wave_ripple_sheet.png") and zip.file_exists("addons/terrain_atlas/map_effects.gd"),"Portable bundle includes terrain, layout, effect sheets and effect runtime")
	zip.close()
	var json_dir:=ProjectSettings.globalize_path("user://effects-json-export")
	var jres:=SharedExport.export_download_json(app,"eff_test","Eff Test",json_dir)
	var jparsed=JSON.parse_string(FileAccess.get_file_as_string(str(jres.get("path",""))))
	check(bool(jres.get("success",false)) and jparsed is Dictionary and jparsed.effects.size()==3 and str(jparsed.effects[0].get("image",""))=="image/effects/waterfall_sheet.png" and str(jparsed.effects[1].get("image",""))=="image/effects/wave_ripple_sheet.png" and is_equal_approx(float(jparsed.effects[2].get("length",0.0)),2.5),"Download/map JSON export includes waterfall & wave ripple image paths and length")

	var migrated:Array=Effects.migrate_legacy_list([{"instance":"w1","kind":6,"point":[100,100],"floor":0,"width":90},{"instance":"w2","kind":7,"point":[200,100],"floor":0,"width":90},{"instance":"old_proc","kind":10,"point":[300,100],"floor":0,"width":90}])
	check(migrated.size()==2 and int(migrated[0].kind)==1 and int(migrated[1].kind)==2,"Legacy .atlasmap migration converts 6->1, 7->2 and drops removed procedural kinds")

	app._select_tool("effect_erase")
	while not app.village.layout.effects.is_empty():
		q=app._effect_quad(0);grab=(q[0]+q[2])*.5;app._begin(grab);app._end(grab)
	check(app.village.layout.effects.is_empty(),"Effect erase tool removes all placed effects")
	app._undo();await app.core.flush();check(app.village.layout.effects.size()==1,"Undo restores last erased effect")
	var spec:Dictionary=app.village.layout.effects[0].duplicate(true);spec.kind={}
	check(not Effects.validate(spec),"Malformed effect IDs reject without runtime errors")
	var removed_kind:Dictionary=app.village.layout.effects[0].duplicate(true);removed_kind.kind=3
	check(not Effects.validate(removed_kind),"Removed procedural effect kinds (>=3) reject cleanly")
	var bad_len:Dictionary=app.village.layout.effects[0].duplicate(true);bad_len["length"]=99.0
	check(not Effects.validate(bad_len),"Out-of-range effect length rejects cleanly")
	var layout:Dictionary=app.village.layout.duplicate(true);layout.effects="invalid"
	check(not app.village._validate_layout(layout,app.village.catalog).is_empty(),"Malformed effect lists reject atomically")
	app.village.animations_playing=false;var clock:float=app.village.animation_time;var count:int=get_node_count();jobs=app.core.jobs_completed
	for i in range(6):await process_frame
	check(clock==app.village.animation_time and count==get_node_count() and jobs==app.core.jobs_completed,"Paused effects keep constant nodes, clock and terrain jobs")
	var report:={"passed":passed,"failed":failed,"checks":"2 sprite-sheet presets ONLY (Thác nước & Sóng lan), zero procedural effects, length stretch, shared materials, touch/pinch, move, erase/undo, save/reopen, portable & JSON export, validation"}
	FileAccess.open("res://verification/effects-runtime-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
	print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

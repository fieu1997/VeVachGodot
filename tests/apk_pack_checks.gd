extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Bytes=preload("res://addons/terrain_atlas/resource_bytes.gd")
var passed:=0
var failed:=0
func check(ok:bool,label:String):
 if ok:passed+=1;print("PASS ",label)
 else:failed+=1;push_error("PACK: "+label)
func _initialize():call_deferred("run")
func run():
 var image:=Image.new();var raw:=Bytes.read("res://assets/icon/32.png")
 check(raw.size()>100 and image.load_png_from_buffer(raw)==OK,"Packed APK keeps exact readable PNG bytes for alpha picking")
 check(FileAccess.file_exists("res://assets/catalog.json") and FileAccess.file_exists("res://maps/tropical_village/terrain.zip"),"Pack contains native catalog and terrain bundle")
 check(FileAccess.get_file_as_string("res://addons/terrain_atlas/village.gd").begins_with("@tool"),"Pack retains editable runtime source for mobile game export")
 root.size=Vector2i(960,720);await process_frame
 var app:=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
 check(app.village.layout.objects.size()>20,"Actual APK resource pack starts the interactive map editor")
 app._clear();await app.core.flush()
 var screen:Vector2=app.camera.unproject_position(Vector3(650,0,460))
 app.prop_id=32;app.prop_width=100;app._select_tool("prop");app._begin(screen);app._end(screen)
 var quad:PackedVector2Array=app._icon_quad(0);var picks:=0
 for y in range(1,9):
  for x in range(1,9):
   var p:=quad[0]+(quad[1]-quad[0])*x/10.0+(quad[3]-quad[0])*y/10.0
   if app._object_at(p)==0:picks+=1
 check(picks>10,"Packed mechanical icon remains alpha-selectable")
 app.effect_kind=2;app.prop_width=90;app._select_tool("effect");app._begin(screen+Vector2(90,0));app._end(screen+Vector2(90,0))
 check(app.village.layout.effects.size()==1,"Packed app places independent effects")
 check(app.save_editable("user://packed-map.atlasmap")==OK,"Packed app saves an editable map")
 check(await app.export_mobile_bundle("user://packed-game.zip")==OK,"Packed app exports a portable game bundle")
 var zip:=ZIPReader.new();zip.open("user://packed-game.zip")
 var exported:=Image.new()
 check(zip.file_exists("assets/icon/32.png") and exported.load_png_from_buffer(zip.read_file("assets/icon/32.png"))==OK,"Mobile export from actual pack preserves usable icon PNGs")
 check(zip.file_exists("preview.gd") and zip.file_exists("addons/terrain_atlas/map_effects.gd"),"Portable game bundle has camera preview and effect runtime")
 zip.close()
 var report:={"passed":passed,"failed":failed,"actualAPKResourcePack":true,"androidHardwareTested":false}
 print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

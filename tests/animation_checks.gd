extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const PropAnimation=preload("res://addons/terrain_atlas/prop_animation.gd")
var passed:=0
var failed:=0
func check(ok:bool,label:String):
 if ok:passed+=1;print("PASS ",label)
 else:failed+=1;push_error("ANIMATION CHECK: "+label)
func _initialize():call_deferred("run")
func buttons(node:Node)->Array:
 var result:=[]
 if node is Button:result.append(node)
 for child in node.get_children():result.append_array(buttons(child))
 return result
func sample(app:Node,index:int,opaque:bool,lower:bool=true)->Vector2:
 var quad:PackedVector2Array=app._icon_quad(index);var node:Sprite3D=app._icon_node(index)
 var entry:Dictionary=app.village.catalog.icon[int(node.get_meta("asset_id"))-1]
 var path:String=entry.animation.file if entry.get("animation",{}).has("file") else entry.file
 var image:=Image.new();image.load_png_from_buffer(FileAccess.get_file_as_bytes("res://"+path))
 for y in range(80 if lower else 5,96,3):
  for x in range(8,93,3):
   var uv:=Vector2(x,y)/100.0;var alpha:=PropAnimation.alpha_at(node,uv,image,app.village.animation_time)
   if (alpha>.8 if opaque else alpha<.01):return quad[0]+(quad[1]-quad[0])*uv.x+(quad[3]-quad[0])*uv.y
 return Vector2(-1,-1)
func run():
 root.size=Vector2i(1440,900);await process_frame
 var app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
 app.village.layout.objects=[];app.village.layout.bridges=[];app.village.layout.stairs=[];app._refresh_objects()
 app._tool_clicked("prop")
 check(app.popup.visible,"Add icon opens numbered asset popup")
 var picker_buttons:=buttons(app.popup)
 check(picker_buttons.size()==40,"Picker contains all reusable icon IDs")
 picker_buttons[6].pressed.emit()
 check(app.prop_id==7 and not app.popup.visible,"Actual popup callback chooses windmill ID 7")
 app.prop_width=130
 var anchor:=Vector2(940,555);var screen:Vector2=app.camera.unproject_position(Vector3(anchor.x,0,anchor.y))
 app._begin(screen);app._end(screen)
 check(app.village.layout.objects.size()==1,"Tap places the selected icon")
 var sprite:Sprite3D=app._icon_node(0)
 check(sprite.get_meta("animation_kind")=="windmill" and sprite.material_override.shader==PropAnimation.SHADER,"Placed windmill automatically uses moving rotor asset")
 var click:=sample(app,0,true)
 check(click.x>=0 and app._object_at(click)==0,"Alpha picking selects opaque part of mechanical icon")
 var empty:=sample(app,0,false,false)
 check(empty.x>=0 and app._object_at(empty)==-1,"Transparent icon margin never captures touch")
 var before:Vector2=Vector2(app.village.layout.objects[0].point[0],app.village.layout.objects[0].point[1])
 app._select_tool("move");app._begin(click);app._drag(click)
 check(Vector2(app.village.layout.objects[0].point[0],app.village.layout.objects[0].point[1]).distance_to(before)<.02,"Grabbing off-center does not jump icon to the cursor")
 var destination:=Vector2(970,40);var elevation:=.3
 var dest_floor:int=app.core.model.floor_at(destination)
 var dest_screen:Vector2=app.camera.unproject_position(Vector3(destination.x,dest_floor*36*app.village.terrain.scale.y+elevation,destination.y))+app.move_grab_screen
 app._drag(dest_screen);app._end(dest_screen)
 var moved:Dictionary=app.village.layout.objects[0]
 check(Vector2(moved.point[0],moved.point[1]).distance_to(destination)<.05 and int(moved.floor)==dest_floor,"Drag preserves grab offset and follows destination cliff floor")
 check(is_equal_approx(app._icon_node(0).position.y,dest_floor*72+elevation),"Visual anchor moves onto selected floor")
 app._undo();check(Vector2(app.village.layout.objects[0].point[0],app.village.layout.objects[0].point[1]).distance_to(before)<.02,"Undo restores icon position")
 app._redo();check(int(app.village.layout.objects[0].floor)==dest_floor,"Redo restores moved icon floor")
 await app.core.flush()
 app._select_tool("prop");app.prop_id=32;app.prop_width=125
 var p:=Vector2(1120,610);screen=app.camera.unproject_position(Vector3(p.x,0,p.y));app._begin(screen);app._end(screen)
 check(app.village.layout.objects.size()==2 and app._icon_node(1).get_meta("animation_kind")=="waterwheel","Water wheel uses separate support and rotor automatically")
 var click_a:=sample(app,0,true);var click_b:=sample(app,1,true)
 app._select_tool("prop_erase");app._begin(click_a);app._drag(click_b);app._end(click_b)
 check(app.village.layout.objects.is_empty(),"Erase gesture removes both swept icons")
 app._undo();check(app.village.layout.objects.size()==2,"Undo restores a whole icon erase gesture")
 await app.core.flush()
 app.selected_instance=app.village.layout.objects[0].instance;app._set_icon_animation(false,.5)
 check(app.village.layout.objects[0].animation=={"enabled":false,"speed":.5},"Selected icon stores independent animation settings")
 check(app._icon_node(0).material_override.get_shader_parameter("animation_enabled")==false,"Disabling one icon changes its own shader")
 check(app._icon_node(1).material_override.get_shader_parameter("animation_enabled")==true,"Disabling windmill leaves water wheel running")
 app._set_animation_speed(2.0);app._toggle_animation()
 var clock:float=app.village.animation_time;var water_clock:float=app.village.terrain._clock
 for tick in range(6):await process_frame
 check(app.village.animation_time==clock and app.village.terrain._clock==water_clock,"Global pause freezes props and terrain water together")
 var save_path:="user://animation-check.atlasmap"
 check(app.save_editable(save_path)==OK,"Animated editable map saves")
 app.dialog_action="open";await app._file_selected(save_path);await app.core.flush()
 check(not app.village.animations_playing and app.village.animation_speed==2.0,"Open restores paused map and global speed")
 check(app.village.layout.objects[0].animation.enabled==false and app.village.layout.objects[0].animation.speed==.5,"Open restores icon-specific settings")
 var jobs:int=app.core.jobs_completed;var revision:int=app.core.model.revision
 app._toggle_animation();revision=app.core.model.revision
 for tick in range(6):await process_frame
 check(app.core.jobs_completed==jobs and app.core.model.revision==revision,"Animation frames never modify terrain or replay brush history")
 var invalid:Dictionary=app.village.layout.duplicate(true);invalid.objects[0].animation.speed="bad"
 check(not app.village._validate_layout(invalid,app.village.catalog).is_empty(),"Malformed animation settings rejected safely")
 var export_path:="user://animation-terrain.zip"
 check(await app.export_game(export_path)==OK,"Animated map exports terrain and separate layout")
 check(FileAccess.get_file_as_bytes("user://assets/animation/machinery.png")==FileAccess.get_file_as_bytes("res://assets/animation/machinery.png"),"Export includes exact reusable animation sheet")
 check(FileAccess.file_exists("user://assets/animation/metadata.json"),"Export includes part pivots and source metadata")
 var exported=JSON.parse_string(FileAccess.get_file_as_string("user://animation-terrain-layout.json"))
 check(exported.objects[0].animation.enabled==false and exported.animation_settings.speed==2.0,"Exported game layout preserves animation options")
 var foliage:=0
 for entry in app.village.catalog.icon:
  if entry.get("animation",{}).get("kind")=="foliage":foliage+=1
 check(foliage==9,"Trees, bushes and flowers have reusable gentle sway")
 app.queue_free();await process_frame
 var report:={"passed":passed,"failed":failed,"checks":"actual picker callback, alpha hit testing, grab offset, floor-aware drag, swept erase and undo, map and per-icon animation settings, save/open/export, no terrain rebuild per animation frame"}
 FileAccess.open("res://verification/animation-runtime-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
 print(JSON.stringify(report));quit(1 if failed else 0)

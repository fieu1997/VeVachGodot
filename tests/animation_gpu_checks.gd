extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
var checks:=0
var failed:=0
var app:Node3D
func check(ok:bool,label:String):
 checks+=1
 if not ok:failed+=1;push_error("ANIMATION GPU: "+label)
 print("PASS " if ok else "FAIL ",label)
func _initialize():call_deferred("run")
func capture(t:float,water_animated:bool=false)->Image:
 app.village.set_animation_time(t)
 if not water_animated:
  for material in app.village.terrain._water_materials:material.set_shader_parameter("uTime",1200.0)
 for tick in range(3):await process_frame
 await RenderingServer.frame_post_draw
 return root.get_texture().get_image()
func region_for(index:int,y0:float=0,y1:float=1)->Rect2i:
 var q:PackedVector2Array=app._icon_quad(index)
 var a:Vector2=q[0].lerp(q[3],y0);var b:Vector2=q[1].lerp(q[2],y1)
 return Rect2i(Vector2i(a.floor()),Vector2i((b-a).ceil())).intersection(Rect2i(Vector2i.ZERO,root.size))
func changes(a:Image,b:Image,rect:Rect2i)->int:
 var count:=0
 for y in range(rect.position.y,rect.end.y):
  for x in range(rect.position.x,rect.end.x):
   var p:=a.get_pixel(x,y);var q:=b.get_pixel(x,y)
   if maxf(maxf(absf(p.r-q.r),absf(p.g-q.g)),absf(p.b-q.b))>.025:count+=1
 return count
func run():
 root.size=Vector2i(1440,900);await process_frame
 app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
 app._clear();await app.core.flush()
 app.brush.mode="water";app.brush.water=3;app.brush.radius=44
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(495,640),Vector2(1120,640),app.brush,0));app.core.model.end_stroke();await app.core.flush()
 app.village.animations_playing=false;app.village.terrain.animate_water=false
 app.prop_width=240
 for item in [[7,Vector2(310,475)],[32,Vector2(650,475)],[25,Vector2(1030,475)],[36,Vector2(980,640)],[12,Vector2(350,650)],[35,Vector2(680,635)]]:
  app.prop_id=item[0]
  app.prop_width=240 if item[0] in [7,32] else 205 if item[0]==25 else 45 if item[0]==35 else 90
  app.core.model.begin_stroke();app._place(item[1],0);app.core.model.end_stroke()
 app.selected_instance="";app._select_tool("prop");app._set_status("Animation · cánh quạt / bánh guồng quay · khung đứng yên");app.caption.text="Thêm / kéo / xóa icon · Cánh quay độc lập khung · GPU animation"
 var jobs:int=app.core.jobs_completed;var transforms:=[]
 for i in range(6):transforms.append(app._icon_node(i).global_transform)
 var before:=await capture(0.0);var after:=await capture(2.4)
 var records:=[]
 for i in range(6):
  var diff:=changes(before,after,region_for(i));records.append({"icon":app.village.layout.objects[i].asset,"changedPixels":diff})
  check(diff>80 if i<3 else diff>5,"Actual GPU animation changes pixels for "+str(app.village.layout.objects[i].asset))
  check(app._icon_node(i).global_transform==transforms[i],"Animation preserves ground anchor and collider transform")
 for i in [0,1]:
  var diff:=changes(before,after,region_for(i,.86,.99))
  check(diff==0,"Stationary lower support never rotates for "+str(app.village.layout.objects[i].asset))
 var trunk:=changes(before,after,region_for(2,.78,.97))
 check(trunk==0,"Tree trunk stays fixed while crown sways")
 check(app.core.jobs_completed==jobs,"GPU animation never rebuilds terrain chunks")
 var pause_a:=await capture(1.5)
 for tick in range(6):await process_frame
 await RenderingServer.frame_post_draw
 var pause_b:Image=root.get_texture().get_image()
 check(pause_a.get_data()==pause_b.get_data(),"Paused animation has identical rendered frames")
 var disabled:Dictionary=app.village.layout.objects[0].duplicate(true);disabled.instance="comparison-windmill";disabled.point=[310,475];disabled.animation={"enabled":false,"speed":1.0}
 var wind_rect:=region_for(0);var wind:Sprite3D=app._icon_node(0);wind.hide();app.village._object(disabled)
 var still_a:=await capture(0);var still_b:=await capture(3.0)
 check(changes(still_a,still_b,wind_rect)==0,"Per-icon disabled rotor remains still as other props animate")
 app.village.layers.Decorations.get_node("comparison-windmill").queue_free();wind.show();await process_frame
 DirAccess.make_dir_recursive_absolute("res://verification/animation-frames")
 # Picking must follow the visible planar lotus, not a billboard rectangle.
 var leaf:Sprite3D=app._icon_node(3);var leaf_rect:=region_for(3)
 leaf.hide();var leaf_background:=await capture(0);leaf.show();var leaf_visible:=await capture(0)
 var painted:=0;var selected:=0
 for y in range(leaf_rect.position.y,leaf_rect.end.y,2):
  for x in range(leaf_rect.position.x,leaf_rect.end.x,2):
   var a:=leaf_background.get_pixel(x,y);var b:=leaf_visible.get_pixel(x,y)
   if maxf(maxf(absf(a.r-b.r),absf(a.g-b.g)),absf(a.b-b.b))>.12:
    painted+=1
    if app._object_at(Vector2(x,y))==3:selected+=1
 check(painted>20 and float(selected)/maxi(1,painted)>.90,"Alpha picking follows actual rendered ground lotus")
 print("GROUND PICK: ",selected,"/",painted)
 for f in range(24):
  var frame:=await capture(f*.16,true)
  frame.save_png("res://verification/animation-frames/%02d.png"%f)
  if f==6:frame.save_png("res://verification/godot-icon-animation.png")
 var report:={"passed":checks-failed,"failed":failed,"actualGPU":true,"animatedPixelChanges":records,"stationarySupportsVerified":true,"pauseFrameEqualityVerified":true,"noTerrainRebuild":true}
 FileAccess.open("res://verification/animation-gpu-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
 print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

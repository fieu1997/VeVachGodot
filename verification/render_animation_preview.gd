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
 DirAccess.make_dir_recursive_absolute("res://verification/animation-preview-frames")
 for f in range(180):
  var frame:=await capture(f/15.0,true)
  frame.save_png("res://verification/animation-preview-frames/%03d.png"%f)
 print("Rendered 180 real GPU frames, 12 seconds at 15fps")
 app.queue_free();await process_frame;quit()

extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Volume=preload("res://addons/terrain_atlas/waterwheel_volume.gd")
var app:Node3D
var checks:=0
var failed:=0
func check(ok:bool,label:String):
 checks+=1
 if not ok:failed+=1;push_error("VOLUME GPU: "+label)
 print("PASS " if ok else "FAIL ",label)
func _initialize():call_deferred("run")
func capture(t:float,debug:int)->Image:
 app.village.set_animation_time(t);app._icon_node(0).material_override.set_shader_parameter("wheel_debug",debug)
 for i in range(3):await process_frame
 await RenderingServer.frame_post_draw
 return root.get_texture().get_image()
func screen(p:Vector2)->Vector2:
 var q:PackedVector2Array=app._icon_quad(0);var uv:=p/Volume.CANVAS
 return q[0]+(q[1]-q[0])*uv.x+(q[3]-q[0])*uv.y
func measure(image:Image)->Dictionary:
 var lo:=Vector2i(image.get_width(),image.get_height());var hi:=Vector2i.ZERO;var center:=Vector2.ZERO;var n:=0
 for y in range(image.get_height()):
  for x in range(image.get_width()):
   if image.get_pixel(x,y).a>.8:
    n+=1;center+=Vector2(x,y);lo.x=mini(lo.x,x);lo.y=mini(lo.y,y);hi.x=maxi(hi.x,x);hi.y=maxi(hi.y,y)
 return {"count":n,"center":center/maxi(1,n),"box":Rect2i(lo,hi-lo+Vector2i.ONE)}
func changed(a:Image,b:Image)->int:
 var n:=0
 for y in range(a.get_height()):
  for x in range(a.get_width()):
   var p:=a.get_pixel(x,y);var q:=b.get_pixel(x,y)
   if maxf(maxf(absf(p.r-q.r),absf(p.g-q.g)),absf(p.b-q.b))>.07:n+=1
 return n
func run():
 root.size=Vector2i(1440,900);root.transparent_bg=true;await process_frame
 app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await app.core.flush()
 app.village.animations_playing=false;app.village.terrain.animate_water=false
 app.prop_id=32;app.prop_width=440;app.core.model.begin_stroke();app._place(Vector2(650,580),0);app.core.model.end_stroke()
 app.selected_instance="";app.marker.hide();app.get_node("EditorUI").hide();app.village.terrain.hide()
 var node:Sprite3D=app._icon_node(0);var original:=node.global_transform;var jobs:int=app.core.jobs_completed
 var front_bounds:=[];var offsets:=[];var front_zero:Image
 var expected:Vector2=screen(Volume.PIVOT+Volume.DEPTH)-screen(Volume.PIVOT)
 for t in [0.0,4.5,9.0,13.5]:
  var front:=await capture(t,1);var rear:=await capture(t,2)
  var f:=measure(front);var r:=measure(rear)
  check(f.count>3000 and float(f.box.size.x)/f.box.size.y<.78,"Front wheel remains an oblique ellipse at phase "+str(t))
  var offset:Vector2=r.center-f.center
  check(offset.distance_to(expected)<2.0 and offset.x>35 and offset.y< -8,"Rear ring preserves visible fixed axial depth at phase "+str(t))
  front_bounds.append(f.box.size);offsets.append([offset.x,offset.y])
  if t==0:front_zero=front
 check(changed(front_zero,await capture(4.5,1))>500,"Spokes actually rotate inside the fixed projection")
 var smallest:=Vector2i(9999,9999);var largest:=Vector2i.ZERO
 for size in front_bounds:smallest.x=mini(smallest.x,size.x);smallest.y=mini(smallest.y,size.y);largest.x=maxi(largest.x,size.x);largest.y=maxi(largest.y,size.y)
 check(largest.x-smallest.x<9 and largest.y-smallest.y<9,"Angle does not swing or flatten as the rotor turns")
 var sides:=await capture(2,3);check(measure(sides).count>1500,"Wooden surfaces visibly connect the two rings")
 var frame:=await capture(0,4);var frame_after:=await capture(9,4)
 check(frame.get_data()==frame_after.get_data(),"Foreground axle, post and support remain pixel-identical while rotor turns")
 var rigid:=await capture(3,0);var visible:=0;var picked:=0;var holes:=0;var correct_holes:=0
 var quad:PackedVector2Array=app._icon_quad(0);var box:=Rect2i(Vector2i(quad[0]),Vector2i(quad[2]-quad[0]))
 for y in range(box.position.y,box.end.y,3):
  for x in range(box.position.x,box.end.x,3):
   if x<0 or y<0 or x>=root.size.x or y>=root.size.y:continue
   var alpha:=rigid.get_pixel(x,y).a;var hit:int=app._object_at(Vector2(x,y))
   if alpha>.8:
    visible+=1
    if hit==0:picked+=1
   elif alpha<.001:
    holes+=1
    if hit==-1:correct_holes+=1
 check(visible>500 and float(picked)/visible>.98,"Actual rendered rear ring, bucket sides and front supports are all selectable")
 check(holes>500 and float(correct_holes)/holes>.98,"Transparent gaps remain transparent to icon picking")
 check(node.global_transform==original and app.core.jobs_completed==jobs,"Volumetric animation leaves anchor, collider and terrain untouched")
 rigid.save_png("res://verification/godot-wheel-volume-isolated.png");sides.save_png("res://verification/godot-wheel-volume-sides.png")
 var report:={"passed":checks-failed,"failed":failed,"actualGPU":true,"fourRotationPhasesChecked":true,"frontBounds":front_bounds,"rearOffsets":offsets,"pickedRigidPixels":picked,"renderedRigidPixels":visible,"correctTransparentSamples":correct_holes,"transparentSamples":holes,"staticForegroundFrameVerified":true}
 FileAccess.open("res://verification/wheel-volume-gpu-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
 print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

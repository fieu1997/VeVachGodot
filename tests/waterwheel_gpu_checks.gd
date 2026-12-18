extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Water=preload("res://addons/terrain_atlas/waterwheel_water.gd")
const PropAnimation=preload("res://addons/terrain_atlas/prop_animation.gd")
var app:Node3D
var checks:=0
var failed:=0
func check(ok:bool,label:String):
 checks+=1
 if not ok:failed+=1;push_error("WHEEL GPU: "+label)
 print("PASS " if ok else "FAIL ",label)
func _initialize():call_deferred("run")
func capture(t:float,wet:bool=true,waves:bool=false)->Image:
 app.village.set_animation_time(t)
 var main:ShaderMaterial=app._icon_node(0).material_override
 main.set_shader_parameter("wheel_water",wet)
 var effects:Sprite3D=app._icon_node(0).get_node_or_null("WaterDischarge")
 if effects:
  effects.visible=int(main.get_shader_parameter("wheel_debug"))==0
  var effect_material:ShaderMaterial=effects.material_override
  for key in ["animation_speed","animation_enabled"]:effect_material.set_shader_parameter(key,main.get_shader_parameter(key))
  effect_material.set_shader_parameter("wheel_water",wet)
 if not waves:
  for m in app.village.terrain._water_materials:m.set_shader_parameter("uTime",1200.0)
 for tick in range(3):await process_frame
 await RenderingServer.frame_post_draw
 return root.get_texture().get_image()
func screen(p:Vector2)->Vector2:
 var quad:PackedVector2Array=app._icon_quad(0);var uv:=p/Vector2(627,704)
 return quad[0]+(quad[1]-quad[0])*uv.x+(quad[3]-quad[0])*uv.y
func blue_change(a:Image,b:Image,p:Vector2,radius:int=2)->bool:
 var c:=Vector2i(p)
 for y in range(c.y-radius,c.y+radius+1):
  for x in range(c.x-radius,c.x+radius+1):
   if x<0 or y<0 or x>=a.get_width() or y>=a.get_height():continue
   var before:=a.get_pixel(x,y);var after:=b.get_pixel(x,y)
   if after.g>after.r*1.25 and after.b>after.r*1.25 and maxf(absf(after.g-before.g),absf(after.r-before.r))>.04:return true
 return false
func water_pixels(a:Image,b:Image,rect:Rect2i)->int:
 var count:=0
 rect=rect.intersection(Rect2i(Vector2i.ZERO,root.size))
 for y in range(rect.position.y,rect.end.y):
  for x in range(rect.position.x,rect.end.x):
   var before:=a.get_pixel(x,y);var after:=b.get_pixel(x,y)
   if after.g>after.r+.025 and after.b>after.r+.03 and maxf(absf(after.r-before.r),absf(after.g-before.g))>.065:count+=1
 return count
func region(index:int,y0:float=0,y1:float=1)->Rect2i:
 var q:PackedVector2Array=app._icon_quad(index);var a:=q[0].lerp(q[3],y0);var b:=q[1].lerp(q[2],y1)
 return Rect2i(Vector2i(a.floor()),Vector2i((b-a).ceil())).intersection(Rect2i(Vector2i.ZERO,root.size))
func changes(a:Image,b:Image,rect:Rect2i)->int:
 var n:=0
 for y in range(rect.position.y,rect.end.y):
  for x in range(rect.position.x,rect.end.x):
   var p:=a.get_pixel(x,y);var q:=b.get_pixel(x,y)
   if maxf(maxf(absf(p.r-q.r),absf(p.g-q.g)),absf(p.b-q.b))>.04:n+=1
 return n
func run():
 root.size=Vector2i(1440,900);await process_frame
 app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await app.core.flush()
 var brush:Dictionary=app.brush.duplicate();brush.mode="water";brush.water=3;brush.radius=85
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(490,570),Vector2(810,570),brush,0));app.core.model.end_stroke();await app.core.flush()
 app.village.animations_playing=false;app.village.terrain.animate_water=false
 for item in [[32,Vector2(650,570),300],[32,Vector2(1030,570),180],[7,Vector2(300,570),240]]:
  app.prop_id=item[0];app.prop_width=item[2];app.core.model.begin_stroke();app._place(item[1],0);app.core.model.end_stroke()
 app.selected_instance="";app._select_tool("prop");app._set_status("Guồng nước · múc → qua đỉnh → đi xuống → rót ở chân");app.caption.text="Giữ nước qua đỉnh và nửa vòng đi xuống · chỉ rót gần chân"
 check(app._icon_node(0).get_meta("wheel_water") and not app._icon_node(1).get_meta("wheel_water"),"Only the actual river wheel enables water")
 var bare:=await capture(3,false);var wet:=await capture(3,true)
 check(changes(bare,wet,region(0))>80,"Real GPU renders carried water and continuous falling ribbons")
 check(changes(bare,wet,region(1))==0,"Nearby dry wheel has no accidental water overlay")
 for angle in [2.2,2.75,3.4,4.0,4.712,5.3,6.2,6.4,6.8]:
  var t:float=(angle-PI*.5)*18/TAU
  var without:=await capture(t,false);var with_water:=await capture(t,true)
  var at:Vector2=screen(Water.bucket(t,1,0).position)
  check(blue_change(without,with_water,at),"Water remains inside the bucket through ascent, crest and descent: angle "+str(angle))
 var drained:float=(7.38-PI*.5)*18/TAU
 var empty_a:=await capture(drained,false);var empty_b:=await capture(drained,true)
 check(not blue_change(empty_a,empty_b,screen(Water.bucket(drained,1,0).position)),"Bucket is empty only after foot release, before pickup")
 var jets:=0;var eligible:=0;var omega:=TAU/18.0;var drain:float=(Water.EMPTY-Water.RELEASE)/omega
 var material:ShaderMaterial=app._icon_node(0).material_override
 material.set_shader_parameter("wheel_debug",5)
 for fraction in [.08,.3,.55,.8]:
  var emission:float=drain*fraction
  var flight:float=Water.flight(emission,1)
  for age_fraction in [.15,.4,.7,.9]:
   var age:float=flight*age_fraction;var t:float=(Water.RELEASE-PI*.5)/omega+emission+age
   var at:Vector2=Water.parcel(emission,age,1).position
   eligible+=1
   var without:=await capture(t,false);var with_water:=await capture(t,true)
   if blue_change(without,with_water,screen(at),2):jets+=1
 check(eligible==16 and jets==eligible,"Foot pours follow all tested gravity trajectories down to the pond")
 print("FOOT POUR GPU: ",jets,"/",eligible," samples")
 var above_foot_pixels:=0;var foot_only_pixels:=0
 # Isolate discharge from carried water: there must be no free stream at the
 # crest or over the upper/middle wheel, at any bucket phase or tested speed.
 for speed in [.5,1.0,3.0]:
  material.set_shader_parameter("animation_speed",speed)
  var phase_drain:float=(Water.EMPTY-Water.RELEASE)/(omega*speed)
  for fraction in [.1,.45,.8]:
   var clock:float=(Water.RELEASE-PI*.5)/(omega*speed)+phase_drain*fraction
   var off:=await capture(clock,false);var on:=await capture(clock,true)
   var top:=screen(Vector2(50,30));var cutoff:=screen(Vector2(555,480))
   var above:=Rect2i(Vector2i(top),Vector2i(cutoff-top))
   above_foot_pixels+=water_pixels(off,on,above)
   foot_only_pixels+=water_pixels(off,on,region(0))
 check(above_foot_pixels==0,"Isolated stream never flows from the crest or across the upper wheel")
 check(foot_only_pixels>200,"Isolated discharge remains visible near the foot at slow, normal and fast speeds")
 material.set_shader_parameter("wheel_debug",0);material.set_shader_parameter("animation_speed",1.0)
 var pour_clock:float=(Water.RELEASE-PI*.5)/omega+.24
 var pour_bare:=await capture(pour_clock,false);var pour_on:=await capture(pour_clock,true)
 var rows:=0;var expected_rows:=0
 var first:=Vector2(99999,99999);var last:=Vector2.ZERO
 for i in range(20):
  var age:float=.012+i*.011;var emission:float=.24-age
  if emission<0 or age>Water.flight(emission,1):continue
  var at:Vector2=Water.parcel(emission,age,1).position;var pos:=screen(at)
  expected_rows+=1;first.x=minf(first.x,pos.x);first.y=minf(first.y,pos.y);last.x=maxf(last.x,pos.x);last.y=maxf(last.y,pos.y)
  if blue_change(pour_bare,pour_on,pos,2):rows+=1
 var jet_rect:=Rect2i(Vector2i(first)-Vector2i(7,7),Vector2i(last-first)+Vector2i(15,15))
 var visible_stream_pixels:=water_pixels(pour_bare,pour_on,jet_rect)
 check(expected_rows>=14 and rows==expected_rows and last.y-first.y>6 and last.y-first.y<90,"Continuous short foot ribbon falls toward the pond without a long upper jet")
 check(visible_stream_pixels>=120,"Foot discharge has a readable body at normal icon scale")
 pour_on.save_png("res://verification/godot-foot-pour.png")
 for speed in [.5,2.0,3.0]:
  app._icon_node(0).material_override.set_shader_parameter("animation_speed",speed)
  var t:float=(3.1-PI*.5)*18/(TAU*speed)
  var without:=await capture(t,false);var with_water:=await capture(t,true)
  check(blue_change(without,with_water,screen(Water.bucket(t,speed,0).position)),"Carried water stays synchronized at icon speed "+str(speed))
  var current_omega:float=TAU*speed/18;var emission:float=(Water.EMPTY-Water.RELEASE)/current_omega*.35;var visible:=0
  for age_fraction in [.2,.5,.8]:
   var age:float=Water.flight(emission,speed)*age_fraction
   var clock:float=(Water.RELEASE-PI*.5)/current_omega+emission+age
   var off:=await capture(clock,false);var on:=await capture(clock,true)
   if blue_change(off,on,screen(Water.parcel(emission,age,speed).position),3):visible+=1
  check(visible>=1,"Foot release stays in phase at icon speed "+str(speed))
 app._icon_node(0).material_override.set_shader_parameter("animation_speed",1.0)
 var a:=await capture(3,false);var b:=await capture(7,false)
 check(changes(a,b,region(0,.89,.98))==0,"Water effects preserve stationary lower supports")
 var freeze_a:=await capture(4)
 for tick in range(6):await process_frame
 await RenderingServer.frame_post_draw
 var freeze_b:Image=root.get_texture().get_image()
 check(freeze_a.get_data()==freeze_b.get_data(),"Global pause freezes wheel, buckets, streams and ripples together")
 material=app._icon_node(0).material_override;material.set_shader_parameter("animation_enabled",false)
 var off_a:=await capture(3);var off_b:=await capture(9)
 check(changes(off_a,off_b,region(0))==0,"Per-icon pause also freezes its water effects")
 material.set_shader_parameter("animation_enabled",true)
 app.village.layout.objects[0].width=104;app._refresh_objects()
 app.village.animations_playing=false;app.village.terrain.animate_water=false
 var small_bare:=await capture(pour_clock,false);var small_on:=await capture(pour_clock,true)
 var small_first:=Vector2(99999,99999);var small_last:=Vector2.ZERO
 for i in range(20):
  var age:float=.012+i*.011;var emission:float=.24-age
  if emission<0 or age>Water.flight(emission,1):continue
  var pos:=screen(Water.parcel(emission,age,1).position)
  small_first.x=minf(small_first.x,pos.x);small_first.y=minf(small_first.y,pos.y);small_last.x=maxf(small_last.x,pos.x);small_last.y=maxf(small_last.y,pos.y)
 var small_rect:=Rect2i(Vector2i(small_first)-Vector2i(3,3),Vector2i(small_last-small_first)+Vector2i(7,7))
 var small_stream_pixels:=water_pixels(small_bare,small_on,small_rect)
 check(small_last.y-small_first.y>2 and small_last.y-small_first.y<35 and small_stream_pixels>12,"Short discharge remains readable at the actual village icon width of 104")
 small_on.save_png("res://verification/godot-foot-pour-map-scale.png")
 app.village.layout.objects[0].width=300;app._refresh_objects()
 app.village.animations_playing=false;app.village.terrain.animate_water=false
 var jobs:int=app.core.jobs_completed
 var preview:=await capture(pour_clock,true,true);preview.save_png("res://verification/godot-waterwheel.png")
 if failed==0 and "--waterwheel-clip" in OS.get_cmdline_user_args():
  DirAccess.make_dir_recursive_absolute("res://verification/waterwheel-frames")
  for f in range(216):
   var frame:=await capture(f/12.0,true,true)
   frame.save_png("res://verification/waterwheel-frames/%03d.png"%f)
 check(app.core.jobs_completed==jobs,"Water animation never rebuilds terrain chunks")
 var report:={"passed":checks-failed,"failed":failed,"actualGPU":true,"visibleFootTrajectorySamples":jets,"testedFootTrajectorySamples":eligible,"readableRibbonSamples":rows,"expectedRibbonSamples":expected_rows,"visibleFootStreamPixels":visible_stream_pixels,"villageScaleFootStreamPixels":small_stream_pixels,"freeStreamPixelsAboveFoot":above_foot_pixels,"isolatedFootPixelsAcrossSpeeds":foot_only_pixels,"bucketSamples":9,"dryWheelChecked":true,"stationarySupportsVerified":true,"pauseFrameEqualityVerified":true}
 FileAccess.open("res://verification/waterwheel-gpu-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
 print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

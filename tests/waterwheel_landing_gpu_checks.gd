extends "res://tests/waterwheel_gpu_checks.gd"
var water_image:Image
var records:=[]
func receiver(x:float)->Dictionary:
 var sprite:Sprite3D=app._icon_node(0)
 var pixels:=sprite.texture.get_width()*sprite.pixel_size/627.0
 var rows:=sprite.texture.get_height()*sprite.pixel_size*sprite.global_basis.y.length()/704.0
 var column:Vector3=sprite.global_position+app.camera.global_basis.x*(x-313.5)*pixels
 var map:Vector3=app.village.terrain.to_local(column)
 var terrain=app.village.terrain
 var point:=Vector2(map.x,map.z);var level:int=terrain.get_floor_level(point)
 if level<0:return {"valid":false}
 var wet:=false
 if water_image:
  var nx:=water_image.get_width();var ny:=water_image.get_height()/5
  var tile:=Vector2i(floori(point.x/16),floori(point.y/16))
  var mask:=roundi(water_image.get_pixel(clampi(tile.x,0,nx-1),clampi(tile.y+level*ny,0,water_image.get_height()-1)).r*255)
  wet=terrain._shape(mask,(point/16)-Vector2(tile))
 var world:Vector3=terrain.to_global(Vector3(map.x,level*36+(.15 if wet else 0),map.z))
 return {"valid":true,"water":wet,"level":level,"world":world,"position":Vector2(x,Water.SURFACE-(world-sprite.global_position).dot(app.camera.global_basis.y)/rows)}
func reference(emission:float,speed:float=1)->Dictionary:
 var previous:=0.0
 for i in range(1,1601):
  var age:=i*.005;var at:Vector2=Water.parcel(emission,age,speed).position;var surface:=receiver(at.x)
  if surface.valid and at.y>=surface.position.y:
   var lo:=previous;var hi:=age
   for j in range(10):
    var mid:float=(lo+hi)*.5;var sample:Vector2=Water.parcel(emission,mid,speed).position;var hit:=receiver(sample.x)
    if hit.valid and sample.y>=hit.position.y:hi=mid
    else:lo=mid
   var pos:Vector2=Water.parcel(emission,hi,speed).position;var hit:=receiver(pos.x)
   hit.age=hi;return hit
  previous=age
 return {"valid":false}
func snapshot_water():
 water_image=null
 if not app.village.terrain._water_materials.is_empty():
  var texture:Texture2D=app.village.terrain._water_materials[0].get_shader_parameter("tWater")
  water_image=texture.get_image()
func freeze():
 app.village.animations_playing=false;app.village.terrain.animate_water=false
 snapshot_water()
func changed_near(a:Image,b:Image,p:Vector2,radius:int=3)->bool:
 var r:=Rect2i(Vector2i(p)-Vector2i(radius,radius),Vector2i(radius*2+1,radius*2+1))
 return changes(a,b,r.intersection(Rect2i(Vector2i.ZERO,root.size)))>0
func inspect(label:String,expect_water:bool,emission:float=0.0):
 app._icon_node(0).material_override.set_shader_parameter("animation_speed",1.0)
 freeze()
 var hit:=reference(emission)
 check(hit.valid and hit.water==expect_water,label+": first impact reads the actual receiving material")
 if not hit.valid:return
 var projected:Vector2=app.camera.unproject_position(hit.world)
 check(screen(hit.position).distance_to(projected)<.6,label+": contact projects onto the real terrain plane")
 var omega:=TAU/18.0;var event:float=(Water.RELEASE-PI*.5)/omega
 var last_air:Vector2=Water.parcel(emission,hit.age-.025,1).position
 var off:=await capture(event+emission+hit.age-.025,false)
 var on:=await capture(event+emission+hit.age-.025,true)
 check(blue_change(off,on,screen(last_air),3),label+": continuous falling water is visible just above impact")
 var material:ShaderMaterial=app._icon_node(0).material_override
 material.set_shader_parameter("wheel_debug",5)
 var after:Vector2=Water.parcel(emission,hit.age+.09,1).position
 var below_off:=await capture(event+emission+hit.age+.09,false)
 var below_on:=await capture(event+emission+hit.age+.09,true)
 check(not blue_change(below_off,below_on,screen(after),2),label+": water never continues below the receiving surface")
 material.set_shader_parameter("wheel_debug",0)
 var contact_off:=await capture(event+emission+hit.age+.17,false)
 var contact_on:=await capture(event+emission+hit.age+.17,true)
 # Ripple/splash event is defined by the first emitted parcel.
 if emission==0:
  var radius:float=5+28*.17/.85
  var sample:Vector2=hit.position+Vector2(radius,0) if expect_water else hit.position+Vector2(0,-36*.17+45*.17*.17)
  check(changed_near(contact_off,contact_on,screen(sample),3),label+": impact produces a surface ripple or a ground splash")
 contact_on.save_png("res://verification/godot-landing-"+label+".png")
 records.append({"case":label,"water":hit.water,"floor":hit.level,"flight":hit.age,"canvasY":hit.position.y,"projectionErrorPixels":screen(hit.position).distance_to(projected)})
func run():
 root.size=Vector2i(1440,900);await process_frame
 app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await app.core.flush()
 var brush:Dictionary=app.brush.duplicate();brush.mode="water";brush.water=3;brush.radius=85
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(490,570),Vector2(810,570),brush,0));app.core.model.end_stroke();await app.core.flush()
 app.prop_id=32;app.prop_width=300;app.core.model.begin_stroke();app._place(Vector2(650,570),0);app.core.model.end_stroke()
 app.selected_instance="";app._select_tool("prop");app._set_status("Nước rót xuống hồ hoặc đất · điểm chạm theo nền map")
 app.caption.text="Đi qua đỉnh → xuống chân → rơi tới nền thật"
 check(app._icon_node(0).get_node_or_null("WaterDischarge")!=null,"One reusable discharge node extends beyond the rigid sprite canvas")
 await inspect("water",true)
 var baseline:=reference(0)
 check(baseline.position.y>625,"Flat-map pour reaches the foot plane rather than the old floating waterline")
 for speed in [.5,2.0,3.0]:
  var main:ShaderMaterial=app._icon_node(0).material_override;main.set_shader_parameter("animation_speed",speed)
  var hit:=reference(.02,speed);var omega:float=TAU*speed/18;var clock:float=(Water.RELEASE-PI*.5)/omega+.02+hit.age-.025
  var pos:Vector2=Water.parcel(.02,hit.age-.025,speed).position
  var off:=await capture(clock,false);var on:=await capture(clock,true)
  check(blue_change(off,on,screen(pos),3),"Actual ground impact remains synchronized at icon speed "+str(speed))
 # Erase only the receiving patch; intake elsewhere remains wet. The shared
 # field must update even though the wheel's wet/dry material key is unchanged.
 var old_material:ShaderMaterial=app._icon_node(0).material_override
 brush.mode="water_erase";brush.radius=18
 var landing_point:Vector3=app.village.terrain.to_local(baseline.world)
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(landing_point.x,landing_point.z),Vector2(landing_point.x,landing_point.z),brush,0));app.core.model.end_stroke();await app.core.flush()
 check(app._icon_node(0).get_meta("wheel_water") and app._icon_node(0).material_override==old_material,"Receiving water edits update an unchanged wet wheel material")
 await inspect("erased-patch",false)
 brush.mode="water"
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(landing_point.x,landing_point.z),Vector2(landing_point.x,landing_point.z),brush,0));app.core.model.end_stroke();await app.core.flush();freeze()
 check(reference(0).water,"Repainting water restores the receiving surface type")
 app.village.layout.objects[0].point=[950,570];app._refresh_objects()
 check(app._icon_node(0).get_meta("wheel_water"),"Bank wheel can scoop from adjacent water while pouring onto land")
 await inspect("ground",false)
 # A narrow raised water-bearing ledge. The late bucket pour leaves its edge
 # before reaching the ledge's top, so it must continue to the lower floor.
 app._clear();await app.core.flush()
 brush.mode="cliff";brush.level=2;brush.radius=4;brush.square=true
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(654,520),Vector2(654,610),brush,0));app.core.model.end_stroke();await app.core.flush()
 brush.mode="water";brush.radius=20
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(654,530),Vector2(654,600),brush,2));app.core.model.end_stroke();await app.core.flush()
 app.prop_id=32;app.prop_width=300;app.core.model.begin_stroke();app._place(Vector2(650,570),2);app.core.model.end_stroke()
 freeze();check(app._icon_node(0).get_meta("wheel_water"),"Raised wheel receives water on its own cliff floor")
 var drain:float=(Water.EMPTY-Water.RELEASE)/(TAU/18.0)
 await inspect("cliff",false,drain*.98)
 var lower:=reference(drain*.98)
 check(lower.valid and lower.level==0 and lower.position.y>704,"Cliff pour reaches a lower floor outside the original icon bounds")
 check(app._object_at(screen(lower.position-Vector2(0,12)))==-1,"The extended water trail never expands rigid icon picking")
 var root_transform:Transform3D=app._icon_node(0).global_transform
 var jobs:int=app.core.jobs_completed;var nodes:int=app.get_tree().get_node_count()
 var paused_a:=await capture(16.8,true)
 for i in range(5):await process_frame
 await RenderingServer.frame_post_draw
 var paused_b:Image=root.get_texture().get_image()
 check(paused_a.get_data()==paused_b.get_data(),"Pause freezes the extended stream and ground effects")
 check(app._icon_node(0).global_transform==root_transform and app.core.jobs_completed==jobs and app.get_tree().get_node_count()==nodes,"Extended falling water does not move the icon, grow nodes, or rebuild terrain")
 var report:={"passed":checks-failed,"failed":failed,"actualGPU":true,"cases":records,"testedSpeeds":[.5,2,3],"source":"current terrain height and water textures","extendedDischarge":true}
 FileAccess.open("res://verification/waterwheel-landing-gpu-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
 print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

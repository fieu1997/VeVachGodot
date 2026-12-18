extends SceneTree
const Water=preload("res://addons/terrain_atlas/waterwheel_water.gd")
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
var passed:=0
var failed:=0
func check(ok:bool,label:String):
 if ok:passed+=1;print("PASS ",label)
 else:failed+=1;push_error("WHEEL WATER: "+label)
func _initialize():call_deferred("run")
func run():
 check(absf(Water.bucket((Water.PICKUP-PI*.5)*18/TAU,1,0).position.y-Water.INTAKE_SURFACE)<1.0,"Established bucket intake phase keeps its rotor reference")
 check(Water.bucket((Water.PICKUP-.04-PI*.5)*18/TAU,1,0).fill==0,"Bucket is empty before entering the water")
 for angle in [2.2,3.0,4.0,4.712,5.3,6.2,6.4,6.8]:
  var t:float=(angle-PI*.5)*18/TAU
  check(Water.bucket(t,1,0).fill>.99,"Bucket retains water through ascent, crest and descent: "+str(angle))
 check(Water.bucket((1.4-PI*.5)*18/TAU,1,0).fill<Water.bucket((1.9-PI*.5)*18/TAU,1,0).fill,"Submerged scoop fills gradually")
 check(Water.fill_at(7.28)<Water.fill_at(7.10),"Bucket drains only near the descending foot")
 check(Water.fill_at(7.38)==0,"Bucket is empty before the next intake")
 check(absf(Water.fill_at(TAU-.0001)-Water.fill_at(TAU+.0001))<.001,"Crossing the angular seam never drops carried water")
 check(Water.parcel(0,0,1).origin.y>Water.INTAKE_SURFACE-50,"Discharge still begins near the descending foot, then falls to the ground")
 var a:Dictionary=Water.bucket(3,1,0);var b:Dictionary=Water.bucket(6,1,0)
 check(b.position.y<a.position.y and b.fill>.99,"Carried water rises with its own bucket")
 check(Water.bucket(2,2,0)==Water.bucket(4,1,0),"Wheel and carried water share the same speed/phase")
 check(Water.bucket(1.5,1,0).position.distance_to(Water.bucket(0,1,1).position)<.01,"Successive buckets keep equal rotor spacing")
 for speed in [.25,1.0,3.0]:
  var drain:float=(Water.EMPTY-Water.RELEASE)/(TAU*speed/18)
  var emission:float=drain*.5;var initial:Dictionary=Water.parcel(emission,0,speed)
  var early:Dictionary=Water.parcel(emission,.02,speed)
  var tangential:Vector2=Water.Volume.inverse(initial.velocity-Water.POUR_VELOCITY)
  var theta:float=Water.RELEASE+TAU*speed/18*emission
  var radial:=Vector2(cos(theta),sin(theta))*Water.RADIUS
  check(absf(tangential.dot(radial))<.02 and absf(tangential.length()-TAU*speed/18*Water.RADIUS)<.01,"Released water retains tangential velocity while exiting towards the viewer")
  var falling:Dictionary=Water.parcel(emission,.7,speed)
  check(falling.velocity.y>initial.velocity.y and falling.position.y>initial.position.y,"Gravity accelerates released water downward")
  var flight:float=Water.flight(emission,speed)
  check(absf(Water.parcel(emission,flight,speed).position.y-Water.SURFACE)<.001,"Water impacts the surface, including slow/fast rotation")
 root.size=Vector2i(1440,900);await process_frame
 var app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
 var native_wheel:Sprite3D=app.village.layers.Decorations.get_node("tropical-decorations-0130")
 check(native_wheel.get_meta("wheel_water"),"Existing village wheel detects river under its footprint")
 app._clear();await app.core.flush();app.prop_id=32;app.prop_width=200
 app.core.model.begin_stroke();app._place(Vector2(650,550),0);app.core.model.end_stroke()
 var sprite:Sprite3D=app._icon_node(0)
 check(not sprite.get_meta("wheel_water"),"Dry wheel never creates water from grass")
 var brush:Dictionary=app.brush.duplicate();brush.mode="water";brush.water=3;brush.radius=55
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(650,550),Vector2(650,550),brush,0));app.core.model.end_stroke();await app.core.flush()
 check(sprite.get_meta("wheel_water") and sprite.material_override.get_shader_parameter("wheel_water"),"Painting water automatically enables intake")
 var wet_material:ShaderMaterial=sprite.material_override
 app.core.model.begin_stroke();app._place(Vector2(1000,550),0);app.core.model.end_stroke()
 check(not app._icon_node(1).get_meta("wheel_water") and app._icon_node(1).material_override!=wet_material,"Wet and dry wheels cannot leak shared material state")
 var wrong:Dictionary=app.village.layout.objects[0].duplicate(true);wrong.floor=1
 check(not app.village.wheel_has_water(wrong),"Water on another cliff floor cannot feed the wheel")
 brush.mode="water_erase"
 app.core.model.data["_layout"]=app.village.layout.duplicate(true)
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(650,550),Vector2(650,550),brush,0));app.core.model.end_stroke();await app.core.flush()
 check(not sprite.get_meta("wheel_water"),"Erasing pond automatically removes intake and pours")
 app._undo();await app.core.flush();sprite=app._icon_node(0)
 check(sprite.get_meta("wheel_water"),"Undo restores river contact and water effects")
 var jobs:int=app.core.jobs_completed;var revision:int=app.core.model.revision
 app.village.animations_playing=false;var clock:float=app.village.animation_time
 for tick in range(4):await process_frame
 check(app.village.animation_time==clock,"Global pause freezes the whole water carrying cycle")
 check(app.core.jobs_completed==jobs and app.core.model.revision==revision,"Water carrying never alters terrain or stroke history")
 var report:={"passed":passed,"failed":failed,"checks":"fill/carry/drain, tangential release and gravity, impact, real river/dry/floor contacts, painting/erasing/undo, independent wet materials, pause and idle terrain"}
 FileAccess.open("res://verification/waterwheel-runtime-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
 print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

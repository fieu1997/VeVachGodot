extends SceneTree
const Model=preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const Builder=preload("res://addons/terrain_atlas/editor/terrain_builder.gd")
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Terrain=preload("res://addons/terrain_atlas/terrain.gd")
var checks:=0
var failures:=0
func check(condition:bool,message:String)->void:
 checks+=1
 if not condition:failures+=1;push_error("EDITOR CHECK: "+message)
func _initialize():call_deferred("run")
func run():
 root.size=Vector2i(1440,900)
 await process_frame
 var m=Model.new();m.new_map()
 var brush={"mode":"raise","radius":24.0,"square":false,"grass":7,"land":0,"wall":3,"top":29,"level":2,"water":5,"flow":1,"strength":.35,"softness":.7}
 var i:int=32*(m.nx+1)+32
 var before=m.snapshot()
 m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(220,128),brush,0)
 for repeat in range(12):m.paint_segment(Vector2(128,128),Vector2(220,128),brush,0)
 check(m.data.height[i]==1,"Raise changes exactly one level during a gesture")
 check(before.data.height[i]==0,"Worker snapshot remains immutable")
 check(m.stroke_base.height[i]==0,"History snapshot remains immutable")
 check(m.data.height[32*(m.nx+1)+45]==1,"Interpolated fast stroke has no gaps")
 check(m.end_stroke(),"Gesture enters history")
 check(m.undo() and m.data.height[i]==0,"Undo restores before brush")
 check(m.redo() and m.data.height[i]==1,"Redo restores after brush")
 brush.mode="soil";brush.land=7;m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),brush,1);m.end_stroke()
 check(m.data.surface[i]==12 and m.data.material[i]==3,"Soil cap independent from brick wall")
 check(m.data.groundBlend[i*21+7]==255 and m.data.ground[i]==0,"Soil uses selected native material")
 brush.mode="blend";brush.land=14;m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),brush,1)
 var weights:PackedByteArray=m.data.groundBlend.slice(i*21,i*21+21)
 for repeat in range(15):m.paint_segment(Vector2(128,128),Vector2(128,128),brush,1)
 check(m.data.groundBlend.slice(i*21,i*21+21)==weights,"Blend strength independent of event count")
 check(weights[7]>0 and weights[14]>0,"Blend retains both materials")
 var sum:=0
 for v in weights:sum+=v
 check(sum==255,"Blend weights normalized to 255")
 m.end_stroke()
 brush.mode="grass";brush.grass=9;m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),brush,1);m.end_stroke()
 check(m.data.surface[i]==31 and m.data.grassTint[i]==9,"Grass palette updates cap and ground")
 brush.mode="blend";brush["blend_grass"]=true;brush.grass=3;m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),brush,1)
 var g_weights:PackedByteArray=m.data.grassBlend.slice(i*9,i*9+9)
 var g_sum:=0
 for v in g_weights:g_sum+=v
 check(g_weights[8]>0 and g_weights[2]>0 and g_sum==255 and m.data.softGrass[i]==1,"Grass blend retains both grass palettes and normalizes to 255")
 m.end_stroke()
 brush["blend_grass"]=false;brush.land=5;m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),brush,1);m.end_stroke()
 check(m.data.ground[i]>0 and m.data.ground[i]<255 and m.data.softGrass[i]==1,"Soil-on-grass blend produces soft intermediate ground coverage")
 var m2=Model.new();m2.new_map()
 var b2={"mode":"blend","radius":24.0,"square":false,"grass":3,"land":5,"wall":3,"top":29,"level":2,"water":5,"flow":1,"strength":.5,"softness":.7,"blend_grass":true}
 m2.begin_stroke();m2.paint_segment(Vector2(256,256),Vector2(256,256),b2,0);m2.end_stroke()
 var ci:int=64*(m2.nx+1)+64
 check(m2.data.softGrass[ci]==1 and m2.data.grassBlend[ci*9+6]>0 and m2.data.grassBlend[ci*9+2]>0,"Center node has soft two-grass blend")
 b2["blend_grass"]=false;b2.land=5
 var g_before_soil:PackedByteArray=m2.data.ground.duplicate()
 m2.begin_stroke();m2.paint_segment(Vector2(256,256),Vector2(256,256),b2,0);m2.end_stroke()
 check(m2.data.groundMaterial[ci]==5 and m2.data.groundBlend[ci*21+5]==255 and m2.data.groundBlend[ci*21]==0,"Blending non-yellow soil over soft grass never leaks default yellow soil id=0")
 var all_mod_cells_soft:=true
 var st2:int=m2.nx+1
 for cy in range(52,76):
  for cx in range(52,76):
   var ca:=cy*st2+cx;var cb:=ca+1;var cc:=ca+st2;var cd:=cc+1
   if m2.data.ground[ca]!=g_before_soil[ca] or m2.data.ground[cb]!=g_before_soil[cb] or m2.data.ground[cc]!=g_before_soil[cc] or m2.data.ground[cd]!=g_before_soil[cd]:
    if (m2.data.softGrass[ca]&m2.data.softGrass[cb]&m2.data.softGrass[cc]&m2.data.softGrass[cd])==0:
     all_mod_cells_soft=false
 check(all_mod_cells_soft,"Every 4x4 cell with modified ground coverage has softGrass=1 on all 4 corners")
 brush.mode="water";m.begin_stroke();m.paint_segment(Vector2(128,128),Vector2(128,128),brush,1);m.end_stroke()
 check(m.data.water[(m.nx/4+1)*(m.ny/4+1)+8*(m.nx/4+1)+8]==5,"Water painted on selected height")
 var serialized=m.native_json();var restored=Model.new()
 check(restored.import_native(serialized),"Native v8 editable roundtrip")
 check(restored.data==m.data,"Roundtrip retains every native field")
 var invalid=serialized.duplicate(true);invalid.height[0]=256
 check(not restored.import_native(invalid) and restored.data==m.data,"Invalid file rejected atomically")
 var m_cliff=Model.new();m_cliff.new_map()
 var b_c1={"mode":"cliff","radius":40.0,"square":true,"grass":7,"land":0,"wall":1,"top":29,"level":1,"water":3,"flow":1,"strength":.35,"softness":.7}
 m_cliff.begin_stroke("cliff");m_cliff.paint_segment(Vector2(200,200),Vector2(200,200),b_c1,0);m_cliff.end_stroke()
 var c_stride:int=m_cliff.nx+1
 var f1_outer_nodes:=PackedInt32Array()
 for y in range(1,m_cliff.ny):
  for x in range(1,m_cliff.nx):
   var idx:int=y*c_stride+x
   if m_cliff.data.height[idx]==1:
    if m_cliff.data.height[idx-1]==0 or m_cliff.data.height[idx+1]==0 or m_cliff.data.height[idx-c_stride]==0 or m_cliff.data.height[idx+c_stride]==0 or m_cliff.data.height[idx-c_stride-1]==0 or m_cliff.data.height[idx-c_stride+1]==0 or m_cliff.data.height[idx+c_stride-1]==0 or m_cliff.data.height[idx+c_stride+1]==0:
     f1_outer_nodes.append(idx)
 check(f1_outer_nodes.size()>0,"Floor 1 plateau has outer boundary rim nodes")
 var b_c2_inner={"mode":"cliff","radius":24.0,"square":true,"grass":7,"land":0,"wall":2,"top":4,"level":2,"water":3,"flow":1,"strength":.35,"softness":.7}
 m_cliff.begin_stroke("cliff");m_cliff.paint_segment(Vector2(200,200),Vector2(200,200),b_c2_inner,1);m_cliff.end_stroke()
 var f1_rim_preserved:=true
 for idx in f1_outer_nodes:
  if m_cliff.data.height[idx]!=1 or m_cliff.data.material[idx]!=1 or m_cliff.data.surface[idx]!=29:
   f1_rim_preserved=false
 check(f1_rim_preserved,"Drawing Floor 2 inside Floor 1 preserves uncovered Floor 1 outer boundary height, wall, and top surface")
 var center_idx:int=50*c_stride+50
 check(m_cliff.data.height[center_idx]==2 and m_cliff.data.material[center_idx]==2 and m_cliff.data.surface[center_idx]==4,"Interior of Floor 1 is raised to Floor 2 with Floor 2 wall and top")
 var b_c2_flush={"mode":"cliff","radius":60.0,"square":true,"grass":7,"land":0,"wall":2,"top":4,"level":2,"water":3,"flow":1,"strength":.35,"softness":.7}
 m_cliff.begin_stroke("cliff");m_cliff.paint_segment(Vector2(200,200),Vector2(260,200),b_c2_flush,1);m_cliff.end_stroke()
 var f1_flush_merged:=true
 for idx in f1_outer_nodes:
  if m_cliff.data.height[idx]!=2:
   f1_flush_merged=false
 check(f1_flush_merged,"Drawing Floor 2 covering Floor 1 edge merges flush to height 2 with zero height-1 grass separator strip")
 var outside_idx:int=50*c_stride+65
 check(m_cliff.data.height[outside_idx]==0,"Sweeping Floor 2 brush outside Floor 1 onto Floor 0 never raises Floor 0")
 var m_tower=Model.new();m_tower.new_map()
 for lv in range(1,9):
  var rad:float=64.0-float(lv-1)*6.0
  var b_lv={"mode":"cliff","radius":rad,"square":true,"grass":7,"land":0,"wall":1+(lv%3),"top":29,"level":lv,"water":3,"flow":1,"strength":.35,"softness":.7}
  m_tower.begin_stroke("cliff");m_tower.paint_segment(Vector2(256,256),Vector2(256,256),b_lv,lv-1);m_tower.end_stroke()
 check(m_tower.data.height[64*(m_tower.nx+1)+64]==8 and m_tower.floor_at(Vector2(256,256))==8,"Unlimited cliff stacking reaches Floor 8 and floor_at reports 8")
 var vertices:=PackedFloat32Array();Builder.vertex(vertices,Vector2.ZERO,0,Vector2.ZERO,0)
 check(vertices.size()==10,"Mesh vertex builder appends native stride")
 for mask in range(16):
  var inside:=0
  for y in range(10):
   for x in range(10):
    if Model.shape(mask,Vector2((x+.5)/10,(y+.5)/10)):inside+=1
  check((inside==0 if mask==0 else inside==100 if mask==15 else inside>0 and inside<100),"Marching-squares mask %d"%mask)
 var distance=Builder.signed_distance(PackedByteArray([0,0,255,255,255]),5,1)
 check(distance[0]<distance[1] and distance[1]<0 and distance[2]>0 and distance[4]>distance[3],"Sea distance has continuous correct sign")
 var app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
 check(int(app.brush.level)==1 and int(app.level_spin.value)==1,"Default cliff level starts at Floor 1")
 app._tool_clicked("raise")
 check(app.brush.mode=="cliff" and int(app.brush.level)==2 and int(app.level_spin.value)==2,"Clicking Up arrow increments cliff level from 1 to 2")
 app._tool_clicked("raise")
 check(int(app.brush.level)==3 and int(app.level_spin.value)==3,"Clicking Up arrow again increments cliff level from 2 to 3")
 app._tool_clicked("lower")
 check(int(app.brush.level)==2 and int(app.level_spin.value)==2,"Clicking Down arrow decrements cliff level from 3 to 2")
 app._tool_clicked("lower")
 check(int(app.brush.level)==1 and int(app.level_spin.value)==1,"Clicking Down arrow again decrements cliff level from 2 to 1")
 check(app.core.chunk_data.size()==60,"Map sample becomes 60 independently editable chunks")
 check(app.core._ground_values().size()==60,"Editable ground mesh exists")
 var initial_model=app.core.model.native_json();var original_objects:int=app.village.layout.objects.size()
 var p:=Vector2(1140,620);var screen:Vector2=app.camera.unproject_position(Vector3(p.x,0,p.y))
 app._select_tool("raise");app._begin(screen)
 check(app.drawing,"Screen picking starts a real brush gesture")
 var fixed_before:Dictionary=app._pick(screen,true)
 app._drag(screen+Vector2(18,0));app._drag(screen);app._end(screen)
 var fixed_after:Dictionary=app._pick(screen,true)
 check(fixed_before.point.is_equal_approx(fixed_after.point),"Raised geometry does not move latched brush plane")
 var painted_index:int=int(p.y/4)*(app.core.model.nx+1)+int(p.x/4)
 check(app.core.model.data.height[painted_index]==1,"Actual screen brush modifies current map")
 await app.core.flush()
 check(app.core.last_changed_chunks<=4,"Local brush only regenerates nearby chunks")
 var idle_jobs:int=app.core.jobs_completed
 for tick in range(8):await process_frame
 check(app.core.jobs_completed==idle_jobs,"Idle frames never replay old gestures")
 app._undo();await app.core.flush()
 check(app.core.model.native_json()==initial_model,"Editor undo restores full terrain")
 app._redo();await app.core.flush()
 check(app.core.model.data.height[painted_index]==1,"Editor redo restores real stroke")
 app._select_tool("prop");app._begin(screen);app._end(screen)
 check(app.village.layout.objects.size()==original_objects+1,"Place numbered reusable icon")
 app._undo();check(app.village.layout.objects.size()==original_objects,"Undo restores decoration layer")
 app._redo();check(app.village.layout.objects.size()==original_objects+1,"Redo restores decoration layer")
 await app.core.flush()
 # Undo while a worker has an old model snapshot in flight.
 app._select_tool("raise");app._begin(screen);app._end(screen);app.core._process(0)
 check(app.core.task>=0,"Dirty edit dispatches background geometry worker")
 app._undo();await app.core.flush()
 check(app.core.applied_revision==app.core.model.revision and app.core.model.data.height[painted_index]==1,"Stale worker cannot overwrite undo")
 var save_path:="user://editor-check.atlasmap"
 check(app.save_editable(save_path)==OK,"Editable file saved atomically")
 var saved=JSON.parse_string(FileAccess.get_file_as_string(save_path))
 var saved_model=Model.new();saved_model.import_native(saved.model)
 check(saved_model.native_json()==app.core.model.native_json(),"Editable save preserves native terrain")
 check(JSON.parse_string(JSON.stringify(app.village.layout,"",true,true))==saved.layout,"Editable save preserves separate decoration layers")
 app._clear();await app.core.flush()
 check(app.village.layout.objects.is_empty() and app.core.model.floor_at(p)==0,"Clear creates an editable blank map")
 app._undo();await app.core.flush()
 check(app.village.layout.objects.size()==original_objects+1 and app.core.model.data.height[painted_index]==1,"Undo clear restores terrain and props")
 app.dialog_action="open";await app._file_selected(save_path);await app.core.flush()
 check(app.core.model.native_json()==saved_model.native_json() and JSON.stringify(app.village.layout)==JSON.stringify(saved.layout),"Open saved file for continued painting")
 var editable_roots:=0
 for node in app.village.terrain._scene.get_children():
  if node.name.begins_with("EditableChunks"):editable_roots+=1
 check(editable_roots==1,"Reopen replaces generated meshes without duplicate roots")
 var export_path:="user://editor-export.zip"
 check(await app.export_game(export_path)==OK,"Native ZIP with companion layout and reusable art exported")
 var exported=Terrain.new();exported.bundle_path=export_path;root.add_child(exported);await process_frame
 check(exported.last_error.is_empty(),"Export reloads through game terrain loader")
 await physics_frame;await physics_frame
 var ray:=PhysicsRayQueryParameters3D.create(Vector3(p.x,200,p.y),Vector3(p.x,-10,p.y))
 var hit:=exported.get_world_3d().direct_space_state.intersect_ray(ray)
 check(not hit.is_empty() and is_equal_approx(hit.position.y,36),"Exported painted cliff has updated physical collision")
 check(exported.get_floor_level(p)==1,"Exported gameplay queries see painted height")
 check(PackedByteArray(exported._map.height)==app.core.model.data.height,"Exported native terrain matches live model")
 exported.queue_free();app.queue_free();await process_frame
 print("EDITOR CHECKS: %d passed, %d failed"%[checks-failures,failures]);quit(1 if failures else 0)

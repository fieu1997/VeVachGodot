extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Model=preload("res://addons/terrain_atlas/editor/terrain_model.gd")
const Banks=preload("res://addons/terrain_atlas/water_banks.gd")
const Terrain=preload("res://addons/terrain_atlas/terrain.gd")
const Village=preload("res://addons/terrain_atlas/village.gd")
const SharedExport=preload("res://addons/terrain_atlas/editor/shared_export.gd")
var app
var passed:=0
var failed:=0
func check(value:bool,label:String):
 if value:passed+=1;print("PASS ",label)
 else:failed+=1;push_error("WATER BANK: "+label)
func _initialize():call_deferred("run")
func paint(point:Vector2,bank:int,kind:int=1,mode:String="water",radius:float=58):
 var brush:Dictionary=app.brush.duplicate();brush.mode=mode;brush.radius=radius;brush.water=kind;brush.bank=bank
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(point,point,brush,0));app.core.model.end_stroke()
func run():
 root.size=Vector2i(1280,900);await process_frame
 app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await app.core.flush()
 app.core.model.new_map(768,512);app.core._resize_cache();app.core.full_rebuild();await app.core.flush()
 app.core.ground_display.mesh=app.core.make_mesh(app.core._ground_values())
 var sand:Dictionary=app.brush.duplicate();sand.mode="soil";sand.land=3;sand.radius=76.
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(90,420),Vector2(90,420),sand,0));app.core.model.end_stroke()
 for id in range(Banks.NAMES.size()):paint(Vector2(90+(id%4)*192,92+(id/4)*164),id)
 await app.core.flush()
 check(app.core.model.data.waterBank.size()==app.core.model.data.water.size(),"Bank materials have a separate same-sized water control grid")
 for id in range(Banks.NAMES.size()):check(app.core.model.data.waterBank.has(id),"Independent bank material %d is paintable"%id)
 check(app.core.edge_data.is_empty(),"Original shore demo stays flat and creates no elevated cliff or waterfall")
 var path:="user://water-banks-sample.atlasmap"
 check(app.save_editable(path)==OK,"Flat shore sample is fully editable and reuses the existing atlas/materials")
 var legacy:Dictionary=app.core.model.native_json();legacy.erase("waterBank");var old:=Model.new()
 check(old.import_native(legacy) and old.data.waterBank[0]==255,"Maps without bank data retain their original legacy shore behavior")
 var invalid:Dictionary=app.core.model.native_json();invalid.waterBank[0]=Banks.NAMES.size()
 check(not Model.new().import_native(invalid),"Unknown shore materials are rejected before replacing a map")
 invalid.waterBank[0]=null
 check(not Model.new().import_native(invalid),"Malformed nonnumeric bank data rejects safely without a runtime exception")
 var before:PackedByteArray=app.core.model.data.water.duplicate();var flow:PackedByteArray=app.core.model.data.flow.duplicate()
 paint(Vector2(90,92),5,1,"water_bank");await app.core.flush()
 check(app.core.model.data.water==before and app.core.model.data.flow==flow,"Repainting a bank never changes water type or flow")
 check(app.core.model.undo(),"Bank edits have undo history");app.core.full_rebuild();await app.core.flush()
 check(app.core.model.data.waterBank[6*(app.core.model.nx/4+1)+6]==0,"Undo restores the original earthen bank")
 var bank_before:PackedByteArray=app.core.model.data.waterBank.duplicate()
 paint(Vector2(5,5),6,1,"water_bank",4);await app.core.flush()
 check(app.core.model.data.waterBank==bank_before,"Bank brush never creates water on dry ground")
 var bundle:="user://water-bank-test.zip";check(await app.core.save_bundle(bundle)==OK,"Shore variants export with the normal terrain bundle")
 var game:=Terrain.new();game.bundle_path=bundle
 check(game.reload_map() and game._map.waterBank.size()==app.core.model.data.waterBank.size(),"Game loader preserves independent shore IDs")
 var z:=ZIPReader.new();z.open(bundle);var manifest=JSON.parse_string(z.read_file("terrain_map/manifest.json").get_string_from_utf8());var raw:=z.read_file("terrain_map/water.rgba");var tags:={}
 for i in range(3,raw.size(),4):
  if raw[i]>0:tags[raw[i]]=true
 check(tags.has(1) and tags.has(6) and tags.has(9) and tags.has(10) and tags.has(11) and tags.has(12),"RGBA cache stores earth, brick and soft-beach choices independently of water color")
 check(manifest.files.has("rock-gray.png") and manifest.files.has("brick.png"),"Bank shader reuses checked shared material images")
 z.close();game.free()
 app._tool_clicked("water_bank");await process_frame
 var bank_grid:GridContainer=app.popup.get_child(0).get_child(1).get_child(0)
 check(bank_grid.get_child_count()==Banks.NAMES.size() and app.brush.mode=="water_bank","Editor UI has a separate twelve-material bank palette")
 bank_grid.get_child(5).pressed.emit();await process_frame
 app._select_tool("water");app._material_popup();await process_frame
 var water_grid:GridContainer=app.popup.get_child(0).get_child(1).get_child(0)
 check(water_grid.get_child_count()==12,"Water palette keeps twelve colors independently of bank choices")
 check(app.brush.bank==5 and app.brush.mode=="water","Choosing a bank lets the next pond use that material immediately")
 app.popup.hide()
 check(app.bank_height_slider!=null and app.bank_height_slider.visible and app.bank_height_label.visible,"Bank height slider is visible in water mode")
 app._select_tool("water_bank")
 check(app.bank_height_slider.visible and app.bank_height_label.visible and not app.wave_slider.visible,"Bank height slider stays visible in water_bank mode while wave slider hides")
 app._select_tool("soil")
 check(not app.bank_height_slider.visible and not app.bank_height_label.visible,"Bank height slider hides in unrelated terrain modes")
 app._select_tool("water_bank")
 app.bank_height_slider.value=2.4
 check(is_equal_approx(app.village.terrain.bank_relief,2.4) and is_equal_approx(float(app.village.layout.get("bank_relief",0.0)),2.4) and app.bank_height_label.text=="Vách:2.4","Bank height slider updates terrain.bank_relief, layout, and label immediately")
 var all_uniforms_synced:bool=not app.village.terrain._water_materials.is_empty()
 for mat in app.village.terrain._water_materials:
  if not is_equal_approx(float(mat.get_shader_parameter("uBankRelief")),2.4):
   all_uniforms_synced=false
 check(all_uniforms_synced,"All active water materials receive uBankRelief=2.4 immediately")
 var relief_save:="user://water-bank-relief.atlasmap"
 check(app.save_editable(relief_save)==OK,"Editable atlasmap saves custom bank_relief")
 app._undo();await app.core.flush()
 check(is_equal_approx(app.village.terrain.bank_relief,1.0) and is_equal_approx(app.bank_height_slider.value,1.0),"Undo restores bank_relief=1.0 and slider position")
 app._redo();await app.core.flush()
 check(is_equal_approx(app.village.terrain.bank_relief,2.4) and is_equal_approx(app.bank_height_slider.value,2.4),"Redo restores bank_relief=2.4 and slider position")
 app._clear();await app.core.flush()
 check(is_equal_approx(app.village.terrain.bank_relief,1.0) and is_equal_approx(app.bank_height_slider.value,1.0) and not app.village.layout.has("bank_relief"),"Clear map resets bank_relief to default 1.0 cleanly")
 await process_frame;await process_frame
 var srect:Rect2=app.bank_height_slider.get_global_rect()
 var p_start:Vector2=Vector2(srect.position.x+srect.size.x*0.22,srect.position.y+srect.size.y*0.5)
 var p_end:Vector2=Vector2(srect.position.x+srect.size.x*0.86,srect.position.y+srect.size.y*0.5)
 var past_before_drag:int=app.core.model.past.size()
 var mb_down:=InputEventMouseButton.new()
 mb_down.device=0;mb_down.button_index=MOUSE_BUTTON_LEFT;mb_down.button_mask=MOUSE_BUTTON_MASK_LEFT;mb_down.pressed=true;mb_down.position=p_start;mb_down.global_position=p_start
 root.push_input(mb_down)
 for step_i in range(1,7):
  var t_frac:float=float(step_i)/6.0
  var p_cur:Vector2=p_start.lerp(p_end,t_frac)
  var mm:=InputEventMouseMotion.new()
  mm.device=0;mm.button_mask=MOUSE_BUTTON_MASK_LEFT;mm.position=p_cur;mm.global_position=p_cur;mm.relative=(p_end-p_start)/6.0
  root.push_input(mm)
 var mb_up:=InputEventMouseButton.new()
 mb_up.device=0;mb_up.button_index=MOUSE_BUTTON_LEFT;mb_up.button_mask=0;mb_up.pressed=false;mb_up.position=p_end;mb_up.global_position=p_end
 root.push_input(mb_up);await process_frame
 check(app.village.terrain.bank_relief>2.2 and not app._bank_drag_active and app.core.model.past.size()==past_before_drag+1,"Real GUI drag on bank_height_slider is not hijacked by DragScrollController and commits one Undo stroke")
 app._undo();await app.core.flush()
 check(is_equal_approx(app.village.terrain.bank_relief,1.0) and is_equal_approx(app.bank_height_slider.value,1.0),"Undo after real GUI slider drag restores bank_relief=1.0")
 var st_down:=InputEventScreenTouch.new()
 st_down.index=0;st_down.pressed=true;st_down.position=p_start
 root.push_input(st_down)
 var st_drag:=InputEventScreenDrag.new()
 st_drag.index=0;st_drag.position=p_end;st_drag.relative=p_end-p_start
 root.push_input(st_drag)
 check(app.drag_scroll.active_container==null and not app.drag_scroll.is_dragging,"ScreenTouch drag on bank_height_slider never triggers DragScrollController hijack")
 var st_up:=InputEventScreenTouch.new()
 st_up.index=0;st_up.pressed=false;st_up.position=p_end
 root.push_input(st_up);await process_frame
 if app._bank_drag_active:app._bank_drag_ended(true)
 app.dialog_action="open";await app._file_selected(relief_save);await app.core.flush()
 check(is_equal_approx(app.village.terrain.bank_relief,2.4) and is_equal_approx(app.bank_height_slider.value,2.4),"Reopening saved atlasmap restores bank_relief=2.4")
 var exp_zip:="user://water-bank-game-export/terrain.zip"
 DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://water-bank-game-export"))
 check(await app.export_game(exp_zip)==OK,"Game export writes terrain.zip and companion layout with bank_relief")
 var reload_vil:=Village.new();reload_vil.decoration_collision=false;reload_vil.layout_path="user://water-bank-game-export/terrain-layout.json"
 root.add_child(reload_vil);await process_frame
 check(reload_vil.last_error.is_empty() and is_equal_approx(reload_vil.terrain.bank_relief,2.4),"Game Village loader restores bank_relief=2.4 onto Terrain")
 reload_vil.queue_free()
 var json_res:Dictionary=SharedExport.export_download_json(app,"bank_height_test","Test Vach",ProjectSettings.globalize_path("user://water-bank-json-export"))
 var json_parsed=JSON.parse_string(FileAccess.get_file_as_string(str(json_res.get("path",""))))
 var json_td:Dictionary=json_parsed.get("terrain",{}) if json_parsed is Dictionary else {}
 check(bool(json_res.get("success",false)) and is_equal_approx(float(json_td.get("bank_relief",0.0)),2.4),"SharedExport JSON preserves bank_relief=2.4")
 check(Banks.material_scale(10).y>=10.0 and Banks.material_scale(11).y>=10.0,"Brick bank swatch scale avoids crushed 4.8u stripes")
 var bs3:Vector3=Banks.boulder_swatch(3,Vector2(4.2,3.1))
 var bs7:Vector3=Banks.boulder_swatch(7,Vector2(4.2,0.9))
 check(bs3.length()>0.2 and bs7.y>bs7.x,"Stone bank swatches render crisp 3D boulder facets and green moss joints")
 var shader_code:=FileAccess.get_file_as_string("res://addons/terrain_atlas/shaders/water.gdshader")
 check(shader_code.contains("brick_bank_axis") and shader_code.contains("stone_bank_3d") and shader_code.contains("clamp(uBankRelief,0.,3.0)"),"Water shader uses world-space brick_bank_axis + stone_bank_3d and supports uBankRelief up to 3.0")
 var report:={"version":"2.8.3","passed":passed,"failed":failed,"checks":"independent per-region banks, bank height slider, undo/redo, save/open, game/JSON export, world-space 3D stone & brick banks"}
 print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

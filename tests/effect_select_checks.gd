extends SceneTree
## Effects tab UX & handle checks for Thác nước (kind=1) and Sóng lan (kind=2).
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const Effects=preload("res://addons/terrain_atlas/map_effects.gd")
var passed:=0
var failed:=0
func check(ok:bool,label:String):
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;print("FAIL ",label);push_error("EFFECT SELECT CHECK: "+label)
func _initialize():call_deferred("run")
func center(app:Node,index:int)->Vector2:
	var q:PackedVector2Array=app._effect_quad(index);return (q[0]+q[2])*.5
func tap(app:Node,screen:Vector2)->void:
	app._begin(screen);app._end(screen)
func bar_button(app:Node,name:String)->Button:
	return app.selection_bar.find_child(name,true,false) as Button
func buttons(node:Node)->Array:
	var result:=[]
	if node is Button:result.append(node)
	for child in node.get_children():result.append_array(buttons(child))
	return result
func effect_nodes(app:Node,instance:String)->int:
	var count:=0
	for child in app.village.layers.Effects.get_children():
		if str(child.name)==instance and not child.is_queued_for_deletion():count+=1
	return count
func close_popup(app:Node)->void:
	app.popup.hide();app.scrim.hide()
func run():
	root.size=Vector2i(1440,900);await process_frame
	var app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
	app._clear();await app.core.flush()

	# 1. Opening the Effects tab lands in Select mode.
	app._select_tool("soil");app._select_category("effect")
	check(app.brush.mode=="effect_move","Opening the Effects tab selects the Select/Edit tool by default")
	check(app.CATEGORIES.effect.tools==["effect_move","effect","effect_erase"] and app.tool_buttons.effect_move.visible and app.tool_buttons.effect.visible and app.tool_buttons.effect_erase.visible,"Effects tab shows Select, Add and sweep-erase tools")
	check(not app.radius_slider.visible,"Brush radius slider is hidden in effect Select mode")

	# 2. Add Thác nước (kind=1) and Sóng lan (kind=2).
	app._select_tool("effect");close_popup(app)
	app.effect_kind=1;app.prop_width=90
	tap(app,app.camera.unproject_position(Vector3(520,0,520)))
	app.effect_kind=2
	tap(app,app.camera.unproject_position(Vector3(900,0,560)))
	await process_frame
	check(app.village.layout.effects.size()==2 and int(app.village.layout.effects[0].kind)==1 and int(app.village.layout.effects[1].kind)==2,"Add tool places Thác nước (1) and Sóng lan (2)")
	check(app.selected_effect_instance==str(app.village.layout.effects[1].instance),"Newly added effect becomes the selection")
	await process_frame
	check(app.selection_bar.visible,"Action bar appears right after adding an effect")
	check(app.selection_bar.settings_button.visible,"Effect bar shows the ⚙ settings button")

	# 3. Select / deselect by tapping.
	app._select_tool("effect_move");app._deselect();await process_frame
	check(not app.selection_bar.visible,"Bar hides when nothing is selected")
	tap(app,center(app,0));await process_frame
	var wf_eff:Dictionary=app.village.layout.effects[0]
	check(app.selected_effect_instance==str(wf_eff.instance),"Tapping Thác nước selects it")
	check(app.selection_bar.visible and app.selection_bar.size_label.text=="90","Bar shows over the effect with its current size")
	var bar_rect:Rect2=app.selection_bar.get_global_rect()
	check(not app._in_canvas(bar_rect.get_center()),"Touches on the action bar never reach the map")
	tap(app,app.camera.unproject_position(Vector3(200,0,720)));await process_frame
	check(app.selected_effect_instance=="" and not app.selection_bar.visible,"Tapping empty ground deselects and hides the bar")
	tap(app,center(app,0));await process_frame

	# 4. Scale via buttons; settings preserved, single node.
	app._set_effect_value("tint",2);app._set_effect_value("speed",2.0);app._set_effect_value("strength",1.5)
	var instance:=str(app.village.layout.effects[0].instance)
	bar_button(app,"scale_up").pressed.emit();await process_frame
	wf_eff=app.village.layout.effects[0]
	check(is_equal_approx(float(wf_eff.width),112.5),"Phóng to multiplies effect width by 1.25 (90 -> 112.5)")
	check(is_equal_approx(app._effect_node(0).pixel_size,112.5),"Updated effect sprite uses the new size")
	check(effect_nodes(app,instance)==1,"Scaling leaves exactly one effect node")
	check(int(wf_eff.tint)==2 and is_equal_approx(float(wf_eff.speed),2.0) and is_equal_approx(float(wf_eff.strength),1.5),"Color, speed and strength survive scaling")
	check(app.selected_effect_instance==instance and app.selection_bar.size_label.text=="113","Effect stays selected and size label updates")
	bar_button(app,"scale_down").pressed.emit()
	check(is_equal_approx(float(app.village.layout.effects[0].width),90.0),"Thu nhỏ multiplies effect width by 0.8")

	# 5. Limits stay valid.
	for i in range(30):app._scale_selected_effect(0.8)
	check(is_equal_approx(float(app.village.layout.effects[0].width),app.EFFECT_MIN_WIDTH) and Effects.validate(app.village.layout.effects[0]),"Effect width stops at the minimum and stays valid")
	for i in range(40):app._scale_selected_effect(1.25)
	check(is_equal_approx(float(app.village.layout.effects[0].width),app.EFFECT_MAX_WIDTH) and Effects.validate(app.village.layout.effects[0]),"Effect width stops at the maximum and stays valid")

	# 6. Undo / redo.
	app._undo();await app.core.flush();await process_frame
	var undone:=float(app.village.layout.effects[0].width)
	check(undone<app.EFFECT_MAX_WIDTH and is_equal_approx(app._effect_node(0).pixel_size,undone),"Undo restores the previous effect size")
	app._redo();await app.core.flush();await process_frame
	check(is_equal_approx(float(app.village.layout.effects[0].width),app.EFFECT_MAX_WIDTH),"Redo reapplies effect scaling")
	check(app._selected_effect_index()==0 and app.selection_bar.visible,"Selection and bar survive undo/redo")
	app._set_effect_value("width",90.0);await app.core.flush();await process_frame

	# 7. Sóng lan scales and is selectable.
	tap(app,center(app,1));await process_frame
	check(app._selected_effect_index()==1,"Tapping Sóng lan switches the selection")
	app._scale_selection(1.25)
	check(is_equal_approx(float(app.village.layout.effects[1].width),112.5) and is_equal_approx(app._effect_node(1).scale.y,0.75),"Sóng lan scales cleanly while preserving 4:3 splash aspect")
	await app.core.flush()

	# 8. Drag the selected effect.
	tap(app,center(app,0));await process_frame
	var grab:=center(app,0);var start:=Vector2(app.village.layout.effects[0].point[0],app.village.layout.effects[0].point[1])
	app._begin(grab);app._drag(grab);app._drag(grab+Vector2(80,30));await process_frame
	check(not app.selection_bar.visible,"Bar hides while the effect is being dragged")
	app._end(grab+Vector2(80,30));await process_frame
	var moved:=Vector2(app.village.layout.effects[0].point[0],app.village.layout.effects[0].point[1])
	check(moved.distance_to(start)>10,"Dragging the selected effect moves it")
	check(app._selected_effect_index()==0 and app.selection_bar.visible,"Moved effect stays selected and bar returns")
	await app.core.flush()

	# 9. Settings button opens the effect popup; hidden on icons.
	bar_button(app,"settings").pressed.emit();await process_frame
	check(app.popup.visible,"⚙ opens the effect settings popup")
	close_popup(app);await process_frame
	app._select_category("prop");app._select_tool("prop");close_popup(app);app.prop_id=25;app.prop_width=110
	tap(app,app.camera.unproject_position(Vector3(300,0,600)));await process_frame;await process_frame
	check(app.selection_bar.visible and not app.selection_bar.settings_button.visible,"Icon bar in the Decoration tab has no ⚙ button")
	app._select_category("effect");app.selected_effect_instance=str(app.village.layout.effects[0].instance);await process_frame
	check(app.selection_bar.visible and app.selection_bar.settings_button.visible,"Switching back to Effects shows the effect bar again")
	await app.core.flush()

	# 10. Disabled effect: selectable from the list, bar shows "Tắt".
	app._set_effect_value("enabled",false);app._deselect();await process_frame
	check(not app._effect_node(0).visible,"Disabled effect is hidden")
	app._effects_list();var entries:=buttons(app.popup)
	var list_buttons:=[]
	for b in entries:if b.icon!=null:list_buttons.append(b)
	if not list_buttons.is_empty():list_buttons[0].pressed.emit()
	close_popup(app);await process_frame;await process_frame
	check(app._selected_effect_index()==0 and app.selection_bar.visible and app.selection_bar.size_label.text.ends_with("Tắt"),"Hidden effect picked from the list still shows the bar marked Tắt")
	app._set_effect_value("enabled",true);await process_frame
	check(not app.selection_bar.size_label.text.ends_with("Tắt"),"Re-enabling updates the bar label")
	await app.core.flush()

	# 11. Delete via the bar; undo / redo.
	var count:int=app.village.layout.effects.size()
	var deleted:=str(app.village.layout.effects[0].instance)
	bar_button(app,"delete").pressed.emit();await process_frame
	check(app.village.layout.effects.size()==count-1 and effect_nodes(app,deleted)==0,"🗑 removes the selected effect and its sprite")
	check(app.selected_effect_instance=="" and not app.selection_bar.visible,"Deleting clears the selection and hides the bar")
	app._undo();await app.core.flush();await process_frame
	check(app.village.layout.effects.size()==count and effect_nodes(app,deleted)==1,"Undo brings the deleted effect back")
	app._redo();await app.core.flush()
	check(app.village.layout.effects.size()==count-1,"Redo deletes it again")
	app._undo();await app.core.flush()

	# 12. Deselect button, keyboard shortcuts, other tabs.
	app.selected_effect_instance=str(app.village.layout.effects[0].instance);await process_frame
	bar_button(app,"deselect").pressed.emit();await process_frame
	check(app.selected_effect_instance=="" and not app.selection_bar.visible,"✕ deselects the effect")
	app.selected_effect_instance=str(app.village.layout.effects[0].instance)
	var w0:=float(app.village.layout.effects[0].width)
	var key:=InputEventKey.new();key.pressed=true;key.keycode=KEY_EQUAL;app._unhandled_input(key)
	check(is_equal_approx(float(app.village.layout.effects[0].width),w0*1.25),"'+' key scales the selected effect")
	key.keycode=KEY_DELETE;app._unhandled_input(key)
	check(app.village.layout.effects.size()==count-1,"Delete key removes the selected effect")
	app._undo();await app.core.flush()
	app.selected_effect_instance=str(app.village.layout.effects[0].instance)
	key.keycode=KEY_ESCAPE;app._unhandled_input(key)
	check(app.selected_effect_instance=="","Esc deselects the effect")
	app.selected_effect_instance=str(app.village.layout.effects[0].instance);app._select_category("terrain");await process_frame
	check(not app.selection_bar.visible,"Bar is hidden outside the Effects tab")
	app._select_category("effect")

	# 13. Save / reopen and game export keep the new size.
	app.selected_effect_instance=str(app.village.layout.effects[0].instance);app._scale_selected_effect(1.25)
	var scaled_w:=float(app.village.layout.effects[0].width)
	var dir:=ProjectSettings.globalize_path("user://effect_select_checks");DirAccess.make_dir_recursive_absolute(dir)
	var path:=dir.path_join("scaled.atlasmap")
	check(app.save_editable(path)==OK,"Editable map with scaled effect saves")
	app.village.layout.effects[0].width=50.0
	app.dialog_action="open";await app._file_selected(path);await app.core.flush()
	check(is_equal_approx(float(app.village.layout.effects[0].width),scaled_w),"Reopened .atlasmap keeps the scaled effect width")
	var game_path:=dir.path_join("terrain.zip")
	var result:Error=await app.export_game(game_path)
	var exported=JSON.parse_string(FileAccess.get_file_as_string(game_path.get_basename()+"-layout.json"))
	var found:=false
	if exported is Dictionary:
		for e in exported.get("effects",[]):
			if is_equal_approx(float(e.get("width",0)),scaled_w):found=true
	check(result==OK and found,"Game export layout carries the scaled effect width")

	# 14. Thác nước (kind=1) & Sóng lan (kind=2) stretch (kéo dài / ngắn), on-canvas handles, and cliff-wall tracking.
	app._clear();await app.core.flush()
	var cb:Dictionary=app.brush.duplicate(true);cb.mode="cliff";cb.level=2;cb.square=true;cb.radius=80.0
	app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(640,260),Vector2(640,260),cb,0));app.core.model.end_stroke();await app.core.flush()
	app._select_category("effect");app._select_tool("effect");close_popup(app)
	app.effect_kind=1;app.prop_width=100.0
	tap(app,app.camera.unproject_position(Vector3(640,36,340)));await process_frame
	check(app.village.layout.effects.size()==1 and int(app.village.layout.effects[0].kind)==1,"Placed Thác nước (kind=1) on cliff wall")
	check(bar_button(app,"length_up").visible and bar_button(app,"length_down").visible and app.selection_bar.length_label.text=="1.0×","Effect action bar shows Ngắn lại / Kéo dài buttons and 1.0× badge")
	bar_button(app,"length_up").pressed.emit();await process_frame
	check(is_equal_approx(float(app.village.layout.effects[0].length),1.25) and is_equal_approx(app._effect_node(0).scale.y,1.25) and app.selection_bar.length_label.text=="1.25×","Kéo dài multiplies waterfall length by 1.25 and updates GPU scale.y")
	bar_button(app,"length_down").pressed.emit();await process_frame
	check(is_equal_approx(float(app.village.layout.effects[0].length),1.0),"Ngắn lại multiplies waterfall length by 0.8 back to 1.0×")
	var k_ev:=InputEventKey.new();k_ev.pressed=true;k_ev.keycode=KEY_BRACKETRIGHT;app._unhandled_input(k_ev)
	check(is_equal_approx(float(app.village.layout.effects[0].length),1.25),"']' key stretches selected waterfall longer")
	k_ev.keycode=KEY_BRACKETLEFT;app._unhandled_input(k_ev)
	check(is_equal_approx(float(app.village.layout.effects[0].length),1.0),"'[' key shortens selected waterfall")
	for i in range(25):app._stretch_selected_effect(0.8)
	check(is_equal_approx(float(app.village.layout.effects[0].length),Effects.MIN_LENGTH),"Waterfall length clamps cleanly at MIN_LENGTH (0.25×)")
	for i in range(30):app._stretch_selected_effect(1.25)
	check(is_equal_approx(float(app.village.layout.effects[0].length),Effects.MAX_LENGTH),"Waterfall length clamps cleanly at MAX_LENGTH (5.0×)")
	app._set_effect_value("length",1.0);await process_frame

	# Direct on-canvas handle drag: Top edge (vertical stretch), Corner (uniform resize), Bottom edge (pin top lip)
	app._select_tool("effect_move");await process_frame
	var q_wf:PackedVector2Array=app._effect_quad(0)
	var top_mp:Vector2=(q_wf[0]+q_wf[1])*0.5
	app._begin(top_mp);app._drag(top_mp+Vector2(0,-45));app._end(top_mp+Vector2(0,-45));await process_frame
	var len_after_top:=float(app.village.layout.effects[0].length)
	check(len_after_top>1.25 and is_equal_approx(app._effect_node(0).scale.y,len_after_top),"Dragging top midpoint handle stretches waterfall taller directly on canvas")
	app._undo();await app.core.flush();await process_frame
	check(is_equal_approx(float(app.village.layout.effects[0].length),1.0),"Undo restores waterfall length before top-handle drag")
	q_wf=app._effect_quad(0)
	var bot_mp:Vector2=(q_wf[2]+q_wf[3])*0.5
	var top_scr_before:Vector2=(q_wf[0]+q_wf[1])*0.5
	app._begin(bot_mp);app._drag(bot_mp+Vector2(0,40));app._end(bot_mp+Vector2(0,40));await process_frame
	var q_wf_after_bot:PackedVector2Array=app._effect_quad(0)
	var top_scr_after:Vector2=(q_wf_after_bot[0]+q_wf_after_bot[1])*0.5
	check(float(app.village.layout.effects[0].length)>1.2 and top_scr_before.distance_to(top_scr_after)<2.5,"Dragging bottom midpoint handle extends plunge downward while pinning top cliff lip")
	var corner_pt:Vector2=q_wf_after_bot[1]
	var w_before_c:=float(app.village.layout.effects[0].width)
	app._begin(corner_pt);app._drag(corner_pt+Vector2(35,-35));app._end(corner_pt+Vector2(35,-35));await process_frame
	check(float(app.village.layout.effects[0].width)>w_before_c*1.1,"Dragging corner handle scales waterfall width uniformly")

	# Place Sóng lan (kind=2) and stretch horizontally
	app._select_tool("effect");close_popup(app);app.effect_kind=2;app.prop_width=96.0
	tap(app,app.camera.unproject_position(Vector3(640,0,380)));await process_frame
	bar_button(app,"length_up").pressed.emit();await process_frame
	check(int(app.village.layout.effects[1].kind)==2 and is_equal_approx(app._effect_node(1).scale.x,1.25) and is_equal_approx(app._effect_node(1).scale.y,0.75),"Sóng lan stretches horizontally along water surface while preserving 4:3 splash aspect")

	# 15. Regression checks:
	# (A) Thác nước stretched upward (top handle / Kéo dài up to 4.5x) keeps bottom splash 100% pinned & unclipped.
	# (B) Sóng lan renders 100% of both top and bottom halves above the Y=0 ground/water depth buffer.
	app._set_effect_value("width",120.0);await process_frame
	var wr_node:Sprite3D=app._effect_node(1)
	var wr_aabb:AABB=wr_node.get_aabb()
	var cam_tr:Transform3D=app.camera.global_transform
	var view_mat:Transform3D=cam_tr.affine_inverse()
	var right_v:Vector3=cam_tr.basis.x
	var up_v:Vector3=cam_tr.basis.y
	var back_v:Vector3=cam_tr.basis.z
	var wr_p0:Vector3=wr_node.global_position
	var wr_sy_top:float=(wr_aabb.position.y+wr_aabb.size.y)*wr_node.scale.y
	var wr_sy_bot:float=wr_aabb.position.y*wr_node.scale.y
	var wr_lift_top:float=maxf(wr_sy_top,0.0)*(maxf(back_v.y,0.0)/maxf(absf(up_v.y),0.15))+maxf(-wr_sy_top,0.0)*(absf(up_v.y)/maxf(back_v.y,0.2))+12.0
	var wr_lift_bot:float=maxf(wr_sy_bot,0.0)*(maxf(back_v.y,0.0)/maxf(absf(up_v.y),0.15))+maxf(-wr_sy_bot,0.0)*(absf(up_v.y)/maxf(back_v.y,0.2))+12.0
	var wr_all_clear:=true
	for uv_y in [0.0,0.25,0.5,0.62,0.75,0.9,1.0]:
		var sy_u:float=lerpf(wr_sy_top,wr_sy_bot,uv_y)
		var eff_vz:float=(view_mat*wr_p0).z+lerpf(wr_lift_top,wr_lift_bot,uv_y)
		var w_sil:Vector3=wr_p0+up_v*sy_u
		var t_gnd:float=-w_sil.y/back_v.y
		var gnd_vz:float=(view_mat*(w_sil+back_v*t_gnd)).z
		if eff_vz<=gnd_vz+4.0:wr_all_clear=false
	check(wr_all_clear,"Sóng lan full ellipse (UV.y 0.0..1.0 including bottom half) stays strictly in front of ground/water depth buffer")

	app.selected_effect_instance=str(app.village.layout.effects[0].instance);await process_frame
	app._set_effect_value("elevation",0.0);app._set_effect_value("width",110.0);app._set_effect_value("length",1.0);await process_frame
	var wf_node:Sprite3D=app._effect_node(0)
	var wf_aabb:AABB=wf_node.get_aabb()
	check(is_equal_approx(wf_aabb.position.y,0.0) and is_equal_approx(wf_node.get_meta("editor_anchor").y,1.0),"Thác nước anchor is pinned at exact bottom foot (UV.y=1.0, VERTEX.y>=0)")
	var q_wf_1x:PackedVector2Array=app._effect_quad(0)
	var foot_before:Vector2=(q_wf_1x[2]+q_wf_1x[3])*0.5
	var foam_h_1x:float=q_wf_1x[0].distance_to(q_wf_1x[3])*0.32
	var top_h_pt:Vector2=(q_wf_1x[0]+q_wf_1x[1])*0.5
	app._begin(top_h_pt);app._drag(top_h_pt+Vector2(0,-220));app._end(top_h_pt+Vector2(0,-220));await process_frame
	var wf_len_tall:=float(app.village.layout.effects[0].length)
	var q_wf_tall:PackedVector2Array=app._effect_quad(0)
	var foot_after:Vector2=(q_wf_tall[2]+q_wf_tall[3])*0.5
	var bot_start_uv:float=1.0-0.32/wf_len_tall
	var foam_h_tall:float=q_wf_tall[0].distance_to(q_wf_tall[3])*(1.0-bot_start_uv)
	var wf_p0:Vector3=wf_node.global_position
	var wf_sy_top:float=(wf_aabb.position.y+wf_aabb.size.y)*wf_node.scale.y
	var wf_sy_bot:float=wf_aabb.position.y*wf_node.scale.y
	var wf_lift_top:float=maxf(wf_sy_top,0.0)*(maxf(back_v.y,0.0)/maxf(absf(up_v.y),0.15))+38.0
	var wf_lift_bot:float=maxf(wf_sy_bot,0.0)*(maxf(back_v.y,0.0)/maxf(absf(up_v.y),0.15))+38.0
	var wf_all_clear:=true
	for uv_y in [0.0,0.5,bot_start_uv,0.95,1.0]:
		var sy_w:float=lerpf(wf_sy_top,wf_sy_bot,uv_y)
		var eff_vz_w:float=(view_mat*wf_p0).z+lerpf(wf_lift_top,wf_lift_bot,uv_y)
		var w_sil_w:Vector3=wf_p0+up_v*sy_w
		var gnd_vz_w:float=(view_mat*(w_sil_w+back_v*(-w_sil_w.y/back_v.y))).z
		if eff_vz_w<=gnd_vz_w+10.0:wf_all_clear=false
	check(wf_len_tall>2.5 and foot_before.distance_to(foot_after)<0.1 and absf(foam_h_tall-foam_h_1x)<0.5 and wf_all_clear,"Stretching Thác nước upward keeps bottom splash 100% pinned at foot and unclipped by depth buffer")

	print("EFFECT SELECT CHECKS: %d passed, %d failed"%[passed,failed])
	quit(1 if failed>0 else 0)

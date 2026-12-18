extends SceneTree
## Decoration tab redesign: tap an icon to select it, then scale / move / delete it
## through the floating action bar. Uses real _begin/_drag/_end gestures and button signals.
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
const PropAnimation=preload("res://addons/terrain_atlas/prop_animation.gd")
var passed:=0
var failed:=0
func check(ok:bool,label:String):
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;print("FAIL ",label);push_error("PROP SELECT CHECK: "+label)
func _initialize():call_deferred("run")
func sample(app:Node,index:int,opaque:bool)->Vector2:
	var quad:PackedVector2Array=app._icon_quad(index);var node:Sprite3D=app._icon_node(index)
	var entry:Dictionary=app.village.catalog.icon[int(node.get_meta("asset_id"))-1]
	var path:String=entry.animation.file if entry.get("animation",{}).has("file") else entry.file
	var image:=Image.new();image.load_png_from_buffer(FileAccess.get_file_as_bytes("res://"+path))
	for y in range(80,96,2):
		for x in range(8,93,2):
			var uv:=Vector2(x,y)/100.0;var alpha:=PropAnimation.alpha_at(node,uv,image,app.village.animation_time)
			if (alpha>.8 if opaque else alpha<.01):return quad[0]+(quad[1]-quad[0])*uv.x+(quad[3]-quad[0])*uv.y
	return Vector2(-1,-1)
func tap(app:Node,screen:Vector2)->void:
	app._begin(screen);app._end(screen)
func bar_button(app:Node,name:String)->Button:
	return app.selection_bar.find_child(name,true,false) as Button
func instances_in_layers(app:Node,instance:String)->int:
	var count:=0
	for layer in app.village.layers.values():
		for child in layer.get_children():
			if str(child.name)==instance or str(child.name)==instance+"_Collision":count+=1
	return count
func run():
	root.size=Vector2i(1440,900);await process_frame
	var app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
	app.village.layout.objects=[];app.village.layout.bridges=[];app.village.layout.stairs=[];app._refresh_objects()

	# 1. Opening the Decoration tab lands in Select mode.
	app._select_tool("soil");app._select_category("prop")
	check(app.brush.mode=="move","Opening the Decoration tab selects the Select/Edit tool by default")
	var order:Array=[]
	for b in app.tool_buttons:if app.tool_buttons[b].visible:order.append(b)
	check(app.CATEGORIES.prop.tools[0]=="move" and app.tool_buttons.move.visible and app.tool_buttons.prop.visible and app.tool_buttons.prop_erase.visible,"Decoration tab shows Select, Add and sweep-erase tools")
	check(not app.radius_slider.visible,"Brush radius slider is hidden in Select mode")

	# 2. Place a banyan tree (solid, animated) and a water wheel through the Add tool.
	app._select_tool("prop");app.prop_id=25;app.prop_width=110
	var tree_anchor:=Vector2(520,560);tap(app,app.camera.unproject_position(Vector3(tree_anchor.x,0,tree_anchor.y)))
	app.prop_id=32;app.prop_width=125
	var wheel_anchor:=Vector2(980,600);tap(app,app.camera.unproject_position(Vector3(wheel_anchor.x,0,wheel_anchor.y)))
	await app.core.flush();await process_frame
	check(app.village.layout.objects.size()==2,"Add tool places two icons")
	check(app.selected_instance==str(app.village.layout.objects[1].instance),"Newly placed icon becomes the selection")
	await process_frame
	check(app.selection_bar.visible,"Action bar appears right after placing an icon")

	# 3. Select mode: tap icon -> bar; tap empty -> deselect.
	app._select_tool("move");app._deselect();await process_frame
	check(not app.selection_bar.visible,"Action bar hides when nothing is selected")
	var tree_click:=sample(app,0,true)
	tap(app,tree_click);await process_frame
	var tree:Dictionary=app.village.layout.objects[0]
	check(app.selected_instance==str(tree.instance),"Tapping the opaque part of an icon selects it")
	check(app.selection_bar.visible and app.selection_bar.size_label.text=="110","Action bar shows over the selection with its current size")
	var quad:PackedVector2Array=app._icon_quad(0);var top:=INF
	for p in quad:top=minf(top,p.y)
	var bar_rect:Rect2=app.selection_bar.get_global_rect()
	check(bar_rect.end.y<=top+1.0 or bar_rect.position.y>=top,"Action bar is placed above (or flipped below) the icon, not over the grab area")
	check(not app._in_canvas(bar_rect.get_center()),"Touches on the action bar never reach the map")
	var empty:Vector2=app.camera.unproject_position(Vector3(250,0,700))
	tap(app,empty);await process_frame
	check(app.selected_instance=="" and not app.selection_bar.visible,"Tapping empty ground deselects and hides the bar")
	tap(app,tree_click);await process_frame

	# 4. Scale up via the real button.
	var node_before:Sprite3D=app._icon_node(0);var px_before:float=node_before.pixel_size
	var col_before=app.village.layers[tree.layer].get_node_or_null(str(tree.instance)+"_Collision")
	var radius_before:float=col_before.get_child(0).shape.radius if col_before else 0.0
	bar_button(app,"scale_up").pressed.emit();await process_frame
	tree=app.village.layout.objects[0]
	var node_after:Sprite3D=app._icon_node(0)
	check(is_equal_approx(float(tree.width),137.5),"Phóng to multiplies width by 1.25 (110 -> 137.5)")
	check(node_after!=null and is_equal_approx(node_after.pixel_size,px_before*1.25),"Rebuilt sprite pixel_size grows by the same factor")
	check(instances_in_layers(app,str(tree.instance))==(2 if col_before else 1),"Scaling leaves exactly one sprite (and one collider), no duplicates")
	if col_before:
		var col_after=app.village.layers[tree.layer].get_node_or_null(str(tree.instance)+"_Collision")
		check(col_after and is_equal_approx(col_after.get_child(0).shape.radius,maxf(3,137.5*.16)) and col_after.get_child(0).shape.radius>radius_before,"Collider radius follows the new width")
	check(node_after.position.is_equal_approx(node_before.position) if is_instance_valid(node_before) else Vector3(tree.point[0],0,tree.point[1]).distance_to(Vector3(tree_anchor.x,0,tree_anchor.y))<.01,"Scaling keeps the icon foot anchored in place")
	check(node_after.material_override!=null and node_after.has_meta("asset_id"),"Animated tree keeps its animation material after scaling")
	check(app.selected_instance==str(tree.instance),"Icon stays selected after scaling")
	await process_frame
	check(app.selection_bar.size_label.text=="138","Size label updates after scaling")
	check(app.core.dirty,"Scaling marks the map as unsaved")

	# 5. Undo / redo scaling.
	app._undo();await app.core.flush();await process_frame
	check(is_equal_approx(float(app.village.layout.objects[0].width),110.0) and is_equal_approx(app._icon_node(0).pixel_size,px_before),"Undo restores original width and sprite size")
	app._redo();await app.core.flush();await process_frame
	check(is_equal_approx(float(app.village.layout.objects[0].width),137.5),"Redo reapplies scaling")
	check(app._selected_index()==0 and app.selection_bar.visible,"Selection and bar survive undo/redo")

	# 6. Scale limits and thu nhỏ.
	bar_button(app,"scale_down").pressed.emit()
	check(is_equal_approx(float(app.village.layout.objects[0].width),110.0),"Thu nhỏ multiplies width by 0.8")
	for i in range(30):app._scale_selected(0.8)
	check(is_equal_approx(float(app.village.layout.objects[0].width),app.PROP_MIN_WIDTH),"Width never drops below the minimum")
	for i in range(40):app._scale_selected(1.25)
	check(is_equal_approx(float(app.village.layout.objects[0].width),app.PROP_MAX_WIDTH),"Width never exceeds the maximum")
	app.village.layout.objects[0].width=110.0;app._rebuild_icon(app.village.layout.objects[0])

	# 7. Height scales proportionally when present.
	app._record_layout_action(func():app.village.layout.objects[0].height=80.0;app._rebuild_icon(app.village.layout.objects[0]))
	app._scale_selected(1.25)
	check(is_equal_approx(float(app.village.layout.objects[0].height),100.0),"Explicit height scales together with width")
	app._record_layout_action(func():app.village.layout.objects[0].erase("height");app.village.layout.objects[0].width=110.0;app._rebuild_icon(app.village.layout.objects[0]))
	await app.core.flush()

	# 7b. With game-style decoration collision enabled, scaling rebuilds exactly one collider.
	app.village.decoration_collision=true;app._rebuild_icon(app.village.layout.objects[0])
	var solid:Dictionary=app.village.layout.objects[0]
	app._scale_selected(1.25)
	var col=app.village.layers[solid.layer].get_node_or_null(str(solid.instance)+"_Collision")
	check(col!=null and is_equal_approx(col.get_child(0).shape.radius,maxf(3,float(app.village.layout.objects[0].width)*.16)),"Collider radius follows the scaled width")
	check(instances_in_layers(app,str(solid.instance))==2,"Scaling with collision keeps one sprite and one collider")
	app._undo();await app.core.flush()
	app.village.decoration_collision=false;app._refresh_objects()

	# 8. Water wheel keeps its moving rotor after scaling.
	var wheel_click:=sample(app,1,true);tap(app,wheel_click);await process_frame
	check(app._selected_index()==1,"Tapping the water wheel switches the selection")
	app._scale_selected(1.25)
	var wheel:Sprite3D=app._icon_node(1)
	check(wheel.get_meta("animation_kind","")=="waterwheel" and is_equal_approx(float(app.village.layout.objects[1].width),156.25),"Scaled water wheel still uses the rotor animation")
	await app.core.flush()

	# 9. Drag the selected icon to move it.
	tap(app,sample(app,0,true));await process_frame
	tree=app.village.layout.objects[0]
	var grab:=sample(app,0,true);var start:=Vector2(tree.point[0],tree.point[1])
	app._begin(grab);app._drag(grab)
	var dest:=Vector2(700,640);var floor_level:int=app.core.model.floor_at(dest)
	var dest_screen:Vector2=app.camera.unproject_position(Vector3(dest.x,floor_level*36*app.village.terrain.scale.y+.3,dest.y))+app.move_grab_screen
	app._drag(dest_screen);await process_frame
	check(not app.selection_bar.visible,"Action bar hides while the icon is being dragged")
	app._end(dest_screen);await process_frame
	tree=app.village.layout.objects[0]
	check(Vector2(tree.point[0],tree.point[1]).distance_to(dest)<.1 and Vector2(tree.point[0],tree.point[1]).distance_to(start)>50,"Dragging the selected icon moves it")
	check(app.selected_instance==str(tree.instance) and app.selection_bar.visible,"Moved icon stays selected and bar returns")
	await app.core.flush()

	# 10. Delete via the bar, then undo.
	var deleted_instance:=str(tree.instance)
	bar_button(app,"delete").pressed.emit();await process_frame
	check(app.village.layout.objects.size()==1 and instances_in_layers(app,deleted_instance)==0,"🗑 removes the sprite and its collider from the scene")
	check(app.selected_instance=="" and not app.selection_bar.visible,"Deleting clears the selection and hides the bar")
	app._undo();await app.core.flush();await process_frame
	check(app.village.layout.objects.size()==2 and instances_in_layers(app,deleted_instance)>=1,"Undo brings the deleted icon back")
	app._redo();await app.core.flush()
	check(app.village.layout.objects.size()==1,"Redo deletes it again")
	app._undo();await app.core.flush()

	# 11. Deselect button and keyboard shortcuts.
	app.selected_instance=str(app.village.layout.objects[0].instance);await process_frame
	bar_button(app,"deselect").pressed.emit();await process_frame
	check(app.selected_instance=="" and not app.selection_bar.visible,"✕ button deselects")
	app.selected_instance=str(app.village.layout.objects[0].instance)
	var w0:=float(app.village.layout.objects[0].width)
	var key:=InputEventKey.new();key.pressed=true;key.keycode=KEY_EQUAL;app._unhandled_input(key)
	check(is_equal_approx(float(app.village.layout.objects[0].width),w0*1.25),"'+' key scales the selected icon up")
	key.keycode=KEY_ESCAPE;app._unhandled_input(key)
	check(app.selected_instance=="","Esc deselects")
	await app.core.flush()

	# 12. Bar hidden in other tabs.
	app.selected_instance=str(app.village.layout.objects[0].instance);app._select_category("terrain");await process_frame
	check(not app.selection_bar.visible,"Action bar is hidden outside the Decoration tab")
	app._select_category("prop")

	# 13. Save / reopen keeps the new width; game export carries it.
	var scaled_w:=float(app.village.layout.objects[0].width)
	var dir:=ProjectSettings.globalize_path("user://prop_select_checks");DirAccess.make_dir_recursive_absolute(dir)
	var path:=dir.path_join("scaled.atlasmap")
	check(app.save_editable(path)==OK,"Editable map saves")
	app.village.layout.objects[0].width=50.0
	app.dialog_action="open";await app._file_selected(path);await app.core.flush()
	check(is_equal_approx(float(app.village.layout.objects[0].width),scaled_w),"Reopened .atlasmap keeps the scaled width")
	var export_path:=dir.path_join("scaled-game.zip")
	var result:Error=await app.export_game(export_path)
	var layout_text:=""
	for f in DirAccess.get_files_at(dir):
		if f.ends_with("-layout.json"):layout_text=FileAccess.get_file_as_string(dir.path_join(f))
	var exported=JSON.parse_string(layout_text) if not layout_text.is_empty() else null
	var found:=false
	if exported is Dictionary:
		for o in exported.get("objects",[]):
			if is_equal_approx(float(o.get("width",0)),scaled_w):found=true
	check(result==OK and found,"Game export layout carries the scaled width")

	print("PROP SELECT CHECKS: %d passed, %d failed"%[passed,failed])
	quit(1 if failed>0 else 0)

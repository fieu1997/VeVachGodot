extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
var app:Node3D
var passed:=0
var failed:=0

func check(value:bool,label:String):
	if value:passed+=1;print("PASS ",label)
	else:failed+=1;push_error("CLEAR_CHECK: "+label)

func _initialize():call_deferred("run")

func run():
	root.size=Vector2i(1440,900)
	await process_frame
	app=Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()
	
	# Load complex map 862 (village)
	app._load_layout("res://maps/village/layout.json")
	await app.core.flush()
	for i in range(5): await process_frame
	
	check(app.village.layout.objects.size()>50,"Sample map has rich prop collection")
	check(app.village.layout.bridges.size()>0,"Sample map has bridges")
	
	var p:=Vector2(630, 460)
	var screen:Vector2=app.camera.unproject_position(Vector3(p.x,0,p.y))
	
	# Test 1: Instant Clear execution speed and completeness
	var t0:=Time.get_ticks_msec()
	app._clear()
	var elapsed:=Time.get_ticks_msec()-t0
	check(elapsed<50,"_clear() executes synchronously in %d ms (< 50ms, no 15s lag)"%elapsed)
	
	check(app.village.layout.objects.is_empty(),"All props cleared")
	check(app.village.layout.bridges.is_empty(),"All bridges cleared")
	check(app.village.layout.stairs.is_empty(),"All stairs cleared")
	check(app.village.layout.get("effects",[]).is_empty(),"All effects cleared")
	check(app.core.model.floor_at(p)==0,"Terrain is flat floor 0")
	
	# Check 100% full grass
	var all_grass:=true
	var ground:PackedByteArray=app.core.model.data.ground
	for b in ground:
		if b!=255:all_grass=false;break
	check(all_grass,"Terrain is 100% full grass (ground=255 everywhere)")
	
	# Check cliff meshes removed
	var non_null_chunks:=0
	for key in app.core.chunks:
		if app.core.chunks[key].mesh!=null:non_null_chunks+=1
	check(non_null_chunks==0,"Zero cliff meshes remain on screen")
	
	# Check water removed
	var water_root:Node=app.village.terrain._scene.get_node_or_null("EditableWater")
	check(water_root!=null and water_root.get_child_count()==0,"Zero water meshes remain")
	check(not app.core.dirty,"Core is clean and ready for immediate painting")
	
	# Check colored grass cleared from both cache.lip and GPU texture tLip
	var lip_all_zero := true
	var lip_cache: PackedByteArray = app.core.cache.get("lip", PackedByteArray())
	for b in lip_cache:
		if b != 0: lip_all_zero = false; break
	check(lip_all_zero and not lip_cache.is_empty(), "cache.lip is 100% all zeroes immediately upon _clear()")
	var lip_tex: ImageTexture = app.core.textures.get("lip")
	check(lip_tex != null, "textures.lip exists on GPU")
	if lip_tex != null:
		var lip_img := lip_tex.get_image()
		var p_tile := Vector2i(int(p.x/4), int(p.y/4))
		var px_col := lip_img.get_pixel(p_tile.x, p_tile.y)
		check(px_col.a == 0.0, "GPU tLip texture has 0.0 alpha immediately after clear (colored grass wiped instantly)")
	
	# Test 2: Paint immediately after clear
	var tile_idx:int=int(p.y/4)*(app.core.model.nx+1)+int(p.x/4)
	app._select_tool("soil")
	app._begin(screen)
	app._drag(screen+Vector2(20,0))
	app._end(screen+Vector2(20,0))
	check(app.core.model.data.ground[tile_idx]<255,"Soil paints immediately on cleared full-grass map")
	await app.core.flush()
	
	# Test 3: Undo paint, then Undo clear
	app._undo()
	await app.core.flush()
	check(app.core.model.data.ground[tile_idx]==255,"Undo paint restores pristine grass")
	
	app._undo()
	await app.core.flush()
	check(app.village.layout.objects.size()>50,"Undo clear restores original 862 map with props")
	
	# Test 4: Redo clear
	app._redo()
	await app.core.flush()
	check(app.village.layout.objects.is_empty() and app.core.model.floor_at(p)==0,"Redo clear restores pristine empty map")
	
	print("\nCLEAR MAP CHECKS: %d passed, %d failed\n"%[passed,failed])
	quit(1 if failed else 0)

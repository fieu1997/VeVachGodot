extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
var app:Node3D
var passed:=0
var failed:=0

func check(value:bool,label:String):
	if value:passed+=1;print("PASS ",label)
	else:failed+=1;push_error("TWO_FINGER_CHECK: "+label)

func _initialize():call_deferred("run")

func touch(index:int,position:Vector2,pressed:bool):
	var event:=InputEventScreenTouch.new()
	event.index=index
	event.position=position
	event.pressed=pressed
	Input.parse_input_event(event)
	await process_frame

func drag(index:int,position:Vector2):
	var event:=InputEventScreenDrag.new()
	event.index=index
	event.position=position
	Input.parse_input_event(event)
	await process_frame

func run():
	root.size=Vector2i(1440,900)
	await process_frame
	app=Editor.new()
	root.add_child(app)
	await process_frame
	await app.core.flush()
	app._clear()
	await app.core.flush()

	var screen:Vector2=app.camera.unproject_position(Vector3(630,0,460))
	var initial_height:=PackedByteArray(app.core.model.data.height).duplicate()
	var initial_ground:=PackedByteArray(app.core.model.data.ground).duplicate()

	# Test 1: Raise tool with two fingers (Pinch / Zoom gesture)
	app._select_tool("raise")
	await process_frame

	# Finger 1 lands on screen
	await touch(0,screen,true)
	check(app.pending_stamp,"Finger 1 sets pending_stamp without painting immediately")
	check(PackedByteArray(app.core.model.data.height)==initial_height,"No height modified on first touch")

	# Finger 1 jitters slightly (< 8px)
	await drag(0,screen+Vector2(2,2))
	check(PackedByteArray(app.core.model.data.height)==initial_height,"Micro jitter does not paint")

	# Finger 2 lands on screen (Pinch gesture initiated)
	await touch(1,screen+Vector2(120,0),true)
	check(not app.pending_stamp,"Finger 2 cancels pending stamp immediately")
	check(PackedByteArray(app.core.model.data.height)==initial_height,"No height modified when finger 2 touches")

	# Two fingers pinch/pan
	await drag(0,screen+Vector2(30,10))
	await drag(1,screen+Vector2(150,10))
	check(PackedByteArray(app.core.model.data.height)==initial_height,"Pinching and panning never paints height")

	# Both fingers release
	await touch(1,screen+Vector2(150,10),false)
	await touch(0,screen+Vector2(30,10),false)
	check(PackedByteArray(app.core.model.data.height)==initial_height,"Releasing two fingers never paints accidental height")
	check(not app.core.model.stroke_changed,"Stroke history remains clean and untouched")

	# Test 2: Single-finger deliberate tap on raise tool
	var point_before:Dictionary=app._pick(screen)
	var tile_idx:int=int(point_before.point.y/4)*(app.core.model.nx+1)+int(point_before.point.x/4)
	var h_before:int=app.core.model.data.height[tile_idx]

	await touch(0,screen,true)
	check(app.core.model.data.height[tile_idx]==h_before,"Touch down does not paint yet")
	await touch(0,screen,false)
	check(app.core.model.data.height[tile_idx]==h_before+1,"Single-finger tap paints exactly 1 stamp on release")

	# Test 3: Soil tool with two fingers
	app._select_tool("soil")
	await process_frame
	var soil_ground:=PackedByteArray(app.core.model.data.ground).duplicate()

	await touch(0,screen,true)
	await drag(0,screen+Vector2(1,1))
	await touch(1,screen+Vector2(100,50),true)
	await drag(0,screen+Vector2(20,20))
	await drag(1,screen+Vector2(120,70))
	await touch(1,screen+Vector2(120,70),false)
	await touch(0,screen+Vector2(20,20),false)
	check(PackedByteArray(app.core.model.data.ground)==soil_ground,"Soil tool with two-finger pinch never leaves garbage paint")

	# Test 4: Single-finger drag with soil tool
	await touch(0,screen,true)
	await drag(0,screen+Vector2(40,0))
	await drag(0,screen+Vector2(80,0))
	await touch(0,screen+Vector2(80,0),false)
	check(PackedByteArray(app.core.model.data.ground)!=soil_ground,"Deliberate single-finger drag paints continuously")

	print("\nTWO-FINGER GESTURE CHECKS: %d passed, %d failed\n"%[passed,failed])
	quit(1 if failed else 0)

extends SceneTree
const Village = preload("res://addons/terrain_atlas/village.gd")
const Bridges = preload("res://addons/terrain_atlas/bridge_factory.gd")
var passed := 0
var failed := 0
func check(ok: bool, label: String) -> void:
	if ok: passed += 1; print("PASS ",label)
	else: failed += 1; push_error("FAIL "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var map := Village.new()
	map.layout_path = "res://maps/village/layout.json"
	root.add_child(map)
	check(map.last_error.is_empty(),"Layered village loads")
	check(map.terrain.map_size == Vector2i(1280,720),"Real terrain model dimensions")
	check(map.catalog.icon.size()>=24 and map.catalog.bridge.size()>=4 and map.catalog.stairs.size()==4,"Shared catalog preserves original art IDs")
	check(map.layers.size()==8,"Decoration, farm, fence, flower, bridge, stair and effect nodes separate")
	var sprites := 0
	for key in map.layers:
		for node in map.layers[key].get_children():
			if node is Sprite3D:sprites += 1
	check(sprites == map.layout.objects.size() and sprites>200,"All retained decoration placements create actual sprites")
	check(map._textures.size()<=40 and map._textures.size()<sprites/4,"Repeated props reuse shared textures")
	var tree: Sprite3D = map.layers.Trees.get_child(0)
	check(tree.offset.y > 0 and tree.billboard==BaseMaterial3D.BILLBOARD_ENABLED,"Tree grows above its ground anchor")
	var bed: Sprite3D = map.layers.Farm.get_child(0)
	check(bed.axis==Vector3.AXIS_Y and bed.billboard==BaseMaterial3D.BILLBOARD_DISABLED,"Crop beds lie on the ground")
	map.set_layer_visible("Trees",false)
	check(not map.layers.Trees.visible and map.layers.Decorations.visible,"Individual layer visibility")
	map.set_layer_visible("Trees",true)
	map.set_water_visible(false)
	var water_hidden := true
	for node in map.terrain._scene.get_children():
		if node.name.begins_with("Water"):water_hidden = water_hidden and not node.visible
	check(water_hidden,"Water is separately controlled")
	map.set_water_visible(true)
	for style in range(1,5):
		var parts: Dictionary = map.catalog.bridge[style-1].parts
		var short_tex := Bridges.make_texture(parts,110,70)
		var long_tex := Bridges.make_texture(parts,240,70)
		check(short_tex.get_width() < long_tex.get_width() and short_tex.get_height()==long_tex.get_height(),"Bridge style %d repeats middle at fixed width"%style)
		var a: Image = load("res://"+str(parts.left)).get_image()
		var b: Image = long_tex.get_image().get_region(Rect2i(0,0,a.get_width(),a.get_height()))
		check(a.get_data()==b.get_data(),"Bridge style %d keeps cap pixels"%style)
	var vertical_spec: Dictionary = map.layout.bridges[0].duplicate(true)
	vertical_spec.start = [200,180]; vertical_spec.end = [200,320]; vertical_spec.style = 3
	var vertical := Bridges.create(vertical_spec,map.catalog,map.terrain.scale.y)
	check(absf(vertical.rotation.y+PI*.5)<.001,"Bridge endpoints support vertical spans")
	var world_end: Vector3 = vertical.position+vertical.basis*Vector3(70,0,0)
	check(Vector2(world_end.x,world_end.z).is_equal_approx(Vector2(200,320)),"Vertical deck reaches requested endpoint")
	vertical.free()
	var invalid: Dictionary = map.layout.duplicate(true)
	invalid.objects[0].asset = "icon:999"
	check(not map._validate_layout(invalid,map.catalog).is_empty(),"Bad asset ID rejected before replacing map")
	var bridge: Node3D = map.layers.Bridges.get_child(0)
	check(bridge.get_meta("walkable") and bridge.get_node_or_null("DeckCollision")!=null,"Bridge deck has real collision")
	var stairs: Node3D = map.layers.Stairs.get_child(0)
	check(stairs.get_node("StairRamp").get_child(0).shape is ConvexPolygonShape3D,"Staircase has sloped collision hull")
	var bs: Dictionary = map.layout.bridges[0]
	var center := (Vector2(bs.start[0],bs.start[1])+Vector2(bs.end[0],bs.end[1]))*.5
	check(is_equal_approx(map.walk_height(center),1.5),"Bridge walk-height query")
	var ss: Dictionary = map.layout.stairs[0]
	var mid := (Vector2(ss.start[0],ss.start[1])+Vector2(ss.end[0],ss.end[1]))*.5
	check(absf(map.walk_height(mid)-72.8)<.1,"Stair height interpolates between levels")
	await physics_frame
	await physics_frame
	var ray := PhysicsRayQueryParameters3D.create(Vector3(center.x,400,center.y),Vector3(center.x,-10,center.y))
	var hit := map.get_world_3d().direct_space_state.intersect_ray(ray)
	check(not hit.is_empty() and hit.collider.name=="DeckCollision" and absf(hit.position.y-1.5)<.1,"Physics ray lands on bridge above the river")
	ray = PhysicsRayQueryParameters3D.create(Vector3(mid.x,400,mid.y),Vector3(mid.x,-10,mid.y))
	hit = map.get_world_3d().direct_space_state.intersect_ray(ray)
	check(not hit.is_empty() and hit.collider.name=="StairRamp" and absf(hit.position.y-72.8)<.2,"Physics ray lands on stair ramp")
	check(map.terrain.get_floor_level(Vector2(402,55))==0,"Wall corridor cleared below stairs")
	var report := {"passed":passed,"failed":failed,"engine":Engine.get_version_info().string,"checks":"Godot runtime, native terrain, layers, shared textures, modular bridge pixels and physics"}
	FileAccess.open("res://verification/village-runtime-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
	print(JSON.stringify(report));quit(1 if failed else 0)

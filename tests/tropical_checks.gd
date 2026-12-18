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
	var map := Village.new(); map.layout_path = "res://maps/tropical_village/layout.json"; root.add_child(map)
	check(map.last_error.is_empty(),"Tropical recipe loads actual native bake")
	check(map.catalog.icon.size()==40 and map.catalog.bridge.size()==5 and map.catalog.stairs.size()==4,"40 stable icon IDs, fifth bridge, original stairs")
	var sprites := {}; var all_sprites := 0
	for layer in map.layers.values():
		for node in layer.get_children():
			if node is Sprite3D:
				all_sprites += 1; sprites[node.get_meta("asset_id")] = node
	check(all_sprites==map.layout.objects.size() and all_sprites>150,"Every placement has a real Sprite3D")
	var found_new := true
	for id in range(25,41): found_new = found_new and sprites.has(id)
	check(found_new,"All appended tropical assets are placed")
	var reused := 0
	for id in sprites: if id<=24: reused += 1
	check(reused>=10,"Existing rocks, fences, bushes, flowers and supplies reused")
	check(sprites[25].billboard==BaseMaterial3D.BILLBOARD_ENABLED and sprites[25].offset.y>0,"Appended banyan stays upright, anchored at its roots")
	check(sprites[30].billboard==BaseMaterial3D.BILLBOARD_ENABLED,"Temple ID above 24 stays upright")
	check(sprites[31].position.z>=180 and map.terrain.get_floor_level(Vector2(sprites[31].position.x,sprites[31].position.z))==0,"Gate sits in front of raised cliff")
	check(sprites[35].axis==Vector3.AXIS_Y and sprites[35].billboard==BaseMaterial3D.BILLBOARD_DISABLED,"Boat is an overhead sprite on water")
	check(sprites[36].axis==Vector3.AXIS_Y and sprites[36].position.y>2,"Lotus clears water depth")
	check(sprites[37].axis==Vector3.AXIS_Y and sprites[37].position.y>0,"Paddy tile lies above terrain")
	var paddies := 0
	for o in map.layout.objects: if o.asset=="icon:37":paddies += 1
	check(paddies==4,"Four independent reusable rice plots")
	check(map._textures.size()<40,"Instances share textures, unused original props stay unloaded")
	var style: Dictionary = map.catalog.bridge[4]
	var texture := Bridges.make_texture(style.parts,280,75)
	var left: Image = load("res://"+style.parts.left).get_image()
	check(texture.get_image().get_region(Rect2i(0,0,left.get_width(),left.get_height())).get_data()==left.get_data(),"Fifth bridge keeps bamboo end-cap pixels")
	var spec: Dictionary = map.layout.bridges[0]
	check(spec.style==5 and spec.autoDetected,"Water span selects the modular bamboo bridge")
	var center := (Vector2(spec.start[0],spec.start[1])+Vector2(spec.end[0],spec.end[1]))*.5
	check(is_equal_approx(map.walk_height(center),1.5),"Bridge walk-height above river")
	await physics_frame; await physics_frame
	var ray := PhysicsRayQueryParameters3D.create(Vector3(center.x,400,center.y),Vector3(center.x,-10,center.y))
	var hit := map.get_world_3d().direct_space_state.intersect_ray(ray)
	check(not hit.is_empty() and hit.collider.name=="DeckCollision" and absf(hit.position.y-1.5)<.1,"Physics ray lands on bamboo deck")
	map.layout_path = "res://maps/village/layout.json"
	await process_frame; await process_frame
	check(map.last_error.is_empty() and map.layout.seed==862 and map.layout.objects.size()>200,"Old map still loads from the same expanded catalog")
	check(map.layers.Farm.get_child(0).axis==Vector3.AXIS_Y,"Original projection behavior stays compatible")
	var report := {"passed":passed,"failed":failed,"engine":Engine.get_version_info().string,"checks":"appended IDs, upright vs flat sprites, reuse, bridge cap pixels and raycast, old-map reload"}
	FileAccess.open("res://verification/tropical-runtime-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
	print(JSON.stringify(report));quit(1 if failed else 0)

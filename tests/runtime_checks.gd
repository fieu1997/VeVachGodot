extends SceneTree

const Terrain = preload("res://addons/terrain_atlas/terrain.gd")
var passed := 0
var failed := 0

func check(condition: bool, label: String) -> void:
	if condition: passed += 1; print("PASS ", label)
	else: failed += 1; push_error("FAIL " + label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var terrain := Terrain.new()
	root.add_child(terrain)
	terrain.bundle_path = "res://demo/demo-map.zip"
	check(terrain.reload_map(), "Load Android bundle in Godot 4")
	check(terrain.map_size == Vector2i(768, 512), "Map dimensions")
	check(terrain._scene.get_node("Terrain").mesh.get_surface_count() == 1, "Real ArrayMesh surface")
	var arrays: Array = terrain._scene.get_node("Terrain").mesh.surface_get_arrays(0)
	check(arrays[Mesh.ARRAY_CUSTOM0] is PackedFloat32Array and arrays[Mesh.ARRAY_CUSTOM1] is PackedFloat32Array, "Native material/rim/head vertex attributes")
	check(terrain.get_floor_level(Vector2(155, 124)) == 3, "Three-level cliff query")
	check(terrain.get_floor_level(Vector2(20, 20)) == 0, "Ground query")
	check(terrain.get_floor_level(Vector2(-1, 50)) == -1, "Outside-map query")
	check(terrain._scene.get_node_or_null("TerrainCollision") != null, "Godot static collision")
	var faces: PackedVector3Array = terrain._scene.get_node("TerrainCollision").get_child(0).shape.get_faces()
	check(faces.size() < arrays[Mesh.ARRAY_VERTEX].size(), "Grass fringe excluded from physical collision")
	terrain.position = Vector3(12, 4, 20)
	terrain.scale = Vector3(0.5, 0.5, 0.5)
	var wp := terrain.map_to_world(Vector2(155, 124), 3)
	check(terrain.world_to_map(wp).is_equal_approx(Vector2(155, 124)), "Transformed map/world coordinates")
	check(is_equal_approx(wp.y, 58.0), "Floor elevation respects node transform")
	var copy := terrain.get_map_data()
	copy["height"][0] = 4
	check(terrain.get_map_data()["height"][0] == 0, "Game code cannot mutate internal source data")
	terrain._clock = 0
	terrain._process(0.1)
	check(is_equal_approx(terrain._clock, 100), "Animated water clock in native milliseconds")
	terrain.animate_water = false
	terrain._process(0.5)
	check(is_equal_approx(terrain._clock, 100), "Pause preserves wave phase")
	terrain.plan_view = true
	check(terrain._materials[0].get_shader_parameter("uPlan") == true, "Plan-view shader switching")
	# Deferred setters are drained before checking physics/reloading fixtures.
	await process_frame
	await physics_frame
	await physics_frame
	var ray := PhysicsRayQueryParameters3D.create(terrain.map_to_world(Vector2(155, 124), 8), terrain.map_to_world(Vector2(155, 124), -1))
	var hit := terrain.get_world_3d().direct_space_state.intersect_ray(ray)
	check(not hit.is_empty() and absf(hit.position.y - 58.0) < 0.1, "Physics ray lands on cliff cap")
	terrain.bundle_path = "res://tests/expanded-map.zip"
	check(terrain.reload_map(), "Expanded map imports")
	check(terrain.map_size == Vector2i(1536, 768) and terrain.get_floor_level(Vector2(155,124)) == 3, "Expansion retains old world coordinates")
	check(terrain.get_floor_level(Vector2(1500,700)) == 0, "Expanded region starts at ground level")
	terrain.bundle_path = "res://tests/empty-map.zip"
	check(terrain.reload_map(), "Empty map imports")
	check(terrain._water_materials.is_empty(), "No water renderer for empty map")
	check(terrain.get_floor_level(Vector2(155,124)) == 0, "Clear-map state")
	var old := terrain._scene
	terrain.bundle_path = "res://tests/corrupt-map.zip"
	check(not terrain.reload_map(), "Corrupt bundle rejected")
	check(terrain._scene == old and terrain.map_size == Vector2i(768,512), "Failed import retains previously loaded scene")
	terrain.bundle_path = ""
	await process_frame
	terrain.queue_free()
	await process_frame
	var report := {"passed": passed, "failed": failed, "engine": Engine.get_version_info().string, "run": "Godot headless runtime and physics; GPU checked separately"}
	var file := FileAccess.open("res://verification/runtime-report.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t") + "\n")
	print(JSON.stringify(report))
	quit(1 if failed else 0)

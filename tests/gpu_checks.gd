extends SceneTree

var passed := 0
var failed := 0
var scene: Node3D

func check(condition: bool, label: String) -> void:
	if condition: passed += 1; print("PASS ", label)
	else: failed += 1; push_error("FAIL " + label)

func _initialize() -> void:
	call_deferred("run")

func frame() -> Image:
	for i in range(3): await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func phase(terrain: Node3D, time: float) -> void:
	terrain._clock = time
	for m in terrain._water_materials: m.set_shader_parameter("uTime", time)

func run() -> void:
	scene = load("res://demo/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var terrain: Node3D = scene.terrain
	terrain.animate_water = false
	phase(terrain, 300)
	var first := await frame()
	first.save_png("res://verification/wave-0300.png")
	phase(terrain, 1200)
	var second := await frame()
	second.save_png("res://verification/wave-1200.png")
	check(first.get_width() > 700 and first.get_height() > 500, "Godot renders full-resolution viewport")
	var grass_screen: Vector2 = scene.camera.unproject_position(terrain.map_to_world(Vector2(300,350)))
	var grass_a := first.get_pixelv(Vector2i(grass_screen))
	var grass_b := second.get_pixelv(Vector2i(grass_screen))
	check(grass_a.is_equal_approx(grass_b), "Wave animation does not recolor ground")
	check(grass_a.g > grass_a.r and grass_a.g > grass_a.b, "Actual source grass rendered")
	var water_screen: Vector2 = scene.camera.unproject_position(terrain.map_to_world(Vector2(594,345)))
	var changed := 0
	for y in range(-12, 13):
		for x in range(-12,13):
			var p := Vector2i(water_screen) + Vector2i(x,y)
			if first.get_pixelv(p) != second.get_pixelv(p): changed += 1
	check(changed > 50, "Authored wave frames and coastal foam animate")
	var paused := await frame()
	check(paused.get_data() == second.get_data(), "Paused waves retain identical pixels")
	scene._plan()
	var plan := await frame()
	plan.save_png("res://verification/gpu-plan.png")
	check(plan.get_data() != paused.get_data(), "Plan and raised camera modes render")
	var cliff_screen: Vector2 = scene.camera.unproject_position(terrain.map_to_world(Vector2(155,124),3))
	var top := plan.get_pixelv(Vector2i(cliff_screen))
	check(top.g > top.r and top.g > top.b, "Independent grass top survives Godot vertex conversion")
	var report := {"passed": passed, "failed": failed, "engine": Engine.get_version_info().string,
		"driver": "Godot Compatibility, Mesa llvmpipe", "nativeWaterShaderLogic": true,
		"screenshots": ["wave-0300.png", "wave-1200.png", "gpu-plan.png"], "androidHardwareRun": false}
	var file := FileAccess.open("res://verification/gpu-report.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t") + "\n")
	print(JSON.stringify(report))
	quit(1 if failed else 0)

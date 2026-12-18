extends Node3D
const Village = preload("res://addons/terrain_atlas/village.gd")
var village: Node3D
var camera: Camera3D
var target := Vector3(640,35,360)
var zoom := 850.0
var dragging := false
var show_decorations := true
var map_label: Label

func _ready() -> void:
	village = Village.new()
	village.layout_path = "res://maps/coastal_altar/layout.json" if FileAccess.file_exists("res://maps/coastal_altar/layout.json") else "res://maps/village/layout.json"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="): village.layout_path = arg.trim_prefix("--layout=")
	add_child(village)
	camera = Camera3D.new(); camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = .1; camera.far = 5000; add_child(camera)
	_update_camera()
	var canvas := CanvasLayer.new(); add_child(canvas)
	var panel := PanelContainer.new(); panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE); panel.offset_bottom = 48; canvas.add_child(panel)
	var row := HBoxContainer.new(); panel.add_child(row)
	for spec in [["↶","Vừa map",_fit],["−","Thu nhỏ",func():_zoom(1.15)],["+","Phóng to",func():_zoom(1/1.15)],["✿","Ẩn/hiện trang trí",_decor],["≈","Chạy/dừng nước",_water]]:
		var button := Button.new(); button.text = spec[0]; button.tooltip_text = spec[1]; button.custom_minimum_size = Vector2(48,48); button.pressed.connect(spec[2]); row.add_child(button)
	var chooser := MenuButton.new(); chooser.text = "▦"; chooser.tooltip_text = "Chọn map"; chooser.custom_minimum_size = Vector2(48,48); row.add_child(chooser)
	for title in ["Map 0 · Bờ Biển Tàu Đắm & Đài Lửa Trại","Map 1 · Làng đồng cỏ 1","Map 2 · Làng nhiệt đới"]:chooser.get_popup().add_item(title)
	chooser.get_popup().id_pressed.connect(_choose_map)
	map_label = Label.new(); map_label.clip_text = true; map_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(map_label); _label()
	if "--capture-village" in OS.get_cmdline_user_args(): _capture()

func _update_camera() -> void:
	camera.size = zoom
	camera.position = target+Vector3(0,2100,700)
	camera.look_at(target)
func _fit() -> void:
	target = Vector3(640,35,360); zoom = 850; _update_camera()
func _choose_map(index: int) -> void:
	var paths := ["res://maps/coastal_altar/layout.json","res://maps/village/layout.json","res://maps/tropical_village/layout.json"]
	var chosen := paths[clampi(index,0,paths.size()-1)]
	if not FileAccess.file_exists(chosen): chosen = "res://maps/village/layout.json"
	village.layout_path = chosen
	# The setter also schedules reload; let the deferred load finish once.
	await get_tree().process_frame
	show_decorations = true; _fit(); _label()
func _label() -> void:
	map_label.text = "%s · %d icon · %d đồ vật" % [village.layout.get("name","Làng đồng cỏ"),village.catalog.get("icon",[]).size(),village.layout.get("objects",[]).size()]
func _zoom(factor: float) -> void:
	zoom = clampf(zoom*factor,250,1600); _update_camera()
func _decor() -> void:
	show_decorations = not show_decorations
	for name in ["Trees","Decorations","Farm","Fences","Flowers"]: village.set_layer_visible(name,show_decorations)
func _water() -> void:
	village.terrain.animate_water = not village.terrain.animate_water
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT: dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:_zoom(1/1.12)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:_zoom(1.12)
	if event is InputEventMouseMotion and dragging:_pan(event.relative)
	if event is InputEventScreenDrag:_pan(event.relative)
	if event is InputEventMagnifyGesture:_zoom(1/event.factor)
func _pan(delta: Vector2) -> void:
	var units := zoom/get_viewport().get_visible_rect().size.y
	target.x -= delta.x*units; target.z -= delta.y*units/.949; _update_camera()
func _frame() -> Image:
	for i in range(4): await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()
func _capture() -> void:
	for i in range(10): await get_tree().process_frame
	village.terrain.animate_water = false
	(get_children().filter(func(n): return n is CanvasLayer)[0] as CanvasLayer).visible = false
	var capture_base: String = village.layout_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(capture_base+"/layers")
	get_viewport().transparent_bg = true
	var complete := await _frame()
	complete.save_png(capture_base+"/preview.png")
	if capture_base=="res://maps/village": complete.save_png("res://verification/village-full.png")
	_decor()
	if capture_base=="res://maps/village": (await _frame()).save_png("res://verification/village-terrain-water-bridge.png")
	village.set_layer_visible("Bridges",false); village.set_layer_visible("Stairs",false); village.set_water_visible(false)
	var ground := await _frame()
	if capture_base=="res://maps/village": ground.save_png("res://verification/village-terrain-only.png")
	ground.save_png(capture_base+"/layers/00-terrain.png")
	village.set_terrain_visible(false)
	for key in village.layers: village.set_layer_visible(key,false)
	village.set_water_visible(true)
	# Wet sand needs its blend-multiply pass over ground in runtime, not a normal PNG layer.
	for node in village.terrain._scene.get_children():
		if node.name.begins_with("WetSand"):node.visible = false
	(await _frame()).save_png(capture_base+"/layers/01-water.png")
	village.set_water_visible(false)
	var index := 2
	for key in village.layers:
		village.set_layer_visible(key,true)
		(await _frame()).save_png((capture_base+"/layers/%02d-%s.png") % [index,key.to_lower()])
		village.set_layer_visible(key,false)
		index += 1
	for key in ["Trees","Decorations","Farm","Fences","Flowers"]: village.set_layer_visible(key,true)
	if capture_base=="res://maps/village": (await _frame()).save_png("res://verification/village-decoration-only.png")
	get_tree().quit()

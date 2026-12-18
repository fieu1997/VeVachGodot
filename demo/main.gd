extends Node3D

const Terrain = preload("res://addons/terrain_atlas/terrain.gd")
var terrain: Node3D
var camera: Camera3D
var target := Vector3(384, 40, 256)
var zoom := 700.0
var dragging := false
var info: Label

func _ready() -> void:
	terrain = Terrain.new()
	terrain.bundle_path = "res://demo/demo-map.zip"
	add_child(terrain)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.1; camera.far = 4000
	add_child(camera)
	_update_camera()
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	panel.offset_bottom = 56
	canvas.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	for pair in [["↶", "Vừa màn hình", _fit], ["−", "Thu nhỏ", func(): _zoom(1.15)], ["+", "Phóng to", func(): _zoom(1.0 / 1.15)], ["▧", "Mặt bằng / xem vách", _plan], ["≈", "Chạy / dừng sóng", _waves]]:
		var button := Button.new()
		button.text = pair[0]; button.tooltip_text = pair[1]
		button.custom_minimum_size = Vector2(56, 56)
		button.pressed.connect(pair[2]); row.add_child(button)
	info = Label.new()
	info.clip_text = true
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.text = "Terrain Atlas · Kéo để di chuyển · Cuộn để zoom"
	row.add_child(info)
	if "--screenshot" in OS.get_cmdline_user_args(): _screenshot()

func _update_camera() -> void:
	camera.size = zoom
	camera.position = target + (Vector3(0, 1600, 0.1) if terrain.plan_view else Vector3(0, 1350, 1200))
	camera.look_at(target)

func _fit() -> void:
	target = Vector3(384, 40, 256); zoom = 700
	_update_camera()

func _zoom(factor: float) -> void:
	zoom = clampf(zoom * factor, 180, 1500); _update_camera()

func _plan() -> void:
	terrain.plan_view = not terrain.plan_view; _update_camera()

func _waves() -> void:
	terrain.animate_water = not terrain.animate_water

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT: dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP: _zoom(1.0 / 1.12)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN: _zoom(1.12)
	if event is InputEventMouseMotion and dragging: _pan(event.relative)
	if event is InputEventScreenDrag: _pan(event.relative)
	if event is InputEventMagnifyGesture: _zoom(1.0 / event.factor)

func _pan(delta: Vector2) -> void:
	var units := zoom / float(get_viewport().get_visible_rect().size.y)
	target.x -= delta.x * units; target.z -= delta.y * units / (1.0 if terrain.plan_view else 0.747)
	_update_camera()

func _screenshot() -> void:
	for i in range(12): await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://verification/godot-raised.png")
	_plan()
	for i in range(5): await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://verification/godot-plan.png")
	get_tree().quit()

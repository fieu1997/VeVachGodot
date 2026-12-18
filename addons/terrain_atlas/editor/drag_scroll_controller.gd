extends Node

## DragScrollController
## Quản lý việc kéo cuộn thanh menu ngang (Horizontal) và bảng menu dọc (Vertical)
## Hỗ trợ cả ngón tay cảm ứng (Touch Swipe) và chuột (Mouse Drag / Wheel).
## Tích hợp cơ chế phân biệt Nhấp (Click/Tap) vs Kéo (Drag) và quán tính lướt (Kinetic Momentum).

const AXIS_HORIZONTAL := 1
const AXIS_VERTICAL := 2
const FRICTION := 0.88

var containers: Array[ScrollContainer] = []
var container_axes: Dictionary = {}
var active_container: ScrollContainer = null
var touch_start_pos := Vector2.ZERO
var touch_last_pos := Vector2.ZERO
var scroll_start_x := 0
var scroll_start_y := 0
var is_dragging := false
var suppress_press := false
var _consume_emulated_release := false
var drag_threshold := 8.0
var velocity_x := 0.0
var velocity_y := 0.0
var last_time := 0
var _vel_ref_pos := Vector2.ZERO
var _vel_ref_time := 0
var touch_index := -1

var kinetic_velocity := 0.0
var kinetic_axis := AXIS_HORIZONTAL
var kinetic_container: ScrollContainer = null

func register(scroll: ScrollContainer) -> void:
	if scroll and not containers.has(scroll):
		containers.append(scroll)
	if scroll:
		container_axes[scroll] = AXIS_HORIZONTAL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var hbar := scroll.get_h_scroll_bar()
		if hbar:
			hbar.modulate.a = 0.35

func register_vertical(scroll: ScrollContainer, ui_scale: float = 1.0) -> void:
	if scroll and not containers.has(scroll):
		containers.append(scroll)
	if scroll:
		container_axes[scroll] = AXIS_VERTICAL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		var vbar := scroll.get_v_scroll_bar()
		if vbar:
			vbar.modulate.a = 0.55
			vbar.custom_minimum_size.x = maxf(6.0, roundf(6.0 * ui_scale))

func unregister(scroll: ScrollContainer) -> void:
	containers.erase(scroll)
	container_axes.erase(scroll)
	if active_container == scroll:
		active_container = null
		is_dragging = false
	if kinetic_container == scroll:
		kinetic_container = null
		kinetic_velocity = 0.0

func _hits_color_picker_interactive(node: Node, pos: Vector2) -> bool:
	for child in node.get_children(true):
		if child is Control and child.is_visible_in_tree():
			if not (child is Container or child is Label or child is TextureRect) and child.mouse_filter == Control.MOUSE_FILTER_STOP and child.get_global_rect().has_point(pos):
				return true
			if child.get_child_count(true) > 0 and _hits_color_picker_interactive(child, pos):
				return true
	return false

func _hits_interactive_control(node: Node, pos: Vector2) -> bool:
	for child in node.get_children(true):
		if child is Control and child.is_visible_in_tree():
			if (child is Slider or child is SpinBox or child is LineEdit or child is ScrollBar) and child.get_global_rect().has_point(pos):
				return true
			if child is ColorPicker and child.get_global_rect().has_point(pos):
				if _hits_color_picker_interactive(child, pos):
					return true
			elif child.get_child_count(true) > 0 and _hits_interactive_control(child, pos):
				return true
	return false

func _find_container_at(pos: Vector2) -> ScrollContainer:
	for c in containers:
		if is_instance_valid(c) and c.is_visible_in_tree():
			if c.get_global_rect().has_point(pos):
				if _hits_interactive_control(c, pos):
					return null
				return c
	return null

func _mark_handled() -> void:
	var vp := active_container.get_viewport() if is_instance_valid(active_container) else get_viewport()
	if vp:
		vp.set_input_as_handled()

func _clear_suppress() -> void:
	suppress_press = false
	_consume_emulated_release = false

func _max_scroll(c: ScrollContainer, axis: int) -> int:
	if not is_instance_valid(c):
		return 0
	if axis == AXIS_VERTICAL:
		var vbar := c.get_v_scroll_bar()
		if not vbar:
			return 0
		var page_h := vbar.page if vbar.page > 0.0 else c.size.y
		return maxi(0, roundi(vbar.max_value - page_h))
	var hbar := c.get_h_scroll_bar()
	if not hbar:
		return 0
	var page_w := hbar.page if hbar.page > 0.0 else c.size.x
	return maxi(0, roundi(hbar.max_value - page_w))

func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		active_container = null
		touch_index = -1
		is_dragging = false
		suppress_press = false
		_consume_emulated_release = false

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_consume_emulated_release = false
			if active_container == null:
				var target := _find_container_at(event.position)
				if target:
					_start_drag(target, event.position, event.index)
		else:
			if event.index == touch_index:
				var was_drag := is_dragging
				var vp := active_container.get_viewport() if is_instance_valid(active_container) else get_viewport()
				_end_drag(event.position)
				if was_drag:
					_consume_emulated_release = true
					if vp:
						vp.set_input_as_handled()

	elif event is InputEventMouseButton:
		if event.device == -1:
			if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and (_consume_emulated_release or suppress_press):
				_consume_emulated_release = false
				event.position = Vector2(0.5, 0.5)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if active_container == null:
					var target := _find_container_at(event.position)
					if target:
						_start_drag(target, event.position, -1)
			else:
				if active_container != null and touch_index == -1:
					var was_drag := is_dragging
					_end_drag(event.position)
					if was_drag:
						event.position = Vector2(0.5, 0.5)

	elif event is InputEventScreenDrag:
		if event.index == touch_index and active_container != null:
			_handle_drag(event.position)

	elif event is InputEventMouseMotion:
		if event.device == -1:
			if is_dragging and active_container != null:
				_mark_handled()
		elif active_container != null and touch_index == -1 and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_handle_drag(event.position)

func _start_drag(target: ScrollContainer, pos: Vector2, idx: int) -> void:
	active_container = target
	kinetic_container = null
	kinetic_velocity = 0.0
	touch_start_pos = pos
	touch_last_pos = pos
	_vel_ref_pos = pos
	scroll_start_x = target.scroll_horizontal
	scroll_start_y = target.scroll_vertical
	is_dragging = false
	suppress_press = false
	velocity_x = 0.0
	velocity_y = 0.0
	last_time = Time.get_ticks_msec()
	_vel_ref_time = last_time
	touch_index = idx

func _handle_drag(pos: Vector2) -> void:
	if not is_instance_valid(active_container):
		active_container = null
		return

	var axis := int(container_axes.get(active_container, AXIS_HORIZONTAL))
	var dx := pos.x - touch_start_pos.x
	var dy := pos.y - touch_start_pos.y
	var delta_main := dy if axis == AXIS_VERTICAL else dx

	if not is_dragging:
		if absf(delta_main) > drag_threshold:
			is_dragging = true
			suppress_press = true
			var vp := active_container.get_viewport()
			if vp:
				var focused := vp.gui_get_focus_owner()
				if focused:
					focused.release_focus()

	if is_dragging:
		var max_scroll := _max_scroll(active_container, axis)
		if axis == AXIS_VERTICAL:
			var target_v := roundi(scroll_start_y - dy)
			active_container.scroll_vertical = clampi(target_v, 0, max_scroll)
		else:
			var target_h := roundi(scroll_start_x - dx)
			active_container.scroll_horizontal = clampi(target_h, 0, max_scroll)

		var now := Time.get_ticks_msec()
		var elapsed_ms := now - _vel_ref_time
		if elapsed_ms >= 8:
			var dt := float(elapsed_ms) / 1000.0
			var inst_vx := clampf((pos.x - _vel_ref_pos.x) / dt, -2400.0, 2400.0)
			var inst_vy := clampf((pos.y - _vel_ref_pos.y) / dt, -2400.0, 2400.0)
			velocity_x = lerpf(velocity_x, inst_vx, 0.65) if absf(velocity_x) > 1.0 else inst_vx
			velocity_y = lerpf(velocity_y, inst_vy, 0.65) if absf(velocity_y) > 1.0 else inst_vy
			_vel_ref_pos = pos
			_vel_ref_time = now
		touch_last_pos = pos
		last_time = now

		_mark_handled()

func _end_drag(_pos: Vector2) -> void:
	if is_dragging and is_instance_valid(active_container):
		suppress_press = true
		call_deferred("_clear_suppress")
		var idle_ms := Time.get_ticks_msec() - last_time
		var axis := int(container_axes.get(active_container, AXIS_HORIZONTAL))
		var vel := velocity_y if axis == AXIS_VERTICAL else velocity_x
		if idle_ms <= 90 and absf(vel) > 60.0:
			kinetic_velocity = clampf(vel, -2400.0, 2400.0)
			kinetic_axis = axis
			kinetic_container = active_container

	active_container = null
	touch_index = -1
	is_dragging = false

func _process(delta: float) -> void:
	if kinetic_container != null and is_instance_valid(kinetic_container):
		if absf(kinetic_velocity) > 8.0:
			var max_scroll := _max_scroll(kinetic_container, kinetic_axis)
			var cur := float(kinetic_container.scroll_vertical if kinetic_axis == AXIS_VERTICAL else kinetic_container.scroll_horizontal)
			var nxt := cur - kinetic_velocity * delta
			if nxt < 0.0 or nxt > float(max_scroll):
				kinetic_velocity = 0.0
				var clamped := clampi(roundi(nxt), 0, max_scroll)
				if kinetic_axis == AXIS_VERTICAL:
					kinetic_container.scroll_vertical = clamped
				else:
					kinetic_container.scroll_horizontal = clamped
				kinetic_container = null
			else:
				if kinetic_axis == AXIS_VERTICAL:
					kinetic_container.scroll_vertical = roundi(nxt)
				else:
					kinetic_container.scroll_horizontal = roundi(nxt)
				kinetic_velocity *= pow(FRICTION, delta * 60.0)
		else:
			kinetic_velocity = 0.0
			kinetic_container = null

extends PanelContainer
## Floating action bar shown above the selected decoration icon ("prop" tab) or
## map effect ("effect" tab). Repositions only when the selection, its transform,
## size/state or the camera change, so an idle editor does no per-frame layout work.

const ICONS := "res://addons/terrain_atlas/editor/icons/"
var editor: Node3D
var size_label: Label
var length_sep: VSeparator
var length_down_button: Button
var length_label: Label
var length_up_button: Button
var settings_button: Button
var _stamp: Array = []

func build(ui_scale: float) -> void:
	name = "SelectionActionBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.14, 0.94)
	style.border_color = Color("b6df80")
	style.set_border_width_all(1)
	style.set_corner_radius_all(roundi(14 * ui_scale))
	style.set_content_margin_all(4 * ui_scale)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 6
	add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(4 * ui_scale))
	add_child(row)
	_btn(row, "scale_down", "Thu nhỏ", func(): editor._scale_selection(0.8), ui_scale)
	size_label = Label.new()
	size_label.custom_minimum_size = Vector2(44 * ui_scale, 0)
	size_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	size_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	size_label.add_theme_color_override("font_color", Color("e2f2bf"))
	size_label.add_theme_font_size_override("font_size", roundi(13 * ui_scale))
	size_label.tooltip_text = "Kích thước mục đang chọn"
	row.add_child(size_label)
	_btn(row, "scale_up", "Phóng to", func(): editor._scale_selection(1.25), ui_scale)
	length_sep = VSeparator.new()
	row.add_child(length_sep)
	length_down_button = _btn(row, "length_down", "Ngắn lại", func(): editor._stretch_selection(0.8), ui_scale)
	length_label = Label.new()
	length_label.custom_minimum_size = Vector2(40 * ui_scale, 0)
	length_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	length_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	length_label.add_theme_color_override("font_color", Color("93c5fd"))
	length_label.add_theme_font_size_override("font_size", roundi(12 * ui_scale))
	length_label.tooltip_text = "Độ kéo dài / ngắn của eff"
	row.add_child(length_label)
	length_up_button = _btn(row, "length_up", "Kéo dài", func(): editor._stretch_selection(1.25), ui_scale)
	var sep := VSeparator.new()
	row.add_child(sep)
	settings_button = _btn(row, "settings", "Chỉnh eff: màu, tốc độ, độ đậm, bật/tắt", func(): editor._effect_settings_popup(), ui_scale)
	var del := _btn(row, "delete", "Xóa mục đang chọn", func(): editor._delete_selection(), ui_scale)
	del.add_theme_color_override("icon_normal_color", Color("fca5a5"))
	_btn(row, "deselect", "Bỏ chọn", func(): editor._deselect(), ui_scale)

func _btn(parent: Node, icon: String, tip: String, callback: Callable, ui_scale: float) -> Button:
	var b := Button.new()
	b.name = icon
	b.icon = editor._ui_icon(icon) if editor else load(ICONS + icon + ".svg")
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = true
	b.custom_minimum_size = Vector2(40, 40) * ui_scale
	b.add_theme_constant_override("icon_max_width", roundi(22 * ui_scale))
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func _hide() -> void:
	if visible:
		visible = false
	_stamp = []

## Current selection for the active tab: {effect, spec, node, quad, dragging} or {}.
func _target() -> Dictionary:
	var cat: String = editor.current_category
	if cat == "prop":
		var i: int = editor._selected_index()
		if i < 0:
			return {}
		return {
			"effect": false,
			"spec": editor.village.layout.objects[i],
			"node": editor._icon_node(i),
			"index": i,
			"dragging": editor.drawing and editor.moving_index >= 0
		}
	if cat == "effect":
		var i: int = editor._selected_effect_index()
		if i < 0:
			return {}
		return {
			"effect": true,
			"spec": editor.village.layout.effects[i],
			"node": editor._effect_node(i),
			"index": i,
			"dragging": editor.drawing and (editor.moving_effect >= 0 or editor.effect_handle_mode != "")
		}
	return {}

func _process(_delta: float) -> void:
	if not is_instance_valid(editor) or editor.village == null or editor.camera == null or editor.busy:
		_hide()
		return
	var target := _target()
	if target.is_empty():
		_hide()
		return
	# Hide while a finger drags the selection so the bar never covers the touch point.
	if target.dragging:
		_hide()
		return
	var node: Node3D = target.node
	if not is_instance_valid(node) or not node.is_inside_tree():
		_hide()
		return
	var spec: Dictionary = target.spec
	var enabled: bool = bool(spec.get("enabled", true))
	var len_val: float = float(spec.get("length", 1.0))
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var stamp := [target.effect, str(spec.instance), node.global_transform, float(spec.width), len_val, enabled, editor.camera.global_transform, editor.camera.size, vp]
	if visible and stamp == _stamp:
		return
	_stamp = stamp
	length_sep.visible = target.effect
	length_down_button.visible = target.effect
	length_label.visible = target.effect
	length_up_button.visible = target.effect
	settings_button.visible = target.effect
	size_label.text = str(roundi(float(spec.width))) + ("" if enabled else " · Tắt")
	length_label.text = "%.2f×" % len_val if absf(len_val - snappedf(len_val, 0.1)) > 0.02 else "%.1f×" % len_val
	var quad: PackedVector2Array = editor._effect_quad(target.index) if target.effect else editor._icon_quad(target.index)
	if quad.size() != 4:
		_hide()
		return
	var lo := quad[0]
	var hi := quad[0]
	for p in quad:
		lo = lo.min(p)
		hi = hi.max(p)
	size = Vector2.ZERO
	var bar := get_combined_minimum_size()
	size = bar
	var gap: float = (18.0 if target.effect else 8.0) * float(editor.ui_scale)
	var top_limit: float = editor.top_height + 4.0
	var bottom_limit: float = vp.y - editor.bottom_height - bar.y - 4.0
	var y: float = lo.y - bar.y - gap
	if y < top_limit:
		y = hi.y + gap
	y = clampf(y, top_limit, maxf(top_limit, bottom_limit))
	var x: float = clampf((lo.x + hi.x) * 0.5 - bar.x * 0.5, 4.0, maxf(4.0, vp.x - bar.x - 4.0))
	position = Vector2(x, y)
	visible = true

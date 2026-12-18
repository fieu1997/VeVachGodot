extends Control
var editor: Node3D
var _selected := ""
var _node: Node3D
var _stamp: Array = []

func _process(_delta: float) -> void:
	if not is_instance_valid(editor):
		return
	var choice: String = editor.selected_effect_instance if not editor.selected_effect_instance.is_empty() else editor.selected_instance
	if choice.is_empty():
		if not _stamp.is_empty():
			_stamp = []
			queue_redraw()
		_selected = ""
		_node = null
		return
	if _selected != choice or not is_instance_valid(_node) or not _node.is_inside_tree():
		_selected = choice
		_node = editor._effect_node(editor._selected_effect_index()) if not editor.selected_effect_instance.is_empty() else editor._icon_node(editor._selected_index())
	if not is_instance_valid(_node) or not _node.is_inside_tree():
		return
	var px_sz: float = (_node as Sprite3D).pixel_size if _node is Sprite3D else 0.0
	var stamp := [_selected, editor.current_category, _node.global_transform, _node.scale, px_sz, editor.camera.global_transform, editor.camera.size]
	if stamp != _stamp:
		_stamp = stamp
		queue_redraw()

func _draw() -> void:
	if not is_instance_valid(editor):
		return
	var effect: bool = not editor.selected_effect_instance.is_empty()
	var index: int = editor._selected_effect_index() if effect else editor._selected_index()
	if index < 0:
		return
	var quad: PackedVector2Array = editor._effect_quad(index) if effect else editor._icon_quad(index)
	if quad.size() != 4:
		return
	var closed := quad.duplicate()
	closed.append(quad[0])
	draw_polyline(closed, Color("b6df80"), 2.0, true)
	if effect and editor.current_category == "effect":
		var hs: float = 5.0 * float(editor.ui_scale)
		for corner in quad:
			var r := Rect2(corner - Vector2(hs, hs), Vector2(hs * 2.0, hs * 2.0))
			draw_rect(r, Color("0f172a"), true)
			draw_rect(r, Color("b6df80"), false, 2.0)
		var mids := [
			(quad[0] + quad[1]) * 0.5,
			(quad[1] + quad[2]) * 0.5,
			(quad[2] + quad[3]) * 0.5,
			(quad[3] + quad[0]) * 0.5
		]
		for mp in mids:
			draw_circle(mp, hs * 0.95, Color("0f172a"))
			draw_arc(mp, hs * 0.95, 0.0, TAU, 16, Color("67e8f9"), 2.0, true)
	if is_instance_valid(_node) and _node.is_inside_tree():
		var foot: Vector2 = editor.camera.unproject_position(_node.global_position)
		draw_line(foot - Vector2(6, 0), foot + Vector2(6, 0), Color("e2f2bf"), 2)
		draw_line(foot - Vector2(0, 6), foot + Vector2(0, 6), Color("e2f2bf"), 2)

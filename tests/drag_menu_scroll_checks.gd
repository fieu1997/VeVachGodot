extends SceneTree

const MapEditorClass = preload("res://addons/terrain_atlas/editor/map_editor.gd")
const DragScrollController = preload("res://addons/terrain_atlas/editor/drag_scroll_controller.gd")

func _init() -> void:
	print("==================================================")
	print("   TEST: KÉO THANH NGANG & VUỐT DỌC CÁC BẢNG MENU ")
	print("==================================================")
	call_deferred("_run_checks")

func _popup_screen(popup: PopupPanel, local_pos: Vector2) -> Vector2:
	return Vector2(popup.position) + local_pos

func _mouse_hover(pos: Vector2, dev: int = 0) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = dev
	ev.button_mask = 0
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev)

func _mouse_btn(pos: Vector2, pressed: bool, dev: int = 0) -> void:
	if pressed and dev >= 0:
		_mouse_hover(pos, dev)
	var ev := InputEventMouseButton.new()
	ev.device = dev
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.position = pos
	ev.global_position = pos
	ev.pressed = pressed
	root.push_input(ev)

func _mouse_move(pos: Vector2, rel: Vector2, dev: int = 0) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = dev
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	root.push_input(ev)

func _touch_btn(pos: Vector2, pressed: bool, idx: int = 0) -> void:
	var st := InputEventScreenTouch.new()
	st.index = idx
	st.position = pos
	st.pressed = pressed
	root.push_input(st)
	# Giả lập cả sự kiện chuột mô phỏng từ cảm ứng (device = -1) như trên Android thật
	_mouse_btn(pos, pressed, -1)

func _touch_drag(pos: Vector2, rel: Vector2, idx: int = 0) -> void:
	var sd := InputEventScreenDrag.new()
	sd.index = idx
	sd.position = pos
	sd.relative = rel
	root.push_input(sd)
	_mouse_move(pos, rel, -1)

func _run_checks() -> void:
	var stats := {"passed": 0, "failed": 0}

	var check := func(cond: bool, msg: String) -> void:
		if cond:
			stats["passed"] += 1
			print("PASS " + msg)
		else:
			stats["failed"] += 1
			push_error("FAIL " + msg)
			print("FAIL " + msg)

	# Khởi tạo ở kích thước màn hình điện thoại để kiểm tra cả cuộn ngang lẫn cuộn dọc
	root.size = Vector2i(420, 780)
	await process_frame

	var root_node := Node3D.new()
	root.add_child(root_node)

	var editor = MapEditorClass.new()
	root_node.add_child(editor)

	for _i in range(4):
		await process_frame
	await editor.core.flush()

	# ---------------------------------------------------------
	# PHẦN 1: KIỂM TRA CUỘN NGANG THANH CÔNG CỤ (HORIZONTAL)
	# ---------------------------------------------------------
	check.call(editor.drag_scroll != null, "DragScrollController đã khởi tạo trong MapEditor")
	if editor.drag_scroll == null:
		quit(1)
		return

	check.call(editor.drag_scroll.containers.size() >= 3, "Đã đăng ký >= 3 thanh cuộn ngang (TopBar, CategoryTabs, OptionBar)")
	var top_scroll: ScrollContainer = editor.drag_scroll.containers[0]
	check.call(top_scroll != null and top_scroll.get_h_scroll_bar() != null, "TopBar ScrollContainer và HScrollBar hợp lệ")

	var start_pos := Vector2(300.0, 20.0)
	var initial_scroll := top_scroll.scroll_horizontal
	editor.drag_scroll._start_drag(top_scroll, start_pos, -1)
	check.call(editor.drag_scroll.active_container == top_scroll, "active_container thiết lập đúng cho TopBar")

	editor.drag_scroll._handle_drag(start_pos + Vector2(-3.0, 0.0))
	check.call(editor.drag_scroll.is_dragging == false, "Di chuyển 3px (< ngưỡng): giữ nguyên trạng thái nhấn Click/Tap")

	editor.drag_scroll._handle_drag(start_pos + Vector2(-150.0, 0.0))
	check.call(editor.drag_scroll.is_dragging == true, "Di chuyển 150px: kích hoạt chế độ kéo cuộn ngang")
	check.call(top_scroll.scroll_horizontal > initial_scroll, "TopBar scroll_horizontal tăng lên (%d)" % top_scroll.scroll_horizontal)

	var scrolled_pos := top_scroll.scroll_horizontal
	editor.drag_scroll._handle_drag(start_pos + Vector2(-50.0, 0.0))
	check.call(top_scroll.scroll_horizontal < scrolled_pos, "TopBar cuộn ngược sang phải thành công (%d)" % top_scroll.scroll_horizontal)

	editor.drag_scroll._end_drag(start_pos + Vector2(-50.0, 0.0))
	check.call(editor.drag_scroll.is_dragging == false and editor.drag_scroll.active_container == null, "Thả tay reset trạng thái kéo ngang")

	editor.drag_scroll._start_drag(top_scroll, start_pos, -1)
	editor.drag_scroll._handle_drag(start_pos + Vector2(-90.0, 0.0))
	editor.drag_scroll.velocity_x = -320.0
	editor.drag_scroll._end_drag(start_pos + Vector2(-90.0, 0.0))
	check.call(editor.drag_scroll.kinetic_container == top_scroll, "Quán tính ngang kích hoạt cho TopBar")
	var before_kin_h := top_scroll.scroll_horizontal
	editor.drag_scroll._process(0.05)
	check.call(top_scroll.scroll_horizontal >= before_kin_h, "Quán tính ngang tiếp tục lướt mượt")

	# ---------------------------------------------------------
	# PHẦN 2: VUỐT LÊN / XUỐNG BẢNG MENU CHỌN ICON (40 ICONS - CHUỘT THẬT QUA ROOT)
	# ---------------------------------------------------------
	root.size = Vector2i(840, 420)
	for _i in range(3):
		await process_frame

	editor._tool_clicked("prop")
	for _i in range(3):
		await process_frame

	check.call(editor.popup.visible, "Bảng menu Chọn thêm icon đã mở")
	var prop_stack: VBoxContainer = editor.popup.get_child(0)
	var prop_drag = editor.popup.get_child(1)
	var prop_scroll: ScrollContainer = prop_stack.get_child(1)
	var prop_grid: GridContainer = prop_scroll.get_child(0)

	check.call(prop_grid.get_child_count() == 40, "Menu icon chứa đủ 40 icon")
	check.call(prop_drag.container_axes.get(prop_scroll, 0) == DragScrollController.AXIS_VERTICAL, "ScrollContainer của menu icon đã đăng ký trục dọc AXIS_VERTICAL")
	check.call(prop_scroll.scroll_vertical == 0, "Ban đầu menu icon ở vị trí đầu trang (scroll_vertical == 0)")

	# Nhấn chuột trực tiếp lên nút icon đầu tiên (hoặc giữa vùng cuộn) và kéo vuốt lên 160px
	var btn0: Button = prop_grid.get_child(0)
	var p0 := _popup_screen(editor.popup, prop_scroll.get_global_rect().position + Vector2(80.0, 220.0))
	var prev_prop_id: int = editor.prop_id
	_mouse_btn(p0, true, 0)
	_mouse_move(p0 + Vector2(0.0, -3.0), Vector2(0.0, -3.0), 0)
	check.call(not prop_drag.is_dragging, "Nhích 3px trên nút menu chưa kích hoạt vuốt")

	for step in range(1, 5):
		var cur_p := p0 + Vector2(0.0, -40.0 * float(step))
		_mouse_move(cur_p, Vector2(0.0, -40.0), 0)
	_mouse_btn(p0 + Vector2(0.0, -160.0), false, 0)
	await process_frame

	check.call(prop_scroll.scroll_vertical > 120, "Vuốt lên 160px cuộn bảng icon xuống mượt mà (scroll_vertical = %d)" % prop_scroll.scroll_vertical)
	check.call(editor.popup.visible, "Thả tay sau khi vuốt KHÔNG bấm nhầm vào icon và KHÔNG đóng bảng menu")
	check.call(editor.prop_id == prev_prop_id, "prop_id giữ nguyên không bị đổi nhầm khi đang vuốt")
	check.call(not btn0.is_pressed(), "Nút icon ban đầu không bị kẹt trạng thái nhấn (pressed)")

	# Vuốt ngược từ trên xuống 90px để kéo bảng menu lên lại
	var after_up := prop_scroll.scroll_vertical
	var mid_p := _popup_screen(editor.popup, prop_scroll.get_global_rect().position + Vector2(80.0, 90.0))
	_mouse_btn(mid_p, true, 0)
	for step in range(1, 4):
		_mouse_move(mid_p + Vector2(0.0, 30.0 * float(step)), Vector2(0.0, 30.0), 0)
	_mouse_btn(mid_p + Vector2(0.0, 90.0), false, 0)
	await process_frame
	check.call(prop_scroll.scroll_vertical < after_up, "Vuốt xuống kéo bảng icon ngược lên thành công (%d -> %d)" % [after_up, prop_scroll.scroll_vertical])
	check.call(editor.popup.visible, "Bảng menu vẫn mở sau khi vuốt lên/xuống nhiều lần")

	# Cuộn xuống cuối danh sách rồi chạm chọn icon thứ 40
	prop_drag.kinetic_container = null
	prop_drag.kinetic_velocity = 0.0
	var max_prop_v: int = prop_drag._max_scroll(prop_scroll, DragScrollController.AXIS_VERTICAL)
	prop_scroll.scroll_vertical = max_prop_v
	for _i in range(2):
		await process_frame
	var btn_last_icon: Button = prop_grid.get_child(39)
	var last_center := _popup_screen(editor.popup, btn_last_icon.get_global_rect().get_center())
	_mouse_btn(last_center, true, 0)
	_mouse_move(last_center + Vector2(0.0, -2.0), Vector2(0.0, -2.0), 0)
	_mouse_btn(last_center + Vector2(0.0, -2.0), false, 0)
	await process_frame
	check.call(editor.prop_id == 40 and not editor.popup.visible, "Chạm nhẹ sau khi cuộn xuống đáy chọn đúng icon thứ 40 (prop_id=%d) và đóng menu gọn gàng" % editor.prop_id)

	# ---------------------------------------------------------
	# PHẦN 3: VUỐT CẢM ỨNG ANDROID (SCREEN TOUCH + EMULATED MOUSE) TRÊN MENU NỀN / MẶT VÁCH
	# ---------------------------------------------------------
	editor._select_tool("top")
	editor._material_popup()
	for _i in range(3):
		await process_frame

	check.call(editor.popup.visible, "Bảng menu Chọn đổi mặt trên vách đã mở")
	var top_stack_v: VBoxContainer = editor.popup.get_child(0)
	var top_drag_v = editor.popup.get_child(1)
	var top_scroll_v: ScrollContainer = top_stack_v.get_child(1)
	var top_grid_v: GridContainer = top_scroll_v.get_child(0)
	check.call(top_grid_v.get_child_count() >= 25, "Menu mặt trên vách có >= 25 lựa chọn cỏ và đất/gạch (%d mục)" % top_grid_v.get_child_count())

	var t_start := _popup_screen(editor.popup, top_scroll_v.get_global_rect().position + Vector2(100.0, 210.0))
	_touch_btn(t_start, true, 0)
	for step in range(1, 5):
		_touch_drag(t_start + Vector2(0.0, -35.0 * float(step)), Vector2(0.0, -35.0), 0)
	top_drag_v.velocity_y = -420.0
	_touch_btn(t_start + Vector2(0.0, -140.0), false, 0)
	await process_frame

	check.call(top_scroll_v.scroll_vertical > 100, "Vuốt cảm ứng Android cuộn dọc menu mặt vách mượt mà (scroll_vertical = %d)" % top_scroll_v.scroll_vertical)
	check.call(editor.popup.visible, "Sự kiện chuột mô phỏng Android (device=-1) khi nhấc ngón tay KHÔNG gây bấm nhầm nút")
	var v_before_kin := top_scroll_v.scroll_vertical
	top_drag_v._process(0.05)
	check.call(top_scroll_v.scroll_vertical > v_before_kin, "Quán tính cuộn dọc (Kinetic Momentum) tiếp tục lướt menu sau khi nhấc tay (%d -> %d)" % [v_before_kin, top_scroll_v.scroll_vertical])
	top_drag_v.kinetic_container = null
	top_drag_v.kinetic_velocity = 0.0

	# Cuộn tới cuối menu mặt trên vách và chạm ngón tay chọn loại đất cuối cùng
	var prev_top_id: int = int(editor.brush.top)
	top_scroll_v.scroll_vertical = top_drag_v._max_scroll(top_scroll_v, DragScrollController.AXIS_VERTICAL)
	for _i in range(2):
		await process_frame
	var last_top_btn: Button = top_grid_v.get_child(top_grid_v.get_child_count() - 1)
	var tap_pt := _popup_screen(editor.popup, last_top_btn.get_global_rect().get_center())
	_touch_btn(tap_pt, true, 0)
	_touch_btn(tap_pt, false, 0)
	await process_frame
	check.call(int(editor.brush.top) != prev_top_id and not editor.popup.visible, "Chạm ngón tay Android vào mục cuối danh sách cập nhật đúng mặt vách (top=%d) và đóng menu" % int(editor.brush.top))

	# ---------------------------------------------------------
	# PHẦN 4: KIỂM TRA ĐỒNG BỘ TOÀN BỘ CÁC BẢNG MENU KHÁC (ĐẤT, CHỈNH EFF, LỚP, SUBMENU, MÀU CỎ, CÁCH VẼ)
	# ---------------------------------------------------------
	# 4a. Menu chọn nền đất / gạch (21 loại)
	editor._select_tool("soil")
	editor._material_popup()
	for _i in range(3):
		await process_frame
	var soil_scroll: ScrollContainer = editor.popup.get_child(0).get_child(1)
	var soil_drag = editor.popup.get_child(1)
	var soil_pt := _popup_screen(editor.popup, soil_scroll.get_global_rect().position + Vector2(100.0, 180.0))
	_touch_btn(soil_pt, true, 0)
	_touch_drag(soil_pt + Vector2(0.0, -100.0), Vector2(0.0, -100.0), 0)
	_touch_btn(soil_pt + Vector2(0.0, -100.0), false, 0)
	await process_frame
	check.call(soil_drag.container_axes.get(soil_scroll, 0) == DragScrollController.AXIS_VERTICAL and soil_scroll.scroll_vertical > 0 and editor.popup.visible, "Menu Chọn vẽ đất / gạch vuốt lên xuống mượt mà (scroll_vertical = %d)" % soil_scroll.scroll_vertical)
	editor.popup.hide()
	editor.scrim.hide()
	await process_frame

	# 4b. Menu chỉnh Eff (28+ mục)
	editor._place_effect(Vector2(512.0, 512.0), 0)
	editor.selected_effect_instance = str(editor.village.layout.effects[editor.village.layout.effects.size() - 1].instance)
	editor._select_tool("effect_move")
	editor._effect_settings_popup()
	for _i in range(3):
		await process_frame
	var eff_scroll: ScrollContainer = editor.popup.get_child(0).get_child(1)
	var eff_pt := _popup_screen(editor.popup, eff_scroll.get_global_rect().position + Vector2(100.0, 200.0))
	_touch_btn(eff_pt, true, 0)
	_touch_drag(eff_pt + Vector2(0.0, -120.0), Vector2(0.0, -120.0), 0)
	_touch_btn(eff_pt + Vector2(0.0, -120.0), false, 0)
	await process_frame
	check.call(eff_scroll.scroll_vertical > 80 and editor.popup.visible, "Menu Chỉnh eff vuốt lên xuống mượt mà (scroll_vertical = %d)" % eff_scroll.scroll_vertical)
	editor.popup.hide()
	editor.scrim.hide()
	await process_frame

	# 4c. Menu Bản đồ và lớp (_more_popup) + chuyển tiếp mượt sang Submenu "Eff trong map"
	editor._more_popup()
	for _i in range(3):
		await process_frame
	var more_scroll: ScrollContainer = editor.popup.get_child(0).get_child(1)
	var more_grid: GridContainer = more_scroll.get_child(0)
	var more_pt := _popup_screen(editor.popup, more_scroll.get_global_rect().position + Vector2(100.0, 200.0))
	_touch_btn(more_pt, true, 0)
	_touch_drag(more_pt + Vector2(0.0, -100.0), Vector2(0.0, -100.0), 0)
	_touch_btn(more_pt + Vector2(0.0, -100.0), false, 0)
	await process_frame
	check.call(more_scroll.scroll_vertical > 50 and editor.popup.visible, "Menu Bản đồ và lớp vuốt lên xuống mượt mà (scroll_vertical = %d)" % more_scroll.scroll_vertical)

	# Bấm mục "Eff trong map" ngay trong menu Bản đồ và lớp để kiểm tra chuyển tiếp Submenu không bị tắt nhầm
	for child in more_grid.get_children():
		if child is Button and child.text.contains("Eff trong map"):
			child.pressed.emit()
			break
	for _i in range(2):
		await process_frame
	check.call(editor.popup.visible, "Mở submenu Eff trong map từ menu Bản đồ và lớp giữ popup hiển thị ổn định")
	editor.popup.hide()
	editor.scrim.hide()
	await process_frame

	# 4d. Bảng Chọn màu cỏ (_color_popup) & Cách vẽ (_help)
	editor._color_popup()
	for _i in range(2):
		await process_frame
	var col_scroll: ScrollContainer = editor.popup.get_child(0).get_child(1)
	var col_drag = editor.popup.get_child(1)
	check.call(col_drag.container_axes.get(col_scroll, 0) == DragScrollController.AXIS_VERTICAL, "Bảng Chọn màu cỏ đã gắn bộ vuốt dọc AXIS_VERTICAL")
	editor.popup.hide()
	editor.scrim.hide()
	await process_frame

	editor._help()
	for _i in range(2):
		await process_frame
	var help_scroll: ScrollContainer = editor.popup.get_child(0).get_child(1)
	var help_drag = editor.popup.get_child(1)
	check.call(help_drag.container_axes.get(help_scroll, 0) == DragScrollController.AXIS_VERTICAL, "Bảng Cách vẽ đã gắn bộ vuốt dọc AXIS_VERTICAL")
	editor.popup.hide()
	editor.scrim.hide()
	await process_frame

	# ---------------------------------------------------------
	# PHẦN 5: KIỂM TRA KHÔNG TRÀN NGANG TRÊN MÀN HÌNH HẸP (420x780 & HI-DPI 680x360)
	# ---------------------------------------------------------
	for cfg in [[Vector2i(420, 780), 1.0], [Vector2i(680, 360), 1.45], [Vector2i(800, 360), 1.80]]:
		var vp_sz: Vector2i = cfg[0]
		var sc: float = cfg[1]
		root.size = vp_sz
		editor.ui_scale = sc
		for _i in range(2):
			await process_frame

		editor._tool_clicked("prop")
		for _i in range(3):
			await process_frame
		var st_p: VBoxContainer = editor.popup.get_child(0)
		var hdr_p: HBoxContainer = st_p.get_child(0)
		var cls_p: Control = hdr_p.get_child(1)
		var scr_p: ScrollContainer = st_p.get_child(1)
		var cls_end_x: float = float(editor.popup.position.x) + cls_p.get_global_rect().end.x
		var st_end_x: float = float(editor.popup.position.x) + st_p.get_global_rect().end.x
		var vb_end_x: float = float(editor.popup.position.x) + scr_p.get_global_rect().end.x
		check.call(cls_end_x <= float(vp_sz.x) and st_end_x <= float(vp_sz.x) and vb_end_x <= float(vp_sz.x), "Menu icon vừa khít chiều ngang trên %dx%d @ %.2fx (end_x=%.1f <= %d)" % [vp_sz.x, vp_sz.y, sc, st_end_x, vp_sz.x])
		editor.popup.hide()
		editor.scrim.hide()
		await process_frame

		editor._color_popup()
		for _i in range(3):
			await process_frame
		var st_c: VBoxContainer = editor.popup.get_child(0)
		var st_c_end_x: float = float(editor.popup.position.x) + st_c.get_global_rect().end.x
		check.call(st_c_end_x <= float(vp_sz.x), "Bảng Chọn màu cỏ vừa khít chiều ngang trên %dx%d @ %.2fx (end_x=%.1f <= %d)" % [vp_sz.x, vp_sz.y, sc, st_c_end_x, vp_sz.x])
		editor.popup.hide()
		editor.scrim.hide()
		await process_frame

	editor.queue_free()
	await process_frame

	print("==================================================")
	print("KẾT QUẢ: %d PASS / %d FAIL" % [stats["passed"], stats["failed"]])
	print("==================================================")

	quit(0 if stats["failed"] == 0 else 1)

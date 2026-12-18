extends Node3D
## F5 editor, entirely GDScript. Pointer-to-map plane is latched for each stroke.
const Village = preload("../village.gd")
const Live = preload("live_terrain.gd")
const Model = preload("terrain_model.gd")
const SelectionOverlay=preload("selection_overlay.gd")
const SelectionActionBar=preload("selection_action_bar.gd")
const PROP_MIN_WIDTH:=16.0
const PROP_MAX_WIDTH:=640.0
const EFFECT_MIN_WIDTH:=12.0
const EFFECT_MAX_WIDTH:=640.0
const PropAnimation=preload("../prop_animation.gd")
const Effects=preload("../map_effects.gd")
const ResourceBytes=preload("../resource_bytes.gd")
const BridgeFactory = preload("../bridge_factory.gd")
const WaterBanks=preload("../water_banks.gd")
const WaterStyles=preload("../water_styles.gd")
const BankRelief=preload("../bank_relief.gd")
const TerrainTextures=preload("../terrain_textures.gd")
const SharedExport=preload("shared_export.gd")
const DragScrollController=preload("drag_scroll_controller.gd")
const MAPS=["coastal_altar","village","tropical_village"]
## Fallback names; the visible catalog res://assets/terrain/terrain_catalog.json overrides them.
const GRASS_NAMES=["Cỏ xanh gốc","Cỏ đậm","Cỏ khô","Cỏ chanh sáng","Cỏ xanh sáng","Cỏ xanh non","Cỏ xanh rêu","Cỏ xanh rừng","Cỏ xanh tối"]
const WALL_NAMES=["Đá xám","Đá nâu","Gạch xám"]
const GRASS_ORDER=[4,5,6,1,7,8,2,9,3]
const LAND_NAMES=["Đất đường gốc","Cát vàng hạt","Cát vàng nhẹ","Cát be","Cát vàng mịn","Đất vàng nâu","Đất cam","Đất nâu sáng","Đất nâu","Đất nâu đỏ","Đất nâu đậm","Đá lát kem","Đá lát sáng","Đá lát vàng","Đá lát xám","Đá lát nâu","Đá cuội","Đá lát lớn","Gạch đá","Đá xám tối","Đá nâu tối"]
const TITLES={"water_bank":"Đổi chất liệu bờ nước","effect":"Thêm eff","effect_move":"Chọn / sửa eff","effect_erase":"Xóa quét nhiều eff","pan":"Di chuyển map","grass":"Vẽ cỏ","soil":"Vẽ đất / gạch","blend":"Hòa trộn nền","cliff":"Vẽ vách theo tầng","raise":"Nâng một tầng","lower":"Hạ một tầng","wall":"Đổi chất liệu thân vách","top":"Đổi mặt trên vách","water":"Vẽ nước","water_erase":"Xóa nước","prop":"Thêm icon","move":"Chọn / sửa icon","prop_erase":"Xóa quét nhiều icon","bridge":"Kéo tạo cầu","stairs":"Kéo cầu thang giữa hai tầng","erase":"Xóa vách"}
const CATEGORIES:={
	"terrain":{"name":"🌿 Địa hình","tools":["soil","grass","blend","water","water_bank","water_erase"]},
	"cliff":{"name":"⛰️ Vách đá","tools":["cliff","raise","lower","wall","top","erase"]},
	"prop":{"name":"🏡 Trang trí","tools":["move","prop","prop_erase"]},
	"effect":{"name":"✨ Hiệu ứng","tools":["effect_move","effect","effect_erase"]},
	"build":{"name":"🌉 Công trình","tools":["bridge","stairs","pan"]}
}
var village:Node3D
var core:Node
var camera:Camera3D
var target:=Vector3(640,35,360)
var zoom:=850.0
var brush:={"mode":"soil","radius":28.0,"square":false,"grass":1,"grass_type":1,"custom_grass_color":true,"grass_color":Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)),"land":0,"blend_grass":false,"wall":1,"top":1,"level":1,"water":3,"bank":0,"flow":1,"strength":.35,"softness":.7}
var base_layout:="res://maps/coastal_altar/layout.json"
var prop_id:=25
var bridge_style:=5
var stair_style:=1
var prop_width:=90.0
var drawing:=false
var panning:=false
var plane_height:=0.0
var stroke_floor:=0
var previous_point:=Vector2.ZERO
var stroke_start:=Vector2.ZERO
var last_screen:=Vector2.ZERO
var moving_index:=-1
var selected_instance:=""
var selected_effect_instance:=""
var effect_kind:=1
var moving_effect:=-1
var effect_handle_mode:=""
var effect_handle_base:Dictionary={}
var pending_stamp:=false
var touch_start_screen:=Vector2.ZERO
var android_files:Object
var phone_dialog:ConfirmationDialog
var phone_name:LineEdit
var move_grab_screen:=Vector2.ZERO
var hit_images:Dictionary={}
var swatch_cache:Dictionary={}
var animation_button:Button
var map_name_button:Button
var drag_scroll:DragScrollController
var gesture_brush:Dictionary={}
var touches:Dictionary={}
var pinch_distance:=0.0
var touch_center:=Vector2.ZERO
var ui_scale:=1.0
var top_height:=46.0
var bottom_height:=150.0
var status:Label
var caption:Label
var material_button:Button
var shape_button:Button
var level_box:HBoxContainer
var level_spin:SpinBox
var level_down_btn:Button
var level_up_btn:Button
var radius_slider:HSlider
var radius_value_label:Label
var blend_strength:HSlider
var wave_slider:HSlider
var wave_value_label:Label
var bank_height_slider:HSlider
var bank_height_label:Label
var _bank_drag_active:=false
var _bank_drag_base:Dictionary={}
var tool_buttons:Dictionary={}
var category_buttons:Dictionary={}
var current_category:="terrain"
var scrim:ColorRect
var popup:PopupPanel
var _popup_open_serial:=0
var floating_hud:Control
var selection_bar:PanelContainer
var file_dialog:FileDialog
var dialog_action:=""
var confirmation:ConfirmationDialog
var current_file:=""
var busy:=false
var marker:MeshInstance3D
var marker_mesh:ImmediateMesh
var marker_mat:StandardMaterial3D
var render_status_at:=0
var max_fps_enabled:=true
var fps_label:Label
var _fps_accum:=0.0
var _last_fps_shown:=-1
static var _icon_cache:Dictionary={}
var _ui_theme:Theme
var _marker_state:=Vector4(-99999.0,-99999.0,-1.0,-1.0)
var _marker_square:=false
var _marker_geom_sig:=Vector3(-1.0,-1.0,-1.0)
static var _circle_pts:=PackedVector2Array()
var _layout_snapshot:Dictionary={}
var _layout_dirty:=true
var _stroke_height_changed:=false
var _stroke_water_changed:=false
var _stroke_geom_rect:=Rect2i()
var _last_status_tick_usec:=0

func _get_layout_snapshot()->Dictionary:
	if _layout_dirty or _layout_snapshot.is_empty():
		_layout_snapshot=village.layout.duplicate(true)
		_layout_dirty=false
	return _layout_snapshot

func _ui_icon(icon_name:String)->Texture2D:
	if not _icon_cache.has(icon_name):
		var path:="res://addons/terrain_atlas/editor/icons/"+icon_name+".svg"
		var tex:Texture2D=load(path) if ResourceLoader.exists(path,"Texture2D") else null
		if tex==null:
			var raw:=ResourceBytes.read(path)
			if not raw.is_empty():
				var img:=Image.new()
				if img.load_svg_from_buffer(raw,2.0)==OK and not img.is_empty():
					tex=ImageTexture.create_from_image(img)
		_icon_cache[icon_name]=tex
	return _icon_cache[icon_name]

func _apply_fps_mode()->void:
	if max_fps_enabled:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps=0
	else:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		Engine.max_fps=60
	OS.low_processor_usage_mode=false
	_last_fps_shown=-1
	_refresh_fps_badge()

func set_max_fps_enabled(enabled:bool)->void:
	max_fps_enabled=enabled
	_apply_fps_mode()
	_set_status("⚡ Đã bật FPS Tối đa (Mở khóa VSync)" if max_fps_enabled else "🔋 Đã giới hạn 60 FPS (Tiết kiệm pin)")

func _refresh_fps_badge()->void:
	if not fps_label:return
	var cur_fps:=maxi(1,roundi(Engine.get_frames_per_second()))
	if cur_fps==_last_fps_shown:return
	_last_fps_shown=cur_fps
	fps_label.text=("%d FPS"%cur_fps) if max_fps_enabled else ("%d/60"%cur_fps)

func _process(delta:float)->void:
	_fps_accum+=delta
	if _fps_accum>=0.25:
		_fps_accum=0.0
		_refresh_fps_badge()

func _sync_water_ripple_gain()->void:
	if not (village and village.terrain):return
	var w_gain:float=clampf(float(village.layout.get("water_detail",wave_slider.value if wave_slider else 1.0)),0.0,4.0)
	var b_rel:float=clampf(float(village.layout.get("bank_relief",bank_height_slider.value if bank_height_slider else 1.0)),0.0,3.0)
	village.terrain.water_detail=w_gain
	village.terrain.bank_relief=b_rel
	for m in village.terrain._water_materials:
		m.set_shader_parameter("uRippleGain",w_gain)
		m.set_shader_parameter("uBankRelief",b_rel)

func _apply_water_layout_settings()->void:
	if not village:return
	var w_val:=clampf(float(village.layout.get("water_detail",1.0)),0.2,2.5)
	var b_raw:=clampf(float(village.layout.get("bank_relief",1.0)),0.0,3.0)
	var b_ui:=clampf(b_raw,0.3,3.0)
	if wave_slider:wave_slider.set_value_no_signal(w_val)
	if wave_value_label:wave_value_label.text="Sóng:%.1f"%w_val
	if bank_height_slider:bank_height_slider.set_value_no_signal(b_ui)
	if bank_height_label:bank_height_label.text="Vách:%.1f"%b_raw
	if village.terrain:
		village.terrain.water_detail=w_val
		village.terrain.bank_relief=b_raw
		for m in village.terrain._water_materials:
			m.set_shader_parameter("uRippleGain",w_val)
			m.set_shader_parameter("uBankRelief",b_raw)

func _ensure_file_dialog()->FileDialog:
	if file_dialog:return file_dialog
	file_dialog=FileDialog.new();file_dialog.access=FileDialog.ACCESS_FILESYSTEM;file_dialog.theme=_ui_theme;add_child(file_dialog)
	var maps_dir:=ProjectSettings.globalize_path("user://maps")
	DirAccess.make_dir_recursive_absolute(maps_dir);file_dialog.current_dir=maps_dir
	file_dialog.file_selected.connect(_file_selected)
	return file_dialog

func _ready()->void:
	get_window().content_scale_size=Vector2i.ZERO
	_apply_fps_mode()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://maps"))
	if not FileAccess.file_exists(base_layout):
		base_layout="res://maps/village/layout.json"
	village=Village.new();village.editor_live_mode=true;village.decoration_collision=false;village.layout_path=base_layout;add_child(village)
	if village.terrain==null and base_layout!="res://maps/village/layout.json" and FileAccess.file_exists("res://maps/village/layout.json"):
		base_layout="res://maps/village/layout.json";village.layout_path=base_layout;village.reload_map()
	if village.terrain==null:push_error("Editor failed to load layout: "+str(village.last_error));return
	if not village.layout.has("title") or str(village.layout.title).strip_edges().is_empty():
		village.layout["title"]="Làng đồng cỏ 1";village.layout["name"]="0"
	core=Live.new();add_child(core)
	if not core.initialize(village.terrain,village.terrain.bundle_path):
		if base_layout!="res://maps/village/layout.json" and FileAccess.file_exists("res://maps/village/layout.json"):
			base_layout="res://maps/village/layout.json";village.layout_path=base_layout;village.reload_map()
		if village.terrain==null or not core.initialize(village.terrain,village.terrain.bundle_path):
			push_error("Editor failed to load terrain");return
	core.dirty=false;core.updated.connect(_render_updated)
	_layout_dirty=true;core.model.data["_layout"]=_get_layout_snapshot()
	village.water_contact_provider=func(object:Dictionary)->bool:return PropAnimation.WheelWater.touches_water(core.model.data.water,core.model.nx/4,core.model.ny/4,object)
	village.refresh_waterwheel_contacts()
	camera=Camera3D.new();camera.projection=Camera3D.PROJECTION_ORTHOGONAL;camera.near=.1;camera.far=10000;camera.current=true;add_child(camera)
	marker_mesh=ImmediateMesh.new()
	marker_mat=StandardMaterial3D.new();marker_mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;marker_mat.albedo_color=Color("d9f1ae");marker_mat.no_depth_test=true
	marker=MeshInstance3D.new();marker.mesh=marker_mesh;marker.material_override=marker_mat;marker.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;add_child(marker)
	_build_ui();_fit();_select_tool("soil")
	_apply_water_layout_settings()
	if Engine.has_singleton("AtlasFiles"):
		android_files=Engine.get_singleton("AtlasFiles")
		android_files.connect("document_result",_document_result)
	if not core.material_error.is_empty():
		_set_status("assets/terrain lỗi, dùng ảnh trong map: "+core.material_error)
	elif core.applied_revision>=0:
		_sync_water_ripple_gain()
		_set_status("Sẵn sàng · %d vùng"%core.last_changed_chunks)
	else:
		_set_status("Đang dựng map để chỉnh sửa…")
	if "--capture-editor" in OS.get_cmdline_user_args():call_deferred("_capture")

func _build_ui()->void:
	var vp_w:=get_viewport().get_visible_rect().size.x
	ui_scale=clampf(float(DisplayServer.screen_get_dpi())/160.0,1.0,2.2)
	if vp_w<800:ui_scale=clampf(ui_scale,1.0,1.45)
	top_height=46*ui_scale;bottom_height=150*ui_scale
	var canvas:=CanvasLayer.new();canvas.name="EditorUI";add_child(canvas)
	var root:=Control.new();root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);root.mouse_filter=Control.MOUSE_FILTER_IGNORE;canvas.add_child(root)

	var theme:=Theme.new();theme.default_font_size=roundi(14*ui_scale)
	var panel_style:=StyleBoxFlat.new()
	panel_style.bg_color=Color("0e1218")
	panel_style.border_color=Color("1e2638")
	panel_style.set_border_width_all(1)
	panel_style.content_margin_left=6*ui_scale;panel_style.content_margin_right=6*ui_scale
	panel_style.content_margin_top=4*ui_scale;panel_style.content_margin_bottom=4*ui_scale
	theme.set_stylebox("panel","PanelContainer",panel_style)

	var button_style:=StyleBoxFlat.new()
	button_style.bg_color=Color("1c2331")
	button_style.border_color=Color("2b374a")
	button_style.set_border_width_all(1)
	button_style.set_corner_radius_all(6)
	button_style.set_content_margin_all(4*ui_scale)
	theme.set_stylebox("normal","Button",button_style)

	var hover_style:=button_style.duplicate()
	hover_style.bg_color=Color("263246")
	hover_style.border_color=Color("475569")
	theme.set_stylebox("hover","Button",hover_style)

	var selected:=button_style.duplicate()
	selected.bg_color=Color("2563eb")
	selected.border_color=Color("93c5fd")
	selected.set_border_width_all(1)
	theme.set_stylebox("pressed","Button",selected)

	var disabled_style:=button_style.duplicate()
	disabled_style.bg_color=Color("111620")
	disabled_style.border_color=Color("1e2638")
	theme.set_stylebox("disabled","Button",disabled_style)

	var popup_style:=StyleBoxFlat.new()
	popup_style.bg_color=Color("0f141d")
	popup_style.border_color=Color("2b374a")
	popup_style.set_border_width_all(1)
	popup_style.set_corner_radius_all(10)
	popup_style.set_content_margin_all(8*ui_scale)
	popup_style.shadow_color=Color(0,0,0,0.55)
	popup_style.shadow_size=12
	theme.set_stylebox("panel","PopupPanel",popup_style)
	root.theme=theme

	var selection=SelectionOverlay.new();selection.editor=self;selection.mouse_filter=Control.MOUSE_FILTER_IGNORE;selection.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);root.add_child(selection)
	selection_bar=SelectionActionBar.new();selection_bar.editor=self;selection_bar.visible=false;selection_bar.build(ui_scale);root.add_child(selection_bar)

	var top:=PanelContainer.new();top.name="TopBar";top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE);top.offset_bottom=top_height;root.add_child(top)
	var top_panel:=panel_style.duplicate()
	top_panel.set_border_width_all(0);top_panel.border_width_bottom=1
	top.add_theme_stylebox_override("panel",top_panel)

	drag_scroll=DragScrollController.new();drag_scroll.name="DragScrollController";drag_scroll.drag_threshold=8.0*ui_scale;add_child(drag_scroll)

	var scroll:=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO;scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;top.add_child(scroll)
	drag_scroll.register(scroll)
	var row:=HBoxContainer.new();row.add_theme_constant_override("separation",roundi(4*ui_scale));scroll.add_child(row)

	for spec in [["new","Map trống",_new_map],["open","Mở map đã lưu",func():_file("open")],["save","Lưu map chỉnh sửa",func():_file("save")],["export","Xuất bản đồ (JSON sạch / ZIP)",_export_popup],["undo","Hoàn tác",_undo],["redo","Làm lại",_redo],["fit","Vừa map",_fit]]:
		_button(row,spec[0],spec[1],spec[2],Vector2(36,36)*ui_scale)

	map_name_button=Button.new()
	map_name_button.name="MapNameButton"
	map_name_button.tooltip_text="Bấm để đổi tên và mã bản đồ"
	map_name_button.focus_mode=Control.FOCUS_NONE
	var name_btn_style:=StyleBoxFlat.new()
	name_btn_style.bg_color=Color("141e2e")
	name_btn_style.border_color=Color("2563eb")
	name_btn_style.set_border_width_all(1)
	name_btn_style.set_corner_radius_all(roundi(12*ui_scale))
	name_btn_style.content_margin_left=10*ui_scale;name_btn_style.content_margin_right=10*ui_scale
	name_btn_style.content_margin_top=2*ui_scale;name_btn_style.content_margin_bottom=2*ui_scale
	map_name_button.add_theme_stylebox_override("normal",name_btn_style)
	var name_btn_hover:=name_btn_style.duplicate();name_btn_hover.bg_color=Color("1d4ed8");name_btn_hover.border_color=Color("60a5fa")
	map_name_button.add_theme_stylebox_override("hover",name_btn_hover)
	map_name_button.add_theme_stylebox_override("pressed",name_btn_hover)
	map_name_button.add_theme_color_override("font_color",Color("f1f5f9"))
	map_name_button.add_theme_font_size_override("font_size",roundi(12*ui_scale))
	map_name_button.text="🏷️ Map mới"
	map_name_button.pressed.connect(_rename_map_popup)
	row.add_child(map_name_button)

	var capsule:=PanelContainer.new()
	var cap_style:=StyleBoxFlat.new()
	cap_style.bg_color=Color("151c27")
	cap_style.border_color=Color("263447")
	cap_style.set_border_width_all(1)
	cap_style.set_corner_radius_all(roundi(12*ui_scale))
	cap_style.content_margin_left=8*ui_scale;cap_style.content_margin_right=8*ui_scale
	cap_style.content_margin_top=2*ui_scale;cap_style.content_margin_bottom=2*ui_scale
	capsule.add_theme_stylebox_override("panel",cap_style)
	row.add_child(capsule)

	status=Label.new();status.clip_text=true;status.custom_minimum_size=Vector2(140*ui_scale,0)
	status.add_theme_color_override("font_color",Color("93c5fd"))
	status.add_theme_font_size_override("font_size",roundi(12*ui_scale))
	capsule.add_child(status)

	var fps_capsule:=PanelContainer.new();fps_capsule.name="FpsBadge"
	var fps_style:=cap_style.duplicate()
	fps_style.bg_color=Color("0f2218")
	fps_style.border_color=Color("22c55e")
	fps_capsule.add_theme_stylebox_override("panel",fps_style)
	row.add_child(fps_capsule)
	fps_label=Label.new();fps_label.name="FpsLabel"
	fps_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	fps_label.custom_minimum_size=Vector2(56*ui_scale,0)
	fps_label.add_theme_color_override("font_color",Color("86efac"))
	fps_label.add_theme_font_size_override("font_size",roundi(11*ui_scale))
	fps_label.text="MAX FPS"
	fps_capsule.add_child(fps_label)
	_refresh_fps_badge()

	for spec in [["maps","Chọn map mẫu",_map_popup],["animation","Chạy / tạm dừng chuyển động map",_toggle_animation],["more","Lớp và tùy chọn",_more_popup]]:
		var action_button:=_button(row,spec[0],spec[1],spec[2],Vector2(36,36)*ui_scale)
		if spec[0]=="animation":animation_button=action_button

	floating_hud=HBoxContainer.new()
	floating_hud.name="FloatingHUD"
	floating_hud.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	floating_hud.offset_right=-10*ui_scale
	floating_hud.offset_bottom=-bottom_height-10*ui_scale
	floating_hud.grow_horizontal=Control.GROW_DIRECTION_BEGIN
	floating_hud.grow_vertical=Control.GROW_DIRECTION_BEGIN
	floating_hud.add_theme_constant_override("separation",roundi(6*ui_scale))
	root.add_child(floating_hud)

	var hud_normal:=StyleBoxFlat.new()
	hud_normal.bg_color=Color(0.08,0.11,0.17,0.85)
	hud_normal.border_color=Color("2b374a")
	hud_normal.set_border_width_all(1)
	hud_normal.set_corner_radius_all(roundi(18*ui_scale))
	hud_normal.set_content_margin_all(3*ui_scale)
	var hud_hover:=hud_normal.duplicate();hud_hover.border_color=Color("3b82f6")
	var hud_pressed:=hud_normal.duplicate();hud_pressed.bg_color=Color("2563eb");hud_pressed.border_color=Color("93c5fd")

	for hud_spec in [
		["zoom_in","+",func():zoom=clampf(zoom*0.8,120.0,3500.0);_update_camera(),"Phóng to"],
		["zoom_out","−",func():zoom=clampf(zoom*1.25,120.0,3500.0);_update_camera(),"Thu nhỏ"],
		["fit_hud","fit",_fit,"Vừa map"],
		["pan_hud","pan",func():_select_tool("pan"),"Di chuyển map"]
	]:
		var h_btn:=Button.new();h_btn.custom_minimum_size=Vector2(36,36)*ui_scale;h_btn.tooltip_text=hud_spec[3]
		h_btn.add_theme_stylebox_override("normal",hud_normal);h_btn.add_theme_stylebox_override("hover",hud_hover);h_btn.add_theme_stylebox_override("pressed",hud_pressed)
		if hud_spec[1] in ["+","−"]:
			h_btn.text=hud_spec[1];h_btn.add_theme_font_size_override("font_size",roundi(18*ui_scale));h_btn.add_theme_color_override("font_color",Color("cbd5e1"))
		else:
			h_btn.icon=_ui_icon(hud_spec[1]);h_btn.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER;h_btn.expand_icon=true;h_btn.add_theme_constant_override("icon_max_width",roundi(18*ui_scale))
		h_btn.pressed.connect(hud_spec[2]);floating_hud.add_child(h_btn)

	var bottom:=PanelContainer.new();bottom.name="BottomBar";bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE);bottom.offset_top=-bottom_height;root.add_child(bottom)
	var bot_panel:=panel_style.duplicate();bot_panel.set_border_width_all(0);bot_panel.border_width_top=1;bottom.add_theme_stylebox_override("panel",bot_panel)
	var stack:=VBoxContainer.new();stack.add_theme_constant_override("separation",roundi(3*ui_scale));bottom.add_child(stack)

	var cat_scroll:=ScrollContainer.new();cat_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO;cat_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;stack.add_child(cat_scroll)
	drag_scroll.register(cat_scroll)
	var cat_row:=HBoxContainer.new();cat_row.name="CategoryTabs";cat_row.size_flags_horizontal=Control.SIZE_EXPAND_FILL;cat_row.add_theme_constant_override("separation",roundi(4*ui_scale));cat_scroll.add_child(cat_row)
	var cat_normal:=StyleBoxFlat.new();cat_normal.bg_color=Color("141a24");cat_normal.border_color=Color("222d3d");cat_normal.set_border_width_all(1);cat_normal.set_corner_radius_all(10);cat_normal.set_content_margin_all(2*ui_scale)
	var cat_active:=cat_normal.duplicate();cat_active.bg_color=Color("2563eb");cat_active.border_color=Color("60a5fa")
	for cat in ["terrain","cliff","prop","effect","build"]:
		var cat_btn:=Button.new();cat_btn.text=CATEGORIES[cat].name;cat_btn.custom_minimum_size=Vector2(maxf(68*ui_scale,0),25*ui_scale);cat_btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL;cat_btn.toggle_mode=true
		cat_btn.add_theme_stylebox_override("normal",cat_normal);cat_btn.add_theme_stylebox_override("pressed",cat_active);cat_btn.add_theme_font_size_override("font_size",roundi(11*ui_scale))
		cat_btn.pressed.connect(_select_category.bind(cat));cat_row.add_child(cat_btn);category_buttons[cat]=cat_btn

	var tool_grid:=GridContainer.new();tool_grid.name="ToolGrid";tool_grid.columns=6
	tool_grid.add_theme_constant_override("h_separation",roundi(4*ui_scale));tool_grid.add_theme_constant_override("v_separation",roundi(3*ui_scale))
	tool_grid.size_flags_horizontal=Control.SIZE_SHRINK_CENTER;stack.add_child(tool_grid)
	var order:=[
		"soil","grass","blend","water","water_bank","water_erase","cliff","raise","lower","wall","top",
		"move","prop","prop_erase","effect_move","effect","effect_erase","bridge","stairs","erase","pan"
	]
	for mode in order:
		var button:=_button(tool_grid,mode,TITLES[mode],_tool_clicked.bind(mode),Vector2(42,42)*ui_scale)
		button.toggle_mode=true;tool_buttons[mode]=button
		if mode in ["move","effect_move"]:button.icon=_ui_icon("select")

	var option_scroll:=ScrollContainer.new();option_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO;option_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;stack.add_child(option_scroll)
	drag_scroll.register(option_scroll)
	var options:=HBoxContainer.new();options.size_flags_horizontal=Control.SIZE_EXPAND_FILL;options.add_theme_constant_override("separation",roundi(6*ui_scale));option_scroll.add_child(options)

	material_button=_button(options,"soil","Chọn vật liệu / asset",_material_popup,Vector2(42,42)*ui_scale)
	var mat_style:=StyleBoxFlat.new();mat_style.bg_color=Color("142217");mat_style.border_color=Color("a3e635");mat_style.set_border_width_all(2);mat_style.set_corner_radius_all(6);mat_style.set_content_margin_all(3*ui_scale)
	material_button.add_theme_stylebox_override("normal",mat_style);material_button.add_theme_stylebox_override("hover",mat_style);material_button.add_theme_stylebox_override("pressed",mat_style)

	shape_button=_button(options,"circle","Cọ tròn / vuông",_toggle_shape,Vector2(38,38)*ui_scale)
	level_box=HBoxContainer.new();level_box.add_theme_constant_override("separation",roundi(3*ui_scale));options.add_child(level_box)
	level_down_btn=Button.new();level_down_btn.text="▼";level_down_btn.tooltip_text="Hạ số tầng vách";level_down_btn.custom_minimum_size=Vector2(32,36)*ui_scale;level_down_btn.pressed.connect(func():_set_cliff_level(int(brush.level)-1));level_box.add_child(level_down_btn)
	level_spin=SpinBox.new();level_spin.min_value=1;level_spin.max_value=255;level_spin.step=1;level_spin.allow_greater=true;level_spin.value=1;level_spin.prefix="Tầng ";level_spin.custom_minimum_size=Vector2(78*ui_scale,36*ui_scale);level_spin.tooltip_text="Tầng vách (mặc định tầng 1, nâng vô hạn)";level_spin.value_changed.connect(func(value):brush.level=clampi(int(value),1,255);_update_caption());level_box.add_child(level_spin)
	level_up_btn=Button.new();level_up_btn.text="▲";level_up_btn.tooltip_text="Tăng số tầng vách";level_up_btn.custom_minimum_size=Vector2(32,36)*ui_scale;level_up_btn.pressed.connect(func():_set_cliff_level(int(brush.level)+1));level_box.add_child(level_up_btn)

	radius_slider=HSlider.new();radius_slider.min_value=4;radius_slider.max_value=96;radius_slider.step=1;radius_slider.value=28;radius_slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;radius_slider.custom_minimum_size=Vector2(75*ui_scale,36*ui_scale);radius_slider.tooltip_text="Bán kính cọ / kích thước đồ vật";radius_slider.value_changed.connect(_radius);options.add_child(radius_slider)

	radius_value_label=Label.new();radius_value_label.text="R:28";radius_value_label.custom_minimum_size=Vector2(34*ui_scale,0);radius_value_label.add_theme_color_override("font_color",Color("94a3b8"));radius_value_label.add_theme_font_size_override("font_size",roundi(12*ui_scale));options.add_child(radius_value_label)

	blend_strength=HSlider.new();blend_strength.min_value=.05;blend_strength.max_value=1;blend_strength.step=.05;blend_strength.value=.35;blend_strength.custom_minimum_size=Vector2(75*ui_scale,36*ui_scale);blend_strength.tooltip_text="Độ mạnh hòa trộn nền";blend_strength.value_changed.connect(func(value):brush.strength=value);options.add_child(blend_strength)

	wave_slider=HSlider.new();wave_slider.min_value=.2;wave_slider.max_value=2.5;wave_slider.step=.05;wave_slider.value=1.0;wave_slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;wave_slider.custom_minimum_size=Vector2(75*ui_scale,36*ui_scale);wave_slider.tooltip_text="Độ rõ nét và tương phản sóng nước";wave_slider.value_changed.connect(_wave_gain_changed);options.add_child(wave_slider)

	wave_value_label=Label.new();wave_value_label.text="Sóng:1.0";wave_value_label.custom_minimum_size=Vector2(45*ui_scale,0);wave_value_label.add_theme_color_override("font_color",Color("94a3b8"));wave_value_label.add_theme_font_size_override("font_size",roundi(12*ui_scale));options.add_child(wave_value_label)

	bank_height_slider=HSlider.new();bank_height_slider.min_value=.3;bank_height_slider.max_value=3.0;bank_height_slider.step=.05;bank_height_slider.value=1.0;bank_height_slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;bank_height_slider.custom_minimum_size=Vector2(80*ui_scale,36*ui_scale);bank_height_slider.tooltip_text="Chiều cao bờ vách nước (tăng để bờ gạch/đá cao rõ nét)";bank_height_slider.drag_started.connect(_bank_drag_started);bank_height_slider.drag_ended.connect(_bank_drag_ended);bank_height_slider.value_changed.connect(_bank_relief_changed);options.add_child(bank_height_slider)

	bank_height_label=Label.new();bank_height_label.text="Vách:1.0";bank_height_label.custom_minimum_size=Vector2(48*ui_scale,0);bank_height_label.add_theme_color_override("font_color",Color("94a3b8"));bank_height_label.add_theme_font_size_override("font_size",roundi(12*ui_scale));options.add_child(bank_height_label)

	caption=Label.new();caption.clip_text=true;caption.custom_minimum_size.y=18*ui_scale;caption.add_theme_color_override("font_color",Color("94a3b8"));caption.add_theme_font_size_override("font_size",roundi(12*ui_scale));stack.add_child(caption)

	_ui_theme=theme
	scrim=ColorRect.new();scrim.name="PopupScrim";scrim.color=Color(0,0,0,0.55);scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);scrim.visible=false;scrim.mouse_filter=Control.MOUSE_FILTER_STOP;root.add_child(scrim)
	scrim.gui_input.connect(func(event:InputEvent):if(event is InputEventMouseButton and event.pressed)or(event is InputEventScreenTouch and event.pressed):popup.hide();scrim.hide())
	popup=PopupPanel.new();popup.theme=theme;popup.popup_hide.connect(func():if scrim:scrim.hide());add_child(popup)
	confirmation=ConfirmationDialog.new();confirmation.theme=theme;confirmation.dialog_text="Xóa toàn bộ nền, nước, vách và trang trí? Có thể hoàn tác.";confirmation.confirmed.connect(_clear);add_child(confirmation)
	update_map_name_display()

func _button(parent:Node,name:String,title:String,callback:Callable,size_override:Vector2=Vector2.ZERO)->Button:
	var button:=Button.new();button.icon=_ui_icon(name);button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER;button.expand_icon=true
	var sz:=size_override if size_override!=Vector2.ZERO else Vector2(38,38)*ui_scale
	button.add_theme_constant_override("icon_max_width",roundi(sz.y*0.58))
	button.tooltip_text=title;button.custom_minimum_size=sz
	button.pressed.connect(callback);parent.add_child(button);return button

func _set_status(text:String)->void:
	if status and status.text!=text:status.text=text

func _render_updated(_revision:int)->void:
	if core.last_apply_water_or_height:
		_sync_water_ripple_gain()
		if not drawing:
			village.refresh_waterwheel_contacts()
	if busy:return
	var now_usec:=Time.get_ticks_usec()
	if drawing and now_usec-_last_status_tick_usec<250000:return
	_last_status_tick_usec=now_usec
	_set_status("Đã cập nhật · %d vùng"%core.last_changed_chunks)

func _set_cliff_level(lv:int)->void:
	var next_lv:=clampi(lv,1,255)
	brush.level=next_lv
	if level_spin and int(level_spin.value)!=next_lv:
		level_spin.value=next_lv
	_update_caption()

func _tool_clicked(mode:String)->void:
	if drawing:_end(last_screen)
	if mode=="raise":
		_set_cliff_level(int(brush.level)+1)
		_select_tool("cliff")
		return
	elif mode=="lower":
		_set_cliff_level(int(brush.level)-1)
		_select_tool("cliff")
		return
	_select_tool(mode)
	if mode in ["prop","effect","water_bank"]:_material_popup()

func _select_category(cat:String)->void:
	current_category=cat
	for c_key in category_buttons:category_buttons[c_key].button_pressed=(c_key==cat)
	var cat_tools:Array=CATEGORIES[cat].tools
	for m in tool_buttons:tool_buttons[m].visible=(m in cat_tools)
	if not (brush.mode in cat_tools):
		_select_tool(cat_tools[0])
	else:
		_update_options_visibility()

func _select_tool(mode:String)->void:
	if mode=="blend":
		if brush.mode=="grass":brush.blend_grass=true
		elif brush.mode=="soil":brush.blend_grass=false
	brush.mode=mode
	for cat in ["terrain","cliff","prop","effect","build"]:
		if mode in CATEGORIES[cat].tools:
			current_category=cat
			break
	for c_key in category_buttons:category_buttons[c_key].button_pressed=(c_key==current_category)
	var cat_tools:Array=CATEGORIES[current_category].tools
	for m in tool_buttons:
		tool_buttons[m].visible=(m in cat_tools)
		tool_buttons[m].button_pressed=(m==mode)
	if mode=="grass":
		if not bool(brush.get("custom_grass_color", true)):
			material_button.icon=_swatch(int(brush.get("grass", 1)), "grass_type")
		else:
			material_button.icon=_grass_color_swatch(brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180))))
	elif mode=="top":
		var cur_top:int=int(brush.get("top",1))
		var is_top_grass := (cur_top in [1, 2, 3] or (cur_top >= 26 and cur_top <= 31))
		if is_top_grass:
			var gid:int=cur_top if cur_top <= 3 else cur_top - 22
			if not bool(brush.get("custom_grass_color", true)):
				material_button.icon=_swatch(gid, "grass_type")
			else:
				material_button.icon=_grass_color_swatch(brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180))))
		else:
			var land_id:int=0 if cur_top==4 else (cur_top-5 if cur_top<=25 else cur_top-11)
			material_button.icon=_swatch(land_id, "land")
	else:
		material_button.icon=_ui_icon("animation" if mode=="move" else "settings" if mode=="effect_move" else mode)
	_update_options_visibility()
	_update_caption()

func _update_options_visibility()->void:
	var mode:String=brush.mode
	material_button.visible=mode in ["soil","grass","blend","wall","top","water","water_bank","prop","move","prop_erase","bridge","stairs","effect","effect_move","effect_erase"]
	shape_button.visible=mode in ["cliff","raise","lower","soil","grass","blend","water","water_bank","erase"]
	level_spin.visible=mode in ["cliff","raise","lower"]
	if level_box:level_box.visible=level_spin.visible
	radius_slider.visible=not (mode in ["pan","bridge","stairs","move","effect_move"])
	if radius_value_label:radius_value_label.visible=radius_slider.visible
	if blend_strength:blend_strength.visible=(mode=="blend")
	if wave_slider:wave_slider.visible=(mode=="water")
	if wave_value_label:wave_value_label.visible=(mode=="water")
	if bank_height_slider:
		var show_bank:bool=(mode in ["water","water_bank"])
		if not show_bank and _bank_drag_active:_bank_drag_ended(true)
		bank_height_slider.visible=show_bank
	if bank_height_label:bank_height_label.visible=(mode in ["water","water_bank"])

func _update_caption()->void:
	var mode:String=brush.mode;var name:String=TITLES[mode]
	if mode=="grass":
		var gid:int=int(brush.get("grass",1))
		var gname:String=str(TerrainTextures.names("grass_types").get(gid,"Cỏ %d"%gid))
		var has_custom:bool=bool(brush.get("custom_grass_color",true))
		if has_custom:
			var gc:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
			name+=" · "+gname+" · #"+gc.to_html(false)
		else:
			name+=" · "+gname+" · (Màu gốc)"
	elif mode=="soil":name+=" · "+_land_name(int(brush.land))
	elif mode=="blend":
		var is_bg:=bool(brush.get("blend_grass",false))
		if is_bg:
			var gid:int=int(brush.get("grass",1))
			var gname:String=str(TerrainTextures.names("grass_types").get(gid,"Cỏ %d"%gid))
			var has_custom:bool=bool(brush.get("custom_grass_color",true))
			if has_custom:
				var gc:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
				name+=" · "+gname+" · #"+gc.to_html(false)
			else:
				name+=" · "+gname+" · (Màu gốc)"
		else:
			name+=" · "+_land_name(int(brush.land))
	elif mode in ["wall","cliff","raise","lower"]:name+=" · Tầng %d · "%int(brush.level)+_wall_name(int(brush.wall))
	elif mode=="top":
		var cur_top:int=int(brush.get("top",1))
		var is_top_grass := (cur_top in [1, 2, 3] or (cur_top >= 26 and cur_top <= 31))
		if is_top_grass:
			var gid:int=cur_top if cur_top <= 3 else cur_top - 22
			var gname:String=str(TerrainTextures.names("grass_types").get(gid,"Cỏ %d"%gid))
			var has_custom:bool=bool(brush.get("custom_grass_color",true))
			if has_custom:
				var gc:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
				name+=" · "+gname+" · #"+gc.to_html(false)
			else:
				name+=" · "+gname+" · (Màu gốc)"
		else:
			var land_id:int=0 if cur_top==4 else (cur_top-5 if cur_top<=25 else cur_top-11)
			name+=" · "+_land_name(land_id)
	elif mode=="effect_move":
		var eff_index:=_selected_effect_index()
		if eff_index<0:name+=" · Chạm eff để chọn"
		else:
			var eff:Dictionary=village.layout.effects[eff_index]
			var eff_len:=float(eff.get("length",1.0))
			var ek_sel:=clampi(int(eff.kind),1,Effects.NAMES.size())
			name+=" · "+Effects.NAMES[ek_sel-1]+" · cỡ %d"%roundi(float(eff.width))+(" · dài %.1f×"%eff_len if not is_equal_approx(eff_len,1.0) else "")+("" if bool(eff.get("enabled",true)) else " · Tắt")+" · Kéo tâm di chuyển / kéo cạnh chỉnh dài"
	elif mode.begins_with("effect"):
		effect_kind=clampi(effect_kind,1,Effects.NAMES.size())
		name+=" · "+Effects.NAMES[effect_kind-1]
	elif mode in ["water","water_erase","water_bank"]:
		name+=" · "+WaterStyles.NAMES[int(brush.get("water",3))-1]+" · Bờ "+WaterBanks.NAMES[int(brush.get("bank",0))]
		if mode in ["water","water_bank"] and village and village.terrain:
			name+=" · Vách %.1f"%village.terrain.bank_relief
	elif mode=="prop":name+=" · "+str(village.catalog.icon[prop_id-1].name)
	elif mode in ["move","prop_erase"]:
		var index:=_selected_index()
		if index<0:name+=" · Chạm icon để chọn" if mode=="move" else " · Chạm hoặc quét để xóa"
		else:
			var sel:Dictionary=village.layout.objects[index]
			name+=" · "+str(village.catalog.icon[int(str(sel.asset).split(":")[1])-1].name)+" · cỡ %d"%roundi(float(sel.width))
			if mode=="move":name+=" · Kéo để di chuyển"
	var full_caption:=name+("" if mode in ["move","effect_move"] else " · %d"%int(brush.radius))+(" · Anim tạm dừng" if not village.animations_playing else "")+(" · Chưa lưu" if core.dirty else "")
	if caption and caption.text!=full_caption:caption.text=full_caption

func _wave_gain_changed(value:float)->void:
	if wave_value_label:wave_value_label.text="Sóng:%.1f"%value
	if village:
		village.layout["water_detail"]=value
		_layout_dirty=true
		if village.terrain:
			village.terrain.water_detail=value
	if core:
		core.model.data["_layout"]=_get_layout_snapshot()
		core.dirty=true
	_update_caption()

func _bank_drag_started()->void:
	if drawing:_end(last_screen)
	_bank_drag_active=true
	_bank_drag_base=_get_layout_snapshot()

func _bank_drag_ended(_value_changed:bool)->void:
	if not _bank_drag_active:return
	_bank_drag_active=false
	if not village or not core:
		_bank_drag_base={}
		return
	var cur_val:=float(village.layout.get("bank_relief",1.0))
	var old_val:=float(_bank_drag_base.get("bank_relief",1.0))
	if not is_equal_approx(cur_val,old_val):
		core.model.begin_stroke("layout")
		core.model.stroke_base["_layout"]=_bank_drag_base
		core.model.stroke_changed=true
		core.model.revision+=1
		core.model.data["_layout"]=_get_layout_snapshot()
		core.model.end_stroke()
		core.dirty=true
	_bank_drag_base={}
	_update_caption()

func _bank_relief_changed(value:float)->void:
	var clamped:=clampf(value,0.0,3.0)
	if bank_height_label:bank_height_label.text="Vách:%.1f"%clamped
	if not village:return
	var prev_snap:Dictionary={}
	var prev_val:=float(village.layout.get("bank_relief",1.0))
	if not _bank_drag_active and core and not is_equal_approx(clamped,prev_val):
		if drawing:_end(last_screen)
		prev_snap=_get_layout_snapshot()
	village.layout["bank_relief"]=clamped
	_layout_dirty=true
	if village.terrain:
		village.terrain.bank_relief=clamped
	if not _bank_drag_active and core and not prev_snap.is_empty():
		core.model.begin_stroke("layout")
		core.model.stroke_base["_layout"]=prev_snap
		core.model.stroke_changed=true
		core.model.revision+=1
		core.model.data["_layout"]=_get_layout_snapshot()
		core.model.end_stroke()
		core.dirty=true
	_update_caption()

func _radius(value:float)->void:
	brush.radius=value;prop_width=value*3
	if radius_value_label:radius_value_label.text="R:%d"%int(value)
	_update_caption()

func _toggle_shape()->void:
	brush.square=not brush.square;shape_button.icon=_ui_icon("square" if brush.square else "circle")

func _popup_max_width(vp:Vector2,target_px:float=460.0)->float:
	return maxf(180.0,minf(target_px*ui_scale,vp.x-(16.0*ui_scale+40.0)))

func _show_popup_fit(vp:Vector2)->void:
	popup.max_size=Vector2i(maxi(200,int(vp.x-16.0)),maxi(160,int(vp.y-16.0)))
	popup.reset_size()
	if not popup.visible:
		popup.popup_centered()
	var p_size:=popup.size
	var p_pos:=Vector2i(roundi((vp.x-float(p_size.x))*0.5),roundi((vp.y-float(p_size.y))*0.5))
	p_pos.x=clampi(p_pos.x,8,maxi(8,int(vp.x-p_size.x-8)))
	p_pos.y=clampi(p_pos.y,8,maxi(8,int(vp.y-p_size.y-8)))
	popup.position=p_pos
	if scrim:scrim.show()

func _popup_grid(title:String,entries:Array)->void:
	_popup_open_serial+=1
	for child in popup.get_children():popup.remove_child(child);child.queue_free()
	var stack:=VBoxContainer.new();popup.add_child(stack)
	var p_drag:=DragScrollController.new();p_drag.drag_threshold=8.0*ui_scale;popup.add_child(p_drag)
	var header:=HBoxContainer.new();header.custom_minimum_size=Vector2(0,34*ui_scale);stack.add_child(header)
	var label:=Label.new();label.text="  "+title;label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;label.clip_text=true
	label.add_theme_color_override("font_color",Color("f8fafc"))
	label.add_theme_font_size_override("font_size",roundi(14*ui_scale))
	header.add_child(label)
	var close_btn:=Label.new();close_btn.text=" ✕ ";close_btn.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;close_btn.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;close_btn.mouse_filter=Control.MOUSE_FILTER_STOP;close_btn.custom_minimum_size=Vector2(34,34)*ui_scale
	close_btn.add_theme_color_override("font_color",Color("ef4444"))
	close_btn.gui_input.connect(func(event:InputEvent):
		if(event is InputEventMouseButton and event.pressed)or(event is InputEventScreenTouch and event.pressed):
			popup.hide();if scrim:scrim.hide())
	header.add_child(close_btn)
	var scroll:=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO;scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;stack.add_child(scroll)
	p_drag.register_vertical(scroll,ui_scale)
	var grid:=GridContainer.new();grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL;grid.mouse_filter=Control.MOUSE_FILTER_PASS;scroll.add_child(grid)
	var vp:=get_viewport().get_visible_rect().size
	var max_popup_w:=_popup_max_width(vp,460.0)
	var max_scroll_h:=minf(380.0*ui_scale,maxf(130.0,minf(vp.y*.65,vp.y-68.0*ui_scale)))
	var vbar_pad:=maxf(8.0,roundf(8.0*ui_scale))
	var is_icon_grid:=true
	for entry in entries:
		if not entry.has("icon") or entry.get("show_label",false) or str(entry.get("title","")).length()>16:
			is_icon_grid=false;break
	if is_icon_grid:
		var cell_target:=roundf(64.0*ui_scale)
		var cols:=clampi(int((max_popup_w-16.0-vbar_pad)/(cell_target+6.0)),3,6)
		grid.columns=cols
		var cell_size:=floorf((max_popup_w-20.0-vbar_pad-(cols-1)*6.0)/cols)
		var row_cnt:=maxi(1,ceili(float(entries.size())/float(cols)))
		scroll.custom_minimum_size=Vector2(max_popup_w,minf(maxf(cell_size+16.0,row_cnt*(cell_size+8.0)),max_scroll_h))
		for entry in entries:
			var b:=Button.new();b.custom_minimum_size=Vector2(cell_size,cell_size);b.tooltip_text=entry.title;b.expand_icon=true;b.add_theme_constant_override("icon_max_width",roundi(cell_size-10.0))
			b.clip_text=true;b.mouse_filter=Control.MOUSE_FILTER_PASS;b.focus_mode=Control.FOCUS_NONE
			if entry.has("icon"):b.icon=entry.icon
			else:b.text=entry.title
			if entry.get("selected",false):
				var sel_box:=StyleBoxFlat.new();sel_box.bg_color=Color("1a2e1d");sel_box.border_color=Color("a3e635");sel_box.set_border_width_all(2);sel_box.set_corner_radius_all(6)
				b.add_theme_stylebox_override("normal",sel_box);b.add_theme_stylebox_override("hover",sel_box);b.add_theme_stylebox_override("pressed",sel_box)
			b.pressed.connect(func():
				if p_drag.suppress_press:
					return
				var serial_before:=_popup_open_serial
				entry.action.call()
				if _popup_open_serial==serial_before and not entry.get("keep_open", false):
					popup.hide()
					if scrim: scrim.hide()
				_update_caption()
			)
			grid.add_child(b)
	else:
		var cols:=2 if (max_popup_w>=320.0*ui_scale and entries.size()>=2) else 1
		grid.columns=cols
		var row_cnt2:=maxi(1,ceili(float(entries.size())/float(cols)))
		scroll.custom_minimum_size=Vector2(max_popup_w,minf(maxf(52.0*ui_scale,row_cnt2*48.0*ui_scale),max_scroll_h))
		for entry in entries:
			var b:=Button.new();b.size_flags_horizontal=Control.SIZE_EXPAND_FILL;b.custom_minimum_size=Vector2(0,40*ui_scale);b.text="  "+entry.title+"  "
			b.clip_text=true;b.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;b.tooltip_text=str(entry.title)
			b.mouse_filter=Control.MOUSE_FILTER_PASS;b.focus_mode=Control.FOCUS_NONE
			if entry.has("icon"):
				b.icon=entry.icon;b.expand_icon=true;b.add_theme_constant_override("icon_max_width",roundi(26*ui_scale));b.alignment=HORIZONTAL_ALIGNMENT_LEFT
			else:
				b.alignment=HORIZONTAL_ALIGNMENT_CENTER
			if entry.get("selected",false):
				var sel_box:=StyleBoxFlat.new();sel_box.bg_color=Color("1a2e1d");sel_box.border_color=Color("a3e635");sel_box.set_border_width_all(2);sel_box.set_corner_radius_all(6)
				b.add_theme_stylebox_override("normal",sel_box);b.add_theme_stylebox_override("hover",sel_box);b.add_theme_stylebox_override("pressed",sel_box)
			b.pressed.connect(func():
				if p_drag.suppress_press:
					return
				var serial_before:=_popup_open_serial
				entry.action.call()
				if _popup_open_serial==serial_before and not entry.get("keep_open", false):
					popup.hide()
					if scrim: scrim.hide()
				_update_caption()
			)
			grid.add_child(b)
	_show_popup_fit(vp)

func _swatch(id:int,kind:String)->Texture2D:
	var key:="%s:%d:%d"%[kind,id,core.generation]
	if swatch_cache.has(key):return swatch_cache[key]
	var image:=Image.new()
	if kind=="land":
		var bank:=Image.create_from_data(core.atlas.bank_width,core.atlas.bank.size()/(core.atlas.bank_width*4),false,Image.FORMAT_RGBA8,core.atlas.bank)
		var p:=TerrainTextures.ground_offset(id)
		image=bank.get_region(Rect2i(p.x,p.y,96,96)) if id>0 else Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,core.atlas.grass).get_region(Rect2i(256,0,128,128))
	elif kind=="wall":
		if id in [1,2]:
			image=Image.create_empty(64,64,false,Image.FORMAT_RGBA8)
			var bank_id:int=3 if id==1 else 4
			for wy in range(64):
				for wx in range(64):
					var pt:=Vector2(float(wx)*15.0/63.0,float(wy)*14.0/63.0)
					var bc:Vector3=WaterBanks.boulder_swatch(bank_id,pt)
					if id==1:bc=bc*Vector3(0.95,0.93,0.88)
					image.set_pixel(wx,wy,Color(clampf(bc.x,0.,1.),clampf(bc.y,0.,1.),clampf(bc.z,0.,1.),1.))
		else:
			var wall_imgs:Dictionary=core.runtime_images.get("walls",{})
			var wall_src:Image=wall_imgs.get("wall_%d.png"%id,null)
			if wall_src==null:
				var leg:=["rock-gray.png","rock-warm.png","brick.png"]
				if id>=1 and id<=leg.size() and wall_imgs.has(leg[id-1]):
					wall_src=wall_imgs[leg[id-1]]
			if wall_src!=null:
				image=wall_src.duplicate()
			else:
				var wall_buf:PackedByteArray=core.source_files.get("wall_%d.png"%id,PackedByteArray())
				if wall_buf.is_empty():
					var leg2:=["rock-gray.png","rock-warm.png","brick.png"]
					if id>=1 and id<=leg2.size() and core.source_files.has(leg2[id-1]):
						wall_buf=core.source_files[leg2[id-1]]
				if not wall_buf.is_empty():
					image.load_png_from_buffer(wall_buf)
	elif kind=="grass_type":
		var g_imgs:Dictionary=core.runtime_images.get("grass_types",{})
		var g_src:Image=g_imgs.get(id,null)
		if g_src!=null:
			image=g_src.duplicate()
			image.resize(64,64)
		else:
			var g_buf:PackedByteArray=core.source_files.get("grass_%d.png"%id,PackedByteArray())
			if not g_buf.is_empty():
				image.load_png_from_buffer(g_buf)
				image.resize(64,64)
			else:
				image=Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,core.atlas.grass).get_region(Rect2i(0,0,256,256))
				image.resize(64,64)
	elif kind=="bank":
		var water_src:Image=core.runtime_images.get("water",null)
		if water_src!=null:
			image=water_src.get_region(Rect2i(288,192,96,96)) if id==8 else BankRelief.preview(water_src,12)
		else:
			image.load_png_from_buffer(core.source_files["water-packed.png"])
			image=image.get_region(Rect2i(288,192,96,96)) if id==8 else BankRelief.preview(image,12)
		var mat_name:String="rock-warm.png" if id==4 else "brick.png" if id in [5,6,10,11] else "rock-gray.png"
		var wall_imgs_b:Dictionary=core.runtime_images.get("walls",{})
		var material:Image=wall_imgs_b.get(mat_name,null)
		if material==null:
			material=Image.new()
			material.load_png_from_buffer(core.source_files[mat_name])
		for y in range(96):
			for x in range(96):
				var original:=image.get_pixel(x,y);var point:=Vector2(x,y)*16./95.
				var use_world:bool=(id>=9 or id in [1,3,4,5,6,7])
				var scale:=WaterBanks.material_scale(id) if use_world else Vector2.ONE
				var texture_color:=material.get_pixel(posmod(floori(point.x/scale.x*material.get_width()),material.get_width()),posmod(floori(point.y/scale.y*material.get_height()),material.get_height())) if use_world else material.get_pixel(x%material.get_width(),y%material.get_height())
				var changed:=WaterBanks.rematerial(original,id,texture_color,point if use_world else Vector2(x,y))
				image.set_pixel(x,y,original.lerp(changed,WaterBanks.bank_fraction(original)))
	elif kind=="water":
		var water_src_w:Image=core.runtime_images.get("water",null)
		if water_src_w!=null:
			image=water_src_w.get_region(Rect2i(7*96,288 if WaterStyles.base_kind(id)==5 else 96,96,96))
		else:
			image.load_png_from_buffer(core.source_files["water-packed.png"])
			image=image.get_region(Rect2i(7*96,288 if WaterStyles.base_kind(id)==5 else 96,96,96))
		image.resize(64,64)
		for y in range(64):
			for x in range(64):
				var c:=image.get_pixel(x,y);var tint:Color=WaterStyles.color(id);var light:=.75+c.get_luminance()*.45
				var color:=c.lerp(Color(tint.r*light,tint.g*light,tint.b*light),.78 if id>5 else .25)
				if WaterStyles.spills(id) and absi((x-int(y*.35))%19)<2:color=color.lightened(.28)
				image.set_pixel(x,y,color)
	else:
		image=Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,core.atlas.grass).get_region(Rect2i(0,0,256,256));image.resize(32,32)
		for y in range(32):
			for x in range(32):
				var c:=image.get_pixel(x,y);var rgb:=Vector3(c.r,c.g,c.b)
				match id:
					2:rgb=rgb*Vector3(.52,.70,.66)*.7+Vector3(.18,.38,.17)*rgb.dot(Vector3(.299,.587,.114))*.3
					3:rgb=Vector3(.70,.53,.24)*(.55+rgb.dot(Vector3(.299,.587,.114))*.7)
					4:rgb=rgb*.85+Vector3(70,65,35)/255
					5:rgb=rgb*.96+Vector3(35,40,15)/255
					6:rgb=rgb*Vector3(1,1.05,1)+Vector3(8,18,5)/255
					7:rgb=rgb*.82+Vector3(5,5,3)/255
					8:rgb=rgb*Vector3(.62,.70,.62)+Vector3(0,0,4)/255
					9:rgb=rgb*Vector3(.32,.43,.40)+Vector3(2,4,5)/255
				image.set_pixel(x,y,Color(rgb.x,rgb.y,rgb.z))
	image.resize(64,64,Image.INTERPOLATE_LANCZOS)
	var tex:=ImageTexture.create_from_image(image)
	swatch_cache[key]=tex
	return tex

func _grass_color_swatch(col:Color)->Texture2D:
	var key:String="grass_col:%s:%d"%[col.to_html(false),core.generation]
	if swatch_cache.has(key):return swatch_cache[key]
	var image:=Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,core.atlas.grass).get_region(Rect2i(0,0,256,256))
	image.resize(32,32)
	for y in range(32):
		for x in range(32):
			var c:=image.get_pixel(x,y)
			var lum:float=c.r*0.299+c.g*0.587+c.b*0.114
			var factor:float=clampf((lum-0.364)*0.75+1.0,0.0,2.0)
			image.set_pixel(x,y,Color(clampf(col.r*factor,0.0,1.0),clampf(col.g*factor,0.0,1.0),clampf(col.b*factor,0.0,1.0)))
	image.resize(64,64,Image.INTERPOLATE_LANCZOS)
	var tex:=ImageTexture.create_from_image(image)
	swatch_cache[key]=tex
	return tex

func _color_popup()->void:
	_popup_open_serial+=1
	for child in popup.get_children():popup.remove_child(child);child.queue_free()
	var stack:=VBoxContainer.new()
	stack.add_theme_constant_override("separation",roundi(6*ui_scale))
	popup.add_child(stack)
	var p_drag:=DragScrollController.new();p_drag.drag_threshold=8.0*ui_scale;popup.add_child(p_drag)
	var header:=HBoxContainer.new()
	header.custom_minimum_size=Vector2(0,34*ui_scale)
	stack.add_child(header)
	var label:=Label.new()
	label.text="  🎨 Chọn màu cỏ"
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color",Color("f8fafc"))
	label.add_theme_font_size_override("font_size",roundi(14*ui_scale))
	header.add_child(label)
	var close_btn:=Label.new()
	close_btn.text=" ✕ "
	close_btn.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	close_btn.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	close_btn.mouse_filter=Control.MOUSE_FILTER_STOP
	close_btn.custom_minimum_size=Vector2(34,34)*ui_scale
	close_btn.add_theme_color_override("font_color",Color("ef4444"))
	close_btn.gui_input.connect(func(event:InputEvent):
		if(event is InputEventMouseButton and event.pressed)or(event is InputEventScreenTouch and event.pressed):
			popup.hide();if scrim:scrim.hide())
	header.add_child(close_btn)
	var scroll:=ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	stack.add_child(scroll)
	p_drag.register_vertical(scroll,ui_scale)
	var content:=VBoxContainer.new()
	content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	content.mouse_filter=Control.MOUSE_FILTER_PASS
	content.add_theme_constant_override("separation",roundi(8*ui_scale))
	scroll.add_child(content)
	var preview_row:=HBoxContainer.new()
	preview_row.alignment=BoxContainer.ALIGNMENT_CENTER
	preview_row.add_theme_constant_override("separation",roundi(12*ui_scale))
	content.add_child(preview_row)
	var current_color:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
	var cur_box:=HBoxContainer.new()
	var cur_label:=Label.new();cur_label.text="Hiện tại: ";cur_label.add_theme_color_override("font_color",Color("94a3b8"))
	var cur_tex:=TextureRect.new()
	cur_tex.texture=_grass_color_swatch(current_color)
	cur_tex.custom_minimum_size=Vector2(32,32)*ui_scale
	cur_tex.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	cur_box.add_child(cur_label);cur_box.add_child(cur_tex)
	preview_row.add_child(cur_box)
	var arrow_lbl:=Label.new();arrow_lbl.text="➜";arrow_lbl.add_theme_color_override("font_color",Color("64748b"))
	preview_row.add_child(arrow_lbl)
	var new_box:=HBoxContainer.new()
	var new_label:=Label.new();new_label.text="Mới: ";new_label.add_theme_color_override("font_color",Color("94a3b8"))
	var new_tex:=TextureRect.new()
	new_tex.texture=_grass_color_swatch(current_color)
	new_tex.custom_minimum_size=Vector2(32,32)*ui_scale
	new_tex.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	new_box.add_child(new_label);new_box.add_child(new_tex)
	preview_row.add_child(new_box)
	var vp:=get_viewport().get_visible_rect().size
	var max_popup_w:=_popup_max_width(vp,380.0)
	var cp:=ColorPicker.new()
	cp.edit_alpha=false
	cp.presets_visible=false
	cp.sampler_visible=false
	cp.color_modes_visible=false
	cp.can_add_swatches=false
	cp.picker_shape=ColorPicker.SHAPE_HSV_RECTANGLE
	var sv_sz:=roundi(clampf(max_popup_w-56.0*ui_scale,130.0,256.0*ui_scale))
	cp.add_theme_constant_override("sv_width",sv_sz)
	cp.add_theme_constant_override("sv_height",roundi(float(sv_sz)*0.72))
	cp.color=current_color
	cp.color_changed.connect(func(c:Color):
		new_tex.texture=_grass_color_swatch(c))
	content.add_child(cp)
	var btn_row:=HBoxContainer.new()
	btn_row.alignment=BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation",roundi(6*ui_scale))
	stack.add_child(btn_row)
	var orig_btn:=Button.new()
	orig_btn.text="Màu gốc"
	orig_btn.tooltip_text="Sử dụng kết cấu ảnh gốc không qua phủ màu"
	orig_btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL;orig_btn.clip_text=true
	orig_btn.custom_minimum_size=Vector2(0,34*ui_scale)
	orig_btn.pressed.connect(func():
		brush.custom_grass_color=false
		var gid:int=int(brush.get("grass",1))
		if brush.mode=="top":
			var cur_top:int=int(brush.get("top",1))
			var is_top_grass := (cur_top in [1, 2, 3] or (cur_top >= 26 and cur_top <= 31))
			if is_top_grass:
				material_button.icon=_swatch(gid,"grass_type")
		else:
			material_button.icon=_swatch(gid,"grass_type")
		_update_caption()
		popup.hide();if scrim:scrim.hide())
	btn_row.add_child(orig_btn)
	var reset_btn:=Button.new()
	reset_btn.text="Mặc định"
	reset_btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL;reset_btn.clip_text=true
	reset_btn.custom_minimum_size=Vector2(0,34*ui_scale)
	reset_btn.pressed.connect(func():
		var def_col:=Color.from_string("#5E8F2E",Color(0.368,0.560,0.180))
		cp.color=def_col
		new_tex.texture=_grass_color_swatch(def_col))
	btn_row.add_child(reset_btn)
	var cancel_btn:=Button.new()
	cancel_btn.text="Hủy"
	cancel_btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL;cancel_btn.clip_text=true
	cancel_btn.custom_minimum_size=Vector2(0,34*ui_scale)
	cancel_btn.pressed.connect(func():
		popup.hide();if scrim:scrim.hide())
	btn_row.add_child(cancel_btn)
	var ok_btn:=Button.new()
	ok_btn.text="Chọn"
	ok_btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL;ok_btn.clip_text=true
	ok_btn.custom_minimum_size=Vector2(0,34*ui_scale)
	var ok_style:=StyleBoxFlat.new()
	ok_style.bg_color=Color("1a2e1d");ok_style.border_color=Color("a3e635")
	ok_style.set_border_width_all(2);ok_style.set_corner_radius_all(6)
	ok_btn.add_theme_stylebox_override("normal",ok_style)
	ok_btn.add_theme_stylebox_override("hover",ok_style)
	ok_btn.add_theme_stylebox_override("pressed",ok_style)
	ok_btn.pressed.connect(func():
		brush.grass_color=cp.color
		brush.custom_grass_color=true
		if brush.mode=="top":
			var cur_top:int=int(brush.get("top",1))
			var is_top_grass := (cur_top in [1, 2, 3] or (cur_top >= 26 and cur_top <= 31))
			if is_top_grass:
				material_button.icon=_grass_color_swatch(cp.color)
		else:
			material_button.icon=_grass_color_swatch(cp.color)
		_update_caption()
		popup.hide();if scrim:scrim.hide())
	btn_row.add_child(ok_btn)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.custom_minimum_size=Vector2(max_popup_w,minf(360.0*ui_scale,maxf(130.0,minf(vp.y*.68,vp.y-104.0*ui_scale))))
	_show_popup_fit(vp)

func _grass_name(id:int)->String:return str(TerrainTextures.names("grass").get(id,GRASS_NAMES[clampi(id-1,0,GRASS_NAMES.size()-1)]))
func _land_name(id:int)->String:return str(TerrainTextures.names("ground").get(id,LAND_NAMES[id] if id>=0 and id<LAND_NAMES.size() else "Đất %d"%id))
func _wall_name(id:int)->String:return str(TerrainTextures.names("wall").get(id,WALL_NAMES[id-1] if id>=1 and id<=WALL_NAMES.size() else "Vách %d"%id))
func _grass_order()->Array:
	var order:=TerrainTextures.grass_order()
	return order if order.size()==GRASS_ORDER.size() else GRASS_ORDER

func _material_popup()->void:
	var entries:=[];var mode:String=brush.mode
	if mode in ["move","prop_erase"]:_animation_popup();return
	if mode in ["effect_move","effect_erase"]:_effect_settings_popup();return
	if mode=="effect":
		for id in range(1,Effects.NAMES.size()+1):entries.append({"title":Effects.NAMES[id-1],"icon":_ui_icon("eff-%d"%id),"show_label":true,"selected":(id==effect_kind),"action":func():effect_kind=id})
	elif mode=="grass":
		var types: Array = TerrainTextures.grass_type_ids()
		var cur_gc:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
		var has_custom:bool=bool(brush.get("custom_grass_color",true))
		var color_title:="🎨 Bảng đổi màu cỏ... (%s)"%("#"+cur_gc.to_html(false) if has_custom else "Màu gốc")
		entries.append({
			"title": color_title,
			"icon": _grass_color_swatch(cur_gc) if has_custom else _swatch(int(brush.get("grass", 1)), "grass_type"),
			"selected": false,
			"keep_open": true,
			"action": _color_popup
		})
		for gid in types:
			entries.append({
				"title": str(TerrainTextures.names("grass_types").get(gid, "Cỏ %d" % gid)),
				"icon": _swatch(gid, "grass_type"),
				"selected": (gid == int(brush.get("grass", 1))),
				"action": func():
					brush.grass = gid
					brush.grass_type = gid
					if not bool(brush.get("custom_grass_color", true)):
						material_button.icon = _swatch(gid, "grass_type")
					else:
						material_button.icon = _grass_color_swatch(brush.grass_color)
			})
	elif mode=="soil":
		for id in TerrainTextures.ground_ids():entries.append({"title":_land_name(id),"icon":_swatch(id,"land"),"selected":(id==brush.land),"action":func():brush.land=id})
	elif mode=="blend":
		var is_g:=bool(brush.get("blend_grass",false))
		var cur_gc:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
		var has_custom:bool=bool(brush.get("custom_grass_color",true))
		var color_title:="🎨 Đổi màu cỏ bút... (%s)"%("#"+cur_gc.to_html(false) if has_custom else "Màu gốc")
		entries.append({
			"title": color_title,
			"icon": _grass_color_swatch(cur_gc) if has_custom else _swatch(int(brush.get("grass", 1)), "grass_type"),
			"selected": false,
			"keep_open": true,
			"action": func(): brush.blend_grass=true; _color_popup()
		})
		var cur_gid:int=int(brush.get("grass",1))
		var cur_gname:String=str(TerrainTextures.names("grass_types").get(cur_gid,"Cỏ %d"%cur_gid))
		entries.append({
			"title": cur_gname + (" (#%s)"%cur_gc.to_html(false) if has_custom else " (Màu gốc)"),
			"icon": _grass_color_swatch(cur_gc) if has_custom else _swatch(cur_gid,"grass_type"),
			"selected": is_g,
			"action": func(): brush.blend_grass=true
		})
		for id in TerrainTextures.ground_ids():entries.append({"title":_land_name(id),"icon":_swatch(id,"land"),"selected":(not is_g and id==brush.land),"action":func():brush.blend_grass=false;brush.land=id})
	elif mode in ["wall","cliff"]:
		for id in TerrainTextures.wall_ids():entries.append({"title":_wall_name(id),"icon":_swatch(id,"wall"),"selected":(id==brush.wall),"action":func():brush.wall=id})
	elif mode=="top":
		var cur_gc:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
		var has_custom:bool=bool(brush.get("custom_grass_color",true))
		var color_title:="🎨 Bảng đổi màu cỏ... (%s)"%("#"+cur_gc.to_html(false) if has_custom else "Màu gốc")
		entries.append({
			"title": color_title,
			"icon": _grass_color_swatch(cur_gc) if has_custom else _swatch(int(brush.get("grass", 1)), "grass_type"),
			"selected": false,
			"keep_open": true,
			"action": _color_popup
		})
		for gid in TerrainTextures.grass_type_ids():
			var s_val:int=gid if gid<=3 else gid+22
			entries.append({
				"title": str(TerrainTextures.names("grass_types").get(gid, "Cỏ %d" % gid)),
				"icon": _swatch(gid, "grass_type"),
				"selected": (brush.top == s_val),
				"action": func():
					brush.top = s_val
					brush.grass = gid
					brush.grass_type = gid
					if not bool(brush.get("custom_grass_color", true)):
						material_button.icon = _swatch(gid, "grass_type")
					else:
						material_button.icon = _grass_color_swatch(brush.grass_color)
			})
		for id in TerrainTextures.ground_ids():
			var s_val:int=4 if id==0 else (5+id if id<=20 else 11+id)
			entries.append({
				"title": _land_name(id),
				"icon": _swatch(id, "land"),
				"selected": (brush.top == s_val),
				"action": func():
					brush.top = s_val
					brush.land = id
					material_button.icon = _swatch(id, "land")
			})
	elif mode in ["prop","bridge","stairs"]:
		var category:String="icon" if mode=="prop" else "bridge" if mode=="bridge" else "stairs"
		for entry in village.catalog[category]:
			var is_sel:bool=(entry.id==prop_id if mode=="prop" else (entry.id==bridge_style if mode=="bridge" else entry.id==stair_style))
			entries.append({"title":str(entry.name)+(" · Có animation" if entry.has("animation") else ""),"icon":village._texture(str(entry.file)),"selected":is_sel,"action":func():
				if mode=="prop":prop_id=entry.id
				elif mode=="bridge":bridge_style=entry.id
				else:stair_style=entry.id})
	elif mode=="water":
		for id in range(1,WaterStyles.NAMES.size()+1):entries.append({"title":WaterStyles.NAMES[id-1],"icon":_swatch(id,"water"),"selected":(id==brush.water),"action":func():brush.water=id})
	elif mode=="water_bank":
		for id in range(WaterBanks.NAMES.size()):entries.append({"title":WaterBanks.NAMES[id],"icon":_swatch(id,"bank"),"selected":(id==int(brush.get("bank",0))),"action":func():brush.bank=id})
	else:_set_status("Cọ này không cần chọn chất liệu");return
	_popup_grid("Chọn "+TITLES[mode].to_lower(),entries)

func _record_layout_action(action:Callable)->void:
	if drawing:_end(last_screen)
	core.model.begin_stroke("layout");core.model.stroke_base["_layout"]=_get_layout_snapshot()
	action.call();_layout_dirty=true;core.model.stroke_changed=true;core.model.revision+=1
	core.model.data["_layout"]=_get_layout_snapshot();core.model.end_stroke();core.dirty=true
	village.sync_animation_settings();_update_caption()

func _toggle_animation()->void:
	_record_layout_action(func():
		var config:Dictionary=village.layout.get("animation_settings",{}).duplicate(true)
		config.playing=not village.animations_playing;village.layout.animation_settings=config)
	animation_button.icon=_ui_icon("animation" if village.animations_playing else "play")

func _set_animation_speed(speed:float)->void:
	_record_layout_action(func():
		var config:Dictionary=village.layout.get("animation_settings",{}).duplicate(true)
		config.speed=speed;village.layout.animation_settings=config)

func _set_icon_animation(enabled:bool,speed:float)->void:
	var index:=_selected_index()
	if index<0:return
	_record_layout_action(func():
		var object:Dictionary=village.layout.objects[index]
		object.animation={"enabled":enabled,"speed":speed}
		var sprite:Sprite3D=_icon_node(index)
		if sprite:
			var id:=int(str(object.asset).split(":")[1])
			var entry:Dictionary=village.catalog.icon[id-1]
			var texture:Texture2D=village._texture(entry.file)
			var part_texture:Texture2D=village._texture(str(entry.animation.file)) if entry.get("animation",{}).has("file") else null
			var ground_projection:bool=entry.get("projection","ground" if id>=19 and id<=24 else "billboard")=="ground"
			PropAnimation.configure(sprite,entry,object,texture,village._sprite_materials,part_texture,village.animation_time,ground_projection,village.wheel_has_water(object) if id==32 else false)
			village._anim_cache_dirty=true
			if id==32:village._bind_wheel_terrain(sprite))

func _animation_popup()->void:
	var entries:=[{"title":"Chạy / Dừng map","action":_toggle_animation}]
	for speed in [.5,1.0,2.0]:entries.append({"title":"Map ×"+str(speed),"action":_set_animation_speed.bind(speed)})
	var index:=_selected_index()
	if index>=0:
		var object:Dictionary=village.layout.objects[index];var entry:Dictionary=village.catalog.icon[int(str(object.asset).split(":")[1])-1]
		if entry.has("animation"):
			var config:Dictionary=PropAnimation.settings(entry,object)
			entries.append({"title":"Bật / Tắt icon","action":_set_icon_animation.bind(not config.enabled,config.speed)})
			for speed in [.5,1.0,2.0]:entries.append({"title":"Icon ×"+str(speed),"action":_set_icon_animation.bind(true,speed)})
	_popup_grid("Animation · chọn icon bằng công cụ di chuyển",entries)

func _map_popup()->void:
	var entries:=[]
	if FileAccess.file_exists("res://maps/coastal_altar/layout.json"):
		entries.append({"title":"Map 1 · Bờ biển tàu đắm 2.5D","action":_load_layout.bind("res://maps/coastal_altar/layout.json")})
	if FileAccess.file_exists("res://maps/tropical_village/layout.json"):
		entries.append({"title":"Map 2 · Đảo nhiệt đới","action":_load_layout.bind("res://maps/tropical_village/layout.json")})
	if FileAccess.file_exists("res://maps/village/layout.json"):
		entries.append({"title":"Map 0 · Làng đồng cỏ 1","action":_load_layout.bind("res://maps/village/layout.json")})
	_popup_grid("Mở map mẫu để chỉnh sửa",entries)

func _open_atlasmap(path:String)->void:
	if busy:return
	if core.dirty and save_editable("user://maps/_before_sample.atlasmap")!=OK:_set_status("Không lưu được bản dự phòng; giữ map hiện tại");return
	dialog_action="open";await _file_selected(path)
	if current_file==path:current_file=""
	update_map_name_display()
	_update_caption()

func update_map_name_display()->void:
	if not map_name_button or not village or not village.layout:return
	var cur_title:String=str(village.layout.get("title","")).strip_edges()
	if cur_title.is_empty():
		cur_title=str(village.layout.get("name","Map mới")).strip_edges()
	if cur_title.is_empty():cur_title="Map mới"
	map_name_button.text="🏷️ "+cur_title

func set_map_name(title:String,key:String="")->void:
	title=title.strip_edges()
	if title.is_empty():title="Map mới"
	village.layout["title"]=title
	if not key.is_empty():
		village.layout["name"]=key.strip_edges().validate_filename()
	_layout_dirty=true
	update_map_name_display()
	if core:
		core.model.data["_layout"]=_get_layout_snapshot()
		core.dirty=true
	_set_status("Đã đổi tên map: "+title)

func _rename_map_popup()->void:
	if busy:return
	var rename_dlg:=ConfirmationDialog.new()
	rename_dlg.theme=popup.theme
	rename_dlg.title="🏷️ Đổi tên bản đồ"
	var vbox:=VBoxContainer.new()
	vbox.add_theme_constant_override("separation",roundi(8*ui_scale))
	rename_dlg.add_child(vbox)

	var lbl_title:=Label.new()
	lbl_title.text="Tên hiển thị bản đồ (Title):"
	lbl_title.add_theme_font_size_override("font_size",roundi(12*ui_scale))
	vbox.add_child(lbl_title)

	var cur_title:String=str(village.layout.get("title","")).strip_edges()
	if cur_title.is_empty():cur_title=str(village.layout.get("name","Map mới")).strip_edges()
	var in_title:=LineEdit.new()
	in_title.text=cur_title
	in_title.placeholder_text="Ví dụ: Làng Hoa Đào, Bến Đò Trăng..."
	in_title.custom_minimum_size=Vector2(minf(300*ui_scale,get_viewport().get_visible_rect().size.x-48),36*ui_scale)
	vbox.add_child(in_title)

	var lbl_key:=Label.new()
	lbl_key.text="Mã file JSON khi xuất (Name / Key):"
	lbl_key.add_theme_font_size_override("font_size",roundi(12*ui_scale))
	vbox.add_child(lbl_key)

	var cur_key:String=str(village.layout.get("name","")).strip_edges()
	if cur_key.ends_with(".json"):cur_key=cur_key.left(-5)
	if cur_key.is_empty():
		cur_key=str(SharedExport.get_next_map_index(SharedExport.get_download_map_dir()))
	var in_key:=LineEdit.new()
	in_key.text=cur_key
	in_key.placeholder_text="Ví dụ: 0, 1, 7 hoặc lang_hoa_dao"
	in_key.custom_minimum_size=Vector2(minf(300*ui_scale,get_viewport().get_visible_rect().size.x-48),36*ui_scale)
	vbox.add_child(in_key)

	var confirm_action:=func():
		var t_val:=in_title.text.strip_edges()
		var k_val:=in_key.text.strip_edges()
		if t_val.is_empty():t_val="Map mới"
		if k_val.is_empty():k_val="0"
		set_map_name(t_val,k_val)
		rename_dlg.queue_free()

	rename_dlg.confirmed.connect(confirm_action)
	rename_dlg.canceled.connect(func():rename_dlg.queue_free())
	in_title.text_submitted.connect(func(_t):rename_dlg.hide();confirm_action.call())
	in_key.text_submitted.connect(func(_t):rename_dlg.hide();confirm_action.call())
	add_child(rename_dlg)
	rename_dlg.popup_centered()
	in_title.grab_focus()

func _export_popup()->void:
	if busy:return
	var entries:=[
		{"title":"💾 Xuất JSON (Download/map/data/)","action":_export_json_dialog},
		{"title":"📦 Xuất Gói ZIP Godot (Legacy)","action":func():_file("export")}
	]
	_popup_grid("Chọn cách xuất bản đồ",entries)

func _export_json_dialog()->void:
	if busy:return
	var exp_dlg:=ConfirmationDialog.new()
	exp_dlg.theme=popup.theme
	exp_dlg.title="💾 Xuất bản đồ sang Download/map"
	var vbox:=VBoxContainer.new()
	vbox.add_theme_constant_override("separation",roundi(8*ui_scale))
	exp_dlg.add_child(vbox)

	var cur_title:String=str(village.layout.get("title","")).strip_edges()
	if cur_title.is_empty():cur_title=str(village.layout.get("name","Map mới")).strip_edges()
	var cur_key:String=str(village.layout.get("name","")).strip_edges()
	if cur_key.ends_with(".json"):cur_key=cur_key.left(-5)
	if cur_key.is_empty():
		cur_key=str(SharedExport.get_next_map_index(SharedExport.get_download_map_dir()))

	var lbl_title:=Label.new()
	lbl_title.text="Tên hiển thị bản đồ (Title):"
	lbl_title.add_theme_font_size_override("font_size",roundi(12*ui_scale))
	vbox.add_child(lbl_title)

	var in_title:=LineEdit.new()
	in_title.text=cur_title
	in_title.custom_minimum_size=Vector2(minf(300*ui_scale,get_viewport().get_visible_rect().size.x-48),36*ui_scale)
	vbox.add_child(in_title)

	var lbl_file:=Label.new()
	lbl_file.text="Tên file JSON (sẽ lưu trong data/):"
	lbl_file.add_theme_font_size_override("font_size",roundi(12*ui_scale))
	vbox.add_child(lbl_file)

	var in_file:=LineEdit.new()
	in_file.text=cur_key
	in_file.placeholder_text="Ví dụ: 0, 1, 7 hoặc ten_map"
	in_file.custom_minimum_size=Vector2(minf(300*ui_scale,get_viewport().get_visible_rect().size.x-48),36*ui_scale)
	vbox.add_child(in_file)

	var lbl_info:=Label.new()
	lbl_info.text="• Dữ liệu JSON: Download/map/data/{tên_file}.json\n• Kho ảnh dùng chung: Download/map/image/\n• Dựng lại 100% bằng tài nguyên gốc, không dùng ảnh preview."
	lbl_info.add_theme_color_override("font_color",Color("94a3b8"))
	lbl_info.add_theme_font_size_override("font_size",roundi(11*ui_scale))
	vbox.add_child(lbl_info)

	var do_export:=func():
		var t_val:=in_title.text.strip_edges()
		var f_val:=in_file.text.strip_edges()
		exp_dlg.queue_free()
		export_download_map_json(f_val,t_val)

	exp_dlg.confirmed.connect(do_export)
	exp_dlg.canceled.connect(func():exp_dlg.queue_free())
	in_file.text_submitted.connect(func(_t):exp_dlg.hide();do_export.call())
	add_child(exp_dlg)
	exp_dlg.popup_centered()
	in_file.grab_focus()

func export_download_map_json(target_name:String="",title_override:String="")->Dictionary:
	if busy:return {"success":false,"error":"Đang bận"}
	busy=true
	_set_status("Đang xuất JSON sang Download/map…")
	var result:Dictionary=SharedExport.export_download_json(self,target_name,title_override)
	busy=false
	if result.get("success",false):
		_layout_dirty=true
		if core:core.model.data["_layout"]=_get_layout_snapshot()
		update_map_name_display()
		_set_status("Đã xuất JSON thành công: data/"+str(result.get("filename","")))
	else:
		_set_status("Lỗi xuất map: "+str(result.get("error","Không rõ")))
	return result

func _more_popup()->void:
	var fps_title:="⚡ FPS Tối đa: BẬT" if max_fps_enabled else "🔋 Giới hạn 60 FPS"
	var entries:=[
		{"title":fps_title,"selected":max_fps_enabled,"action":func():set_max_fps_enabled(not max_fps_enabled)},
		{"title":"🏷️ Đổi tên map","action":_rename_map_popup},
		{"title":"💾 Xuất JSON sạch","action":_export_json_dialog},
		{"title":"Chuyển động","action":_animation_popup},
		{"title":"Eff trong map","action":_effects_list},
		{"title":"Làm mới chất liệu","action":_reload_materials},
		{"title":"Xóa sạch","action":func():confirmation.popup_centered()},
		{"title":"Cách vẽ","action":_help}
	]
	for name in village.layers:entries.append({"title":name,"action":func():village.layers[name].visible=not village.layers[name].visible})
	_popup_grid("Bản đồ và lớp",entries)

func _reload_materials()->void:
	TerrainTextures.clear_cache()
	if core and village and village.terrain:
		core.initialize(village.terrain, village.terrain.bundle_path, core.model.native_json())
		core.request({"rect": Rect2i(0, 0, core.model.width, core.model.height), "geometry": true, "land": true, "grass": true, "water": true, "water_levels": 31})
	_update_caption()

func _help()->void:
	_popup_open_serial+=1
	for child in popup.get_children():popup.remove_child(child);child.queue_free()
	var stack:=VBoxContainer.new();stack.add_theme_constant_override("separation",roundi(6*ui_scale));popup.add_child(stack)
	var p_drag:=DragScrollController.new();p_drag.drag_threshold=8.0*ui_scale;popup.add_child(p_drag)
	var header:=HBoxContainer.new();header.custom_minimum_size=Vector2(0,34*ui_scale);stack.add_child(header)
	var label:=Label.new();label.text="  Cách vẽ & điều khiển";label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color",Color("f8fafc"));label.add_theme_font_size_override("font_size",roundi(14*ui_scale));header.add_child(label)
	var close_btn:=Label.new();close_btn.text=" ✕ ";close_btn.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;close_btn.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;close_btn.mouse_filter=Control.MOUSE_FILTER_STOP;close_btn.custom_minimum_size=Vector2(34,34)*ui_scale
	close_btn.add_theme_color_override("font_color",Color("ef4444"))
	close_btn.gui_input.connect(func(event:InputEvent):
		if(event is InputEventMouseButton and event.pressed)or(event is InputEventScreenTouch and event.pressed):
			popup.hide();if scrim:scrim.hide())
	header.add_child(close_btn)
	var scroll:=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO;scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;stack.add_child(scroll)
	p_drag.register_vertical(scroll,ui_scale)
	var body:=Label.new();body.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;body.size_flags_horizontal=Control.SIZE_EXPAND_FILL;body.mouse_filter=Control.MOUSE_FILTER_PASS
	body.add_theme_color_override("font_color",Color("cbd5e1"));body.add_theme_font_size_override("font_size",roundi(13*ui_scale))
	body.text="• Chọn cọ ở thanh dưới, kéo trên map để vẽ.\n• Các bảng menu (chọn icon, đất, cỏ, mặt vách, bờ nước, chỉnh eff...) hỗ trợ vuốt lên / xuống để chọn mọi mục.\n• Eff: chọn Thác nước hoặc Sóng lan rồi chạm map; dùng công cụ chọn Eff để di chuyển, kéo 8 điểm neo hoặc thanh nổi để thu phóng, kéo dài, thu ngắn hoặc xóa.\n• Thêm icon: chọn hình rồi chạm map. Di chuyển: chạm hình và kéo. Xóa: chạm hoặc quét qua hình.\n• Nút animation trên thanh trên chạy/dừng; mục Chuyển động trong menu đổi tốc độ map hoặc icon đang chọn.\n• + / − nâng, hạ đúng một tầng mỗi nét. Cọ vách dùng số tầng bên cạnh.\n• Cầu: kéo nối hai bờ cùng tầng. Cầu thang: kéo từ tầng thấp lên tầng cao.\n• Hai ngón tay di chuyển / thu phóng. Chuột phải để kéo map.\n• Lưu .atlasmap để vẽ tiếp; xuất JSON hoặc ZIP để đưa map vào game."
	scroll.add_child(body)
	var vp:=get_viewport().get_visible_rect().size
	var max_popup_w:=_popup_max_width(vp,460.0)
	scroll.custom_minimum_size=Vector2(max_popup_w,minf(280.0*ui_scale,maxf(120.0,vp.y-80.0*ui_scale)))
	_show_popup_fit(vp)

func _update_camera()->void:
	var scale_y:float=village.terrain.scale.y if (village and village.terrain) else 2.0
	var cam_y:=maxf(2100.0,float(core.model.max_cliff_level if (core and core.model) else 4)*36.0*scale_y+1650.0)
	camera.size=zoom;camera.position=target+Vector3(0,cam_y,cam_y*0.54);camera.look_at(target)

func _fit()->void:
	if not core or not camera:return
	var viewport:=get_viewport().get_visible_rect().size;var available:=maxf(200,viewport.y-top_height-bottom_height)
	target=Vector3(core.model.width*.5,35,core.model.height*.5);zoom=maxf(core.model.height*1.08,core.model.width/(viewport.x/viewport.y)*1.05)*viewport.y/available
	_update_camera()

func _in_canvas(point:Vector2)->bool:
	if busy or popup.visible or (scrim and scrim.visible) or (file_dialog and file_dialog.visible) or confirmation.visible or (phone_dialog and phone_dialog.visible):
		return false
	if floating_hud and floating_hud.get_global_rect().has_point(point):
		return false
	if selection_bar and selection_bar.visible and selection_bar.get_global_rect().has_point(point):
		return false
	return point.y>top_height and point.y<get_viewport().get_visible_rect().size.y-bottom_height

func _pick(screen:Vector2,fixed:bool=false,elevation:float=0.0)->Dictionary:
	var origin:=camera.project_ray_origin(screen);var direction:=camera.project_ray_normal(screen)
	if absf(direction.y)<.0001:return {}
	if fixed:
		var hit:=origin+direction*((plane_height-origin.y)/direction.y);return {"point":Vector2(hit.x,hit.z),"floor":stroke_floor}
	var best:=INF;var picked:={}
	var h_unit:float=36.0*village.terrain.scale.y
	var max_lvl:int=maxi(int(core.model.max_cliff_level) if (core and core.model) else 4,maxi(8,int(brush.level)+2))
	for level in range(max_lvl,-1,-1):
		var t:float=(level*h_unit+elevation-origin.y)/direction.y
		if t<0 or t>=best:continue
		var hit:=origin+direction*t;var point:=Vector2(hit.x,hit.z)
		if int(core.model.floor_at(point))==level:best=t;picked={"point":point,"floor":level};break
	if picked.is_empty():
		var t_hi:float=maxf(0.0,(max_lvl*h_unit+elevation-origin.y)/direction.y)
		var t_lo:float=(elevation-origin.y)/direction.y
		if t_lo>0:
			var p_lo:=origin+direction*t_lo
			if int(core.model.floor_at(Vector2(p_lo.x,p_lo.z)))>0:
				var a_t:float=t_hi;var b_t:float=t_lo
				for _iter in range(10):
					var m_t:float=(a_t+b_t)*0.5
					var pm:=origin+direction*m_t
					var fl:int=int(core.model.floor_at(Vector2(pm.x,pm.z)))
					if fl>=0 and pm.y<=fl*h_unit+elevation:b_t=m_t
					else:a_t=m_t
				var ph:=origin+direction*b_t;var pt:=Vector2(ph.x,ph.z)
				picked={"point":pt,"floor":maxi(0,int(core.model.floor_at(pt))),"wall_y":ph.y-elevation}
	return picked

func _paint_and_request(a:Vector2,b:Vector2)->void:
	var ch:Dictionary=core.model.paint_segment(a,b,gesture_brush,stroke_floor)
	if ch.get("height_changed",false):
		_stroke_height_changed=true
		var gr:Rect2i=ch.get("geom_rect",ch.rect)
		if not gr.has_area():gr=ch.rect
		if gr.has_area():
			_stroke_geom_rect=gr if not _stroke_geom_rect.has_area() else _stroke_geom_rect.merge(gr)
	if ch.get("water",false):_stroke_water_changed=true
	core.request(ch)

func _begin(screen:Vector2)->void:
	if not _in_canvas(screen) or core.applied_revision<0:return
	last_screen=screen
	if brush.mode=="pan":panning=true;return
	moving_index=-1;moving_effect=-1;effect_handle_mode="";effect_handle_base={}
	var hit:Dictionary={}
	if brush.mode=="effect_move":
		var cur_eff:=_selected_effect_index()
		if cur_eff>=0:
			var h_hit:=_effect_handle_at(cur_eff,screen)
			if not h_hit.is_empty():
				var h_spec:Dictionary=village.layout.effects[cur_eff]
				effect_handle_mode=str(h_hit.mode)
				effect_handle_base=h_hit
				pending_stamp=false
				drawing=true;stroke_floor=int(h_spec.floor);plane_height=stroke_floor*36*village.terrain.scale.y
				previous_point=Vector2(h_spec.point[0],h_spec.point[1]);stroke_start=previous_point;gesture_brush=brush.duplicate()
				_stroke_height_changed=false;_stroke_water_changed=false;_stroke_geom_rect=Rect2i()
				core.model.begin_stroke("effect_move");core.model.stroke_base["_layout"]=_get_layout_snapshot()
				_update_caption();return
	if brush.mode in ["effect_move","effect_erase"]:
		var index:=_effect_at(screen)
		if index<0:
			selected_effect_instance="";_update_caption()
			if brush.mode=="effect_move":return
			hit=_pick(screen)
			if hit.is_empty():return
		else:
			var spec:Dictionary=village.layout.effects[index];var node:=_effect_node(index)
			selected_effect_instance=str(spec.instance);selected_instance="";effect_kind=int(spec.kind);moving_effect=index
			hit={"point":Vector2(spec.point[0],spec.point[1]),"floor":int(spec.floor)}
			move_grab_screen=screen-camera.unproject_position(node.global_position)
	elif brush.mode in ["move","prop_erase"]:
		selected_effect_instance=""
		var index:=_object_at(screen)
		if index<0:
			selected_instance="";_update_caption()
			if brush.mode=="move":return
			hit=_pick(screen)
			if hit.is_empty():return
		else:
			var object:Dictionary=village.layout.objects[index];var node:Node3D=_icon_node(index)
			selected_instance=str(object.instance);moving_index=index
			hit={"point":Vector2(object.point[0],object.point[1]),"floor":int(object.floor)}
			move_grab_screen=screen-camera.unproject_position(node.global_position)
	elif brush.mode=="cliff":
		stroke_floor=maxi(0,int(brush.level)-1)
		plane_height=stroke_floor*36*village.terrain.scale.y
		hit=_pick(screen,true)
		if hit.is_empty():return
	else:
		hit=_pick(screen)
		if hit.is_empty():return
	drawing=true;stroke_floor=hit.floor;plane_height=stroke_floor*36*village.terrain.scale.y;previous_point=hit.point;stroke_start=hit.point;gesture_brush=brush.duplicate()
	_stroke_height_changed=false;_stroke_water_changed=false;_stroke_geom_rect=Rect2i()
	core.model.begin_stroke(brush.mode);core.model.stroke_base["_layout"]=_get_layout_snapshot()
	if brush.mode=="effect":
		var ep:=_effect_placement_from_hit(hit,effect_kind)
		stroke_floor=int(ep.floor)
		var cur_eff_add:=_selected_effect_index()
		var add_h_hit:Dictionary=_effect_handle_at(cur_eff_add,screen) if cur_eff_add>=0 else {}
		if not add_h_hit.is_empty():
			effect_handle_mode=str(add_h_hit.mode)
			effect_handle_base=add_h_hit
			gesture_brush["wall_elev"]=float(ep.elev)
			pending_stamp=true
		elif touches.is_empty():
			_place_effect(hit.point,int(ep.floor),float(ep.elev))
		else:
			gesture_brush["wall_elev"]=float(ep.elev)
			pending_stamp=true
	elif brush.mode=="effect_erase":
		if touches.is_empty():_erase_effect(screen)
		else:pending_stamp=true
	elif brush.mode=="prop":
		if touches.is_empty():_place(hit.point,hit.floor)
		else:pending_stamp=true
	elif brush.mode=="prop_erase":
		if touches.is_empty():_erase_prop(screen)
		else:pending_stamp=true
	elif brush.mode=="erase":
		if touches.is_empty():
			if not _erase_span_at(hit.point):
				_paint_and_request(hit.point,hit.point)
		else:pending_stamp=true
	elif brush.mode not in ["move","bridge","stairs","effect","effect_move","effect_erase"]:
		if touches.is_empty():_paint_and_request(hit.point,hit.point)
		else:pending_stamp=true
	_update_marker(screen);_update_caption()

func _drag(screen:Vector2)->void:
	if panning:_pan(screen-last_screen);last_screen=screen;return
	if not drawing:return
	if brush.mode=="effect_erase":
		if pending_stamp:
			if touches.is_empty() or touch_start_screen.distance_to(screen)>8.0*ui_scale:
				pending_stamp=false;_erase_effect(screen)
			else:
				last_screen=screen;return
		else:
			_erase_effect(screen)
		last_screen=screen;return
	if effect_handle_mode!="":
		var start_h_scr:Vector2=effect_handle_base.get("start_screen",touch_start_screen)
		if start_h_scr.distance_to(screen)<=4.0*ui_scale:
			last_screen=screen;return
		pending_stamp=false
		_drag_effect_handle(screen)
		last_screen=screen;return
	if brush.mode=="effect_move" and moving_effect>=0:
		if not touches.is_empty() and touch_start_screen.distance_to(screen)<=8.0*ui_scale:
			last_screen=screen;return
		var spec:Dictionary=village.layout.effects[moving_effect];var hit:=_pick(screen-move_grab_screen,false,.5)
		if hit.is_empty():return
		var next_elev:=0.0
		var next_floor:int=int(hit.floor)
		if not Effects.is_ground(int(spec.kind)) and hit.has("wall_y"):
			var h_unit:float=36.0*village.terrain.scale.y
			var wy:float=maxf(0.0,float(hit.wall_y))
			next_floor=clampi(floori((wy+0.01)/h_unit),0,255)
			next_elev=wy-float(next_floor)*h_unit
		var old_elev:=float(spec.get("elevation",0.0))
		if Vector2(spec.point[0],spec.point[1]).is_equal_approx(hit.point) and int(spec.floor)==next_floor and is_equal_approx(old_elev,next_elev):return
		spec.point=[hit.point.x,hit.point.y];spec.floor=next_floor
		if absf(next_elev)>0.01:spec["elevation"]=next_elev
		else:spec.erase("elevation")
		_layout_dirty=true;Effects.position(_effect_node(moving_effect),spec,village.terrain.scale.y)
		core.model.stroke_changed=true;core.model.revision+=1;last_screen=screen;return
	if brush.mode=="prop_erase":
		if pending_stamp:
			if touches.is_empty() or touch_start_screen.distance_to(screen)>8.0*ui_scale:
				pending_stamp=false;_erase_prop(screen)
			else:
				last_screen=screen;return
		else:
			_erase_prop(screen)
		last_screen=screen;return
	if brush.mode=="move" and moving_index>=0:
		if not touches.is_empty() and touch_start_screen.distance_to(screen)<=8.0*ui_scale:
			last_screen=screen;return
		var object:Dictionary=village.layout.objects[moving_index]
		var hit:=_pick(screen-move_grab_screen,false,float(object.get("elevation",1.1 if object.asset=="icon:22" else .3)))
		if hit.is_empty():return
		var point:Vector2=hit.point
		if Vector2(object.point[0],object.point[1]).is_equal_approx(point):return
		object.point=[point.x,point.y];object.floor=hit.floor;_layout_dirty=true
		var node:Node3D=_icon_node(moving_index)
		if node:node.position=Vector3(point.x,int(hit.floor)*36*village.terrain.scale.y+float(object.get("elevation",1.1 if object.asset=="icon:22" else .3)),point.y)
		if object.asset=="icon:32":village.refresh_single_waterwheel_contact(object)
		core.model.stroke_changed=true;core.model.revision+=1;previous_point=point;last_screen=screen;return
	var hit:=_pick(screen,true)
	if hit.is_empty():return
	var point:Vector2=hit.point
	if brush.mode in ["prop","effect"]:
		stroke_start=point
	elif pending_stamp:
		if touches.is_empty() or touch_start_screen.distance_to(screen)>8.0*ui_scale:
			if brush.mode not in ["prop","move","bridge","stairs","effect","effect_move","effect_erase","prop_erase"]:
				_paint_and_request(stroke_start,point)
			pending_stamp=false
		else:
			last_screen=screen;_apply_marker_hit(point,hit.floor,screen);return
	else:
		if not pending_stamp and point.distance_squared_to(previous_point) < 4.0:
			last_screen=screen;_apply_marker_hit(point,hit.floor,screen);return
		if brush.mode not in ["prop","move","bridge","stairs","effect","effect_move","effect_erase","prop_erase"]:
			_paint_and_request(previous_point,point)
	previous_point=point;last_screen=screen;_apply_marker_hit(point,hit.floor,screen)

func _end(screen:Vector2,cancel_stamp:bool=false)->void:
	panning=false
	if not drawing:return
	if pending_stamp and not cancel_stamp:
		if brush.mode=="effect":_place_effect(stroke_start,stroke_floor,float(gesture_brush.get("wall_elev",0.0)))
		elif brush.mode=="effect_erase":_erase_effect(screen)
		elif brush.mode=="prop":_place(stroke_start,stroke_floor)
		elif brush.mode=="prop_erase":_erase_prop(screen)
		elif brush.mode=="erase":
			if not _erase_span_at(stroke_start):
				_paint_and_request(stroke_start,stroke_start)
		elif brush.mode not in ["move","bridge","stairs","effect_move"]:
			_paint_and_request(stroke_start,stroke_start)
	pending_stamp=false
	if not cancel_stamp and brush.mode in ["bridge","stairs"]:
		var hit:=_pick(screen)
		if not hit.is_empty():_connection(stroke_start,stroke_floor,hit.point,hit.floor)
	drawing=false;effect_handle_mode="";effect_handle_base={}
	if core.model.stroke_changed:
		if _stroke_height_changed:
			_reanchor(_stroke_geom_rect)
		elif _stroke_water_changed:
			village.refresh_waterwheel_contacts()
		core.model.data["_layout"]=_get_layout_snapshot()
		core.dirty=true
	core.model.end_stroke();_update_marker(screen);_update_caption()

func _pan(delta:Vector2)->void:
	var units:float=zoom/get_viewport().get_visible_rect().size.y;target.x-=delta.x*units;target.z-=delta.y*units/.880;_update_camera()

func _input(event:InputEvent)->void:
	# Releases over a toolbar are consumed by GUI; terminate the gesture here too.
	if event is InputEventMouseButton and not event.pressed and event.button_index==MOUSE_BUTTON_LEFT and event.device!=-1:
		if drawing or panning:_end(event.position)
	elif event is InputEventScreenTouch and not event.pressed:
		if touches.has(event.index):
			if touches.size()==1:_end(event.position)
			touches.erase(event.index)
			if touches.size()==1:
				last_screen=touches.values()[0]
				touch_center=last_screen
				pinch_distance=0.0
			elif touches.size()>=2:
				var pts:Array=touches.values()
				pinch_distance=pts[0].distance_to(pts[1])
				touch_center=(pts[0]+pts[1])*.5

func _unhandled_input(event:InputEvent)->void:
	if event is InputEventScreenTouch:
		if event.pressed:
			touches[event.index]=event.position
			if touches.size()==1:touch_start_screen=event.position;_begin(event.position)
			else:
				_end(last_screen,true);panning=false;var points:Array=touches.values();pinch_distance=points[0].distance_to(points[1]);touch_center=(points[0]+points[1])*.5
	elif event is InputEventScreenDrag:
		if not touches.has(event.index):return
		touches[event.index]=event.position
		if touches.size()==1:
			if drawing or panning:_drag(event.position)
		elif touches.size()>=2:
			var points:Array=touches.values();var distance:float=points[0].distance_to(points[1]);var center:Vector2=(points[0]+points[1])*.5
			if pinch_distance>1:zoom=clampf(zoom*pinch_distance/maxf(1,distance),120.0,3500.0)
			_pan(center-touch_center);pinch_distance=distance;touch_center=center
	elif event is InputEventMouseButton and touches.is_empty() and event.device!=-1:
		if event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed:_begin(event.position)
			else:_end(event.position)
		elif event.button_index==MOUSE_BUTTON_RIGHT:panning=event.pressed;last_screen=event.position
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:zoom=clampf(zoom*(1/1.12 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.12),120.0,3500.0);_update_camera()
	elif event is InputEventMouseMotion and touches.is_empty() and event.device!=-1:
		if drawing or panning:
			_drag(event.position)
			if not drawing:_update_marker(event.position)
		else:
			_update_marker(event.position)
	elif event is InputEventKey and event.pressed:
		if event.ctrl_pressed and event.keycode==KEY_Z:_undo()
		elif event.ctrl_pressed and event.keycode==KEY_Y:_redo()
		elif event.ctrl_pressed and event.keycode==KEY_S:_file("save")
		elif not drawing and ((current_category=="prop" and _selected_index()>=0) or (current_category=="effect" and _selected_effect_index()>=0)):
			if event.keycode in [KEY_DELETE,KEY_BACKSPACE]:_delete_selection()
			elif event.keycode in [KEY_EQUAL,KEY_PLUS,KEY_KP_ADD]:_scale_selection(1.25)
			elif event.keycode in [KEY_MINUS,KEY_KP_SUBTRACT]:_scale_selection(0.8)
			elif event.keycode==KEY_BRACKETRIGHT:_stretch_selection(1.25)
			elif event.keycode==KEY_BRACKETLEFT:_stretch_selection(0.8)
			elif event.keycode==KEY_ESCAPE:_deselect()

func _update_marker(screen:Vector2)->void:
	if not marker_mesh:return
	var hit:Dictionary
	if not drawing and brush.mode=="cliff":
		var mf:=maxi(0,int(brush.level)-1)
		var origin:=camera.project_ray_origin(screen);var direction:=camera.project_ray_normal(screen)
		if absf(direction.y)<.0001:marker.hide();return
		var hp:Vector3=origin+direction*((float(mf*36)*float(village.terrain.scale.y)-origin.y)/direction.y)
		hit={"point":Vector2(hp.x,hp.z),"floor":mf}
	else:
		hit=_pick(screen,drawing)
	if hit.is_empty():marker.hide();return
	_apply_marker_hit(hit.point,hit.floor,screen)

func _apply_marker_hit(center:Vector2,floor_lvl:int,screen:Vector2)->void:
	if not marker_mesh:return
	if not _in_canvas(screen):marker.hide();return
	var radius:float=brush.radius;var z:float=floor_lvl*36*village.terrain.scale.y+2
	var is_span:bool=drawing and brush.mode in ["bridge","stairs"]
	var sq:bool=bool(brush.square)
	var next_state:=Vector4(snappedf(center.x,0.25),snappedf(center.y,0.25),radius,z)
	if not is_span and marker.visible and _marker_square==sq and _marker_state.is_equal_approx(next_state):
		return
	_marker_state=next_state if not is_span else Vector4(-99999.0,-99999.0,-1.0,-1.0)
	_marker_square=sq
	marker.show()
	if is_span:
		_marker_geom_sig=Vector3(-1.0,-1.0,-1.0)
		marker.position=Vector3.ZERO
		marker_mesh.clear_surfaces()
		marker_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP,marker_mat)
		var dir:Vector2=center-stroke_start
		if dir.length_squared()>1.0:
			var side:Vector2=Vector2(-dir.y,dir.x).normalized()*maxf(12.0,radius)
			var z0:float=stroke_floor*36*village.terrain.scale.y+2
			for v in [
				Vector3(stroke_start.x-side.x,z0,stroke_start.y-side.y),
				Vector3(stroke_start.x+side.x,z0,stroke_start.y+side.y),
				Vector3(center.x+side.x,z,center.y+side.y),
				Vector3(center.x-side.x,z,center.y-side.y),
				Vector3(stroke_start.x-side.x,z0,stroke_start.y-side.y)
			]:marker_mesh.surface_add_vertex(v)
		else:
			marker_mesh.surface_add_vertex(Vector3(center.x-radius,z,center.y))
			marker_mesh.surface_add_vertex(Vector3(center.x+radius,z,center.y))
		marker_mesh.surface_end()
		return
	var want_sig:=Vector3(radius,1.0 if sq else 0.0,1.0)
	if not _marker_geom_sig.is_equal_approx(want_sig):
		_marker_geom_sig=want_sig
		marker_mesh.clear_surfaces()
		marker_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP,marker_mat)
		if sq:
			for p in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1),Vector2(-1,-1)]:
				marker_mesh.surface_add_vertex(Vector3(p.x*radius,0.0,p.y*radius))
		else:
			if _circle_pts.is_empty():
				_circle_pts.resize(49)
				for i in range(49):_circle_pts[i]=Vector2(cos(i*TAU/48.0),sin(i*TAU/48.0))
			for i in range(49):
				var cp:Vector2=_circle_pts[i]
				marker_mesh.surface_add_vertex(Vector3(cp.x*radius,0.0,cp.y*radius))
		marker_mesh.surface_end()
	marker.position=Vector3(center.x,z,center.y)

func _refresh_objects()->void:
	village._sprite_materials.clear()
	village._anim_cache_dirty=true
	for name in village.layers:
		for child in village.layers[name].get_children():village.layers[name].remove_child(child);child.queue_free()
	for object in village.layout.objects:village._object(object)
	for spec in village.layout.get("effects",[]):village._effect(spec)
	for bridge in village.layout.bridges:village.layers.Bridges.add_child(BridgeFactory.create(bridge,village.catalog,village.terrain.scale.y,village.decoration_collision))
	for stair in village.layout.stairs:village._stair(stair)
	village.refresh_waterwheel_contacts()
	village.sync_animation_settings()

func _place(point:Vector2,level:int)->void:
	var entry:Dictionary=village.catalog.icon[prop_id-1];var layer:String="Trees" if prop_id in [1,2,3,25,26,27,28] else "Flowers" if prop_id in [23,24] else "Fences" if prop_id in [19,20] else "Farm" if prop_id in [21,22,37] else "Decorations"
	var object:={"instance":"placed-%d-%d"%[Time.get_ticks_usec(),prop_id],"asset":"icon:%d"%prop_id,"point":[point.x,point.y],"floor":level,"width":prop_width,"layer":layer}
	if prop_id in [35,36,37]:object.elevation=2.3 if prop_id==35 else 2.2 if prop_id==36 else 1.2
	if entry.has("animation"):object.animation={"enabled":true,"speed":1.0}
	village.layout.objects.append(object);_layout_dirty=true;village._object(object);selected_instance=str(object.instance);core.model.stroke_changed=true;core.model.revision+=1

func _effect_placement_from_hit(hit:Dictionary,k:int)->Dictionary:
	var fl:int=int(hit.floor)
	var elev:=0.0
	if not Effects.is_ground(k) and hit.has("wall_y"):
		var h_unit:float=36.0*village.terrain.scale.y
		var wy:float=maxf(0.0,float(hit.wall_y))
		fl=clampi(floori((wy+0.01)/h_unit),0,255)
		elev=wy-float(fl)*h_unit
	return {"floor":fl,"elev":elev}

func _place_effect(point:Vector2,level:int,wall_elev:float=0.0)->void:
	if not village.layout.has("effects"):village.layout.effects=[]
	if village.layout.effects.size()>=256:_set_status("Map đã có 256 eff; hãy xóa bớt trước khi thêm");return
	effect_kind=clampi(effect_kind,1,Effects.NAMES.size())
	var spec:={"instance":"eff-%d"%Time.get_ticks_usec(),"kind":effect_kind,"point":[point.x,point.y],"floor":level,"width":clampf(prop_width,12,288),"length":1.0,"speed":1.0,"strength":1.0,"tint":Effects.default_tint(effect_kind),"enabled":true}
	if absf(wall_elev)>0.01:spec["elevation"]=wall_elev
	village.layout.effects.append(spec);_layout_dirty=true;village._effect(spec);selected_effect_instance=spec.instance;selected_instance=""
	core.model.stroke_changed=true;core.model.revision+=1

func _selected_effect_index()->int:
	for i in range(village.layout.get("effects",[]).size()):
		if village.layout.effects[i].instance==selected_effect_instance:return i
	return -1

func _effect_node(index:int)->Sprite3D:
	if index<0 or index>=village.layout.get("effects",[]).size():return null
	return village.layers.Effects.get_node_or_null(str(village.layout.effects[index].instance))

func _effect_quad(index:int)->PackedVector2Array:
	var node:=_effect_node(index);var out:=PackedVector2Array()
	if not node:return out
	if node.axis==Vector3.AXIS_Y:
		var box:=node.get_aabb()
		for p in [Vector3(box.position.x,0,box.position.z),Vector3(box.end.x,0,box.position.z),Vector3(box.end.x,0,box.end.z),Vector3(box.position.x,0,box.end.z)]:out.append(camera.unproject_position(node.to_global(p)))
	else:
		var anchor:Vector2=node.get_meta("editor_anchor")
		var size_x:float=node.pixel_size*node.scale.x
		var size_y:float=node.pixel_size*node.scale.y
		for uv in [Vector2.ZERO,Vector2(1,0),Vector2.ONE,Vector2(0,1)]:out.append(camera.unproject_position(node.global_position+camera.global_basis.x*(uv.x-anchor.x)*size_x+camera.global_basis.y*(anchor.y-uv.y)*size_y))
	return out

func _effect_handle_at(index:int,screen:Vector2)->Dictionary:
	var node:=_effect_node(index)
	if not node or not node.is_visible_in_tree():return {}
	var quad:=_effect_quad(index)
	if quad.size()!=4:return {}
	var spec:Dictionary=village.layout.effects[index]
	var center:Vector2=(quad[0]+quad[2])*0.5
	var qw:float=maxf(8.0,quad[0].distance_to(quad[1]))
	var qh:float=maxf(8.0,quad[0].distance_to(quad[3]))
	var hr:float=clampf(maxf(18.0*ui_scale,minf(qw,qh)*0.36),12.0,26.0*ui_scale)
	var base:={
		"index":index,
		"start_screen":screen,
		"center":center,
		"quad_w":qw,
		"quad_h":qh,
		"width":float(spec.width),
		"length":float(spec.get("length",1.0)),
		"elevation":float(spec.get("elevation",0.0)),
		"side_sign":1.0
	}
	var candidates:=[
		{"pt":(quad[0]+quad[1])*0.5,"mode":"top","sign":1.0},
		{"pt":(quad[2]+quad[3])*0.5,"mode":"bottom","sign":1.0},
		{"pt":(quad[1]+quad[2])*0.5,"mode":"side","sign":1.0},
		{"pt":(quad[3]+quad[0])*0.5,"mode":"side","sign":-1.0},
		{"pt":quad[0],"mode":"corner","sign":1.0},
		{"pt":quad[1],"mode":"corner","sign":1.0},
		{"pt":quad[2],"mode":"corner","sign":1.0},
		{"pt":quad[3],"mode":"corner","sign":1.0}
	]
	var best_d:=hr
	var best_mode:=""
	var best_sign:=1.0
	for cand in candidates:
		var d:float=screen.distance_to(cand.pt)
		if d<=best_d:
			best_d=d
			best_mode=str(cand.mode)
			best_sign=float(cand.sign)
	if best_mode.is_empty():
		return {}
	if (qw<36.0 or qh<36.0) and screen.distance_to(center)<best_d*0.85:
		return {}
	base["mode"]=best_mode
	base["side_sign"]=best_sign
	return base

func _drag_effect_handle(screen:Vector2)->void:
	var index:int=int(effect_handle_base.get("index",-1))
	if index<0 or index>=village.layout.get("effects",[]).size():return
	var spec:Dictionary=village.layout.effects[index]
	var node:=_effect_node(index)
	if not node:return
	var k:int=int(spec.kind)
	var base_w:float=float(effect_handle_base.width)
	var base_len:float=float(effect_handle_base.length)
	var base_elev:float=float(effect_handle_base.elevation)
	var start_scr:Vector2=effect_handle_base.start_screen
	if effect_handle_mode=="corner":
		var c_scr:Vector2=effect_handle_base.center
		var d0:float=maxf(8.0,c_scr.distance_to(start_scr))
		var d1:float=maxf(2.0,c_scr.distance_to(screen))
		spec.width=clampf(base_w*(d1/d0),EFFECT_MIN_WIDTH,EFFECT_MAX_WIDTH)
	elif effect_handle_mode in ["top","bottom"]:
		var h0:float=maxf(8.0,float(effect_handle_base.quad_h))
		var dy:float=screen.y-start_scr.y
		var ratio:float=maxf(0.1,(h0-dy)/h0 if effect_handle_mode=="top" else (h0+dy)/h0)
		if Effects.is_horizontal_stretch(k):
			var nw:float=clampf(base_w*ratio,EFFECT_MIN_WIDTH,EFFECT_MAX_WIDTH)
			spec.width=nw
			spec["length"]=clampf((base_w*base_len)/maxf(nw,1.0),Effects.MIN_LENGTH,Effects.MAX_LENGTH)
		else:
			var nl:float=clampf(base_len*ratio,Effects.MIN_LENGTH,Effects.MAX_LENGTH)
			spec["length"]=nl
			if effect_handle_mode=="bottom" and not Effects.is_ground(k):
				var anchor:Vector2=node.get_meta("editor_anchor",Vector2(0.5,1.0))
				var up_y:float=maxf(absf(camera.global_basis.y.y),0.1)
				var ne:float=base_elev-anchor.y*base_w*(nl-base_len)/up_y
				if absf(ne)>0.01:spec["elevation"]=ne
				else:spec.erase("elevation")
	elif effect_handle_mode=="side":
		var w0:float=maxf(8.0,float(effect_handle_base.quad_w))
		var dx:float=(screen.x-start_scr.x)*float(effect_handle_base.side_sign)
		var ratio_x:float=maxf(0.1,(w0+dx*2.0)/w0)
		if Effects.is_horizontal_stretch(k):
			spec["length"]=clampf(base_len*ratio_x,Effects.MIN_LENGTH,Effects.MAX_LENGTH)
		else:
			var nw_x:float=clampf(base_w*ratio_x,EFFECT_MIN_WIDTH,EFFECT_MAX_WIDTH)
			spec.width=nw_x
			spec["length"]=clampf((base_w*base_len)/maxf(nw_x,1.0),Effects.MIN_LENGTH,Effects.MAX_LENGTH)
	_layout_dirty=true
	Effects.apply_transform(node,spec,village.terrain.scale.y)
	core.model.stroke_changed=true;core.model.revision+=1
	_update_caption()

func _effect_at(screen:Vector2)->int:
	var best:=-1;var depth:=INF
	for i in range(village.layout.get("effects",[]).size()):
		var node:=_effect_node(i)
		if not node or not node.is_visible_in_tree():continue
		var quad:=_effect_quad(i)
		if not Geometry2D.is_point_in_polygon(screen,quad):continue
		var d:float=-camera.to_local(node.global_position).z
		if d<depth:depth=d;best=i
	return best

func _erase_effect(screen:Vector2)->void:
	var index:=_effect_at(screen)
	if index<0:return
	var node:=_effect_node(index)
	if node:
		village.layers.Effects.remove_child(node)
		node.queue_free()
	village.layout.effects.remove_at(index);_layout_dirty=true;selected_effect_instance="";moving_effect=-1
	core.model.stroke_changed=true;core.model.revision+=1

func _set_effect_value(key:String,value:Variant)->void:
	var index:=_selected_effect_index()
	if index<0:return
	_record_layout_action(func():
		var spec:Dictionary=village.layout.effects[index]
		spec[key]=value
		var old_node:=_effect_node(index)
		if old_node and key in ["width","length","elevation"]:
			Effects.apply_transform(old_node,spec,village.terrain.scale.y)
		else:
			if old_node:
				village.layers.Effects.remove_child(old_node)
				old_node.queue_free()
			village._effect(spec)
			village._anim_cache_dirty=true)

func _effects_list()->void:
	var entries:=[]
	for spec in village.layout.get("effects",[]):
		var ek:=clampi(int(spec.kind),1,Effects.NAMES.size())
		entries.append({"title":Effects.NAMES[ek-1]+(" · Tắt" if not spec.get("enabled",true) else ""),"icon":_ui_icon("eff-%d"%ek),"action":func():selected_effect_instance=str(spec.instance);selected_instance="";effect_kind=ek;_select_tool("effect_move");_effect_settings_popup()})
	if entries.is_empty():_set_status("Chọn nút Eff ở thanh dưới để thêm hiệu ứng");return
	_popup_grid("Eff trong map · chọn để chỉnh",entries)

func _effect_settings_popup()->void:
	var index:=_selected_effect_index()
	if index<0:_effects_list();return
	var spec:Dictionary=village.layout.effects[index]
	var cur_len:=float(spec.get("length",1.0))
	var cur_w:=float(spec.get("width",90.0))
	var cur_spd:=float(spec.get("speed",1.0))
	var cur_str:=float(spec.get("strength",1.0))
	var cur_tint:=int(spec.get("tint",Effects.default_tint(int(spec.kind))))
	var entries:=[
		{"title":"Bật / Tắt","selected":bool(spec.get("enabled",true)),"action":_set_effect_value.bind("enabled",not spec.get("enabled",true))},
		{"title":"Xóa eff này","icon":_ui_icon("delete"),"action":_delete_selected_effect}
	]
	for len_preset in [0.5,0.75,1.0,1.6,2.4,3.6]:
		entries.append({"title":"Dài ×"+str(len_preset),"selected":absf(cur_len-len_preset)<0.08,"action":_set_effect_value.bind("length",len_preset)})
	for size in [36,64,90,150,240,360]:
		entries.append({"title":"Cỡ "+str(size),"selected":absf(cur_w-size)<4.0,"action":_set_effect_value.bind("width",size)})
	for speed in [.5,1.0,1.5,2.0]:
		entries.append({"title":"Tốc độ ×"+str(speed),"selected":absf(cur_spd-speed)<0.08,"action":_set_effect_value.bind("speed",speed)})
	for strength in [.5,1.0,1.5,2.0]:
		entries.append({"title":"Đậm ×"+str(strength),"selected":absf(cur_str-strength)<0.08,"action":_set_effect_value.bind("strength",strength)})
	for i in range(Effects.COLORS.size()):
		var c_key:="eff_color:%d"%i
		if not swatch_cache.has(c_key):
			var image:=Image.create(32,32,false,Image.FORMAT_RGBA8);image.fill(Effects.COLORS[i])
			swatch_cache[c_key]=ImageTexture.create_from_image(image)
		entries.append({"title":"Màu "+str(i+1),"icon":swatch_cache[c_key],"selected":(cur_tint==i),"action":_set_effect_value.bind("tint",i)})
	var ek_pop:=clampi(int(spec.kind),1,Effects.NAMES.size())
	_popup_grid(Effects.NAMES[ek_pop-1]+" · Chỉnh eff",entries)

func _selected_index()->int:
	for i in range(village.layout.objects.size()):
		if str(village.layout.objects[i].instance)==selected_instance:return i
	return -1

func _icon_node(index:int)->Node3D:
	if index<0 or index>=village.layout.objects.size():return null
	var object:Dictionary=village.layout.objects[index]
	return village.layers[object.layer].get_node_or_null(str(object.instance))

func _icon_quad(index:int)->PackedVector2Array:
	var node:Sprite3D=_icon_node(index)
	if not node or not node.is_visible_in_tree():return PackedVector2Array()
	var out:=PackedVector2Array()
	if node.axis==Vector3.AXIS_Y:
		var box:=node.get_aabb()
		for p in [Vector3(box.position.x,0,box.position.z),Vector3(box.end.x,0,box.position.z),Vector3(box.end.x,0,box.end.z),Vector3(box.position.x,0,box.end.z)]:out.append(camera.unproject_position(node.to_global(p)))
	else:
		var anchor:Vector2=node.get_meta("editor_anchor",Vector2(.5,.94))
		var size:=Vector2(node.texture.get_width(),node.texture.get_height())*node.pixel_size*Vector2(node.global_basis.x.length(),node.global_basis.y.length())
		for uv in [Vector2.ZERO,Vector2(1,0),Vector2.ONE,Vector2(0,1)]:
			var offset:=Vector2((uv.x-anchor.x)*size.x,(anchor.y-uv.y)*size.y)
			out.append(camera.unproject_position(node.global_position+camera.global_basis.x*offset.x+camera.global_basis.y*offset.y))
	return out

func _object_at(screen:Vector2)->int:
	var best:=-1;var best_depth:=INF
	for i in range(village.layout.objects.size()):
		var node:Sprite3D=_icon_node(i)
		if not node or not node.is_visible_in_tree():continue
		var quad:=_icon_quad(i)
		if quad.size()!=4:continue
		var a:=quad[1]-quad[0];var b:=quad[3]-quad[0];var p:=screen-quad[0];var det:=a.cross(b)
		if absf(det)<.0001:continue
		var uv:=Vector2(p.cross(b)/det,a.cross(p)/det)
		if uv.x<0 or uv.y<0 or uv.x>1 or uv.y>1:continue
		var entry:Dictionary=village.catalog.icon[int(node.get_meta("asset_id"))-1]
		var source:String=str(entry.animation.file) if entry.get("animation",{}).has("file") else str(entry.file)
		if not hit_images.has(source):
			var image:=Image.new();image.load_png_from_buffer(ResourceBytes.read("res://"+source));hit_images[source]=image
		if PropAnimation.alpha_at(node,uv,hit_images[source],village.animation_time)<=.1:continue
		var depth:float=-camera.to_local(node.global_position).z
		if node.axis!=Vector3.AXIS_Y:
			var anchor:Vector2=node.get_meta("editor_anchor",Vector2(.5,.94))
			var rise:float=maxf(camera.global_basis.z.y,0)/maxf(absf(camera.global_basis.y.y),.2)
			var local_y:float=(anchor.y-uv.y)*node.texture.get_height()*node.pixel_size*node.global_basis.y.length()
			depth-=local_y*camera.global_basis.y.dot(camera.global_basis.z)+maxf(local_y,0)*rise
		else:
			var box:=node.get_aabb();var world:=node.to_global(Vector3(lerpf(box.position.x,box.end.x,uv.x),0,lerpf(box.position.z,box.end.z,uv.y)))
			depth=-camera.to_local(world).z
		if depth<best_depth:best=i;best_depth=depth
	return best

func _erase_span_at(point:Vector2)->bool:
	for i in range(village.layout.bridges.size()-1,-1,-1):
		var spec:Dictionary=village.layout.bridges[i]
		var a:=Vector2(spec.start[0],spec.start[1]);var b:=Vector2(spec.end[0],spec.end[1])
		var len_sq:float=(b-a).length_squared()
		if len_sq<1.0:continue
		var t:=clampf((point-a).dot(b-a)/len_sq,0.0,1.0)
		if point.distance_to(a.lerp(b,t))<=float(spec.width)*0.5:
			var node:Node=village.layers.Bridges.get_node_or_null(str(spec.instance))
			if node:village.layers.Bridges.remove_child(node);node.queue_free()
			village.layout.bridges.remove_at(i);_layout_dirty=true
			core.model.stroke_changed=true;core.model.revision+=1
			return true
	for i in range(village.layout.stairs.size()-1,-1,-1):
		var spec:Dictionary=village.layout.stairs[i]
		var a:=Vector2(spec.start[0],spec.start[1]);var b:=Vector2(spec.end[0],spec.end[1])
		var len_sq:float=(b-a).length_squared()
		if len_sq<1.0:continue
		var t:=clampf((point-a).dot(b-a)/len_sq,0.0,1.0)
		if point.distance_to(a.lerp(b,t))<=float(spec.width)*0.5:
			var node:Node=village.layers.Stairs.get_node_or_null(str(spec.instance))
			if node:village.layers.Stairs.remove_child(node);node.queue_free()
			village.layout.stairs.remove_at(i);_layout_dirty=true
			core.model.stroke_changed=true;core.model.revision+=1
			return true
	return false

func _erase_prop(screen:Vector2)->void:
	var index:=_object_at(screen)
	if index<0:
		var hit:=_pick(screen)
		if not hit.is_empty():_erase_span_at(hit.point)
		return
	var object:Dictionary=village.layout.objects[index]
	var layer_node:Node3D=village.layers[object.layer]
	var sprite:Node=layer_node.get_node_or_null(str(object.instance))
	if sprite:layer_node.remove_child(sprite);sprite.queue_free()
	var col:Node=layer_node.get_node_or_null(str(object.instance)+"_Collision")
	if col:layer_node.remove_child(col);col.queue_free()
	selected_instance="";moving_index=-1;village.layout.objects.remove_at(index);_layout_dirty=true;core.model.stroke_changed=true;core.model.revision+=1

func _free_icon_nodes(object:Dictionary)->void:
	var layer_node:Node3D=village.layers[object.layer]
	for suffix in ["","_Collision"]:
		var n:Node=layer_node.get_node_or_null(str(object.instance)+suffix)
		if n:layer_node.remove_child(n);n.queue_free()

func _rebuild_icon(object:Dictionary)->void:
	# Recreate sprite, animation material and collider from the edited layout entry.
	_free_icon_nodes(object)
	village._object(object)
	if object.asset=="icon:32":village.refresh_single_waterwheel_contact(object)

func _scale_selected(factor:float)->void:
	var index:=_selected_index()
	if index<0 or busy:return
	var old_w:=float(village.layout.objects[index].width)
	var new_w:=clampf(old_w*factor,PROP_MIN_WIDTH,PROP_MAX_WIDTH)
	if is_equal_approx(new_w,old_w):_set_status("Icon đã đạt giới hạn kích thước %d–%d"%[int(PROP_MIN_WIDTH),int(PROP_MAX_WIDTH)]);return
	_record_layout_action(func():
		var object:Dictionary=village.layout.objects[index]
		if object.has("height"):object.height=float(object.height)*new_w/old_w
		object.width=new_w
		_rebuild_icon(object))
	_set_status("Cỡ icon: %d"%roundi(new_w))

func _delete_selected()->void:
	var index:=_selected_index()
	if index<0 or busy:return
	_record_layout_action(func():
		_free_icon_nodes(village.layout.objects[index])
		village.layout.objects.remove_at(index))
	selected_instance="";moving_index=-1
	village.refresh_waterwheel_contacts();_set_status("Đã xóa icon");_update_caption()

func _deselect()->void:
	selected_instance="";moving_index=-1;selected_effect_instance="";moving_effect=-1;_update_caption()

func _scale_selected_effect(factor:float)->void:
	var index:=_selected_effect_index()
	if index<0 or busy:return
	var old_w:=float(village.layout.effects[index].width)
	var new_w:=clampf(old_w*factor,EFFECT_MIN_WIDTH,EFFECT_MAX_WIDTH)
	if is_equal_approx(new_w,old_w):_set_status("Eff đã đạt giới hạn kích thước %d–%d"%[int(EFFECT_MIN_WIDTH),int(EFFECT_MAX_WIDTH)]);return
	_set_effect_value("width",new_w)
	_set_status("Cỡ eff: %d"%roundi(new_w))

func _stretch_selected_effect(factor:float)->void:
	var index:=_selected_effect_index()
	if index<0 or busy:return
	var old_len:=float(village.layout.effects[index].get("length",1.0))
	var new_len:=clampf(old_len*factor,Effects.MIN_LENGTH,Effects.MAX_LENGTH)
	if is_equal_approx(new_len,old_len):_set_status("Eff đã đạt giới hạn độ dài %.2f×–%.1f×"%[Effects.MIN_LENGTH,Effects.MAX_LENGTH]);return
	_set_effect_value("length",new_len)
	_set_status("Độ dài eff: %.2f×"%new_len)

func _delete_selected_effect()->void:
	var index:=_selected_effect_index()
	if index<0 or busy:return
	_record_layout_action(func():
		var node:=_effect_node(index)
		if node:village.layers.Effects.remove_child(node);node.queue_free()
		village.layout.effects.remove_at(index))
	selected_effect_instance="";moving_effect=-1;effect_handle_mode="";effect_handle_base={};_set_status("Đã xóa eff");_update_caption()

## Floating bar / keyboard entry points: act on the selection of the active tab.
func _scale_selection(factor:float)->void:
	if current_category=="effect":_scale_selected_effect(factor)
	else:_scale_selected(factor)

func _stretch_selection(factor:float)->void:
	if current_category=="effect":_stretch_selected_effect(factor)

func _delete_selection()->void:
	if current_category=="effect":_delete_selected_effect()
	else:_delete_selected()

func _connection(a:Vector2,la:int,b:Vector2,lb:int)->void:
	if a.distance_to(b)<16:return
	if brush.mode=="bridge":
		if la!=lb:_set_status("Cầu cần hai đầu cùng tầng");return
		var spec:={"instance":"bridge-%d"%Time.get_ticks_usec(),"style":bridge_style,"start":[a.x,a.y],"end":[b.x,b.y],"width":maxf(96,brush.radius*3.4),"floor":la,"bank_overlap":16}
		village.layout.bridges.append(spec);_layout_dirty=true
		village.layers.Bridges.add_child(BridgeFactory.create(spec,village.catalog,village.terrain.scale.y,village.decoration_collision))
	else:
		if la==lb:_set_status("Cầu thang cần hai tầng khác nhau");return
		if la>lb:var p:=a;a=b;b=p;var l:=la;la=lb;lb=l
		var spec:={"instance":"stairs-%d"%Time.get_ticks_usec(),"asset":"stairs:%d"%stair_style,"start":[a.x,a.y],"end":[b.x,b.y],"width":maxf(84,brush.radius*3.0),"from_floor":la,"to_floor":lb}
		village.layout.stairs.append(spec);_layout_dirty=true
		village._stair(spec)
	core.model.stroke_changed=true;core.model.revision+=1

func _reanchor(dirty_rect:Rect2i=Rect2i())->void:
	var has_filter:=dirty_rect.has_area()
	var filter_r:=Rect2(dirty_rect).grow(16.0) if has_filter else Rect2()
	var any_floor_changed:=false
	for spec in village.layout.get("effects",[]):
		var pt:=Vector2(spec.point[0],spec.point[1])
		if has_filter and not filter_r.has_point(pt):continue
		if absf(float(spec.get("elevation",0.0)))>0.01:continue
		var floor_level:int=core.model.floor_at(pt)
		if floor_level<0 or int(spec.floor)==floor_level:continue
		spec.floor=floor_level;any_floor_changed=true
		var node:Node3D=village.layers.Effects.get_node_or_null(str(spec.instance))
		if node:Effects.position(node,spec,village.terrain.scale.y)
	for object in village.layout.objects:
		var pt:=Vector2(object.point[0],object.point[1])
		if has_filter and not filter_r.has_point(pt):continue
		var floor_level:int=core.model.floor_at(pt)
		if floor_level<0 or int(object.floor)==floor_level:continue
		object.floor=floor_level;any_floor_changed=true;var sprite=village.layers[object.layer].get_node_or_null(str(object.instance))
		if sprite:sprite.position=Vector3(pt.x,floor_level*36*village.terrain.scale.y+float(object.get("elevation",1.1 if object.asset=="icon:22" else .3)),pt.y)
	if any_floor_changed:_layout_dirty=true
	village.refresh_waterwheel_contacts()

func _undo()->void:
	if drawing or busy:return
	if _bank_drag_active:_bank_drag_ended(true)
	if core.model.undo():
		if core.model.data.has("_layout"):
			var target_layout:Dictionary=core.model.data._layout
			if _layout_dirty or not is_same(target_layout,_layout_snapshot):
				_layout_snapshot=target_layout
				_layout_dirty=false
				village.layout=_layout_snapshot.duplicate(true)
				_apply_water_layout_settings()
				_refresh_objects()
		core.full_rebuild();_set_status("Hoàn tác");_update_caption()

func _redo()->void:
	if drawing or busy:return
	if _bank_drag_active:_bank_drag_ended(true)
	if core.model.redo():
		if core.model.data.has("_layout"):
			var target_layout:Dictionary=core.model.data._layout
			if _layout_dirty or not is_same(target_layout,_layout_snapshot):
				_layout_snapshot=target_layout
				_layout_dirty=false
				village.layout=_layout_snapshot.duplicate(true)
				_apply_water_layout_settings()
				_refresh_objects()
		core.full_rebuild();_set_status("Làm lại");_update_caption()

func _clear()->void:
	if _bank_drag_active:_bank_drag_ended(true)
	var old:Dictionary=core.model.data.duplicate(false);old["_layout"]=_get_layout_snapshot()
	var w:int=core.model.width;var h:int=core.model.height;var past:Array[Dictionary]=core.model.past.duplicate()
	core.model.new_map(w,h);core.model.past=past;core.model.stroke_base=old;core.model.stroke_changed=true
	selected_instance="";selected_effect_instance="";village.layout.effects=[];village.layout.objects=[];village.layout.bridges=[];village.layout.stairs=[];village.layout["title"]="Map mới";village.layout["name"]=""
	village.layout.erase("bank_relief");village.layout.erase("water_detail")
	_apply_water_layout_settings()
	_layout_dirty=true;core.model.data["_layout"]=_get_layout_snapshot();core.model.end_stroke();_refresh_objects();core.instant_clear();current_file="";update_map_name_display();_update_caption();_set_status("Đã xóa sạch map (toàn bộ cỏ phẳng)")

func _new_map()->void:confirmation.popup_centered()

func _file(action:String)->void:
	if busy:return
	if drawing:_end(last_screen)
	if OS.get_name()=="Android":_phone_file(action);return
	var dlg:=_ensure_file_dialog()
	dialog_action=action;dlg.file_mode=FileDialog.FILE_MODE_OPEN_FILE if action=="open" else FileDialog.FILE_MODE_SAVE_FILE
	dlg.filters=PackedStringArray(["*.atlasmap ; Map chỉnh sửa Godot"]) if action!="export" else PackedStringArray(["*.zip ; Gói terrain Godot"])
	dlg.current_file="map.atlasmap" if action!="export" else "terrain.zip";dlg.popup_centered_ratio(.8)

func _phone_file(action:String)->void:
	dialog_action=action
	if action=="open":
		var entries:=[]
		for filename in DirAccess.get_files_at("user://maps"):
			if filename.ends_with(".atlasmap"):entries.append({"title":filename.get_basename(),"action":_file_selected.bind("user://maps/"+filename)})
		if android_files:entries.append({"title":"Nhập từ điện thoại","action":func():android_files.openDocument()})
		if entries.is_empty():_set_status("Chưa có map đã lưu");return
		_popup_grid("Map đã lưu · chọn để mở",entries);return
	phone_dialog=ConfirmationDialog.new();phone_dialog.theme=popup.theme;phone_dialog.title="Lưu map" if action=="save" else "Xuất map cho Godot";add_child(phone_dialog)
	phone_name=LineEdit.new();phone_name.text=current_file.get_file().get_basename() if not current_file.is_empty() else "map";phone_name.placeholder_text="Tên map";phone_name.custom_minimum_size=Vector2(minf(260*ui_scale,get_viewport().get_visible_rect().size.x-64),44*ui_scale);phone_dialog.add_child(phone_name)
	phone_dialog.confirmed.connect(_phone_save_confirmed);phone_name.text_submitted.connect(func(_text):phone_dialog.hide();_phone_save_confirmed())
	phone_dialog.popup_centered();phone_name.grab_focus()

func _phone_save_confirmed()->void:
	if busy:return
	var name:String=phone_name.text.strip_edges().validate_filename()
	if name.is_empty():_set_status("Hãy nhập tên map");return
	busy=true
	if dialog_action=="save":
		var path:="user://maps/"+name+".atlasmap";var result:=save_editable(path);busy=false
		if result!=OK:_set_status("Không lưu được map");return
		_set_status("Đã lưu "+name);_update_caption()
		if android_files:android_files.saveDocument(ProjectSettings.globalize_path(path),name+".atlasmap","application/octet-stream")
	else:
		var result:Error=await export_mobile_bundle("user://maps/"+name+"-game.zip");busy=false
		if result!=OK:_set_status("Không xuất được map");return
		_set_status("Đã tạo gói map "+name)
		if android_files:android_files.saveDocument(ProjectSettings.globalize_path("user://maps/"+name+"-game.zip"),name+"-game.zip","application/zip")

func _document_result(action:String,path:String,success:bool,message:String)->void:
	if action=="cancel":return
	if not success:_set_status(message);return
	if action=="open":dialog_action="open";_file_selected(path)
	else:_set_status("Đã xuất tệp đến nơi bạn chọn")

func _notification(what:int)->void:
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if drawing:_end(last_screen,true)
		if _bank_drag_active:_bank_drag_ended(true)
		panning=false;touches.clear()
	elif what==NOTIFICATION_APPLICATION_PAUSED and is_instance_valid(core) and not busy:
		if drawing:_end(last_screen)
		if _bank_drag_active:_bank_drag_ended(true)
		panning=false;touches.clear()
		if core.dirty:
			var previous_file:=current_file
			save_editable("user://maps/_autosave.atlasmap");current_file=previous_file;core.dirty=true

func export_mobile_bundle(path:String)->Error:
	var folder:="user://export_stage";DirAccess.make_dir_recursive_absolute(folder)
	var result:Error=await export_game(folder+"/terrain.zip")
	if result!=OK:return result
	var zip:=ZIPPacker.new();result=zip.open(path)
	if result!=OK:return result
	var files:=_folder_files(folder)
	for filename in files:
		zip.start_file(filename.trim_prefix(folder+"/"));zip.write_file(FileAccess.get_file_as_bytes(filename));zip.close_file()
	for filename in _folder_files("res://addons/terrain_atlas"):
		if filename.ends_with(".gd") or filename.ends_with(".gdshader"):
			zip.start_file(filename.trim_prefix("res://"));zip.write_file(FileAccess.get_file_as_bytes(filename));zip.close_file()
	zip.start_file("project.godot");zip.write_file('config_version=5\n[application]\nconfig/name="Atlas Export"\nrun/main_scene="res://map.tscn"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n'.to_utf8_buffer());zip.close_file()
	zip.start_file("map.tscn");zip.write_file('[gd_scene load_steps=3 format=3]\n[ext_resource type="Script" path="res://addons/terrain_atlas/village.gd" id="1"]\n[ext_resource type="Script" path="res://preview.gd" id="2"]\n[node name="Map" type="Node3D"]\nscript=ExtResource("2")\n[node name="Village" type="Node3D" parent="."]\nscript=ExtResource("1")\nlayout_path="res://terrain-layout.json"\n'.to_utf8_buffer());zip.close_file()
	zip.start_file("preview.gd")
	var preview:='extends Node3D\nfunc _ready():\n\tvar camera=Camera3D.new()\n\tcamera.projection=Camera3D.PROJECTION_ORTHOGONAL\n\tcamera.far=8000\n\tcamera.size=%f\n\tadd_child(camera)\n\tcamera.position=Vector3(%f,2100,%f)\n\tcamera.look_at(Vector3(%f,0,%f))\n\tcamera.current=true\n'%[maxf(core.model.height*1.2,core.model.width*.8),core.model.width*.5,core.model.height*.5+1134,core.model.width*.5,core.model.height*.5]
	zip.write_file(preview.to_utf8_buffer());zip.close_file();zip.close()
	return OK

func _folder_files(folder:String)->Array[String]:
	var files:Array[String]=[]
	for filename in DirAccess.get_files_at(folder):files.append(folder+"/"+filename)
	for dirname in DirAccess.get_directories_at(folder):files.append_array(_folder_files(folder+"/"+dirname))
	return files

func _file_selected(path:String)->void:
	busy=true;_set_status("Đang xử lý tệp…")
	if dialog_action=="open":
		var value=JSON.parse_string(FileAccess.get_file_as_string(path))
		var validate=Model.new()
		if not value is Dictionary or value.get("format")!="terrain-atlas-editor" or not validate.import_native(value.get("model",{})) or not value.get("layout") is Dictionary:
			_set_status("Tệp map không hợp lệ; map hiện tại được giữ");busy=false;return
		if value.layout.has("effects"):
			value.layout["effects"]=Effects.migrate_legacy_list(value.layout["effects"])
		var error:String=village._validate_layout(value.layout,village.catalog)
		if not error.is_empty():_set_status(error);busy=false;return
		await core.flush()
		var bundle:String=str(value.get("base_bundle",village.terrain.bundle_path))
		if not bundle.begins_with("res://") and not bundle.begins_with("user://") and not bundle.is_absolute_path():bundle=path.get_base_dir().path_join(bundle).simplify_path()
		if not core.initialize(village.terrain,bundle,value.model):_set_status("Không mở được atlas nguồn");busy=false;return
		_bank_drag_active=false;_bank_drag_base={}
		village.layout=value.layout
		_apply_water_layout_settings()
		_layout_dirty=true;core.model.data["_layout"]=_get_layout_snapshot()
		_refresh_objects();current_file=path;_fit();core.dirty=false;update_map_name_display();_set_status("Đã mở map để vẽ tiếp")
	elif dialog_action=="save":
		var result:=save_editable(path)
		_set_status("Đã lưu map chỉnh sửa" if result==OK else "Không lưu được tệp: %d"%result)
	else:
		var result:Error=await export_game(path)
		_set_status("Đã xuất ZIP và layout" if result==OK else "Xuất thất bại: %d"%result)
	busy=false;_update_caption()

func save_editable(path:String)->Error:
	var content:={"format":"terrain-atlas-editor","version":1,"base_bundle":core.base_bundle,"base_layout":base_layout,"model":core.model.native_json(),"layout":village.layout.duplicate(true)}
	var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null:return FileAccess.get_open_error()
	file.store_string(JSON.stringify(content,"",true,true));file.flush();file.close();var error:=DirAccess.rename_absolute(path+".tmp",path)
	if error==OK:core.dirty=false;current_file=path
	return error

func export_game(path:String)->Error:
	var error:Error=await core.save_bundle(path)
	if error!=OK:return error
	var layout:Dictionary=village.layout.duplicate(true);layout.terrain=path.get_file();layout.catalog="assets/catalog.json"
	var file:=FileAccess.open(path.get_basename()+"-layout.json",FileAccess.WRITE)
	if file==null:return FileAccess.get_open_error()
	file.store_string(JSON.stringify(layout,"",true,true));file.close()
	# Export the same reusable catalog next to the map; the complete reusable game art library is copied.
	var folder:=path.get_base_dir();DirAccess.make_dir_recursive_absolute(folder.path_join("assets"))
	var catalog:Dictionary=village.catalog.duplicate(true)
	var art_files:={"assets/catalog.json":true}
	if FileAccess.file_exists("res://assets/terrain/terrain_catalog.json"):art_files["assets/terrain/terrain_catalog.json"]=true
	for eff_sheet in ["assets/effects/waterfall_sheet.png","assets/effects/wave_ripple_sheet.png","assets/effects/rock_splash_sheet.png","assets/effects/seafoam_erosion_tile.png"]:
		art_files[eff_sheet]=true
	for category in ["icon","bridge","stairs"]:
		for entry in catalog[category]:
			art_files[entry.file]=true
			if entry.get("animation",{}).has("file"):art_files[entry.animation.file]=true;art_files["assets/animation/metadata.json"]=true
			if entry.has("parts"):
				for key in entry.parts:art_files[entry.parts[key]]=true
	for name in art_files:
		var target_file:String=folder.path_join(name);DirAccess.make_dir_recursive_absolute(target_file.get_base_dir())
		var output:=FileAccess.open(target_file,FileAccess.WRITE)
		if output==null:return FileAccess.get_open_error()
		output.store_buffer(ResourceBytes.read("res://"+name));output.close()
	return OK

func _load_layout(path:String)->void:
	if busy:return
	_bank_drag_active=false;_bank_drag_base={}
	busy=true;await core.flush();base_layout=path;village.layout_path=path
	await get_tree().process_frame;await get_tree().process_frame
	if not village.layout.has("title") or str(village.layout.title).strip_edges().is_empty():
		village.layout["title"]="Làng đồng cỏ 1";village.layout["name"]="0"
	_apply_water_layout_settings()
	core.initialize(village.terrain,village.terrain.bundle_path);_layout_dirty=true;core.model.data["_layout"]=_get_layout_snapshot();village.refresh_waterwheel_contacts();_sync_water_ripple_gain();current_file="";_fit();core.dirty=false;busy=false;update_map_name_display();_update_caption();_set_status("Map mẫu đã mở để chỉnh sửa")

func _capture()->void:
	await core.flush()
	for i in range(5):await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://verification/godot-map-editor.png")
	get_tree().quit()

@tool
extends EditorPlugin

var editor_button:Button

func _enter_tree() -> void:
	add_custom_type("AtlasTerrain", "Node3D", preload("terrain.gd"), get_editor_interface().get_base_control().get_theme_icon("MeshInstance3D", "EditorIcons"))

	add_custom_type("AtlasVillage", "Node3D", preload("village.gd"), get_editor_interface().get_base_control().get_theme_icon("Node3D", "EditorIcons"))

	add_custom_type("AtlasMapEditor", "Node3D", preload("editor/map_editor.gd"), get_editor_interface().get_base_control().get_theme_icon("Edit", "EditorIcons"))
	editor_button=Button.new()
	editor_button.text="Vẽ map"
	editor_button.tooltip_text="Mở bộ chỉnh sửa map Godot: cỏ, đất, nước, vách và trang trí"
	editor_button.pressed.connect(func():get_editor_interface().play_custom_scene("res://demo/map_editor.tscn"))
	add_control_to_container(EditorPlugin.CONTAINER_TOOLBAR,editor_button)

func _exit_tree() -> void:
	if is_instance_valid(editor_button):
		remove_control_from_container(EditorPlugin.CONTAINER_TOOLBAR,editor_button);editor_button.queue_free()
	remove_custom_type("AtlasMapEditor")
	remove_custom_type("AtlasTerrain")
	remove_custom_type("AtlasVillage")

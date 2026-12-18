extends SceneTree
const Village = preload("res://addons/terrain_atlas/village.gd")
var passed := 0
var failed := 0
func _initialize() -> void: call_deferred("run")
func snapshot() -> Image:
	for i in range(4): await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
func run() -> void:
	root.size = Vector2i(1440,900); root.transparent_bg = true
	var map := Village.new(); map.layout_path = "res://maps/tropical_village/layout.json"; root.add_child(map)
	var camera := Camera3D.new(); camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 850; camera.near = .1; camera.far = 5000
	root.add_child(camera); var target := Vector3(640,35,360)
	camera.position = target+Vector3(0,2100,700); camera.look_at(target)
	map.animations_playing=false;map.set_animation_time(0);map.terrain.animate_water = false; map.set_water_visible(false)
	for key in map.layers: map.set_layer_visible(key,key=="Trees")
	var trees := []
	for node in map.layers.Trees.get_children():
		if node is Sprite3D:
			node.visible = false
			if node.get_meta("asset_id")==25:trees.append(node)
	var records := []
	var index := 0
	var occlusion_kept := false
	for tree in trees:
		index += 1; tree.visible = true; map.set_terrain_visible(false)
		var isolated := await snapshot()
		map.set_terrain_visible(true); var composite := await snapshot()
		var leaf_pixels := 0; var visible_leaves := 0
		for y in range(isolated.get_height()):
			for x in range(isolated.get_width()):
				var a := isolated.get_pixel(x,y)
				if a.a<.9 or a.g<a.r*1.15 or a.g<a.b*1.3:continue
				leaf_pixels += 1
				var b := composite.get_pixel(x,y)
				if maxf(maxf(absf(a.r-b.r),absf(a.g-b.g)),absf(a.b-b.b))<.09:visible_leaves += 1
		var ratio := float(visible_leaves)/maxi(1,leaf_pixels)
		var ok := leaf_pixels>1000 and ratio>.98
		if ok:passed += 1
		else:failed += 1; push_error("Banyan %d canopy hidden: %.3f"%[index,ratio])
		records.append({"tree":tree.name,"canopyPixels":leaf_pixels,"visibleRatio":ratio,"passed":ok})
		composite.save_png("res://verification/banyan-%d-with-cliff.png"%index)
		isolated.save_png("res://verification/banyan-%d-isolated.png"%index)
		if index==1:
			# A taller wall genuinely in front must still hide the tree. This catches
			# fixes that disable depth testing or place all decorations on top.
			var blocker := MeshInstance3D.new(); var box := BoxMesh.new()
			box.size = Vector3(300,750,8); blocker.mesh = box
			blocker.position = Vector3(tree.position.x,375,tree.position.z+35)
			var material := StandardMaterial3D.new(); material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.albedo_color = Color(.7,.12,.15); blocker.material_override = material; root.add_child(blocker)
			var blocked := await snapshot()
			var surviving := 0
			for y in range(isolated.get_height()):
				for x in range(isolated.get_width()):
					var a := isolated.get_pixel(x,y)
					if a.a<.9 or a.g<a.r*1.15 or a.g<a.b*1.3:continue
					var b := blocked.get_pixel(x,y)
					if maxf(maxf(absf(a.r-b.r),absf(a.g-b.g)),absf(a.b-b.b))<.09:surviving += 1
			occlusion_kept = float(surviving)/leaf_pixels<.05
			if occlusion_kept:passed += 1
			else:failed += 1; push_error("Foreground wall depth lost")
			blocked.save_png("res://verification/banyan-foreground-depth.png")
			blocker.queue_free(); await process_frame
		tree.visible = false
	var report := {"passed":passed,"failed":failed,"actualGPU":true,"canopies":records,"foregroundDepthKept":occlusion_kept}
	FileAccess.open("res://verification/sprite-occlusion-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
	print(JSON.stringify(report));quit(1 if failed else 0)

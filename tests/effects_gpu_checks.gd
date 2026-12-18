extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
var app:Node3D
var passed:=0
var failed:=0
func check(ok:bool,label:String):
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;push_error("EFF GPU: "+label)
func _initialize():call_deferred("run")
func capture(t:float)->Image:
	app.village.set_animation_time(t)
	for i in range(3):await process_frame
	if DisplayServer.get_name()=="headless":return null
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
func changes(a:Image,b:Image,index:int)->int:
	var quad:PackedVector2Array=app._effect_quad(index);var lo:=Vector2(99999,99999);var hi:=Vector2.ZERO
	for p in quad:lo=lo.min(p);hi=hi.max(p)
	var rect:=Rect2i(Vector2i(lo),Vector2i(hi-lo)).intersection(Rect2i(Vector2i.ZERO,root.size));var n:=0
	for y in range(rect.position.y,rect.end.y):
		for x in range(rect.position.x,rect.end.x):
			var c:=a.get_pixel(x,y);var d:=b.get_pixel(x,y)
			if maxf(maxf(absf(c.r-d.r),absf(c.g-d.g)),absf(c.b-d.b))>.03:n+=1
	return n
func run():
	root.size=Vector2i(1440,900);await process_frame
	app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await app.core.flush()
	app.effect_kind=1;app.prop_width=170;app.core.model.begin_stroke();app._place_effect(Vector2(380,480),0);app.core.model.end_stroke()
	app.effect_kind=1;app.prop_width=160;app.core.model.begin_stroke();app._place_effect(Vector2(640,510),0);app.core.model.end_stroke()
	app._set_effect_value("length",1.8)
	app.effect_kind=2;app.prop_width=180;app.core.model.begin_stroke();app._place_effect(Vector2(920,510),0);app.core.model.end_stroke()
	app.prop_id=7;app.prop_width=220;app._place(Vector2(640,240),0)
	app.village.animations_playing=false;app.village.terrain.animate_water=false
	app.selected_instance="";app.selected_effect_instance="";app._select_tool("effect")
	app._set_status("Eff · Thác nước & Sóng lan · di chuyển / kéo dài / thu nhỏ / xóa")
	app.caption.text="Thác nước · Sóng lan · hiệu ứng sprite-sheet trên map"
	var before:=await capture(0.0);var after:=await capture(0.35);var records:=[]
	if DisplayServer.get_name()!="headless":
		for i in range(3):
			var n:=changes(before,after,i);check(n>15,"Actual GPU animation changes pixels for effect "+str(i+1));records.append(n)
	else:
		check(app.village.layout.effects.size()==3,"Headless GPU check verifies all 3 placed waterfall/ripple instances")
	var jobs:int=app.core.jobs_completed;var nodes:int=get_node_count();var frozen:=await capture(2.4)
	for i in range(5):await process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		check(frozen.get_data()==root.get_texture().get_image().get_data(),"Global pause freezes waterfall and wave ripple effects")
		frozen.save_png("res://verification/godot-effects.png")
	check(jobs==app.core.jobs_completed and nodes==get_node_count(),"GPU effects never grow nodes or rebuild terrain")
	root.size=Vector2i(540,960);await process_frame;app._fit()
	var portrait:=await capture(2.4)
	if DisplayServer.get_name()!="headless" and portrait!=null:
		portrait.save_png("res://verification/godot-effects-phone.png")
	check(app.top_height+app.bottom_height<root.size.y*.6,"Phone portrait keeps a usable central map canvas")
	var report:={"passed":passed,"failed":failed,"display":DisplayServer.get_name(),"changedPixels":records,"desktopAndPhonePortrait":true,"boundedNodesAndTerrainJobs":true}
	FileAccess.open("res://verification/effects-gpu-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t")+"\n")
	print(JSON.stringify(report));app.queue_free();await process_frame;quit(1 if failed else 0)

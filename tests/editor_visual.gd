extends SceneTree
const Editor=preload("res://addons/terrain_atlas/editor/map_editor.gd")
func _initialize():call_deferred("run")
func run():
 var app=Editor.new();root.add_child(app);await process_frame;await app.core.flush()
 app._clear();await app.core.flush()
 app.brush.radius=26
 app.brush.mode="soil";app.brush.land=0
 stroke(app,Vector2(40,390),Vector2(430,390))
 stroke(app,Vector2(430,390),Vector2(630,540))
 stroke(app,Vector2(630,540),Vector2(1230,540))
 app.brush.mode="water";app.brush.water=3;app.brush.radius=35
 stroke(app,Vector2(650,20),Vector2(590,710))
 app.brush.mode="cliff";app.brush.radius=80;app.brush.level=2;app.brush.wall=3;app.brush.top=29
 stroke(app,Vector2(850,220),Vector2(1130,220))
 app.brush.top=4;app.brush.wall=2;app.brush.square=true;app.brush.radius=56;app.brush.level=1
 stroke(app,Vector2(130,190),Vector2(390,190))
 app.brush.mode="grass";app.brush.grass=6;app.brush.square=false;app.brush.radius=44
 stroke(app,Vector2(170,540),Vector2(380,580))
 app.brush.mode="blend";app.brush.land=7;app.brush.radius=70;app.brush.strength=.7
 stroke(app,Vector2(830,590),Vector2(1140,610))
 app.core.model.begin_stroke();app.prop_id=25;app.prop_width=110;app._place(Vector2(260,305),0)
 app.prop_id=29;app._place(Vector2(340,460),0)
 app.brush.mode="bridge";app._connection(Vector2(540,515),0,Vector2(650,515),0)
 app.core.model.data["_layout"]=app.village.layout.duplicate(true);app.core.model.end_stroke()
 await app.core.flush()
 app._select_tool("grass");app.brush.grass=6;app._update_caption()
 app._set_status("Map mới · Vẽ trực tiếp bằng GDScript")
 for tick in range(5):await process_frame
 await RenderingServer.frame_post_draw
 get_root().get_texture().get_image().save_png("res://verification/godot-editor-painted.png")
 print("Painted map from blank raster; worker %0.1f ms, %d chunks"%[app.core.last_job_ms,app.core.last_changed_chunks]);quit()
func stroke(app:Node,a:Vector2,b:Vector2):
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(a,b,app.brush,0));app.core.model.end_stroke()

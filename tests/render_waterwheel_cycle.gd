extends "res://tests/waterwheel_gpu_checks.gd"
## Native preview only. Reuses the GPU test capture path without repeating checks.
func run():
 root.size=Vector2i(1440,900);await process_frame
 app=Editor.new();root.add_child(app);await process_frame;await app.core.flush();app._clear();await app.core.flush()
 var brush:Dictionary=app.brush.duplicate();brush.mode="water";brush.water=3;brush.radius=85
 app.core.model.begin_stroke();app.core.request(app.core.model.paint_segment(Vector2(490,570),Vector2(810,570),brush,0));app.core.model.end_stroke();await app.core.flush()
 for item in [[32,Vector2(620,570),360],[32,Vector2(945,570),300],[7,Vector2(300,570),240]]:
  app.prop_id=item[0];app.prop_width=item[2];app.core.model.begin_stroke();app._place(item[1],0);app.core.model.end_stroke()
 app.village.animations_playing=false;app.village.terrain.animate_water=false
 app.zoom=720;app.target=Vector3(740,35,555);app._update_camera()
 app.selected_instance="";app._select_tool("prop")
 app._set_status("Guồng nước · qua đỉnh → rót ở chân → rơi tới nền thật")
 app.caption.text="Trái: rơi xuống hồ · Phải: rơi xuống đất · nước không dừng giữa không trung"
 var pour_clock:float=(Water.RELEASE-PI*.5)*18/TAU+.7
 var poster:=await capture(pour_clock,true,true);poster.save_png("res://verification/godot-waterwheel.png")
 DirAccess.make_dir_recursive_absolute("res://verification/waterwheel-frames")
 for f in range(216):
  var frame:=await capture(f/12.0,true,true)
  frame.save_png("res://verification/waterwheel-frames/%03d.png"%f)
 print("Native waterwheel preview: 216 frames, one 18-second revolution, water and ground receiving surfaces")
 app.queue_free();await process_frame;quit()

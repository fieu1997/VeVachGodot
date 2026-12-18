extends SceneTree
func _initialize():
 copy_folder("res://assets")
 quit()
func copy_folder(folder:String):
 if folder.ends_with("/preview"):return
 for name in DirAccess.get_files_at(folder):
  if not name.ends_with(".png"):continue
  var source:=folder+"/"+name;var target:="res://android_raw/"+source.trim_prefix("res://")+".bytes"
  DirAccess.make_dir_recursive_absolute(target.get_base_dir())
  var file:=FileAccess.open(target,FileAccess.WRITE);file.store_buffer(FileAccess.get_file_as_bytes(source));file.close()
 for name in DirAccess.get_directories_at(folder):
  if name=="preview":continue
  copy_folder(folder+"/"+name)

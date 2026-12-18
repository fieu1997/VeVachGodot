extends RefCounted
## Resolve only named shared PNGs next to data/<map>/terrain.zip.
static func read_image(bundle:String,manifest:Dictionary,name:String)->PackedByteArray:
 var value=manifest.get("external_images",{}).get(name,"")
 if not value is String or not value.begins_with("../../image/"):return PackedByteArray()
 var filename:String=value.trim_prefix("../../image/")
 if filename.is_empty() or filename!=filename.validate_filename() or not filename.ends_with(".png"):return PackedByteArray()
 var path:=bundle.get_base_dir().path_join(value).simplify_path()
 if not FileAccess.file_exists(path):return PackedByteArray()
 var file:=FileAccess.open(path,FileAccess.READ)
 if not file or file.get_length()>32*1024*1024:return PackedByteArray()
 return file.get_buffer(file.get_length())

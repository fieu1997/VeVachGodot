extends RefCounted
## Texture import remaps PNGs in exported packs. Keep originals for picking/export.
static func read(path:String)->PackedByteArray:
 var raw:="res://android_raw/"+path.trim_prefix("res://")+".bytes"
 if FileAccess.file_exists(raw):return FileAccess.get_file_as_bytes(raw)
 return FileAccess.get_file_as_bytes(path)

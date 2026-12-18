extends RefCounted
## One immutable, shared lookup. No texture rebuilds during strokes or animation.
const Data=preload("bank_relief_data.gd")
static var _image:Image
static var _texture:ImageTexture
static func image()->Image:
 if _image==null:
  _image=Image.new();_image.load_png_from_buffer(Marshalls.base64_to_raw(Data.PNG_BASE64))
 return _image
static func texture()->ImageTexture:
 if _texture==null:_texture=ImageTexture.create_from_image(image())
 return _texture
static func preview(atlas:Image,mask:int)->Image:
 var source:=atlas.get_region(Rect2i((mask%8)*96,(mask/8)*96,96,96));var result:=source.duplicate()
 var lookup:=image()
 for y in range(96):
  for x in range(96):
   var original:=source.get_pixel(x,y);var uv:=lookup.get_pixel((mask%8)*96+x,(mask/8)*96+y)
   var p:=Vector2(uv.r,uv.g)*95.;var i:=Vector2i(p);var f:=p-Vector2(i)
   var changed:=source.get_pixel(i.x,i.y).lerp(source.get_pixel(mini(i.x+1,95),i.y),f.x).lerp(source.get_pixel(i.x,mini(i.y+1,95)).lerp(source.get_pixel(mini(i.x+1,95),mini(i.y+1,95)),f.x),f.y)
   var c:=original.lerp(changed,minf(1.,changed.a/maxf(original.a,.001)));c.a=original.a
   c=c*Color(1.,1.,1.,1.).lerp(Color(uv.b,uv.b,uv.b,1.),preload("water_banks.gd").bank_fraction(c))
   result.set_pixel(x,y,c)
 return result

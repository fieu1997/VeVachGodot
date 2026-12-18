extends RefCounted
## Shared shader materials animate the render only; object anchors/colliders stay fixed.
const SHADER=preload("shaders/animated_prop.gdshader")
const WheelWater=preload("waterwheel_water.gd")
const MECHANISMS={
 "windmill":{"body_rect":Vector4(0,0,627,627),"rotor_rect":Vector4(627,0,627,627),"canvas":Vector2(627,815),"body_offset":Vector2(0,180),"pivot":Vector2(336,380),"rotor_pivot":Vector2(315,328),"plane":Vector4(1,0,0,1),"anchor":Vector2(.5,.934),"period":12.0},
 "waterwheel":{"body_rect":Vector4(0,627,627,627),"rotor_rect":Vector4(627,627,627,627),"canvas":Vector2(627,704),"body_offset":Vector2(0,120),"pivot":WheelWater.PIVOT,"rotor_pivot":Vector2(318,294),"plane":WheelWater.PLANE,"anchor":Vector2(.5,.908),"period":18.0}
}
const KINDS={"foliage":1,"lotus":2,"boat":3,"rune":4,"windmill":5,"waterwheel":5}

static func settings(entry:Dictionary,object:Dictionary)->Dictionary:
 var result:Dictionary=entry.get("animation",{}).duplicate(true)
 result.merge(object.get("animation",{}),true)
 result.speed=clampf(float(result.get("speed",1.0)),.25,3)
 result.enabled=bool(result.get("enabled",true))
 return result

static func configure(sprite:Sprite3D,entry:Dictionary,object:Dictionary,texture:Texture2D,materials:Dictionary,parts:Texture2D,clock:float,ground:bool,wet:bool=false)->bool:
 var config:=settings(entry,object);var kind:String=str(entry.get("animation",{}).get("kind",""))
 if not KINDS.has(kind):return false
 var key:String="anim:%s:%d:%s:%.2f"%[kind,int(entry.id),str(config.enabled),float(config.speed)]
 if kind=="waterwheel":key+=":wet:"+str(wet)
 if not materials.has(key):
  var material:=ShaderMaterial.new();material.shader=SHADER
  material.set_shader_parameter("sprite_texture",texture);material.set_shader_parameter("kind",KINDS[kind]);material.set_shader_parameter("ground_projection",ground)
  material.set_shader_parameter("animation_enabled",config.enabled);material.set_shader_parameter("animation_speed",config.speed);material.set_shader_parameter("animation_time",clock)
  material.set_shader_parameter("wheel_water",kind=="waterwheel" and wet)
  material.set_shader_parameter("wheel_volume",kind=="waterwheel")
  material.set_shader_parameter("separate_discharge",kind=="waterwheel")
  material.set_shader_parameter("axial_depth",WheelWater.Volume.DEPTH);material.set_shader_parameter("body_plane",WheelWater.Volume.BODY_PLANE)
  material.set_shader_parameter("body_pivot",WheelWater.Volume.BODY_PIVOT)
  material.set_shader_parameter("bucket_count",WheelWater.COUNT);material.set_shader_parameter("wheel_radius",WheelWater.RADIUS)
  material.set_shader_parameter("pickup_angle",WheelWater.PICKUP);material.set_shader_parameter("full_angle",WheelWater.FULL)
  material.set_shader_parameter("release_angle",WheelWater.RELEASE);material.set_shader_parameter("empty_angle",WheelWater.EMPTY)
  material.set_shader_parameter("water_gravity",WheelWater.GRAVITY);material.set_shader_parameter("water_surface",WheelWater.SURFACE)
  material.set_shader_parameter("pour_mouth",WheelWater.MOUTH);material.set_shader_parameter("pour_velocity",WheelWater.POUR_VELOCITY)
  material.set_shader_parameter("stream_half_width",WheelWater.STREAM_HALF_WIDTH)
  if MECHANISMS.has(kind):
   var m:Dictionary=MECHANISMS[kind]
   material.set_shader_parameter("parts_texture",parts);material.set_shader_parameter("sheet_size",Vector2(parts.get_width(),parts.get_height()))
   for pair in [["canvas_size","canvas"],["body_rect","body_rect"],["rotor_rect","rotor_rect"],["body_offset","body_offset"],["pivot","pivot"],["rotor_pivot","rotor_pivot"],["plane","plane"],["period_seconds","period"]]:material.set_shader_parameter(pair[0],m[pair[1]])
  materials[key]=material
 sprite.material_override=materials[key]
 sprite.set_meta("animation_kind",kind);sprite.set_meta("animation_settings",config)
 sprite.set_meta("wheel_water",kind=="waterwheel" and wet)
 if MECHANISMS.has(kind):
  var m:Dictionary=MECHANISMS[kind];var anchor:Vector2=m.anchor
  sprite.texture=parts;sprite.pixel_size=float(object.width)/parts.get_width()
  sprite.scale.y=m.canvas.y/m.canvas.x
  sprite.offset=Vector2((.5-anchor.x)*parts.get_width(),(anchor.y-.5)*parts.get_height())
  sprite.set_meta("editor_anchor",anchor)
 if kind=="waterwheel":
  var effects:Sprite3D=sprite.get_node_or_null("WaterDischarge")
  if wet:
   var effects_key:=key+":discharge"
   if not materials.has(effects_key):
    var effects_material:ShaderMaterial=materials[key].duplicate()
    effects_material.set_shader_parameter("effects_only",true)
    effects_material.set_shader_parameter("canvas_size",WheelWater.EFFECTS_CANVAS)
    effects_material.render_priority=2
    materials[effects_key]=effects_material
   if not effects:
    effects=Sprite3D.new();effects.name="WaterDischarge";sprite.add_child(effects)
   effects.texture=parts;effects.pixel_size=sprite.pixel_size
   effects.scale.y=WheelWater.EFFECTS_CANVAS.y/MECHANISMS.waterwheel.canvas.y
   effects.offset=Vector2(0,(WheelWater.SURFACE/WheelWater.EFFECTS_CANVAS.y-.5)*parts.get_height())
   effects.material_override=materials[effects_key]
   effects.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  if effects:effects.visible=wet
 return true

static func _sample_alpha(image:Image,local:Vector2,box:Vector4)->float:
 if local.x<0 or local.y<0 or local.x>=box.z or local.y>=box.w:return 0
 return image.get_pixel(clampi(floori(box.x+local.x),0,image.get_width()-1),clampi(floori(box.y+local.y),0,image.get_height()-1)).a

static func alpha_at(sprite:Sprite3D,uv:Vector2,image:Image,clock:float)->float:
 var kind:String=sprite.get_meta("animation_kind","")
 if not MECHANISMS.has(kind):
  return image.get_pixel(clampi(int(uv.x*image.get_width()),0,image.get_width()-1),clampi(int(uv.y*image.get_height()),0,image.get_height()-1)).a
 var m:Dictionary=MECHANISMS[kind];var config:Dictionary=sprite.get_meta("animation_settings",{})
 var p:Vector2=uv*m.canvas;var d:Vector2=p-m.pivot;var plane:Vector4=m.plane;var det:=plane.x*plane.w-plane.y*plane.z
 var u:=Vector2(plane.w*d.x-plane.y*d.y,-plane.z*d.x+plane.x*d.y)/det
 var angle:float=TAU*clock*float(config.get("speed",1.0))/float(m.period) if config.get("enabled",true) else 0.0
 if kind=="waterwheel":return WheelWater.Volume.rigid_alpha(p,angle,image,m.body_rect,m.rotor_rect,m.rotor_pivot)
 var r:Vector2=Vector2(cos(angle)*u.x+sin(angle)*u.y,-sin(angle)*u.x+cos(angle)*u.y)+m.rotor_pivot
 var base:=_sample_alpha(image,p-m.body_offset,m.body_rect);var rotor:=_sample_alpha(image,r,m.rotor_rect)
 return rotor+base*(1-rotor)

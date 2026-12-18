extends RefCounted
## Fixed oblique projection of a circular rotor and its axial extrusion.
const PLANE=Vector4(.67,.035,.10,.94)
const PIVOT=Vector2(284,314)
const DEPTH=Vector2(92,-26)
const BODY_PLANE=Vector4(.88,.05,.12,1.0)
const BODY_PIVOT=Vector2(306,185)
const CANVAS=Vector2(627,704)
const POST_A=Vector2(260,320)
const POST_B=Vector2(254,624)
const BEAM_A=Vector2(46,334)
const BEAM_B=Vector2(284,314)

static func project(v:Vector2)->Vector2:
 return Vector2(PLANE.x*v.x+PLANE.y*v.y,PLANE.z*v.x+PLANE.w*v.y)
static func inverse(v:Vector2,m:Vector4=PLANE)->Vector2:
 var det:=m.x*m.w-m.y*m.z
 return Vector2(m.w*v.x-m.y*v.y,-m.z*v.x+m.x*v.y)/det
static func beam_uv(p:Vector2,a:Vector2,b:Vector2,half_width:float)->Vector2:
 var d:=b-a;var length:=d.length();var axis:=d/length;var q:=p-a
 return Vector2(q.dot(axis)/length,.5+q.dot(Vector2(-axis.y,axis.x))/(2*half_width))
static func in_beam(p:Vector2,a:Vector2,b:Vector2,half_width:float)->bool:
 var uv:=beam_uv(p,a,b,half_width)
 return uv.x>=0 and uv.x<=1 and uv.y>=0 and uv.y<=1
static func front_support(p:Vector2)->bool:
 return in_beam(p,POST_A,POST_B,20) or in_beam(p,BEAM_A,BEAM_B,18) or Rect2(228,622,54,18).has_point(p) or (p-PIVOT).length()<25
static func side_hit(u:Vector2,radius:float)->float:
 var e:=inverse(DEPTH);var a:=e.length_squared();var b:float=-2*u.dot(e);var c:=u.length_squared()-radius*radius
 var disc:=b*b-4*a*c
 if disc<0:return -1
 var root:=sqrt(disc)
 for z in [(-b-root)/(2*a),(-b+root)/(2*a)]:
  if z>=0 and z<=1:return z
 return -1
static func cup_local(u:Vector2,angle:float)->Vector2:
 var step:=TAU/12.0;var theta:=atan2(u.y,u.x)
 var slot:=floorf((theta-angle-PI*.5)/step+.5)
 var radial:=Vector2(cos(PI*.5+slot*step+angle),sin(PI*.5+slot*step+angle))
 var local:=u-radial*245
 return Vector2(local.dot(Vector2(-radial.y,radial.x)),local.dot(radial))
static func rigid_alpha(p:Vector2,angle:float,image:Image,body_rect:Vector4,rotor_rect:Vector4,rotor_pivot:Vector2)->float:
 var front:=front_alpha(p,angle,image,rotor_rect,rotor_pivot)
 if front>.99:return front
 var u:=inverse(p-PIVOT)
 if side_hit(u,248)>=0 or side_hit(u,224)>=0:return 1.0
 var z:=side_hit(u,268)
 if z>=0:
  var at:=u-inverse(DEPTH)*z
  if absf(cup_local(at,angle).x)<=19.6:return 1.0
 var back:=inverse(p-PIVOT-DEPTH);var ca:=cos(angle);var sa:=sin(angle)
 var front_uv:=Vector2(ca*u.x+sa*u.y,-sa*u.x+ca*u.y)+rotor_pivot
 var back_uv:=Vector2(ca*back.x+sa*back.y,-sa*back.x+ca*back.y)+rotor_pivot
 var body_uv:=inverse(p-PIVOT-DEPTH,BODY_PLANE)+BODY_PIVOT
 return maxf(maxf(front,sample(image,back_uv,rotor_rect)),sample(image,body_uv,body_rect))
static func front_alpha(p:Vector2,angle:float,image:Image,rotor_rect:Vector4,rotor_pivot:Vector2)->float:
 if front_support(p):return 1.0
 var u:=inverse(p-PIVOT);var cup:=cup_local(u,angle)
 if absf(cup.x)<=19 and absf(cup.y)<=23:return 1.0
 var ca:=cos(angle);var sa:=sin(angle)
 return sample(image,Vector2(ca*u.x+sa*u.y,-sa*u.x+ca*u.y)+rotor_pivot,rotor_rect)
static func sample(image:Image,p:Vector2,box:Vector4)->float:
 if p.x<0 or p.y<0 or p.x>=box.z or p.y>=box.w:return 0
 return image.get_pixel(clampi(floori(box.x+p.x),0,image.get_width()-1),clampi(floori(box.y+p.y),0,image.get_height()-1)).a

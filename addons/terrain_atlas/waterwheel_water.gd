extends RefCounted
const Volume=preload("waterwheel_volume.gd")
## Small deterministic kinematic model; the shader evaluates water on the GPU.
const COUNT=12
const RADIUS=245.0
const PICKUP=1.13
const FULL=1.73
# Unwrapped angles: retain water past the crest and the 2π seam, then empty
# near the foot on the descending side, before the next pickup at 2π+PICKUP.
const RELEASE=7.00
const EMPTY=7.35
const GRAVITY=520.0
const INTAKE_SURFACE=532.74
const SURFACE=639.232 # foot anchor; only the fallback landing plane
const EFFECTS_CANVAS=Vector2(627,16384)
const MAX_FLIGHT=8.0
const PIVOT=Volume.PIVOT
const PLANE=Volume.PLANE
const MOUTH=Vector2(-8,4)
const POUR_VELOCITY=Vector2(-72,20)
const STREAM_HALF_WIDTH=11.0

static func project(p:Vector2)->Vector2:
 return Vector2(PLANE.x*p.x+PLANE.y*p.y,PLANE.z*p.x+PLANE.w*p.y)

static func fill_at(angle:float)->float:
 var cycle:=PICKUP+fposmod(angle-PICKUP,TAU)
 return smoothstep(PICKUP,FULL,cycle)*(1.0-smoothstep(RELEASE,EMPTY,cycle))

static func bucket(time:float,speed:float,index:int)->Dictionary:
 var omega:=TAU*speed/18.0
 var angle:=fposmod(PI*.5+TAU*index/COUNT+omega*time,TAU)
 var fill:=fill_at(angle)
 return {"angle":angle,"fill":fill,"position":PIVOT+project(Vector2(cos(angle),sin(angle))*RADIUS)}

static func parcel(emission:float,age:float,speed:float)->Dictionary:
 var omega:=TAU*speed/18.0;var angle:=RELEASE+omega*emission
 var radial:=Vector2(cos(angle),sin(angle))*RADIUS
 var velocity:=project(Vector2(-radial.y,radial.x)*omega)+POUR_VELOCITY
 var origin:=PIVOT+project(radial)+MOUTH
 return {"position":origin+velocity*age+Vector2(0,.5*GRAVITY*age*age),"origin":origin,"velocity":velocity+Vector2(0,GRAVITY*age)}

static func flight(emission:float,speed:float,surface:float=SURFACE)->float:
 var initial:=parcel(emission,0,speed);var vy:float=initial.velocity.y
 return maxf(0,(-vy+sqrt(maxf(0,vy*vy+2*GRAVITY*(surface-initial.origin.y))))/GRAVITY)

static func touches_water(water:Variant,nx:int,ny:int,object:Dictionary)->bool:
 var level:=int(object.floor)
 if level<0 or level>4 or nx<=0 or ny<=0 or not (water is Array or water is PackedByteArray):return false
 if water.size()!=(nx+1)*(ny+1)*5:return false
 var center:=Vector2(object.point[0],object.point[1]);var width:=float(object.width)
 for offset in [Vector2.ZERO,Vector2(-.23,0),Vector2(.23,0),Vector2(0,-.14),Vector2(-.23,-.14),Vector2(.23,-.14)]:
  var p:Vector2=(center+offset*width)/16.0
  if p.x<0 or p.y<0 or p.x>=nx or p.y>=ny:continue
  var x:=floori(p.x);var y:=floori(p.y);var f:=p-Vector2(x,y)
  var i:=level*(nx+1)*(ny+1)+y*(nx+1)+x
  var top:=lerpf(1.0 if water[i]>0 else 0.0,1.0 if water[i+1]>0 else 0.0,f.x)
  var bottom:=lerpf(1.0 if water[i+nx+1]>0 else 0.0,1.0 if water[i+nx+2]>0 else 0.0,f.x)
  if lerpf(top,bottom,f.y)>.5:return true
 return false

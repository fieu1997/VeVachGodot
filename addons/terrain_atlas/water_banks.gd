extends RefCounted
## Shore materials are independent from water kind. 255 preserves legacy bank behavior.
## Names may be renamed in assets/terrain/terrain_catalog.json ("bank"); the 12 procedural ids are fixed.
const DEFAULT_NAMES=["Đất gốc","Đất sẫm","Cát vàng","Đá xám","Đá nâu","Gạch xám","Gạch đỏ","Đá rêu","Bãi cát mềm","Đá viên","Gạch nâu","Gạch đỏ nung"]
static var NAMES:Array=_names()
static func _names()->Array:
 var names:=preload("terrain_textures.gd").names("bank")
 if names.size()!=DEFAULT_NAMES.size():return DEFAULT_NAMES.duplicate()
 var out:=[]
 for id in range(DEFAULT_NAMES.size()):out.append(names.get(id,DEFAULT_NAMES[id]))
 return out
const LEGACY=255
static func bank_fraction(c:Color)->float:return smoothstep(.01,.10,c.r-c.b)*smoothstep(-.01,.04,c.r-c.g)
static func water_fraction(c:Color)->float:
 var brightest:=maxf(c.r,maxf(c.g,c.b));var darkest:=minf(c.r,minf(c.g,c.b))
 var foam:=smoothstep(.80,.96,darkest)*(1.-smoothstep(.04,.15,brightest-darkest))
 return (1.-bank_fraction(c))*(1.-foam)
static func is_beach(kind:int,bank:int)->bool:
 return bank==8 or (bank==LEGACY and preload("water_styles.gd").base_kind(kind)==5)
static func rematerial(c:Color,id:int,pixel:Color,p:Vector2)->Color:
 if id==0 or id==LEGACY or id==8:return c
 var shade:=clampf(c.get_luminance()/.52,.28,1.55)
 if id==2:return Color(.85*shade,.71*shade,.43*shade,c.a)
 if id in [1,3,4,7]:
  var b_art:=boulder_swatch(id,p)*lerpf(1.,shade,.55)
  return Color(clampf(b_art.x,0.,1.),clampf(b_art.y,0.,1.),clampf(b_art.z,0.,1.),c.a)
 if id>=9:
  var art:=pattern(id,p,pixel)*shade
  return Color(art.x,art.y,art.z,c.a)
 var rgb:=Vector3(pixel.r,pixel.g,pixel.b)
 if id==5:
  var lum5:=pixel.get_luminance()
  rgb=Vector3(.17,.19,.22).lerp(rgb*1.08,lerpf(.25,1.,smoothstep(.16,.34,lum5)))
 elif id==6:
  var lum6:=pixel.get_luminance()
  rgb=Vector3(.24,.18,.16).lerp(Vector3(.68,.31,.21)*(.56+.88*lum6),smoothstep(.16,.34,lum6))
 rgb*=shade
 return Color(rgb.x,rgb.y,rgb.z,c.a)
static func hash_cell(p:Vector2)->float:return fposmod(sin(p.dot(Vector2(127.1,311.7)))*43758.5453,1.)
static func boulder_swatch(id:int,p:Vector2)->Vector3:
 var wy:=p.y+.18*sin(p.x*.9+.5)
 var tier:=floorf(wy/4.8)
 var fy:=fposmod(wy/4.8,1.)
 var wx:=(p.x+fposmod(tier,2.)*3.1+.22*sin(p.y*.8))/5.8
 var cell:=Vector2(floorf(wx),tier)
 var fx:=fposmod(wx,1.)
 var h1:=hash_cell(cell+Vector2(5.3,17.9))
 var h2:=hash_cell(cell+Vector2(29.1,41.7))
 var d_joint:=minf(minf(fx,1.-fx)*5.8,minf(fy,1.-fy)*4.8)
 var crev:=1.-smoothstep(.26,.58,d_joint)
 var chamfer:=(1.-smoothstep(.28,1.35,d_joint))*.24
 var top_shelf:=smoothstep(.22,.55,fy*4.8)*(1.-smoothstep(.85,1.85,fy*4.8))*(1.-crev)
 var diag:=(fx-.5)*.85+(.48-fy)*(.46 if h2>.5 else -.46)+(h1-.5)*.16
 var plane:=smoothstep(-.09,.09,-diag)
 var col_shade:=Vector3(.385,.314,.188)
 var col_mid:=Vector3(.540,.448,.260)
 var col_sun:=Vector3(.705,.590,.330)
 var col_shelf:=Vector3(.815,.692,.415)
 var col_crev:=Vector3(.195,.148,.092)
 if id==1:
  col_shade=Vector3(.245,.205,.160);col_mid=Vector3(.355,.298,.232);col_sun=Vector3(.480,.406,.315)
  col_shelf=Vector3(.575,.492,.388);col_crev=Vector3(.110,.088,.066)
 elif id==3:
  col_shade=Vector3(.368,.378,.388);col_mid=Vector3(.530,.542,.550);col_sun=Vector3(.705,.715,.716)
  col_shelf=Vector3(.825,.832,.828);col_crev=Vector3(.155,.165,.178)
 elif id==4:
  col_shade=Vector3(.410,.282,.182);col_mid=Vector3(.580,.415,.265);col_sun=Vector3(.755,.565,.362)
  col_shelf=Vector3(.865,.695,.475);col_crev=Vector3(.175,.115,.072)
 elif id==7:
  col_shade=Vector3(.348,.365,.338);col_mid=Vector3(.502,.520,.480);col_sun=Vector3(.662,.678,.622)
  col_shelf=Vector3(.775,.790,.730);col_crev=Vector3(.142,.175,.122)
 var body:=col_shade.lerp(col_mid,clampf(.32+.44*(1.-fy)+.24*h1,0.,1.))
 body=body.lerp(col_sun,plane*(.65+.30*h2))*(1.-chamfer)
 body=body.lerp(col_shelf,top_shelf*.55)
 var out_col:=body.lerp(col_crev,crev*.86)
 if id==7:
  var moss_m:=clampf((1.-smoothstep(.20,1.45,d_joint))*.78+top_shelf*.55,0.,1.)
  var moss_c:=Vector3(.18,.36,.12).lerp(Vector3(.45,.70,.22),clampf(.30+.55*plane,0.,1.))
  out_col=out_col.lerp(moss_c,moss_m*.82)
 return out_col
static func material_scale(id:int)->Vector2:return Vector2(12,12) if id==9 else Vector2(18,10.5)
static func pattern(id:int,p:Vector2,pixel:Color)->Vector3:
 if id>=10:
  var lum:=pixel.get_luminance()
  var joint:=smoothstep(.16,.34,lum)
  var bevel:=smoothstep(.60,.84,lum)
  var base_col:=Vector3(.56,.36,.21) if id==10 else Vector3(.76,.32,.19)
  var mortar_col:=Vector3(.21,.16,.13) if id==10 else Vector3(.26,.18,.15)
  var hi_col:=(base_col*1.32).lerp(Vector3(.96,.84,.72),.28)
  var face:=(base_col*(.56+.88*lum)).lerp(hi_col,bevel*.48)
  return mortar_col.lerp(face,joint)
 var row:=floorf(p.y/2.6);var cell:=Vector2(p.x/3.8+fposmod(row,2.)*.5,p.y/2.6)
 var index:=cell.floor();var seed:=hash_cell(index)
 var q:=Vector2(fposmod(cell.x,1.),fposmod(cell.y,1.))-Vector2(.5,.5)
 q+=Vector2((seed-.5)*.08,(hash_cell(index+Vector2(3,7))-.5)*.05)
 q.x+=q.y*(seed-.5)*.35
 var distance:float=(q/Vector2(.43+seed*.035,.40+hash_cell(index+Vector2(8,2))*.045)).length()
 var body:=Vector3(.68,.68,.62).lerp(Vector3(pixel.r,pixel.g,pixel.b),.35)*(.80+.20*seed)
 body*=.75+.25*sqrt(maxf(0.,1.-distance*distance))+.12*(-q.x-q.y)
 return Vector3(.24,.25,.23).lerp(body,1.-smoothstep(.88,1.04,distance))

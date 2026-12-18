extends RefCounted
## Deterministic geometry, built only for dirty chunks. No particles or stroke history.
const Model=preload("editor/terrain_model.gd")
const Styles=preload("water_styles.gd")
const EDGES=[[],[[4,7]],[[5,4]],[[5,7]],[[6,5]],[[4,7],[6,5]],[[4,6]],[[6,7]],[[7,6]],[[6,4]],[[5,4],[7,6]],[[5,6]],[[7,5]],[[4,5]],[[7,4]],[]]
const P=[Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1),Vector2(.5,0),Vector2(1,.5),Vector2(.5,1),Vector2(0,.5)]
const STRIDE=9
static func floor_at(data:Dictionary,nx:int,ny:int,p:Vector2)->int:
 if p.x<0 or p.y<0 or p.x>=nx*4 or p.y>=ny*4:return -1
 var c:=Vector2i(p/4);var f:=p/4-Vector2(c);var i:=c.y*(nx+1)+c.x
 var h_arr:PackedByteArray=data.height
 var c0:int=h_arr[i];var c1:int=h_arr[i+1];var c2:int=h_arr[i+nx+2];var c3:int=h_arr[i+nx+1]
 var max_c:int=maxi(maxi(c0,c1),maxi(c2,c3))
 for level in range(max_c,0,-1):
  var mask:=(1 if c0>=level else 0)|(2 if c1>=level else 0)|(4 if c2>=level else 0)|(8 if c3>=level else 0)
  if Model.shape(mask,f):return level
 return 0
static func water_at(data:Dictionary,nx:int,ny:int,p:Vector2,level:int,atlas:PackedByteArray=PackedByteArray())->int:
 if not data.has("water") or level<0 or level>4 or p.x<0 or p.y<0 or p.x>=nx*4 or p.y>=ny*4:return 0
 var mx:=nx/4;var my:=ny/4;var cell:=Vector2i(p/16);var uv:=p/16-Vector2(cell)
 var s:=mx+1
 var i:=level*s*(my+1)+cell.y*s+cell.x
 var w_arr:PackedByteArray=data.water
 var w0:int=w_arr[i];var w1:int=w_arr[i+1];var w2:int=w_arr[i+s+1];var w3:int=w_arr[i+s]
 var mask:=(1 if w0>0 else 0)|(2 if w1>0 else 0)|(4 if w2>0 else 0)|(8 if w3>0 else 0)
 if mask==0:return 0
 var kind:=1
 if w0==w1 and w0==w2 and w0==w3:
  kind=w0
 else:
  var votes:=PackedInt32Array();votes.resize(Styles.NAMES.size()+1)
  votes[w0]+=1;votes[w1]+=1;votes[w2]+=1;votes[w3]+=1
  for k in range(2,votes.size()):
   if votes[k]>votes[kind]:kind=k
 if not atlas.is_empty():
  var row:=192 if Styles.base_kind(kind)==5 else 0
  var x: int=(mask%8)*96+clampi(roundi(uv.x*95),0,95)
  var y: int=row+(mask/8)*96+clampi(roundi(uv.y*95),0,95)
  if atlas[(y*768+x)*4+3]<128:return 0
 elif not Model.shape(mask,uv):return 0
 return kind
static func build_chunk(_data:Dictionary,_nx:int,_ny:int,_cx:int,_cy:int,_atlas:PackedByteArray)->PackedFloat32Array:
 return PackedFloat32Array()
static func quad(out:PackedFloat32Array,points:Array,heights:Array,a_lip:Vector2,b_lip:Vector2,kind:int,part:int,edge_a:float,edge_b:float,depth:float)->void:
 var edges:=[edge_a,edge_b,edge_b,edge_a]
 for k in [0,1,2,0,2,3]:
  var p:Vector2=points[k]
  var lip_p:Vector2=a_lip if (k==0 or k==3) else b_lip
  var along:=(lip_p.x+lip_p.y)*.11
  out.append_array(PackedFloat32Array([p.x,heights[k],p.y,along,0 if k<2 else 1,kind/255.0,float(part)/3.0,edges[k],depth]))
static func make_mesh(values:PackedFloat32Array)->ArrayMesh:
 if values.is_empty():return null
 if values.size()%STRIDE!=0:return null
 var positions:=PackedVector3Array();var uv:=PackedVector2Array();var colors:=PackedColorArray()
 for i in range(0,values.size(),STRIDE):
  for k in range(STRIDE):
   if not is_finite(values[i+k]):return null
  positions.append(Vector3(values[i],values[i+1],values[i+2]));uv.append(Vector2(values[i+3],values[i+4]));colors.append(Color(values[i+5],values[i+6],values[i+7],values[i+8]))
 var arrays:=[];arrays.resize(Mesh.ARRAY_MAX);arrays[Mesh.ARRAY_VERTEX]=positions;arrays[Mesh.ARRAY_TEX_UV]=uv;arrays[Mesh.ARRAY_COLOR]=colors
 var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays);return mesh

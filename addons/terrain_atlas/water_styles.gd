extends RefCounted
## IDs 1–5 keep their original meaning. New styles reuse the authored atlas.
## Styles are read from res://assets/terrain/terrain_catalog.json ("water.styles");
## the DEFAULT_* lists below include coastal ocean styles 13–15 for Terrain Atlas 3.0.
const TerrainTextures=preload("terrain_textures.gd")
const DEFAULT_NAMES=["Hồ","Hồ gợn","Sông","Sông gợn","Biển","Hồ ngọc","Suối trong","Sông phù sa","Hồ băng","Biển sâu","Đầm lầy","Ghềnh trắng","Biển ngọc bờ cát","Biển khơi xanh thẫm","Sóng bạc ven ghềnh"]
const DEFAULT_BASE=[1,2,3,4,5,1,3,4,2,5,1,4,5,5,4]
const DEFAULT_COLORS=[Color("4babb8"),Color("55b7bf"),Color("42a5c0"),Color("61bacb"),Color("22bfd0"),Color("369e82"),Color("81d4db"),Color("a58c60"),Color("9ac9e0"),Color("286491"),Color("667b45"),Color("a8d7db"),Color("3cc4c2"),Color("237fa3"),Color("82e2e4")]
const DEFAULT_SPEEDS=[1.,1.,1.,1.,1.,.65,1.55,.8,.4,.75,.35,1.9,1.15,.85,1.65]
static var NAMES:Array=[]
static var BASE:Array=[]
static var COLORS:Array=[]
static var SPEEDS:Array=[]
static var _loaded:=_load()
static func _load()->bool:
 var styles:Array=[]
 var cat:=TerrainTextures.catalog()
 if TerrainTextures.is_valid(cat):styles=cat.water.styles
 NAMES=[];BASE=[];COLORS=[];SPEEDS=[]
 if styles.is_empty():
  NAMES=DEFAULT_NAMES.duplicate();BASE=DEFAULT_BASE.duplicate();COLORS=DEFAULT_COLORS.duplicate();SPEEDS=DEFAULT_SPEEDS.duplicate()
  return false
 for style in styles:
  NAMES.append(str(style.name));BASE.append(int(style.base));COLORS.append(Color(str(style.color)));SPEEDS.append(float(style.get("speed",1.)))
 return true
## Re-read the catalog (tests / after editing the JSON).
static func reload()->void:TerrainTextures.clear_cache();_loaded=_load()
static func base_kind(kind:int)->int:return BASE[clampi(kind-1,0,BASE.size()-1)]
static func spills(_kind:int)->bool:return false
static func color(kind:int)->Color:return COLORS[clampi(kind-1,0,COLORS.size()-1)]
static func speed(kind:int)->float:return SPEEDS[clampi(kind-1,0,SPEEDS.size()-1)]
## Pushes the style table to water.gdshader / wet_sand.gdshader (uStyle rgb=color a=speed, uStyleBase).
static func apply(material:ShaderMaterial)->void:
 var styles:=PackedVector4Array();var bases:=PackedFloat32Array()
 for i in range(TerrainTextures.WATER_MAX):
  var k:=mini(i,NAMES.size()-1);var c:Color=COLORS[k]
  styles.append(Vector4(c.r,c.g,c.b,SPEEDS[k]));bases.append(float(BASE[k]))
 material.set_shader_parameter("uStyle",styles);material.set_shader_parameter("uStyleBase",bases)
 material.set_shader_parameter("uStyleCount",NAMES.size())

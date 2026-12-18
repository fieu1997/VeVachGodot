extends RefCounted
## Mutable native-v8 raster. No stroke replay; one bounded snapshot per gesture.
const WaterStyles = preload("../water_styles.gd")
const WaterBanks = preload("../water_banks.gd")
const TerrainTextures = preload("../terrain_textures.gd")
const FIELDS = ["height","material","surface","ground","groundMaterial","grassTint","water","flow","waterBank"]
const GROUND_FIELDS = ["height","material","surface","ground","groundMaterial","grassTint"]
var data: Dictionary = {}
var nx: int
var ny: int
var width: int
var height: int
var revision := 0
var past: Array[Dictionary] = []
var future: Array[Dictionary] = []
var stroke_base: Dictionary = {}
var stroke_changed := false
var active_stroke_mode := ""
var coverage := PackedByteArray()
var max_cliff_level := 4

func import_native(native: Dictionary) -> bool:
	var grid: Dictionary = native.get("grid", {})
	if native.get("version")!=8 or grid.get("cell")!=4 or grid.get("step")!=36:return false
	var x := int(grid.get("nx", 0)); var y := int(grid.get("ny", 0))
	if x < 192 or x > 384 or y < 128 or y > 192 or x % 4 or y % 4: return false
	var n := (x+1)*(y+1); var wn := (x/4+1)*(y/4+1)*5
	var staged: Dictionary = {}
	var max_h_found := 4
	var max_wall := maxi(3, TerrainTextures.wall_count())
	var max_gt := maxi(9, TerrainTextures.grass_type_ids().size())
	var max_gm := maxi(20, TerrainTextures.ground_count() - 1)
	if WaterStyles.NAMES.size() < 15: WaterStyles.reload()
	var max_ws := maxi(15, WaterStyles.NAMES.size())
	var wb_count := WaterBanks.NAMES.size()
	var wb_legacy := WaterBanks.LEGACY
	for field in FIELDS:
		if field=="waterBank" and not native.has(field):
			var legacy:=PackedByteArray();legacy.resize(wn);legacy.fill(wb_legacy);staged[field]=legacy;continue
		var values = native.get(field)
		var expected_len: int = wn if field in ["water","flow","waterBank"] else n
		var maximum: int = 255
		if field == "material": maximum = max_wall
		elif field == "surface": maximum = 63
		elif field == "grassTint": maximum = max_gt
		elif field == "groundMaterial": maximum = max_gm
		elif field == "water": maximum = max_ws
		elif field == "flow": maximum = 8
		if values is PackedByteArray:
			var pba: PackedByteArray = values
			if pba.size() != expected_len: return false
			if field == "waterBank":
				for idx in range(expected_len):
					var bv: int = pba[idx]
					if bv != wb_legacy and bv >= wb_count: return false
			elif field == "height":
				for idx in range(expected_len):
					var hv: int = pba[idx]
					if hv > max_h_found: max_h_found = hv
			elif maximum < 255:
				for idx in range(expected_len):
					if pba[idx] > maximum: return false
			staged[field] = pba.duplicate()
		elif values is Array:
			var arr: Array = values
			if arr.size() != expected_len: return false
			var out := PackedByteArray()
			out.resize(expected_len)
			var is_wb: bool = (str(field) == "waterBank")
			var is_h: bool = (str(field) == "height")
			for idx in range(expected_len):
				var value = arr[idx]
				if not (value is float or value is int): return false
				var fv := float(value)
				if not is_finite(fv): return false
				var iv := int(fv)
				if fv != float(iv) or iv < 0 or iv > maximum: return false
				if is_wb and iv != wb_legacy and iv >= wb_count: return false
				if is_h and iv > max_h_found: max_h_found = iv
				out[idx] = iv
			staged[field] = out
		else:
			return false
	var blend_value = native.get("groundBlend", "")
	var blend: PackedByteArray = blend_value.duplicate() if blend_value is PackedByteArray else Marshalls.base64_to_raw(str(blend_value))
	if blend.size()!=n*21: return false
	var gmat: PackedByteArray = staged.groundMaterial
	for i in range(n):
		var o := i * 21
		var dom: int = blend[o + gmat[i]]
		var sum: int = (
			blend[o] + blend[o + 1] + blend[o + 2] + blend[o + 3] + blend[o + 4] +
			blend[o + 5] + blend[o + 6] + blend[o + 7] + blend[o + 8] + blend[o + 9] +
			blend[o + 10] + blend[o + 11] + blend[o + 12] + blend[o + 13] + blend[o + 14] +
			blend[o + 15] + blend[o + 16] + blend[o + 17] + blend[o + 18] + blend[o + 19] +
			blend[o + 20]
		)
		if sum != 255: return false
		if dom < 128:
			for j in range(21):
				if blend[o + j] > dom: return false
	staged.groundBlend = blend
	var g_blend_val = native.get("grassBlend", "")
	var g_blend: PackedByteArray = g_blend_val.duplicate() if g_blend_val is PackedByteArray else (Marshalls.base64_to_raw(str(g_blend_val)) if (g_blend_val is String and not g_blend_val.is_empty()) else PackedByteArray())
	var valid_g_blend := (g_blend.size() == n * 9)
	if valid_g_blend:
		var gt_arr: PackedByteArray = staged.grassTint
		for i in range(n):
			var o := i * 9
			var gt_idx := clampi(int(gt_arr[i]) - 1, 0, 8)
			var dom_g: int = g_blend[o + gt_idx]
			var g_sum: int = (
				g_blend[o] + g_blend[o + 1] + g_blend[o + 2] + g_blend[o + 3] + g_blend[o + 4] +
				g_blend[o + 5] + g_blend[o + 6] + g_blend[o + 7] + g_blend[o + 8]
			)
			if g_sum != 255:
				valid_g_blend = false; break
			if dom_g < 128:
				for j in range(9):
					if g_blend[o + j] > dom_g:
						valid_g_blend = false; break
				if not valid_g_blend: break
	if not valid_g_blend:
		g_blend = PackedByteArray(); g_blend.resize(n * 9); g_blend.fill(0)
		var gt_init: PackedByteArray = staged.grassTint
		for i in range(n):
			var tid := clampi(int(gt_init[i]) - 1, 0, 8)
			g_blend[i * 9 + tid] = 255
	var s_grass_val = native.get("softGrass", "")
	var s_grass: PackedByteArray = PackedByteArray(s_grass_val).duplicate() if (s_grass_val is Array or s_grass_val is PackedByteArray) else (Marshalls.base64_to_raw(str(s_grass_val)) if (s_grass_val is String and not s_grass_val.is_empty()) else PackedByteArray())
	if s_grass.size() != n:
		s_grass = PackedByteArray(); s_grass.resize(n); s_grass.fill(0)
	var g_color_val = native.get("grassColor", "")
	var g_color: PackedByteArray = PackedByteArray(g_color_val).duplicate() if (g_color_val is Array or g_color_val is PackedByteArray) else (Marshalls.base64_to_raw(str(g_color_val)) if (g_color_val is String and not g_color_val.is_empty()) else PackedByteArray())
	if g_color.size() != n * 4:
		g_color = PackedByteArray(); g_color.resize(n * 4); g_color.fill(0)
	staged.grassBlend = g_blend; staged.softGrass = s_grass; staged.grassColor = g_color
	data = staged; nx=x;ny=y;width=x*4;height=y*4;max_cliff_level=max_h_found
	past.clear();future.clear();stroke_base={};stroke_changed=false;revision+=1
	return true

func export_binary_dict() -> Dictionary:
	var copied: Dictionary = {}
	for k in data:
		if k == "_layout": continue
		if data[k] is PackedByteArray:
			copied[k] = (data[k] as PackedByteArray).duplicate()
	return {
		"nx": nx,
		"ny": ny,
		"width": width,
		"height": height,
		"max_cliff_level": max_cliff_level,
		"data": copied,
	}

func import_binary_dict(blob: Dictionary) -> bool:
	var x := int(blob.get("nx", 0))
	var y := int(blob.get("ny", 0))
	var d = blob.get("data")
	if x < 192 or x > 384 or y < 128 or y > 192 or x % 4 or y % 4 or not d is Dictionary:
		return false
	var n := (x + 1) * (y + 1)
	var wn := (x / 4 + 1) * (y / 4 + 1) * 5
	var staged: Dictionary = {}
	for field in FIELDS:
		var pba = d.get(field)
		var expected_len: int = wn if field in ["water", "flow", "waterBank"] else n
		if not pba is PackedByteArray or (pba as PackedByteArray).size() != expected_len:
			return false
		staged[field] = (pba as PackedByteArray).duplicate()
	for extra in [["groundBlend", n * 21], ["grassBlend", n * 9], ["softGrass", n], ["grassColor", n * 4]]:
		var eb = d.get(extra[0])
		if not eb is PackedByteArray or (eb as PackedByteArray).size() != int(extra[1]):
			return false
		staged[extra[0]] = (eb as PackedByteArray).duplicate()
	data = staged
	nx = x; ny = y; width = x * 4; height = y * 4
	max_cliff_level = maxi(4, int(blob.get("max_cliff_level", 4)))
	past.clear(); future.clear(); stroke_base = {}; stroke_changed = false; revision += 1
	return true

func new_map(w: int = 768, h: int = 512) -> void:
	width=clampi(w,768,1536)/16*16;height=clampi(h,512,768)/16*16;nx=width/4;ny=height/4;max_cliff_level=4
	var n := (nx+1)*(ny+1); data={}
	for field in GROUND_FIELDS:
		var bytes := PackedByteArray();bytes.resize(n)
		bytes.fill(255 if field=="ground" else 7 if field=="grassTint" else 0);data[field]=bytes
	for field in ["water","flow","waterBank"]:
		var bytes := PackedByteArray();bytes.resize((nx/4+1)*(ny/4+1)*5);data[field]=bytes
	var blend:=PackedByteArray([255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
	var target_blend_size:=n*21
	while blend.size()*2<=target_blend_size:
		blend.append_array(blend)
	var rem_blend:=target_blend_size-blend.size()
	if rem_blend>0:
		blend.append_array(blend.slice(0,rem_blend))
	data.groundBlend=blend
	var g_blend:=PackedByteArray([0,0,0,0,0,0,255,0,0])
	var target_g_size:=n*9
	while g_blend.size()*2<=target_g_size:
		g_blend.append_array(g_blend)
	var rem_g:=target_g_size-g_blend.size()
	if rem_g>0:
		g_blend.append_array(g_blend.slice(0,rem_g))
	data.grassBlend=g_blend
	var s_grass:=PackedByteArray();s_grass.resize(n);s_grass.fill(0)
	data.softGrass=s_grass
	var g_col:=PackedByteArray();g_col.resize(n*4);g_col.fill(0)
	data.grassColor=g_col
	past.clear();future.clear();stroke_base={};revision+=1

func snapshot(need_blend: bool = true, need_water: bool = true, need_state: bool = true, need_lip: bool = true) -> Dictionary:
	# Packed arrays are shared references. Deep-copy mutable raster fields; share immutable stroke-untouched fields via COW.
	var copied: Dictionary = {}
	var m := active_stroke_mode
	var is_geom_stroke := m in ["raise", "lower", "cliff", "erase", "wall", "top"]
	var is_soil_stroke := (m == "soil")
	var is_grass_stroke := (m == "grass")
	var is_water_stroke := m in ["water", "water_erase", "water_bank"]
	var fields_to_copy: Array = FIELDS if (need_water and need_state) else (GROUND_FIELDS if need_state else (["height", "material", "surface", "water", "flow", "waterBank"] if need_water else ["height", "material", "surface"]))
	for field in fields_to_copy:
		var immutable := false
		if is_geom_stroke and field in ["ground", "groundMaterial", "grassTint"]:
			immutable = true
		elif is_soil_stroke and field in ["height", "material", "grassTint", "water", "flow", "waterBank"]:
			immutable = true
		elif is_grass_stroke and field in ["height", "material", "groundMaterial", "water", "flow", "waterBank"]:
			immutable = true
		elif is_water_stroke and field not in ["water", "flow", "waterBank"]:
			immutable = true
		copied[field] = data[field] if immutable else data[field].duplicate()
	if need_state:
		var sg_imm := is_geom_stroke or is_water_stroke
		var gb_imm := is_geom_stroke or is_soil_stroke or is_water_stroke
		if data.has("softGrass"):
			copied["softGrass"] = data.softGrass if sg_imm else data.softGrass.duplicate()
		if data.has("grassBlend"):
			copied["grassBlend"] = data.grassBlend if gb_imm else data.grassBlend.duplicate()
	if need_lip and data.has("grassColor"):
		copied["grassColor"] = data.grassColor if is_water_stroke else data.grassColor.duplicate()
	if need_blend and data.has("groundBlend"):
		var gr_imm := is_geom_stroke or is_grass_stroke or is_water_stroke
		copied["groundBlend"] = data.groundBlend if gr_imm else data.groundBlend.duplicate()
	return {"grid":{"nx":nx,"ny":ny,"cell":4,"step":36},"data":copied}

func native_json() -> Dictionary:
	var result := {"version":8,"grid":{"nx":nx,"ny":ny,"cell":4,"step":36},"waterGrid":{"nx":nx/4,"ny":ny/4,"cell":16,"levels":5}}
	for field in FIELDS:result[field]=Array(data[field])
	result.groundBlend=Marshalls.raw_to_base64(data.groundBlend)
	if data.has("grassBlend"):result.grassBlend=Marshalls.raw_to_base64(data.grassBlend)
	if data.has("softGrass"):result.softGrass=Marshalls.raw_to_base64(data.softGrass)
	if data.has("grassColor"):result.grassColor=Marshalls.raw_to_base64(data.grassColor)
	return result

func begin_stroke(mode: String = "") -> void:
	var copied: Dictionary = data.duplicate(false)
	if data.has("_layout"):
		copied["_layout"] = data["_layout"]
	if mode in ["raise", "lower", "cliff", "erase", "wall", "top"]:
		for f in ["height", "material", "surface", "water", "flow", "waterBank"]:
			data[f] = data[f].duplicate()
		if data.has("grassColor"):
			data["grassColor"] = data.grassColor.duplicate()
	elif mode == "grass":
		for f in ["ground", "grassTint", "surface"]:
			data[f] = data[f].duplicate()
		if data.has("grassBlend"):
			data["grassBlend"] = data.grassBlend.duplicate()
		if data.has("softGrass"):
			data["softGrass"] = data.softGrass.duplicate()
		if data.has("grassColor"):
			data["grassColor"] = data.grassColor.duplicate()
	elif mode == "soil":
		for f in ["ground", "groundMaterial", "surface"]:
			data[f] = data[f].duplicate()
		if data.has("groundBlend"):
			data["groundBlend"] = data.groundBlend.duplicate()
		if data.has("softGrass"):
			data["softGrass"] = data.softGrass.duplicate()
		if data.has("grassColor"):
			data["grassColor"] = data.grassColor.duplicate()
	elif mode == "blend":
		for f in ["ground", "groundMaterial", "grassTint", "surface"]:
			data[f] = data[f].duplicate()
		if data.has("groundBlend"):
			data["groundBlend"] = data.groundBlend.duplicate()
		if data.has("grassBlend"):
			data["grassBlend"] = data.grassBlend.duplicate()
		if data.has("softGrass"):
			data["softGrass"] = data.softGrass.duplicate()
		if data.has("grassColor"):
			data["grassColor"] = data.grassColor.duplicate()
	elif mode in ["water", "water_erase", "water_bank"]:
		for f in ["water", "flow", "waterBank"]:
			data[f] = data[f].duplicate()
	elif mode in ["prop", "move", "prop_erase", "effect", "effect_move", "effect_erase", "bridge", "stairs", "layout"]:
		pass
	else:
		for field in FIELDS:
			data[field] = data[field].duplicate()
		if data.has("groundBlend"):
			data["groundBlend"] = data.groundBlend.duplicate()
		if data.has("grassBlend"):
			data["grassBlend"] = data.grassBlend.duplicate()
		if data.has("softGrass"):
			data["softGrass"] = data.softGrass.duplicate()
		if data.has("grassColor"):
			data["grassColor"] = data.grassColor.duplicate()
	stroke_base = copied
	stroke_changed = false
	active_stroke_mode = mode
	if mode == "" or mode == "blend":
		coverage.resize((nx+1)*(ny+1))
		coverage.fill(0)

func end_stroke() -> bool:
	if stroke_changed:
		past.append(stroke_base);future.clear();_trim()
	stroke_base={};coverage.clear();active_stroke_mode=""
	return stroke_changed

func _trim() -> void:
	var bytes := (nx+1)*(ny+1)*37+(nx/4+1)*(ny/4+1)*15
	while past.size()>1 and (past.size()+future.size()>32 or (past.size()+future.size())*bytes>48*1024*1024):past.pop_front()

func _clone_model_state(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in src:
		if k == "_layout":
			out[k] = src[k]
		elif src[k] is PackedByteArray:
			out[k] = (src[k] as PackedByteArray).duplicate()
		else:
			out[k] = src[k]
	return out

func undo() -> bool:
	if past.is_empty():return false
	future.append(_clone_model_state(data));data=past.pop_back();revision+=1;return true

func redo() -> bool:
	if future.is_empty():return false
	past.append(_clone_model_state(data));data=future.pop_back();revision+=1;_trim();return true

func floor_at(point: Vector2) -> int:
	if point.x<0 or point.y<0 or point.x>=width or point.y>=height:return -1
	var p:=point/4.0;var x:=int(p.x);var y:=int(p.y);var f:=p-Vector2(x,y);var i:=y*(nx+1)+x
	var h_arr: PackedByteArray = data.height
	var c0:int=h_arr[i];var c1:int=h_arr[i+1];var c2:int=h_arr[i+nx+2];var c3:int=h_arr[i+nx+1]
	var max_c:int=maxi(maxi(c0,c1),maxi(c2,c3))
	for level in range(max_c,0,-1):
		var mask := (1 if c0>=level else 0)|(2 if c1>=level else 0)|(4 if c2>=level else 0)|(8 if c3>=level else 0)
		if shape(mask,f):return level
	return 0

static func shape(mask: int,p: Vector2) -> bool:
	match mask:
		0:return false
		1:return p.x+p.y<=.5
		2:return p.x-p.y>=.5
		3:return p.y<=.5
		4:return p.x+p.y>=1.5
		5:return p.x+p.y<=.5 or p.x+p.y>=1.5
		6:return p.x>=.5
		7:return p.y-p.x<=.5
		8:return p.y-p.x>=.5
		9:return p.x<=.5
		10:return absf(p.x-p.y)>=.5
		11:return p.x+p.y<=1.5
		12:return p.y>=.5
		13:return p.x-p.y<=.5
		14:return p.x+p.y>=.5
	return true

func paint_segment(a: Vector2,b: Vector2,brush: Dictionary,floor_level: int) -> Dictionary:
	var steps:=maxi(1,ceili(a.distance_to(b)/maxf(4,float(brush.radius)*.22)))
	var result:={"rect":Rect2i(),"geom_rect":Rect2i(),"geometry":false,"height_changed":false,"land":false,"grass":false,"state":false,"water":false,"water_levels":0}
	for k in range(1,steps+1):
		var d:=_stamp(a.lerp(b,float(k)/steps),brush,floor_level)
		if d.rect.has_area():result.rect=d.rect if not result.rect.has_area() else result.rect.merge(d.rect)
		var gr:Rect2i=d.get("geom_rect",Rect2i())
		if gr.has_area():result.geom_rect=gr if not result.geom_rect.has_area() else result.geom_rect.merge(gr)
		result.geometry = result.geometry or d.geometry
		result.height_changed = result.height_changed or d.get("height_changed", false)
		result.land = result.land or d.land
		result.grass = result.grass or d.get("grass", false)
		result.state = result.state or d.get("state", false)
		result.water = result.water or d.water
		result.water_levels=int(result.water_levels)|int(d.get("water_levels",0))
	return result

func _stamp(point: Vector2,brush: Dictionary,floor_level: int) -> Dictionary:
	var mode: String=brush.mode;var radius:float=brush.radius
	var is_square:bool=bool(brush.get("square",false))
	var water_mode:bool=(mode=="water" or mode=="water_erase" or mode=="water_bank")
	var land_mode:bool=(mode=="grass" or mode=="soil" or mode=="blend")
	var cell:=16 if water_mode else 4;var mx:=width/cell;var my:=height/cell
	var r:=radius+6.4 if water_mode else (radius+6.0 if mode=="blend" else (radius+2.0 if land_mode else radius))
	var r_sq:=r*r;var radius_sq:=radius*radius
	var r_inner:=maxf(0.0,radius-2.0);var r_inner_sq:=r_inner*r_inner
	var min_x:=999999;var max_x:=-1;var min_y:=999999;var max_y:=-1
	var g_min_x:=999999;var g_max_x:=-1;var g_min_y:=999999;var g_max_y:=-1
	var changed:=false;var geometry:=false;var height_changed:=false;var land:=false;var grass_changed:=false
	var x0:=maxi(0 if (water_mode or land_mode) else 1, ceili((point.x-r)/cell))
	var x1:=mini(mx if (water_mode or land_mode) else nx-1, floori((point.x+r)/cell))
	var y0:=maxi(0 if (water_mode or land_mode) else 1, ceili((point.y-r)/cell))
	var y1:=mini(my if (water_mode or land_mode) else ny-1, floori((point.y+r)/cell))
	var px:=point.x;var py:=point.y;var stride:=nx+1
	if not water_mode and not land_mode:
		var h_arr:PackedByteArray=data.height
		var m_arr:PackedByteArray=data.material
		var s_arr:PackedByteArray=data.surface
		var g_arr:PackedByteArray=data.ground
		var base_h:PackedByteArray=stroke_base.get("height", h_arr)
		var b_level:int=clampi(int(brush.get("level",1)),1,255)
		var b_wall:int=int(brush.get("wall",0))
		var b_top:int=int(brush.get("top",1))
		var is_top_grass:bool=(b_top in [1, 2, 3] or (b_top >= 26 and b_top <= 31))
		var n:=(nx+1)*(ny+1)
		var gr_col:PackedByteArray=data.get("grassColor",PackedByteArray())
		if gr_col.size()!=n*4:
			gr_col=PackedByteArray();gr_col.resize(n*4);gr_col.fill(0);data.grassColor=gr_col
		var b_grass_col:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
		var b_use_custom_col:bool=bool(brush.get("custom_grass_color",true))
		var want_custom_col:bool=is_top_grass and b_use_custom_col
		var b_cr:=int(roundf(b_grass_col.r*255.0))
		var b_cg:=int(roundf(b_grass_col.g*255.0))
		var b_cb:=int(roundf(b_grass_col.b*255.0))
		var mode_id:=0
		if mode=="raise":mode_id=1
		elif mode=="lower":mode_id=2
		elif mode=="cliff":mode_id=3
		elif mode=="erase":mode_id=4
		elif mode=="wall":mode_id=5
		elif mode=="top":mode_id=6
		var assign_mat:bool=(mode_id==3 or mode_id==5)
		var assign_top:bool=(mode_id==3 or mode_id==6)
		var stack_mode:bool=(floor_level>0)
		if mode_id==3 and b_level>1 and not stack_mode:
			for sy in range(maxi(0,y0-1),mini(ny,y1+1)+1):
				var srow:=sy*stride
				for sx in range(maxi(0,x0-1),mini(nx,x1+1)+1):
					var sh:int=base_h[srow+sx]
					if sh>0 and sh<b_level:
						stack_mode=true;break
				if stack_mode:break
		var sq_x0:=maxi(x0, ceili((px-radius)*0.25))
		var sq_x1:=mini(x1, floori((px+radius)*0.25))
		for y in range(y0,y1+1):
			var dy:=float(y*4)-py;var abs_dy:=absf(dy)
			if abs_dy>radius:continue
			var rx0:=sq_x0
			var rx1:=sq_x1
			if not is_square:
				var max_dx:=sqrt(maxf(0.0,radius_sq-dy*dy))
				rx0=maxi(x0, ceili((px-max_dx)*0.25))
				rx1=mini(x1, floori((px+max_dx)*0.25))
			if rx0>rx1:continue
			var row:=y*stride
			for x in range(rx0,rx1+1):
				var i:=row+x;var local_change:=false
				var old:int=h_arr[i];var next:=old;var bh:int=base_h[i]
				if mode_id==1:
					var req_h:int=maxi(0,floor_level)
					if bh!=req_h and old!=mini(255,req_h+1):continue
					next=mini(255,req_h+1)
				elif mode_id==2:
					if floor_level>0:
						if bh!=floor_level and old!=floor_level-1:continue
						next=maxi(0,floor_level-1)
					else:
						if bh==0 and old==0:continue
						next=maxi(0,bh-1)
				elif mode_id==3:
					if b_level==1:
						if bh>1:continue
						next=1
					elif stack_mode:
						var req_h:int=b_level-1
						if bh!=req_h and bh!=b_level:continue
						next=b_level
					else:
						if bh!=0 and bh!=b_level:continue
						next=b_level
				elif mode_id==4:
					if floor_level>0:
						if bh<floor_level and old<floor_level:continue
						next=floor_level-1
					else:
						if bh==0 and old==0:continue
						next=0
				elif mode_id==5 or mode_id==6:
					if old==0 or (floor_level>0 and old!=floor_level):continue
				if next!=old:
					h_arr[i]=next;local_change=true;height_changed=true
					if next>max_cliff_level:max_cliff_level=next
					if next==0 and g_arr[i]<255:land=true
				if next==0:
					if m_arr[i]!=0 or s_arr[i]!=0:m_arr[i]=0;s_arr[i]=0;local_change=true
				elif assign_mat or assign_top or old==0:
					if mode_id!=6 and m_arr[i]!=b_wall:m_arr[i]=b_wall;local_change=true
					if mode_id!=5 and s_arr[i]!=b_top:s_arr[i]=b_top;local_change=true
					if (assign_top or old==0) and mode_id!=5:
						var i4:=i*4
						if want_custom_col:
							if gr_col[i4+3]!=255 or gr_col[i4]!=b_cr or gr_col[i4+1]!=b_cg or gr_col[i4+2]!=b_cb:
								gr_col[i4]=b_cr;gr_col[i4+1]=b_cg;gr_col[i4+2]=b_cb;gr_col[i4+3]=255
								local_change=true;grass_changed=true
						elif gr_col[i4+3]!=0:
							gr_col[i4]=0;gr_col[i4+1]=0;gr_col[i4+2]=0;gr_col[i4+3]=0
							local_change=true;grass_changed=true
				if local_change:
					geometry=true;changed=true
					if x<min_x:min_x=x
					if x>max_x:max_x=x
					if y<min_y:min_y=y
					if y>max_y:max_y=y
		if height_changed and ((mode_id==3 and b_level>1 and stack_mode) or (mode_id==1 and floor_level>0)):
			var target_h:int=b_level if mode_id==3 else mini(255,floor_level+1)
			var req_h:int=target_h-1
			var sx0:=maxi(1,x0-1);var sx1:=mini(nx-1,x1+1)
			var sy0:=maxi(1,y0-1);var sy1:=mini(ny-1,y1+1)
			var snap_x:=PackedInt32Array();var snap_y:=PackedInt32Array()
			for ry in range(sy0,sy1+1):
				var r_row:=ry*stride
				for rx in range(sx0,sx1+1):
					var ri:=r_row+rx
					if h_arr[ri]!=req_h:continue
					if base_h[ri-1]>=req_h and base_h[ri+1]>=req_h and base_h[ri-stride]>=req_h and base_h[ri+stride]>=req_h and base_h[ri-stride-1]>=req_h and base_h[ri-stride+1]>=req_h and base_h[ri+stride-1]>=req_h and base_h[ri+stride+1]>=req_h:continue
					if h_arr[ri-1]==target_h or h_arr[ri+1]==target_h or h_arr[ri-stride]==target_h or h_arr[ri+stride]==target_h or h_arr[ri-stride-1]==target_h or h_arr[ri-stride+1]==target_h or h_arr[ri+stride-1]==target_h or h_arr[ri+stride+1]==target_h:
						snap_x.append(rx);snap_y.append(ry)
			for k in range(snap_x.size()):
				var rx:int=snap_x[k];var ry:int=snap_y[k];var ri:=ry*stride+rx
				h_arr[ri]=target_h
				if assign_mat or assign_top:
					if mode_id!=6:m_arr[ri]=b_wall
					if mode_id!=5:
						s_arr[ri]=b_top
						if gr_col.size()==n*4:
							var ri4:=ri*4
							if is_top_grass:
								if b_use_custom_col:
									if gr_col[ri4]!=b_cr or gr_col[ri4+1]!=b_cg or gr_col[ri4+2]!=b_cb or gr_col[ri4+3]!=255:
										gr_col[ri4]=b_cr;gr_col[ri4+1]=b_cg;gr_col[ri4+2]=b_cb;gr_col[ri4+3]=255
										grass_changed=true
								else:
									if gr_col[ri4+3]!=0:
										gr_col[ri4]=0;gr_col[ri4+1]=0;gr_col[ri4+2]=0;gr_col[ri4+3]=0
										grass_changed=true
							else:
								if gr_col[ri4+3]!=0:
									gr_col[ri4]=0;gr_col[ri4+1]=0;gr_col[ri4+2]=0;gr_col[ri4+3]=0
									grass_changed=true
				if rx<min_x:min_x=rx
				if rx>max_x:max_x=rx
				if ry<min_y:min_y=ry
				if ry>max_y:max_y=ry
		g_min_x=min_x;g_max_x=max_x;g_min_y=min_y;g_max_y=max_y
	elif water_mode:
		if floor_level<0 or floor_level>=5:
			return {"rect":Rect2i(),"geom_rect":Rect2i(),"geometry":false,"height_changed":false,"land":false,"water":false,"water_levels":0}
		var w_arr:PackedByteArray=data.water
		var f_arr:PackedByteArray=data.flow
		var b_arr:PackedByteArray=data.waterBank
		var bank_only:=(mode=="water_bank")
		var kind:=0 if mode=="water_erase" else int(brush.get("water",3))
		var flow:=0 if kind==0 else int(brush.get("flow",1))
		var bank:=0 if kind==0 else int(brush.get("bank",0))
		var check_floor:=(mode=="water" or mode=="water_bank")
		var w_stride:=mx+1
		var level_base:=floor_level*w_stride*(my+1)
		var max_wx:=float(width)-0.01;var max_wy:=float(height)-0.01
		for y in range(y0,y1+1):
			var wy:=float(y*16);var dy:=wy-py;var dy_sq:=dy*dy;var abs_dy:=absf(dy)
			var w_row:=level_base+y*w_stride
			var qy:=minf(wy+0.01,max_wy)
			for x in range(x0,x1+1):
				var wx:=float(x*16);var dx:=wx-px
				if is_square:
					if maxf(absf(dx),abs_dy)>r:continue
				else:
					if dx*dx+dy_sq>r_sq:continue
				var wi:=w_row+x
				if bank_only:
					if w_arr[wi]==0 or b_arr[wi]==bank:continue
					if check_floor and floor_at(Vector2(minf(wx+0.01,max_wx),qy))!=floor_level:continue
					b_arr[wi]=bank;changed=true
				else:
					if w_arr[wi]==kind and f_arr[wi]==flow and b_arr[wi]==bank:continue
					if check_floor and floor_at(Vector2(minf(wx+0.01,max_wx),qy))!=floor_level:continue
					w_arr[wi]=kind;f_arr[wi]=flow;b_arr[wi]=bank;changed=true
				if x<min_x:min_x=x
				if x>max_x:max_x=x
				if y<min_y:min_y=y
				if y>max_y:max_y=y
	else:
		var n:=(nx+1)*(ny+1)
		var g_arr:PackedByteArray=data.ground
		var g_blend:PackedByteArray=data.groundBlend
		var g_mat:PackedByteArray=data.groundMaterial
		var g_tint:PackedByteArray=data.grassTint
		var gr_blend:PackedByteArray=data.grassBlend
		var s_grass:PackedByteArray=data.softGrass
		var gr_col:PackedByteArray=data.get("grassColor",PackedByteArray())
		if gr_col.size()!=n*4:
			gr_col=PackedByteArray();gr_col.resize(n*4);gr_col.fill(0);data.grassColor=gr_col
		var b_grass_col:Color=brush.get("grass_color",Color.from_string("#5E8F2E",Color(0.368,0.560,0.180)))
		var b_use_custom_col:bool=bool(brush.get("custom_grass_color",true))
		var b_cr:=int(roundf(b_grass_col.r*255.0))
		var b_cg:=int(roundf(b_grass_col.g*255.0))
		var b_cb:=int(roundf(b_grass_col.b*255.0))
		var h_arr:PackedByteArray=data.height
		var s_arr:PackedByteArray=data.surface
		var b_land:int=clampi(int(brush.get("land",0)),0,maxi(20, TerrainTextures.ground_count() - 1))
		var b_grass:int=clampi(int(brush.get("grass",1)),1,maxi(9,TerrainTextures.grass_type_ids().size()))
		var b_gi:int=clampi(b_grass-1,0,8)
		var blend_grass:bool=bool(brush.get("blend_grass",false))
		var grass_surf:int=b_grass if b_grass<=3 else b_grass+22
		var land_surf:int=4 if b_land==0 else (5+b_land if b_land<=20 else 11+b_land)
		var surf_val:int=grass_surf if (mode=="grass" or (mode=="blend" and blend_grass)) else land_surf
		if mode=="blend":
			var base_blend:PackedByteArray=stroke_base.groundBlend
			var base_g:PackedByteArray=stroke_base.ground
			var base_mat:PackedByteArray=stroke_base.groundMaterial
			var base_tint:PackedByteArray=stroke_base.grassTint
			var base_gr_blend:PackedByteArray=stroke_base.grassBlend
			var base_soft:PackedByteArray=stroke_base.softGrass
			var cov_arr:PackedByteArray=coverage
			var inv_soft:=1.0/maxf(2.0,radius*float(brush.get("softness",0.7)))
			var strength_255:=255.0*float(brush.get("strength",0.35))
			for y in range(y0,y1+1):
				var dy:=float(y*4)-py;var dy_sq:=dy*dy;var abs_dy:=absf(dy)
				var row:=y*stride
				for x in range(x0,x1+1):
					var dx:=float(x*4)-px
					var d:float
					if is_square:
						d=maxf(absf(dx),abs_dy)
						if d>r:continue
					else:
						var d_sq:=dx*dx+dy_sq
						if d_sq>r_sq:continue
						d=sqrt(d_sq)
					var i:=row+x
					if d>=radius:
						if s_grass[i]==0 and (blend_grass or base_g[i]>0 or base_soft[i]>0):
							s_grass[i]=1;changed=true
							if x<min_x:min_x=x
							if x>max_x:max_x=x
							if y<min_y:min_y=y
							if y>max_y:max_y=y
						continue
					var t:=clampf((radius-d)*inv_soft,0.0,1.0)
					t=t*t*t*(t*(t*6.0-15.0)+10.0)
					var alpha:=roundi(strength_255*t)
					if alpha<=0:
						if s_grass[i]==0 and (blend_grass or base_g[i]>0 or base_soft[i]>0):
							s_grass[i]=1;changed=true
							if x<min_x:min_x=x
							if x>max_x:max_x=x
							if y<min_y:min_y=y
							if y>max_y:max_y=y
						continue
					if alpha<=cov_arr[i]:continue
					cov_arr[i]=alpha
					if blend_grass:
						var i9:=i*9
						if base_g[i]==0:
							var old_gi:=clampi(int(g_tint[i])-1,0,8)
							if gr_blend[i9+b_gi]!=255:
								if gr_blend[i9+old_gi]==255:gr_blend[i9+old_gi]=0
								else:
									for j in range(9):gr_blend[i9+j]=0
								gr_blend[i9+b_gi]=255
							g_tint[i]=b_grass
							g_arr[i]=alpha
						else:
							var b_dom_g:=clampi(int(base_tint[i])-1,0,8)
							if base_gr_blend[i9+b_dom_g]==255:
								if b_dom_g==b_gi:
									gr_blend[i9+b_gi]=255;g_tint[i]=b_grass
								else:
									var w_dom_g:=255-alpha
									gr_blend[i9+b_dom_g]=w_dom_g;gr_blend[i9+b_gi]=alpha
									g_tint[i]=(b_dom_g+1) if w_dom_g>=alpha else b_grass
							else:
								var total_g:=0;var carry_g:=127;var one_minus_ag:=255-alpha
								var best_g:=0;var dom_g:=0
								for j in range(9):
									if j==b_gi:continue
									var bv_g:int=base_gr_blend[i9+j]
									if bv_g==0:gr_blend[i9+j]=0;continue
									var raw_g:int=bv_g*one_minus_ag+carry_g
									var wg:=raw_g/255;carry_g=raw_g%255;total_g+=wg
									gr_blend[i9+j]=wg
									if wg>best_g:best_g=wg;dom_g=j
								var w_tgt_g:=255-total_g
								gr_blend[i9+b_gi]=w_tgt_g
								if w_tgt_g>best_g or (w_tgt_g==best_g and b_gi<dom_g):dom_g=b_gi
								g_tint[i]=dom_g+1
							g_arr[i]=clampi(base_g[i]+roundi(float(255-base_g[i])*alpha/255.0),0,255)
						s_grass[i]=1;grass_changed=true
						if gr_col.size()==n*4:
							var i4:=i*4
							if not b_use_custom_col:
								if gr_col[i4+3]!=0:
									gr_col[i4]=0;gr_col[i4+1]=0;gr_col[i4+2]=0;gr_col[i4+3]=0
							elif gr_col[i4+3]==0:
								gr_col[i4]=b_cr;gr_col[i4+1]=b_cg;gr_col[i4+2]=b_cb;gr_col[i4+3]=255
							else:
								gr_col[i4]=clampi(roundi(lerpf(float(gr_col[i4]),float(b_cr),float(alpha)/255.0)),0,255)
								gr_col[i4+1]=clampi(roundi(lerpf(float(gr_col[i4+1]),float(b_cg),float(alpha)/255.0)),0,255)
								gr_col[i4+2]=clampi(roundi(lerpf(float(gr_col[i4+2]),float(b_cb),float(alpha)/255.0)),0,255)
								gr_col[i4+3]=255
						if h_arr[i]>0 and (floor_level==0 or h_arr[i]==floor_level) and g_arr[i]>=128:
							var dom_t:int=g_tint[i]
							var dom_s:int=dom_t if dom_t<=3 else dom_t+22
							if s_arr[i]!=dom_s:
								s_arr[i]=dom_s;geometry=true
								if x<g_min_x:g_min_x=x
								if x>g_max_x:g_max_x=x
								if y<g_min_y:g_min_y=y
								if y>g_max_y:g_max_y=y
					else:
						var i21:=i*21
						var b_dom:int=base_mat[i]
						if b_land >= 21:
							for j in range(21):g_blend[i21+j]=0
							g_mat[i]=b_land
							g_arr[i]=clampi(roundi(float(base_g[i])*(255-alpha)/255.0),0,255)
							if g_arr[i]==0 and gr_col.size()==n*4:
								var i4:=i*4
								if gr_col[i4+3]!=0:
									gr_col[i4]=0;gr_col[i4+1]=0;gr_col[i4+2]=0;gr_col[i4+3]=0
									grass_changed=true
							if base_g[i]>0 or base_soft[i]>0:s_grass[i]=1
						elif base_g[i]==255:
							if g_blend[i21+b_land]!=255:
								if b_dom < 21 and g_blend[i21+b_dom]==255:g_blend[i21+b_dom]=0
								else:
									for j in range(21):g_blend[i21+j]=0
								g_blend[i21+b_land]=255
							g_mat[i]=b_land
							g_arr[i]=255-alpha
							s_grass[i]=1
						else:
							if b_dom >= 21 or base_blend[i21+b_dom]==255:
								if b_dom==b_land:
									g_blend[i21+b_land]=255;g_mat[i]=b_land
								else:
									var w_dom:=255-alpha
									if b_dom < 21:
										g_blend[i21+b_dom]=w_dom
									g_blend[i21+b_land]=alpha
									g_mat[i]=b_dom if w_dom>=alpha else b_land
							else:
								var total:=0;var carry:=127;var one_minus_a:=255-alpha
								var best:=0;var dominant:=0
								for j in range(21):
									if j==b_land:continue
									var b_val:int=base_blend[i21+j]
									if b_val==0:g_blend[i21+j]=0;continue
									var raw:int=b_val*one_minus_a+carry
									var weight:=raw/255;carry=raw%255;total+=weight
									g_blend[i21+j]=weight
									if weight>best:best=weight;dominant=j
								var w_tgt:=255-total
								g_blend[i21+b_land]=w_tgt
								if w_tgt>best or (w_tgt==best and b_land<dominant):dominant=b_land
								g_mat[i]=dominant
							g_arr[i]=clampi(roundi(float(base_g[i])*(255-alpha)/255.0),0,255)
							if g_arr[i]==0 and gr_col.size()==n*4:
								var i4:=i*4
								if gr_col[i4+3]!=0:
									gr_col[i4]=0;gr_col[i4+1]=0;gr_col[i4+2]=0;gr_col[i4+3]=0
									grass_changed=true
							if base_g[i]>0 or base_soft[i]>0:s_grass[i]=1
						if h_arr[i]>0 and (floor_level==0 or h_arr[i]==floor_level) and g_arr[i]<128:
							var dom_m:int=g_mat[i]
							var dom_ls:int=4 if dom_m==0 else (5+dom_m if dom_m<=20 else 11+dom_m)
							if s_arr[i]!=dom_ls:
								s_arr[i]=dom_ls;geometry=true
								if x<g_min_x:g_min_x=x
								if x>g_max_x:g_max_x=x
								if y<g_min_y:g_min_y=y
								if y>g_max_y:g_max_y=y
					changed=true
					if not blend_grass:
						land=true
					if x<min_x:min_x=x
					if x>max_x:max_x=x
					if y<min_y:min_y=y
					if y>max_y:max_y=y
		elif mode=="soil":
			for y in range(y0,y1+1):
				var dy:=float(y*4)-py;var dy_sq:=dy*dy;var abs_dy:=absf(dy)
				var row:=y*stride
				for x in range(x0,x1+1):
					var dx:=float(x*4)-px
					var next_g:=0;var in_radius:=true
					if is_square:
						var d:=maxf(absf(dx),abs_dy)
						if d>r:continue
						if d>r_inner:
							var cover:=clampf((radius-d)*0.25+0.5,0.0,1.0)
							if cover<=0.0:continue
							next_g=roundi((1.0-cover)*255.0);in_radius=(d<=radius)
					else:
						var d_sq:=dx*dx+dy_sq
						if d_sq>r_sq:continue
						if d_sq>r_inner_sq:
							var d:=sqrt(d_sq)
							var cover:=clampf((radius-d)*0.25+0.5,0.0,1.0)
							if cover<=0.0:continue
							next_g=roundi((1.0-cover)*255.0);in_radius=(d_sq<=radius_sq)
					var i:=row+x;var local_change:=false;var i21:=i*21;var h_cur:int=h_arr[i]
					if s_grass[i]!=0 and (in_radius or next_g<=g_arr[i]):
						s_grass[i]=0;local_change=true;if h_cur==0:land=true
					var need_soil_mat := (b_land < 21 and g_blend[i21+b_land] != 255) or (b_land >= 21 and g_mat[i] != b_land)
					if need_soil_mat and (in_radius or next_g<=g_arr[i]):
						var old_dom:int=g_mat[i]
						if old_dom < 21 and g_blend[i21+old_dom]==255:g_blend[i21+old_dom]=0
						else:
							for j in range(21):g_blend[i21+j]=0
						if b_land < 21:
							g_blend[i21+b_land]=255
						g_mat[i]=b_land;local_change=true;if h_cur==0:land=true
					if next_g<g_arr[i]:g_arr[i]=next_g;local_change=true;if h_cur==0:land=true;grass_changed=true
					if gr_col.size()==n*4 and (in_radius or next_g<=g_arr[i]):
						var i4:=i*4
						if gr_col[i4+3]!=0:
							gr_col[i4]=0;gr_col[i4+1]=0;gr_col[i4+2]=0;gr_col[i4+3]=0
							local_change=true;grass_changed=true
					if h_cur>0 and (floor_level==0 or h_cur==floor_level) and in_radius and s_arr[i]!=surf_val:
						s_arr[i]=surf_val;local_change=true;geometry=true
						if x<g_min_x:g_min_x=x
						if x>g_max_x:g_max_x=x
						if y<g_min_y:g_min_y=y
						if y>g_max_y:g_max_y=y
					if local_change:
						changed=true
						if x<min_x:min_x=x
						if x>max_x:max_x=x
						if y<min_y:min_y=y
						if y>max_y:max_y=y
		else:
			for y in range(y0,y1+1):
				var dy:=float(y*4)-py;var dy_sq:=dy*dy;var abs_dy:=absf(dy)
				var row:=y*stride
				for x in range(x0,x1+1):
					var dx:=float(x*4)-px
					var next_g:=255;var in_radius:=true
					if is_square:
						var d:=maxf(absf(dx),abs_dy)
						if d>r:continue
						if d>r_inner:
							var cover:=clampf((radius-d)*0.25+0.5,0.0,1.0)
							if cover<=0.0:continue
							next_g=roundi(cover*255.0);in_radius=(d<=radius)
					else:
						var d_sq:=dx*dx+dy_sq
						if d_sq>r_sq:continue
						if d_sq>r_inner_sq:
							var d:=sqrt(d_sq)
							var cover:=clampf((radius-d)*0.25+0.5,0.0,1.0)
							if cover<=0.0:continue
							next_g=roundi(cover*255.0);in_radius=(d_sq<=radius_sq)
					var i:=row+x;var local_change:=false;var i9:=i*9
					if s_grass[i]!=0 and (in_radius or next_g>=g_arr[i]):
						s_grass[i]=0;local_change=true
					if gr_blend[i9+b_gi]!=255 and (in_radius or next_g>=g_arr[i]):
						var old_gt:=clampi(int(g_tint[i])-1,0,8)
						if gr_blend[i9+old_gt]==255:gr_blend[i9+old_gt]=0
						else:
							for j in range(9):gr_blend[i9+j]=0
						gr_blend[i9+b_gi]=255;local_change=true;grass_changed=true
					if g_tint[i]!=b_grass and (in_radius or next_g>=g_arr[i]):g_tint[i]=b_grass;local_change=true;grass_changed=true
					if gr_col.size()==n*4 and (in_radius or next_g>=g_arr[i]):
						var i4:=i*4
						if b_use_custom_col:
							if gr_col[i4]!=b_cr or gr_col[i4+1]!=b_cg or gr_col[i4+2]!=b_cb or gr_col[i4+3]!=255:
								gr_col[i4]=b_cr;gr_col[i4+1]=b_cg;gr_col[i4+2]=b_cb;gr_col[i4+3]=255
								local_change=true;grass_changed=true
						else:
							if gr_col[i4+3]!=0:
								gr_col[i4]=0;gr_col[i4+1]=0;gr_col[i4+2]=0;gr_col[i4+3]=0
								local_change=true;grass_changed=true
					if next_g>g_arr[i]:g_arr[i]=next_g;local_change=true;grass_changed=true
					if h_arr[i]>0 and (floor_level==0 or h_arr[i]==floor_level) and in_radius and s_arr[i]!=surf_val:
						s_arr[i]=surf_val;local_change=true;geometry=true
						if x<g_min_x:g_min_x=x
						if x>g_max_x:g_max_x=x
						if y<g_min_y:g_min_y=y
						if y>g_max_y:g_max_y=y
					if local_change:
						changed=true
						if x<min_x:min_x=x
						if x>max_x:max_x=x
						if y<min_y:min_y=y
						if y>max_y:max_y=y
	if changed:
		stroke_changed=true;revision+=1
		var rect:=Rect2i(min_x*cell,min_y*cell,(max_x-min_x)*cell+1,(max_y-min_y)*cell+1).grow(4).intersection(Rect2i(0,0,width,height))
		var geom_rect:=Rect2i((g_min_x-1)*4,(g_min_y-1)*4,(g_max_x-g_min_x+2)*4,(g_max_y-g_min_y+2)*4).intersection(Rect2i(0,0,width,height)) if geometry else Rect2i()
		var buried_levels:=_clear_buried_water(rect) if (geometry and height_changed) else 0
		var water_changed:bool=water_mode or (buried_levels!=0)
		var water_levels:int=((1<<floor_level) if water_mode else 0)|buried_levels
		return {"rect":rect,"geom_rect":geom_rect,"geometry":geometry,"height_changed":height_changed,"land":land,"grass":grass_changed,"state":not water_mode,"water":water_changed,"water_levels":water_levels}
	return {"rect":Rect2i(),"geom_rect":Rect2i(),"geometry":false,"height_changed":false,"land":false,"grass":false,"state":false,"water":false,"water_levels":0}

func _clear_buried_water(rect:Rect2i)->int:
	var levels_mask:=0;var mx:=nx/4;var my:=ny/4;var wn:=(mx+1)*(my+1)
	var w_arr:PackedByteArray=data.water
	var f_arr:PackedByteArray=data.flow
	var b_arr:PackedByteArray=data.waterBank
	for y in range(maxi(0,floori(float(rect.position.y)/16)),mini(my,ceili(float(rect.end.y)/16))+1):
		for x in range(maxi(0,floori(float(rect.position.x)/16)),mini(mx,ceili(float(rect.end.x)/16))+1):
			var receiver:=floor_at(Vector2(x*16+.01,y*16+.01))
			for level in range(5):
				var i:=level*wn+y*(mx+1)+x
				if level!=receiver and w_arr[i]>0:
					w_arr[i]=0;f_arr[i]=0;b_arr[i]=0;levels_mask|=(1<<level)
	return levels_mask

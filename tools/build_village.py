#!/usr/bin/env python3
"""Cut AI atlases, build catalog, deterministic village layers and native-compatible model.
Image illustration is done by imagegen; this script automates alpha packing and scene data.
"""
import argparse, base64, hashlib, json, math, random, shutil, os
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from fence_routes import FARM_GATES,clear_fence_routes
ROOT=Path(__file__).resolve().parents[1]
NAMES=['Cây tán rộng','Cây tán hẹp','Cây khô','Bụi cây','Nhà mái rơm','Đống rơm','Cối xay gió','Quầy mái xanh','Xe hàng','Cổng đá tròn','Bệ rune lớn','Bệ rune nhỏ','Thùng gỗ','Thùng rượu','Biển gỗ','Đá lớn','Đá nhỏ','Đống củi','Hàng rào ngang','Hàng rào dọc','Ô đất trồng','Luống hoa tím','Hoa trắng','Hoa vàng cam']

def write(path,obj):
 path.parent.mkdir(parents=True,exist_ok=True);path.write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n')
def alpha_objects(path,count,columns):
 image=Image.open(path).convert('RGBA'); a=np.asarray(image)
 labels,n=ndimage.label(a[:,:,3]>90)
 found=[]
 for i,s in enumerate(ndimage.find_objects(labels)):
  if s is not None and int((labels[s]==i+1).sum())>400:
   box=(s[1].start,s[0].start,s[1].stop,s[0].stop);found.append(box)
 if len(found)!=count: raise ValueError(f'{path}: expected {count} isolated objects, found {len(found)}')
 found.sort(key=lambda b:(b[1]+b[3])/2)
 ordered=[]
 for start in range(0,count,columns): ordered+=sorted(found[start:start+columns],key=lambda b:(b[0]+b[2])/2)
 for box in ordered:
  x0,y0,x1,y1=box; pad=10
  crop=image.crop((max(0,x0-pad),max(0,y0-pad),min(image.width,x1+pad),min(image.height,y1+pad)))
  # Cropping already authored transparent PNGs. No matte/color replacement.
  yield crop,list(box)

def assets():
 previous=json.loads((ROOT/'assets/catalog.json').read_text()) if (ROOT/'assets/catalog.json').exists() else {}
 catalog={'version':1,'icon':[],'bridge':[],'stairs':[],'imageOrigin':'AI reconstruction of user reference; not pixel-exact extraction from flattened JPEG'}
 for category,name,count,cols in [('icon','decoration-ai.png',24,6),('bridge','bridge-ai.png',4,2),('stairs','stairs-ai.png',4,2)]:
  for index,(image,box) in enumerate(alpha_objects(ROOT/'authoring/source'/name,count,cols),1):
   path=ROOT/'assets'/category/f'{index}.png';path.parent.mkdir(parents=True,exist_ok=True);image.save(path)
   anchor=[.5,.93] if category=='icon' else [.5,.5]
   if category=='icon' and index in [19,20,21,22,23,24]:anchor=[.5,.5]
   entry={'id':index,'file':f'assets/{category}/{index}.png','size':[image.width,image.height],'anchor':anchor,'sourceBox':box,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
   if category=='icon':
    entry['name']=NAMES[index-1];entry['solid']=index in [1,2,3,5,7,8,9,10,11,13,14,15,16,17,18]
   else:entry.update(name=f'{category} {index}',orientation='horizontal' if category=='bridge' and index<=2 else 'vertical' if category=='bridge' else 'front' if index<=2 else 'diagonal_left' if index==3 else 'diagonal_right')
   old_entry=next((e for e in previous.get(category,[]) if e['id']==index),{})
   if 'animation' in old_entry:entry['animation']=old_entry['animation']
   catalog[category].append(entry)
 for entry in catalog['bridge']:
  image=Image.open(ROOT/entry['file'])
  vertical=entry['orientation']=='vertical'
  cap=min(round(image.height*.20),round(image.width*.55)) if vertical else round(image.width*.22)
  boxes=[('left',(0,0,image.width,cap)),('middle',(0,cap,image.width,image.height-cap)),('right',(0,image.height-cap,image.width,image.height))] if vertical else [('left',(0,0,cap,image.height)),('middle',(cap,0,image.width-cap,image.height)),('right',(image.width-cap,0,image.width,image.height))]
  for part,box in boxes:
   piece=image.crop(box)
   if vertical:piece=piece.transpose(Image.Transpose.ROTATE_90)
   p=ROOT/'assets/bridge/parts'/str(entry['id'])/f'{part}.png';p.parent.mkdir(parents=True,exist_ok=True);piece.save(p)
  entry['parts']={part:f'assets/bridge/parts/{entry["id"]}/{part}.png' for part in ['left','middle','right']}
 # Extra map themes append stable IDs; rebuilding the base must never discard them.
 for category,base_count in [('icon',24),('bridge',4),('stairs',4)]:
  catalog[category].extend(e for e in previous.get(category,[]) if e['id']>base_count)
 write(ROOT/'assets/catalog.json',catalog)
 # Human-readable numbered index, separate from sprites used by the game.
 sheet=Image.new('RGB',(960,math.ceil(len(catalog['icon'])/6)*190),(29,35,40)); d=ImageDraw.Draw(sheet)
 try: font=ImageFont.truetype('DejaVuSans.ttf',13)
 except OSError: font=ImageFont.load_default()
 for i,entry in enumerate(catalog['icon']):
  icon=Image.open(ROOT/entry['file']);icon.thumbnail((140,140),Image.Resampling.LANCZOS)
  x=(i%6)*160+(160-icon.width)//2;y=(i//6)*190+8
  sheet.paste(icon,(x,y),icon);d.text(((i%6)*160+8,(i//6)*190+155),f'{entry["id"]}. {entry["name"]}',font=font,fill=(225,231,232))
 sheet.save(ROOT/'verification/icon-index.png')
 write(ROOT/'authoring/source/provenance.json',{'reference':'reference-map.jpg','decorations':'decoration-ai.png','bridges':'bridge-ai.png','stairs':'stairs-ai.png','sprites':32,'method':'Image model creates/cleans transparent atlases; alpha connected components locate each sprite; stable IDs assigned by row/column; terrain rebuilt from recipe, never uses flattened reference as background'})
 return catalog

def polygon(points,w,h):
 image=Image.new('L',(w,h));ImageDraw.Draw(image).polygon(points,fill=255);return np.asarray(image)>0

def model(seed,out,prune_fences=True):
 w,h=1280,720;nx,ny=w//4,h//4;n=(nx+1)*(ny+1);rng=random.Random(seed)
 sand=polygon([(72,345),(221,345),(260,309),(279,272),(326,239),(409,246),(419,302),(475,381),(466,423),(443,564),(411,641),(356,657),(341,691),(234,686),(211,702),(153,704),(130,680),(73,672),(86,609),(60,575),(78,484),(61,435)],w,h)
 road=polygon([(472,389),(742,387),(746,350),(988,350),(991,135),(1040,130),(1051,300),(1039,352),(1180,348),(1210,372),(1191,410),(968,409),(960,459),(916,561),(901,672),(882,720),(835,720),(852,647),(869,558),(900,501),(910,410),(740,410),(733,435),(472,441)],w,h)
 river=polygon([(612,-1),(704,-1),(699,63),(709,140),(693,242),(690,303),(670,334),(634,343),(639,426),(653,450),(651,550),(690,592),(686,661),(702,690),(710,721),(617,721),(609,675),(624,634),(624,615),(601,590),(591,491),(596,445),(583,399),(589,354),(566,326),(589,297),(595,198),(591,129),(596,58)],w,h)
 river|=polygon([(0,0),(30,0),(30,90),(18,157),(18,313),(21,486),(31,572),(15,665),(7,720),(0,720)],w,h)
 cliffs=polygon([(42,4),(463,4),(468,37),(452,60),(382,65),(305,64),(199,63),(71,47),(45,37)],w,h)
 cliffs|=polygon([(903,4),(1070,4),(1089,28),(1173,50),(1181,184),(1230,211),(1279,211),(1279,290),(1197,286),(1162,233),(1155,124),(1070,83),(912,78)],w,h)
 # Other seeds shift the central river and change grass theme, while reusing all asset IDs.
 if seed != 862:
  ry,rx=np.mgrid[:h,:w]
  phase=(seed%97)/97*math.tau
  shift=(12+seed%13)*np.sin(ry/120+phase)
  warped=ndimage.map_coordinates(river.astype(float),[ry,rx-shift],order=0,mode='nearest')>.5
  river=np.where((rx>500)&(rx<780),warped,river)
 grass_palette=1 if seed==862 else [1,6,7][seed%3]
 # Multi-scale contour perturbation stays in world coordinates, independent of seed stroke count.
 yy,xx=np.mgrid[:h,:w];jitter=1.7*np.sin(xx*.095+yy*.065)+1.2*np.sin(xx*.041-yy*.076)
 dirt=sand|road;distance=ndimage.distance_transform_edt(dirt)-ndimage.distance_transform_edt(~dirt)+jitter
 coverage=np.clip(.5-distance/4,0,1)
 height=np.zeros((ny+1,nx+1),dtype=np.uint8);mat=height.copy();surface=height.copy();ground=np.full_like(height,255);tint=np.full_like(height,grass_palette);gm=height.copy()
 for y in range(ny+1):
  py=min(h-1,y*4)
  for x in range(nx+1):
   px=min(w-1,x*4);ground[y,x]=round(coverage[py,px]*255)
   if sand[py,px]:gm[y,x]=3
   if cliffs[py,px] and 0<x<nx and 0<y<ny:height[y,x]=2;mat[y,x]=2;surface[y,x]=grass_palette if grass_palette<=3 else grass_palette+22
 # Open a corridor beneath the stair ramp so the old vertical wall does not block it.
 for y in range(ny+1):
  for x in range(nx+1):
   if 378 <= x*4 <= 426 and 48 <= y*4 <= 134:
    height[y,x]=mat[y,x]=surface[y,x]=0
 # Normalized one-hot ground weights; native shader smoothly interpolates nodes/materials.
 blend=np.zeros((n,21),dtype=np.uint8);blend[np.arange(n),gm.ravel()]=255
 wnx,wny=w//16,h//16;water=np.zeros((5,wny+1,wnx+1),dtype=np.uint8);flow=water.copy()
 for y in range(wny+1):
  for x in range(wnx+1):
   py=min(h-1,y*16);px=min(w-1,x*16)
   if river[py,px] and height[min(ny,y*4),min(nx,x*4)]==0:water[0,y,x]=3;flow[0,y,x]=1
 state={'version':8,'grid':{'nx':nx,'ny':ny,'cell':4,'step':36},'waterGrid':{'nx':wnx,'ny':wny,'cell':16,'levels':5}}
 for key,a in [('height',height),('material',mat),('surface',surface),('ground',ground),('grassTint',tint),('groundMaterial',gm),('water',water),('flow',flow)]:state[key]=a.ravel().astype(int).tolist()
 state['groundBlend']=base64.b64encode(blend.tobytes()).decode()
 out.mkdir(parents=True,exist_ok=True);(out/'terrain-v8.json').write_text(json.dumps(state,separators=(',',':')))
 for name,a in [('grass-mask',ground),('cliff-height',height),('sand-mask',sand),('road-mask',road),('water-mask',river)]:
  b=a if a.dtype==np.uint8 else a.astype('uint8')*255
  if name=='cliff-height':b=a*60
  Image.fromarray(b).save(out/(name+'.png'))
 objects=[]
 def add(id,x,y,width,layer='Decorations',floor=None,height_pixels=None):
  if floor is None:floor=int(height[min(ny,max(0,round(y/4))),min(nx,max(0,round(x/4)))])
  objects.append({'instance':f'{layer.lower()}-{len(objects)+1:04d}','asset':f'icon:{id}','point':[round(x,2),round(y,2)],'floor':floor,'width':width,'layer':layer,**({'height':height_pixels} if height_pixels else {})})
 # Layout anchors echo the reference; artwork is reconstructed into independent PNGs.
 for i,x,y,width in [(7,111,335,108),(8,482,359,83),(9,762,302,84),(10,1018,165,81),(5,1134,313,87),(11,1187,415,116),(12,1080,449,58),(15,942,289,45),(13,1133,465,36),(14,1181,464,23),(13,1123,579,31),(14,1128,602,22),(6,774,467,47),(6,1126,223,44),(6,1163,553,36),(16,552,505,50),(16,476,228,45),(17,960,705,36),(18,1019,699,35)]:add(i,x,y,width)
 trees=[(70,100,107),(210,117,95),(327,99,93),(381,25,86),(490,24,84),(562,32,67),(83,179,101),(278,174,106),(730,70,99),(1173,75,104),(1231,133,106),(1264,187,113),(476,626,113),(576,658,109),(709,658,109),(451,688,100),(1063,578,103),(1251,640,118),(1228,545,109),(1210,708,112),(129,714,117),(30,704,128),(315,739,127),(835,730,122)]
 for j,(x,y,width) in enumerate(trees):add(1 if j%3 else 2,x,min(705,y),width,'Trees')
 for x,y,width in [(211,189,41),(34,246,50),(294,222,43),(546,137,39),(573,701,43),(782,127,40),(855,138,43)]:add(3,x,y,width,'Trees')
 for x,y,width in [(228,215,28),(428,175,26),(440,283,29),(898,254,25),(766,601,28),(459,518,20)]:add(4,x,y,width)
 # Independent crop beds/flowers, not baked into terrain.
 for row in range(7):
  for col in range(7):
   x=169+col*36;y=442+row*27
   add(21,x,y,37,'Farm',0,29)
   if (row,col) in {(0,0),(0,1),(0,4),(0,5),(2,1),(2,2),(2,3),(4,3),(4,4),(5,0),(5,2),(6,4)}:add(22,x,y-2,34,'Farm',0,20)
 for x in range(166,419,62):add(19,x,416,66,'Fences',0,16);add(19,x,643,66,'Fences',0,16)
 for y in range(444,625,42):add(20,139,y,12,'Fences',0,42);add(20,415,y,12,'Fences',0,42)
 for x in range(777,1270,65):add(19,x,490,68,'Fences',0,15)
 for y in range(347,491,41):add(20,1263,y,12,'Fences',0,43)
 # Reproducible scatter obeys grass/river/cliff/path masks and stays clear of large props.
 planted=[]
 for attempt in range(1000):
  if len(planted)>=65:break
  x,y=rng.uniform(52,w-35),rng.uniform(85,h-30);px,py=int(x),int(y)
  if dirt[py,px] or river[py,px] or cliffs[py,px]:continue
  if any((x-o['point'][0])**2+(y-o['point'][1])**2<max(14,o['width']*.30)**2 for o in objects):continue
  if any((x-a)**2+(y-b)**2<22**2 for a,b in planted):continue
  planted.append((x,y));add(23 if len(planted)%3 else 24,x,y,rng.uniform(9,16),'Flowers',0)
 # Auto bridge: find contiguous water span at the recipe's road crossing, then overlap dry banks.
 cross_y=416;wet=np.flatnonzero(river[cross_y]);groups=np.split(wet,np.flatnonzero(np.diff(wet)>1)+1)
 crossing=min([g for g in groups if len(g)>12],key=lambda g:abs(float(g.mean())-620))
 start=[int(crossing[0])-26,cross_y];end=[int(crossing[-1])+26,cross_y]
 bridges=[{'instance':'river-bridge-1','style':1,'start':start,'end':end,'width':70,'floor':0,'bank_overlap':26,'autoDetected':True}]
 stairs=[{'instance':'north-stairs-1','asset':'stairs:1','start':[402,132],'end':[402,44],'width':48,'from_floor':0,'to_floor':2}]
 fence_report=None
 if prune_fences:objects,fence_report=clear_fence_routes(objects,road,river)
 layout={'version':1,'seed':seed,'size':[w,h],'terrain':'terrain.zip','catalog':Path(os.path.relpath(ROOT/'assets/catalog.json',out)).as_posix(),'height_scale':2.0,'objects':objects,'bridges':bridges,'stairs':stairs,'sourceReference':'authoring/source/reference-map.jpg','layers':['Terrain','Water','Trees','Decorations','Farm','Fences','Flowers','Bridges','Stairs'],'method':'recipe reconstruction; reusable AI sprites with alpha; no flattened reference background'}
 if fence_report is not None:layout.update(fenceGates=FARM_GATES,fenceRouting=fence_report)
 write(out/'layout.json',layout)
 write(out/'recipe-report.json',{'seed':seed,'decorations':len(objects),'uniqueIcons':24,'bridges':len(bridges),'stairs':len(stairs),'bridgeDetection':'water-mask contiguous row run + bank overlap','sourceDimensions':[w,h],'terrainJSONVersion':8,'fenceRouting':fence_report})
 return state,layout

def main():
 p=argparse.ArgumentParser();p.add_argument('--seed',type=int,default=862);p.add_argument('--output',default='maps/village');p.add_argument('--skip-assets',action='store_true');args=p.parse_args()
 if not args.skip_assets:assets()
 state,layout=model(args.seed,ROOT/args.output)
 c=json.loads((ROOT/'assets/catalog.json').read_text())
 print(json.dumps({'map':args.output,'seed':args.seed,'objects':len(layout['objects']),'icons':len(c['icon']),'bridges':len(c['bridge']),'stairs':len(c['stairs']),'terrainVersion':8}))
if __name__=='__main__':main()

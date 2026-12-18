#!/usr/bin/env python3
"""Append art IDs without renumbering; construct a Vietnamese tropical village recipe."""
import argparse, base64, hashlib, json, math, os, random
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from build_village import ROOT, assets, alpha_objects, model, polygon, write
from fence_routes import FARM_GATES,clear_fence_routes
from ground_variation import natural_ground

NAMES=['Cây đa rễ buông','Bụi tre','Cây chuối','Cây dừa','Nhà mái rạ','Đình mái ngói','Cổng làng gạch','Guồng nước gỗ','Quầy chợ mái rạ','Xe bò chở rơm','Thuyền gỗ','Sen và lá súng','Ô ruộng lúa nước','Bù nhìn nón lá','Bia thờ đá','Lư hương đồng']

def grouped_sprites():
 image=Image.open(ROOT/'authoring/source/tropical-decoration-ai.png').convert('RGBA');a=np.array(image)
 labels,n=ndimage.label(a[:,:,3]>90)
 # Disconnected lotus leaves belong to one asset. Assign components to authored slots;
 # do not cut a canopy at a grid boundary or lose floating leaves/flames.
 centers=np.array([(240,162),(614,157),(961,162),(1337,157),(204,442),(624,428),(1003,431),(1340,447),(222,662),(661,661),(1004,671),(1338,685),(234,895),(621,877),(1005,891),(1347,899)])
 assignment=np.zeros(n+1,dtype=np.uint8)
 for i,box in enumerate(ndimage.find_objects(labels),1):
  if box is None:continue
  yy,xx=np.nonzero(labels[box]==i)
  if len(xx)<5:continue
  center=np.array([xx.mean()+box[1].start,yy.mean()+box[0].start])
  assignment[i]=int(np.argmin(np.sum(((centers-center)/[370,230])**2,axis=1)))+1
 # Preserve original RGBA including alpha fringe. The nearest opaque component
 # assigns antialias/shadow pixels without replacing colors or adding a matte.
 nearest=ndimage.distance_transform_edt(labels==0,return_distances=False,return_indices=True)
 groups=assignment[labels[nearest[0],nearest[1]]]
 for slot in range(1,17):
  mask=(groups==slot)&(a[:,:,3]>90);yy,xx=np.nonzero(mask)
  if len(xx)<400:raise ValueError(f'Missing tropical sprite {slot}')
  box=[max(0,int(xx.min())-10),max(0,int(yy.min())-10),min(image.width,int(xx.max())+11),min(image.height,int(yy.max())+11)]
  x0,y0,x1,y1=box;crop=a[y0:y1,x0:x1].copy();crop[:,:,3][groups[y0:y1,x0:x1]!=slot]=0
  yield Image.fromarray(crop),box

def index_sheet(catalog):
 sheet=Image.new('RGB',(1120,math.ceil(len(catalog['icon'])/7)*180),(25,32,37));d=ImageDraw.Draw(sheet)
 try:font=ImageFont.truetype('DejaVuSans.ttf',12)
 except OSError:font=ImageFont.load_default()
 for n,e in enumerate(catalog['icon']):
  i=Image.open(ROOT/e['file']);i.thumbnail((144,140),Image.Resampling.LANCZOS)
  x=n%7*160+(160-i.width)//2;y=n//7*180+7
  sheet.paste(i,(x,y),i);d.text((n%7*160+6,n//7*180+150),f'{e["id"]}. {e["name"]}',fill=(229,235,229),font=font)
 sheet.save(ROOT/'verification/icon-index.png')

def append_assets():
 c=assets()
 for id,(i,box) in enumerate(grouped_sprites(),25):
  path=ROOT/f'assets/icon/{id}.png';i.save(path)
  flat=id in [35,36,37]
  entry={'id':id,'name':NAMES[id-25],'file':f'assets/icon/{id}.png','size':list(i.size),'anchor':[.5,.5] if flat else [.5,.94],
   'projection':'ground' if flat else 'billboard','solid':id in [25,28,29,30,31,32,33,34,39,40],
   'sourceBox':box,'sourceSheet':'authoring/source/tropical-decoration-ai.png','sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
  if len(c['icon'])>=id:
   if 'animation' in c['icon'][id-1]:entry['animation']=c['icon'][id-1]['animation']
   c['icon'][id-1]=entry
  else:
   assert len(c['icon'])==id-1
   c['icon'].append(entry)
 bridge,box=next(alpha_objects(ROOT/'authoring/source/bamboo-bridge-ai.png',1,1))
 path=ROOT/'assets/bridge/5.png';bridge.save(path)
 cap=round(bridge.width*.16)
 boxes={'left':(0,0,cap,bridge.height),'middle':(cap,0,bridge.width-cap,bridge.height),'right':(bridge.width-cap,0,bridge.width,bridge.height)}
 parts={}
 for name,b in boxes.items():
  p=ROOT/f'assets/bridge/parts/5/{name}.png';p.parent.mkdir(parents=True,exist_ok=True);bridge.crop(b).save(p);parts[name]=p.relative_to(ROOT).as_posix()
 entry={'id':5,'name':'Cầu tre buộc dây','file':'assets/bridge/5.png','size':list(bridge.size),'anchor':[.5,.5],'orientation':'horizontal','parts':parts,'sourceBox':box,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
 if len(c['bridge'])>=5:c['bridge'][4]=entry
 else:c['bridge'].append(entry)
 write(ROOT/'assets/catalog.json',c);index_sheet(c)
 write(ROOT/'authoring/source/tropical-provenance.json',{'reference':'reference-tropical.jpg','decorationSheet':'tropical-decoration-ai.png','bridgeSheet':'bamboo-bridge-ai.png','appendedIconIDs':[25,40],'appendedBridgeID':5,'keptOriginalIconIDs':[1,24],'method':'AI reconstruction; grouping alpha components including detached lotus leaves; original RGBA preserved; terrain reconstructed separately'})
 return c

def tropical_model(seed,out):
 state,base=model(seed,out,prune_fences=False)
 nx,ny=state['grid']['nx'],state['grid']['ny'];w,h=base['size'];n=(nx+1)*(ny+1)
 height=np.array(state['height'],np.uint8).reshape(ny+1,nx+1)
 # All paths use the warm sand surface seen in the new reference.
 gm=np.array(state['groundMaterial'],np.uint8);ground=np.array(state['ground'],np.uint8)
 gm[ground<220]=3
 # A separate paved temple yard leads into the east bank.
 courtyard=polygon([(748,157),(940,157),(946,253),(748,253)],w,h)
 for y in range(ny+1):
  for x in range(nx+1):
   if courtyard[min(h-1,y*4),min(w-1,x*4)]:
    k=y*(nx+1)+x;ground[k]=0;gm[k]=14
 tint=1 if seed==875 else [1,6,7][seed%3]
 state['grassTint']=[tint]*n
 state['material']=[1 if level else 0 for level in state['height']]
 state['surface']=[(tint if tint<=3 else tint+22) if level else 0 for level in state['height']]
 state['ground']=ground.astype(int).tolist();state['groundMaterial']=gm.astype(int).tolist()
 blend=np.zeros((n,21),np.uint8);blend[np.arange(n),gm]=255;state['groundBlend']=base64.b64encode(blend.tobytes()).decode()
 river=np.array(Image.open(out/'water-mask.png'))>0
 river|=polygon([(0,274),(54,275),(75,278),(105,281),(138,286),(163,301),(163,321),(152,337),(111,333),(90,316),(0,317)],w,h)
 # Map water coverage, including the wheel inlet, remains native animated water.
 water=np.array(state['water'],np.uint8).reshape(5,h//16+1,w//16+1);flow=np.zeros_like(water);water[:]=0
 for y in range(h//16+1):
  for x in range(w//16+1):
   if river[min(h-1,y*16),min(w-1,x*16)] and height[min(ny,y*4),min(nx,x*4)]==0:water[0,y,x]=3;flow[0,y,x]=1
 state['water']=water.ravel().astype(int).tolist();state['flow']=flow.ravel().astype(int).tolist()
 (out/'terrain-v8.json').write_text(json.dumps(state,separators=(',',':')))
 Image.fromarray(river.astype(np.uint8)*255).save(out/'water-mask.png');Image.fromarray(ground.reshape(ny+1,nx+1)).save(out/'grass-mask.png');Image.fromarray(courtyard.astype(np.uint8)*255).save(out/'courtyard-mask.png')
 objects=[];rng=random.Random(seed)
 def add(id,x,y,width,layer='Decorations',hp=None,elevation=None,floor=None):
  x=min(w-1,max(0,x));y=min(h-1,max(0,y))
  level=int(height[min(ny,round(y/4)),min(nx,round(x/4))]) if floor is None else floor
  o={'instance':f'tropical-{layer.lower()}-{len(objects)+1:04d}','asset':f'icon:{id}','point':[round(x,2),round(y,2)],'floor':level,'width':width,'layer':layer}
  if hp is not None:o['height']=hp
  if elevation is not None:o['elevation']=elevation
  objects.append(o)
 # Reuse fences, rocks, bushes, crates, barrels, hay and wildflowers unchanged.
 for o in base['objects']:
  id=int(o['asset'].split(':')[1])
  if id in [4,6,12,13,14,16,17,18,19,20,23,24]:
   q=o.copy();q['instance']=f'tropical-reused-{len(objects)+1:04d}';objects.append(q)
 # Distinctive tropical buildings and props, independent of grass/river meshes.
 for id,x,y,width in [(25,138,185,252),(25,1200,382,247),(29,316,186,142),(29,1112,245,85),
  (30,843,193,179),(31,1018,190,153),(33,480,365,183),(34,780,328,137),(39,1182,424,60),
  (40,843,237,28),(30,788,608,172),(30,1063,616,178),(29,1205,703,132),(38,137,586,36),
  (32,119,319,104)]:add(id,x,y,width,'Trees' if id==25 else 'Decorations')
 # Palms have small trunks; foliage is placed separately and can be hidden as one layer.
 for id,x,y,width in [(28,729,146,80),(28,755,85,79),(27,744,245,73),(27,512,136,75),(27,553,136,70),
  (28,722,669,79),(28,595,712,88),(28,555,658,80),(28,581,592,75),(28,849,714,83),
  (27,770,704,80),(27,1250,189,85),(27,1225,112,86),(26,383,132,73),(26,591,60,74),
  (26,801,63,80),(26,839,42,80),(26,51,266,76),(26,35,692,91),(26,463,703,89),
  (26,524,712,91),(26,392,695,90),(26,1193,682,88),(26,1238,602,90),(26,1260,79,96)]:add(id,x,y,width,'Trees')
 for x,y in [(210,486),(344,486),(210,597),(344,597)]:add(37,x,y,128,'Farm',hp=101,elevation=1.2,floor=0)
 # Water-bound decorations are anchored to the detected native water span, not fixed X.
 def center(y):
  wet=np.flatnonzero(river[int(y)]);groups=np.split(wet,np.flatnonzero(np.diff(wet)>1)+1)
  run=min([g for g in groups if len(g)>12],key=lambda g:abs(g.mean()-640))
  return float(run.mean()),run
 for y in [118,303,511,675]:
  x,run=center(y);add(36,x,y,min(45,len(run)*.68),'Decorations',hp=30,elevation=2.2,floor=0)
 x,run=center(277);add(35,min(x+len(run)*.22,float(run[-1])-14),277,25,'Decorations',hp=80,elevation=2.3,floor=0)
 # Extra hay mound and logs tie the courtyard/market to existing icon material.
 for id,x,y,width in [(6,776,483,67),(6,429,150,60),(6,274,221,62),(18,1098,272,48),(18,1105,310,42)]:add(id,x,y,width)
 for j in range(7):
  x=rng.uniform(19,66);y=rng.uniform(410,691)
  add(26,x,y,rng.uniform(48,72),'Trees')
 _,run=center(416)
 bridges=[{'instance':'bamboo-river-bridge','style':5,'start':[int(run[0])-26,416],'end':[int(run[-1])+26,416],'width':75,'floor':0,'bank_overlap':26,'autoDetected':True}]
 road=np.array(Image.open(out/'road-mask.png'))>0
 objects,fence_report=clear_fence_routes(objects,road,river)
 base.update(name='Làng tre và đình mái ngói',theme='tropical',objects=objects,bridges=bridges,sourceReference='authoring/source/reference-tropical.jpg',method='tropical recipe; append icon IDs 25–40 and bridge style 5, reuse old art; terrain rebuilt independently')
 base.update(fenceGates=FARM_GATES,fenceRouting=fence_report)
 ground,earth,ground_report=natural_ground(state,objects,seed,river)
 (out/'terrain-v8.json').write_text(json.dumps(state,separators=(',',':')))
 Image.fromarray(ground).save(out/'grass-mask.png')
 Image.fromarray(earth.astype(np.uint8)*255).save(out/'earth-patches-mask.png')
 write(out/'ground-variation-report.json',ground_report)
 write(out/'layout.json',base)
 used=sorted({int(o['asset'].split(':')[1]) for o in objects})
 write(out/'recipe-report.json',{'seed':seed,'theme':'tropical','decorations':len(objects),'usedIconIDs':used,'reusedIconIDs':[i for i in used if i<=24],'newIconIDs':[i for i in used if i>=25],'bridgeStyle':5,'paddyTiles':4,'lotusClusters':4,'boat':1,'nativeWaterWheelInlet':True,'nativeJSONVersion':8,'fenceRouting':fence_report})
 return state,base

def main():
 p=argparse.ArgumentParser();p.add_argument('--seed',type=int,default=875);p.add_argument('--output',default='maps/tropical_village');a=p.parse_args()
 catalog=append_assets();_,layout=tropical_model(a.seed,ROOT/a.output)
 print(json.dumps({'theme':'tropical','map':a.output,'seed':a.seed,'objects':len(layout['objects']),'catalogIcons':len(catalog['icon']),'bridgeStyles':len(catalog['bridge'])}))
if __name__=='__main__':main()

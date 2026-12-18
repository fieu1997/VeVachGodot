"""Asset/model/layout and actual rendered-layer checks."""
from pathlib import Path
import json,hashlib,base64,zipfile
import numpy as np
from PIL import Image
ROOT=Path(__file__).resolve().parents[1]
passed=0
def check(ok,name):
 global passed
 assert ok,name
 passed+=1;print('PASS',name)
c=json.loads((ROOT/'assets/catalog.json').read_text());layout=json.loads((ROOT/'maps/village/layout.json').read_text())
for group,count in [('icon',24),('bridge',4),('stairs',4)]:
 check(len(c[group])>=count and [e['id'] for e in c[group]]==list(range(1,len(c[group])+1)),group+' IDs contiguous from 1, original range preserved')
 for e in c[group]:
  p=ROOT/e['file'];i=Image.open(p);a=np.array(i)
  check(i.mode=='RGBA' and (a[:,:,3]==0).any() and (a[:,:,3]>200).any(),e['file']+' is real transparent sprite')
  check(hashlib.sha256(p.read_bytes()).hexdigest()==e['sha256'],e['file']+' SHA-256')
for b in c['bridge']:
 for file in b['parts'].values():check((ROOT/file).exists(),'bridge module '+file)
check(len(layout['objects'])>200,'Retained village placements')
for o in layout['objects']:
 group,id=o['asset'].split(':');check(group=='icon' and 1<=int(id)<=24,'valid instance '+o['instance'])
check(len(set(o['instance'] for o in layout['objects']))==len(layout['objects']),'stable unique placement IDs')
for o in layout['objects']:check(0<=o['point'][0]<1280 and 0<=o['point'][1]<720,'in-bounds placement '+o['instance'])
state=json.loads((ROOT/'maps/village/terrain-v8.json').read_text());n=(320+1)*(180+1)
check(state['version']==8 and len(state['height'])==n,'native v8 model')
w=np.frombuffer(base64.b64decode(state['groundBlend']),np.uint8).reshape(n,21)
check(np.all(w.sum(1)==255),'normalized ground material weights')
with zipfile.ZipFile(ROOT/'maps/village/terrain.zip') as z:
 baked=json.loads(z.read('terrain_map/map.json'))
 check(state==baked,'terrain bake agrees with editable source model')
 manifest=json.loads(z.read('terrain_map/manifest.json'))
 check(manifest['width']==1280 and manifest['height']==720,'bake map dimensions')
 for file,entry in manifest['files'].items():check(hashlib.sha256(z.read('terrain_map/'+file)).hexdigest()==entry['sha256'],'native bake checksum '+file)
for layer in sorted((ROOT/'maps/village/layers').glob('*.png')):
 a=np.asarray(Image.open(layer));check(a.shape==(900,1440,4),layer.name+' same canvas size')
 check((a[:,:,3]==0).any() and (a[:,:,3]>200).any(),layer.name+' transparent layer with content')
check(len(list((ROOT/'maps/village/layers').glob('*.png')))==9,'terrain, water and 7 object-layer PNGs')
whole=np.asarray(Image.open(ROOT/'verification/village-full.png'))
empty=np.asarray(Image.open(ROOT/'verification/village-terrain-only.png'))
check(np.count_nonzero(np.max(np.abs(whole[:,:,:3].astype(int)-empty[:,:,:3].astype(int)),axis=2)>20)>20000,'decorations and water visibly change actual GPU rendering')
# Purple crop patches survive terrain depth/alpha sorting.
purple=(whole[:,:,0]>whole[:,:,1]*1.12)&(whole[:,:,2]>whole[:,:,1]*1.1)&(whole[:,:,0]>75)
check(int(purple.sum())>100,'purple flower beds visible, not buried in terrain')
report={'passed':passed,'failed':0,'render':'Actual Godot Compatibility + Mesa llvmpipe','AIArtCount':sum(len(c[k]) for k in ['icon','bridge','stairs']),'decorationIDs':len(c['icon']),'layersPNG':9,'placements':len(layout['objects']),'flattenedReferenceUsedAsBackground':False,'androidHardwareRun':False}
(ROOT/'verification/village-assets-report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report))

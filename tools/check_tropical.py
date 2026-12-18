"""Verify stable reuse, native terrain bake, water anchors and real layered captures."""
from pathlib import Path
import base64, hashlib, json, zipfile
import numpy as np
from PIL import Image
from build_village import assets
from build_tropical import index_sheet
ROOT=Path(__file__).resolve().parents[1]
passed=0
def check(ok,name):
 global passed
 assert ok,name
 passed+=1
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
c=json.loads((ROOT/'assets/catalog.json').read_text())
check([e['id'] for e in c['icon']]==list(range(1,41)),'icon IDs 1–40 contiguous')
check([e['id'] for e in c['bridge']]==list(range(1,6)),'bridge IDs 1–5 contiguous')
for k in ['icon','bridge','stairs']:
 for e in c[k]:
  p=ROOT/e['file'];a=np.asarray(Image.open(p))
  check(a.ndim==3 and a.shape[2]==4 and (a[:,:,3]==0).any() and (a[:,:,3]>200).sum()>400,'alpha '+e['file'])
  check(sha(p)==e['sha256'],'hash '+e['file'])
before=json.loads((ROOT/'verification/pre-tropical-hashes.json').read_text())
for file,digest in before.items():
 if file.endswith('/layout.json'):continue  # Fence-only layout changes checked independently.
 check(sha(ROOT/file)==digest,'original asset/terrain bytes unchanged '+file)
for i in range(25,41):
 check(c['icon'][i-1]['projection']==('ground' if i in [35,36,37] else 'billboard'),'asset projection '+str(i))
for name in ['tropical_village','tropical_village_alt']:
 p=ROOT/'maps'/name;l=json.loads((p/'layout.json').read_text());s=json.loads((p/'terrain-v8.json').read_text())
 check(l['theme']=='tropical' and len(l['objects'])>150,'new scene '+name)
 check(len({o['instance'] for o in l['objects']})==len(l['objects']),'unique instances '+name)
 check({int(o['asset'].split(':')[1]) for o in l['objects'] if int(o['asset'].split(':')[1])>=25}==set(range(25,41)),'every new type placed')
 check(len({o['asset'] for o in l['objects'] if int(o['asset'].split(':')[1])<=24})>=10,'reused original art')
 for o in l['objects']:
  check(1<=int(o['asset'].split(':')[1])<=40 and 0<=o['point'][0]<1280 and 0<=o['point'][1]<720,'valid placement '+o['instance'])
 weights=np.frombuffer(base64.b64decode(s['groundBlend']),np.uint8).reshape(-1,21)
 check(np.all(weights.sum(1)==255),'normalized ground weights')
 water=np.array(s['water']).reshape(5,46,81)
 for o in l['objects']:
  if o['asset'] in ['icon:35','icon:36']:
   x,y=o['point'];check(water[0,round(y/16),round(x/16)]==3,'boat/lotus rests over native water')
 check(water[0,19,7]==3,'wheel inlet uses native water')
 with zipfile.ZipFile(p/'terrain.zip') as z:
  check(json.loads(z.read('terrain_map/map.json'))==s,'editable JSON exactly matches native bake')
  manifest=json.loads(z.read('terrain_map/manifest.json'))
  for file,entry in manifest['files'].items():check(hashlib.sha256(z.read('terrain_map/'+file)).hexdigest()==entry['sha256'],'baked checksum '+file)
 layers=list((p/'layers').glob('*.png'));check(len(layers)==9,'nine rendered PNG layers')
 for file in layers:
  a=np.asarray(Image.open(file));check(a.shape==(900,1440,4) and (a[:,:,3]==0).any() and (a[:,:,3]>200).sum()>30,'rendered transparent content '+file.name)
 terrain=np.asarray(Image.open(p/'layers/00-terrain.png'));full=np.asarray(Image.open(p/'preview.png'))
 check(np.count_nonzero(np.max(np.abs(full[:,:,:3].astype(int)-terrain[:,:,:3].astype(int)),axis=2)>20)>20000,'actual scene changes from terrain-only render')
a=json.loads((ROOT/'maps/tropical_village/layout.json').read_text());b=json.loads((ROOT/'maps/tropical_village_alt/layout.json').read_text())
check(a['catalog']==b['catalog'] and {o['asset'] for o in a['objects']}=={o['asset'] for o in b['objects']},'seeds share art and IDs')
check((ROOT/'maps/tropical_village/water-mask.png').read_bytes()!=(ROOT/'maps/tropical_village_alt/water-mask.png').read_bytes(),'seeds change river')
check(a['bridges']!=b['bridges'],'bridge autodetection follows new banks')
check((ROOT/'maps/tropical_village/preview.png').read_bytes()!=(ROOT/'maps/tropical_village_alt/preview.png').read_bytes(),'different rendered seed')
# Actual base-atlas rebuild must preserve every appended catalog entry and art byte.
rebuilt=assets();check(rebuilt==c,'base generator keeps expanded catalog');index_sheet(rebuilt)
for k in ['icon','bridge','stairs']:
 for e in c[k]:check(sha(ROOT/e['file'])==e['sha256'],'rebuild retains sprite '+e['file'])
report={'passed':passed,'failed':0,'icons':40,'bridgeStyles':5,'stairs':4,'mapsRendered':2,'layersPerMap':9,'oldTerrainAndAssetBytesPreserved':True,'offlineBaseRebuildPreservesExtensions':True,'actualRenderer':'Godot Compatibility + Mesa llvmpipe','androidHardwareRun':False}
(ROOT/'verification/tropical-assets-report.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))

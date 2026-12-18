"""Independent raster passage and unchanged-content checks for all shipped maps."""
from pathlib import Path
import json,hashlib,math,gzip
import numpy as np
from PIL import Image,ImageDraw
from scipy import ndimage
ROOT=Path(__file__).resolve().parents[1]
passed=0
def check(ok,label):
 global passed
 assert ok,label
 passed+=1
def raster_fences(objects,size):
 image=Image.new('L',size);draw=ImageDraw.Draw(image)
 for o in objects:
  if o['layer']!='Fences':continue
  x,y=o['point'];a=o['width']/2;b=o.get('height',16)/2
  draw.rectangle((math.floor(x-a),math.floor(y-b),math.ceil(x+a),math.ceil(y+b)),fill=255)
 return np.asarray(image)>0
before=json.loads((ROOT/'verification/pre-fence-layouts.json').read_text())
records=[]
for name,old in before.items():
 p=ROOT/'maps'/name;new=json.loads((p/'layout.json').read_text());road=np.asarray(Image.open(p/'road-mask.png'))>0
 orig={o['instance']:o for o in old['objects']};retained={o['instance']:o for o in new['objects']}
 removed=[o for k,o in orig.items() if k not in retained]
 check(len(removed)==3 and all(o['layer']=='Fences' for o in removed),'only three blocking fence pieces removed '+name)
 for k,o in retained.items():check(orig[k]==o,'stable object identity and placement '+k)
 ignored={'objects','fenceRouting','fenceGates'}
 check({k:v for k,v in old.items() if k not in ignored}=={k:v for k,v in new.items() if k not in ignored},'all other layout fields kept')
 old_fences=raster_fences(old['objects'],tuple(old['size']));fences=raster_fences(new['objects'],tuple(new['size']))
 distance=ndimage.distance_transform_edt(~fences)
 check(not np.any(road & (distance<=12)),'road has player clearance around every fence')
 old_walk=road & (ndimage.distance_transform_edt(~old_fences)>12)
 new_walk=road & (distance>12)
 old_parts=ndimage.label(old_walk)[1];new_parts=ndimage.label(new_walk)[1]
 check(old_parts>new_parts and new_parts==1,'road network no longer split by fence')
 check(int((old_fences&road).sum())>0,'original blockage reproduced')
 for y in range(401,432):check(distance[y,290]>12,'farm entry admits a 24-unit-wide actor')
 check(new['fenceRouting']['kept']==sum(o['layer']=='Fences' for o in new['objects']),'report agrees with actual placements')
 check(new['bridges']==old['bridges'] and new['stairs']==old['stairs'],'bridge and stairs preserved')
 records.append({'map':name,'beforePlacements':len(old['objects']),'afterPlacements':len(new['objects']),'oldRoadComponents':old_parts,'newRoadComponents':new_parts,'fences':new['fenceRouting']})
for path,digest in json.loads((ROOT/'verification/pre-fence-terrain-hashes.json').read_text()).items():
 if '/tropical_village' in path:
  # Natural ground intentionally changes coverage, palettes, and the baked cache.
  # Independently verify the unchanged native geometry/water against the snapshot.
  if path.endswith('terrain-v8.json'):
   with gzip.open(ROOT/'verification/pre-natural-ground.json.gz','rt') as f:baseline=json.load(f)
   name=Path(path).parent.name;s=json.loads((ROOT/path).read_text())
   for field in ['grid','waterGrid','height','material','surface','water','flow']:
    check(s[field]==baseline[name][field],'native geometry/water preserved '+name+'/'+field)
  continue
 check(hashlib.sha256((ROOT/path).read_bytes()).hexdigest()==digest,'terrain source and baked ZIP unchanged '+path)
report={'passed':passed,'failed':0,'playerRadius':12,'onlyFencePlacementsRemoved':True,'otherObjectIDsAndPositionsPreserved':True,'oldVillageTerrainBytesPreserved':True,'tropicalGeometryAndWaterPreserved':True,'intentionalTropicalGroundVariation':True,'maps':records}
(ROOT/'verification/fence-routes-report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n');print(json.dumps(report,indent=2))

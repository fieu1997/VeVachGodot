"""Verify intentional ground changes, reproducibility, and preserved routes/geometry."""
import base64,gzip,hashlib,json
from pathlib import Path
import numpy as np
from PIL import Image
from ground_variation import natural_ground

ROOT=Path(__file__).resolve().parents[1]
with gzip.open(ROOT/'verification/pre-natural-ground.json.gz','rt') as f:before=json.load(f)
passed=0;records=[]
def check(ok,label):
 global passed
 assert ok,label
 passed+=1
for name,old in before.items():
 p=ROOT/'maps'/name;s=json.loads((p/'terrain-v8.json').read_text());layout=json.loads((p/'layout.json').read_text())
 changed={'ground','groundMaterial','grassTint','groundBlend'}
 for field in s:
  if field not in changed:check(s[field]==old[field],'geometry/water field preserved '+name+'/'+field)
 cover=np.array(s['ground']);original=np.array(old['ground']);eligible=original>=250
 check(np.array_equal(cover[~eligible],original[~eligible]),'existing path and courtyard coverage preserved')
 weights=np.frombuffer(base64.b64decode(s['groundBlend']),np.uint8).reshape(-1,21)
 original_weights=np.frombuffer(base64.b64decode(old['groundBlend']),np.uint8).reshape(-1,21)
 check(np.all(weights.sum(1)==255),'normalized material mixture')
 check(np.array_equal(weights[~eligible],original_weights[~eligible]),'existing path and courtyard material preserved')
 earth=eligible&(cover<128);fraction=earth.sum()/max(1,eligible.sum())
 check(.02<fraction<.20,'visible earth interspersed without overwhelming grass')
 check(np.all(np.array(s['grassTint'])[(np.array(s['height'])==0)&(original>128)]==7),'soft grass palette on grass ground')
 river=np.asarray(Image.open(p/'water-mask.png'))>0
 ground,patch,report=natural_ground(old,layout['objects'],layout['seed'],river)
 check(s==old,'same seed reproduces entire model')
 check(report==json.loads((p/'ground-variation-report.json').read_text()),'report matches exact recipe')
 check(np.array_equal(ground,np.asarray(Image.open(p/'grass-mask.png'))),'coverage mask matches model')
 check(np.array_equal(patch,np.asarray(Image.open(p/'earth-patches-mask.png'))>0),'earth mask matches recipe')
 records.append({'map':name,'exposedFractionOfOriginalGrass':round(float(fraction),4),'groundRecipe':report})
result={'passed':passed,'failed':0,'nativeGeometryAndWaterPreserved':True,'existingPathsAndPavingPreserved':True,'deterministic':True,'maps':records}
(ROOT/'verification/natural-ground-report.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps(result,indent=2))

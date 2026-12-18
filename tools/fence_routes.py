"""Reserve walking passages before committing decorative fence placements."""
import math
import numpy as np
from scipy import ndimage

FARM_GATES=[{'name':'farm-north-entry','point':[290,416],'width':56,'height':32}]

def clear_fence_routes(objects,road,water,gates=FARM_GATES,clearance=12):
 # A path is distinct from a sand field: fences can surround a field, while
 # the actual road and its player clearance must remain unobstructed.
 h,w=road.shape
 reserved=ndimage.distance_transform_edt(~road.astype(bool))<=clearance
 wet=water.astype(bool)
 result=[];removed=[];before=0
 for o in objects:
  if o.get('layer')!='Fences':result.append(o);continue
  before+=1;x,y=o['point'];half_w=o['width']*.5
  half_h=float(o.get('height',42 if o['asset']=='icon:20' else 16))*.5
  x0=max(0,math.floor(x-half_w));x1=min(w,math.ceil(x+half_w)+1)
  y0=max(0,math.floor(y-half_h));y1=min(h,math.ceil(y+half_h)+1)
  reason=''
  if np.any(reserved[y0:y1,x0:x1]):reason='road-and-player-clearance'
  elif np.any(wet[y0:y1,x0:x1]):reason='water'
  else:
   for gate in gates:
    gx,gy=gate['point']
    if abs(x-gx)<=half_w+gate['width']*.5 and abs(y-gy)<=half_h+gate['height']*.5:
     reason=gate['name'];break
  if reason:removed.append({'instance':o['instance'],'point':o['point'],'reason':reason})
  else:result.append(o)
 return result,{'clearance':clearance,'before':before,'kept':before-len(removed),'removed':removed}

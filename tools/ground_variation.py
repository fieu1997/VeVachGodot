"""Bake coherent exposed soil into native coverage, with reused grass edges/shadows."""
import base64
import numpy as np
from scipy import ndimage


def natural_ground(state, objects, seed, water_mask):
    grid=state['grid'];cell=grid['cell'];shape=(grid['ny']+1,grid['nx']+1)
    yy,xx=np.indices(shape,dtype=float);xx*=cell;yy*=cell
    original=np.array(state['ground'],np.uint8).reshape(shape)
    height=np.array(state['height']).reshape(shape)
    weights=np.frombuffer(base64.b64decode(state['groundBlend']),np.uint8).reshape(*shape,21).copy()
    rng=np.random.default_rng(seed+90210)
    noise=ndimage.gaussian_filter(rng.normal(size=shape),7)
    noise=(noise-noise.mean())/max(noise.std(),1e-6)
    detail=ndimage.gaussian_filter(rng.normal(size=shape),2)
    detail/=max(detail.std(),1e-6)
    water=water_mask[np.minimum(yy.astype(int),water_mask.shape[0]-1),np.minimum(xx.astype(int),water_mask.shape[1]-1)]
    # Reserve existing paths, paving, cliff tops, and a strip beside the river.
    eligible=(original>=250)&(height==0)&~water
    eligible &= ndimage.distance_transform_edt(original>=250)*cell>10
    eligible &= ndimage.distance_transform_edt(~water)*cell>12
    distance=np.full(shape,1e6)
    root_count=0
    for obj in objects:
        asset=int(obj['asset'].split(':')[1])
        if asset not in [25,26,27,28,29,30,33,34]:continue
        if obj['floor']!=0:continue
        x,y=obj['point'];width=obj['width']
        if asset==25:rx,ry=width*.34,24
        elif asset in [26,27,28]:rx,ry=width*.15,8
        elif asset in [29,30,33]:rx,ry=width*.29,15;y+=5
        else:rx,ry=width*.27,11
        # Small coherent distortions avoid round stamps and isolated pixel noise.
        d=(np.sqrt(((xx-x)/rx)**2+((yy-y)/ry)**2)-1)*min(rx,ry)
        d+=detail*1.8+noise*2.4
        distance=np.minimum(distance,d);root_count+=1
    # A handful of broad worn/dry clearings, rather than evenly scattered dots.
    for x,y,rx,ry in [(400,251,42,21),(222,339,48,20),(1000,310,36,19),
                      (881,547,42,20),(1118,675,38,19),(503,539,30,20)]:
        x+=rng.uniform(-10,10);y+=rng.uniform(-8,8)
        d=(np.sqrt(((xx-x)/rx)**2+((yy-y)/ry)**2)-1)*min(rx,ry)+detail*2+noise*3
        distance=np.minimum(distance,d)
    # Signed contour smoothing retains authored grass fringe and cast shadow.
    patch=(distance<0)&eligible
    signed=(ndimage.distance_transform_edt(~patch)-ndimage.distance_transform_edt(patch))*cell
    cover=np.rint(np.clip(.5+signed/10,0,1)*255).astype(np.uint8)
    ground=original.copy();ground[eligible]=np.minimum(original,cover)[eligible]
    affected=eligible&(signed<10)
    # Earth is warm brown/beige, separate from the lighter main sandy paths.
    brown=np.rint(np.clip(.64+noise*.065,.48,.80)*255).astype(np.uint8)
    weights[affected]=0
    weights[:,:,0][affected]=brown[affected]
    weights[:,:,7][affected]=255-brown[affected]
    material=np.array(state['groundMaterial'],np.uint8).reshape(shape)
    material[affected]=weights.argmax(axis=2)[affected]
    # A softer moss palette retains the source texture's mottling, without abrupt
    # bands between palette IDs. This is baked once, with no per-frame work.
    tint=np.array(state['grassTint'],np.uint8).reshape(shape)
    tint[(height==0)&(original>128)]=7
    state['ground']=ground.ravel().astype(int).tolist()
    state['groundMaterial']=material.ravel().astype(int).tolist()
    state['grassTint']=tint.ravel().astype(int).tolist()
    state['groundBlend']=base64.b64encode(weights.tobytes()).decode()
    report={'seed':seed,'rootAndFootTrafficAreas':root_count,'broadClearings':6,
            'previousGrassNodes':int(eligible.sum()),'exposedEarthNodes':int((eligible&(ground<128)).sum()),
            'exposedFractionOfEligibleGrass':round(float((eligible&(ground<128)).sum()/max(1,eligible.sum())),4),
            'groundGrassPalette':7,'earthMaterialWeights':[0,7],
            'method':'baked native coverage + normalized soil weights; authored grass fringe and shadow reused'}
    return ground,patch,report

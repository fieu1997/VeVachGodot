shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform vec3 uWaterTint = vec3(1.);
uniform float uRippleGain = 1.;
uniform float uBankRelief = 1.;
uniform sampler2D tBankRelief : filter_linear, repeat_disable;
uniform sampler2D tBankGray : filter_linear, repeat_enable;
uniform sampler2D tBankWarm : filter_linear, repeat_enable;
uniform sampler2D tBankBrick : filter_linear, repeat_enable;
uniform sampler2D tSurfSheet : filter_linear, repeat_enable;
uniform bool uHasSurfSheet = false;
uniform sampler2D tGrass : hint_default_transparent, filter_linear, repeat_disable;
uniform sampler2D tTops : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D tLip : hint_default_transparent, filter_linear, repeat_disable;
uniform sampler2D tAtlas : filter_linear, repeat_disable;uniform sampler2D tWater : filter_nearest, repeat_disable;uniform sampler2D tTerrain : filter_nearest, repeat_disable;uniform sampler2D tContact : filter_linear, repeat_disable;uniform sampler2D tBeach : filter_linear, repeat_disable;uniform sampler2D tProfile : filter_linear, repeat_disable;uniform vec4 uGrid;uniform vec4 uFields;uniform vec2 uLandSize = vec2(1024., 1024.);const bool uWetOnly = false;
   uniform float uTime;uniform float uLevel;uniform bool uPlan;varying vec2 vWorld;
   // Water style table pushed by water_styles.gd (rgb=color, a=speed); 0 count = built-in constants.
   uniform vec4 uStyle[32];uniform float uStyleBase[32];uniform int uStyleCount=0;
void vertex() { vWorld = VERTEX.xz; }
   float sq(float x){return x*x;}
   float spow(float x,float e){return pow(max(x,1e-5),e);}

   float shape(float m,vec2 f){float x=f.x,y=f.y;
    if(m<.5)return 0.;if(m>14.5)return 1.;
    if(m<1.5)return x+y<=.5?1.:0.;if(m<2.5)return x-y>=.5?1.:0.;if(m<3.5)return y<=.5?1.:0.;
    if(m<4.5)return x+y>=1.5?1.:0.;if(m<5.5)return x+y<=.5||x+y>=1.5?1.:0.;if(m<6.5)return x>=.5?1.:0.;
    if(m<7.5)return y-x<=.5?1.:0.;if(m<8.5)return y-x>=.5?1.:0.;if(m<9.5)return x<=.5?1.:0.;
    if(m<10.5)return abs(x-y)>=.5?1.:0.;if(m<11.5)return x+y<=1.5?1.:0.;if(m<12.5)return y>=.5?1.:0.;
    if(m<13.5)return x-y<=.5?1.:0.;return x+y>=.5?1.:0.;
   }
   float heightNode(vec2 i){return textureLod(tTerrain,(clamp(i,vec2(0.),(uGrid.xy-1.))+.5)/uGrid.xy,0.).r*255.;}
   float receiver(vec2 p){vec2 c=p/4.,i=floor(c);
    vec4 h=vec4(heightNode(i),heightNode(i+vec2(1.,0.)),heightNode(i+vec2(1.,1.)),heightNode(i+vec2(0.,1.)));
    float hMax=max(max(h.x,h.y),max(h.z,h.w));
    if(hMax<.5)return 0.;
    float hMin=min(min(h.x,h.y),min(h.z,h.w));
    if(hMax-hMin<.01)return min(floor(hMax+.5),5.);
    vec2 f=c-i;float z=0.;
    for(int k=1;k<=5;k++){vec4 wet=step(vec4(float(k)),h);float m=dot(wet,vec4(1.,2.,4.,8.));if(shape(m,f)>.5)z=float(k);}return z;
   }
   int wcell(vec2 c){
    vec2 cc=clamp(c,vec2(0.),uFields.zw-1.);
    return int(floor(textureLod(tWater,(cc+vec2(.5,.5+uLevel*uFields.w))/vec2(uFields.z,uFields.w*5.),0.).r*255.+.5));
   }
   float v4(vec4 v,int i){return i<2?(i==0?v.x:v.y):(i==2?v.z:v.w);}
   bool vwet(vec2 v){
    vec2 vc=clamp(v,vec2(0.),uFields.zw);
    vec2 c=clamp(vc,vec2(0.),uFields.zw-1.);
    ivec2 o=clamp(ivec2(floor(vc-c+.5)),ivec2(0),ivec2(1));
    int b=(o.y==0)?((o.x==0)?1:2):((o.x==0)?8:4);
    return (wcell(c)&b)!=0;
   }
   bool vdry_level(vec2 v,bool canSpill){
    vec2 vc=clamp(v,vec2(0.),uFields.zw);
    if(vwet(vc))return false;
    vec2 wp=clamp(vc*16.,vec2(.1),uFields.zw*16.-vec2(.1));
    float rw=receiver(wp);
    return !((rw>uLevel+.1)||(canSpill&&rw<uLevel-.1));
   }
   vec3 basin_sdf(vec2 p,float rim,bool canSpill){
    vec2 pB=p/16.,gB=floor(pB);
    vec2 c00=clamp(gB+vec2(-1.,-1.),vec2(0.),uFields.zw-1.);
    vec2 c10=clamp(gB+vec2( 1.,-1.),vec2(0.),uFields.zw-1.);
    vec2 c01=clamp(gB+vec2(-1., 1.),vec2(0.),uFields.zw-1.);
    vec2 c11=clamp(gB+vec2( 1., 1.),vec2(0.),uFields.zw-1.);
    int m00=wcell(c00),m10=wcell(c10),m01=wcell(c01),m11=wcell(c11);
    if((m00&m10&m01&m11)==15){
     return vec3(.8434*29.074,0.,0.);
    }
    vec2 uB=pB-gB;
    float u2=uB.x*uB.x,u3=u2*uB.x,v2=uB.y*uB.y,v3=v2*uB.y;
    float iu=1.-uB.x,iv=1.-uB.y;
    vec4 bx=vec4(iu*iu*iu,3.*u3-6.*u2+4.,-3.*u3+3.*u2+3.*uB.x+1.,u3)/6.;
    vec4 by=vec4(iv*iv*iv,3.*v3-6.*v2+4.,-3.*v3+3.*v2+3.*uB.y+1.,v3)/6.;
    vec4 dbx=vec4(-iu*iu,3.*u2-4.*uB.x,-3.*u2+2.*uB.x+1.,u2)*.5;
    vec4 dby=vec4(-iv*iv,3.*v2-4.*uB.y,-3.*v2+2.*uB.y+1.,v2)*.5;
    float dryF=0.;vec2 dryG=vec2(0.);
    for(int iy=0;iy<4;iy++){
     float wyB=v4(by,iy),dwyB=v4(dby,iy);
     for(int ix=0;ix<4;ix++){
      vec2 vv=clamp(gB+vec2(float(ix-1),float(iy-1)),vec2(0.),uFields.zw);
      float dry=0.;
      vec2 cc=(ix<2)?((iy<2)?c00:c01):((iy<2)?c10:c11);
      int mm=(ix<2)?((iy<2)?m00:m01):((iy<2)?m10:m11);
      ivec2 co=clamp(ivec2(floor(vv-cc+.5)),ivec2(0),ivec2(1));
      int bit=(co.y==0)?((co.x==0)?1:2):((co.x==0)?8:4);
      if((mm&bit)==0){
       vec2 wp=clamp(vv*16.,vec2(.1),uFields.zw*16.-vec2(.1));
       float rw=receiver(wp);
       bool cliffV=(rim<.5)&&((rw>uLevel+.1)||(canSpill&&rw<uLevel-.1));
       if(cliffV){
        bool hasWet=vwet(vv+vec2(1.,0.))||vwet(vv-vec2(1.,0.))||vwet(vv+vec2(0.,1.))||vwet(vv-vec2(0.,1.));
        bool adjDry=(!hasWet)&&(vdry_level(vv+vec2(0.,1.),canSpill)||vdry_level(vv+vec2(0.,2.),canSpill)||vdry_level(vv+vec2(0.,-1.),canSpill)||vdry_level(vv+vec2(1.,0.),canSpill)||vdry_level(vv-vec2(1.,0.),canSpill));
        dry=adjDry?1.:0.;
       }else{
        dry=1.;
       }
      }
      if(dry>.5){
       float wxB=v4(bx,ix),dwxB=v4(dbx,ix);
       dryF+=wxB*wyB;
       dryG+=vec2(dwxB*wyB,wxB*dwyB);
      }
     }
    }
    float dist=(.8434-pow(max(dryF,0.),.3333333))*29.074;
    return vec3(dist,-dryG.x,-dryG.y);
   }
   float sample_cliff_a(vec2 q){
    vec2 fuv=(clamp(q*.5,vec2(0.),uFields.xy-1.)+vec2(.5,.5+uLevel*uFields.y))/vec2(uFields.x,uFields.y*5.);
    float a=textureLod(tBeach,fuv,0.).a;
    return a>.998?1.:a;
   }
   float cliff_spline_dist(vec2 p){
    vec2 q=p*.25,gq=floor(q),uq=q-gq;
    float u2=uq.x*uq.x,u3=u2*uq.x,v2=uq.y*uq.y,v3=v2*uq.y;
    float iu=1.-uq.x,iv=1.-uq.y;
    vec4 bx=vec4(iu*iu*iu,3.*u3-6.*u2+4.,-3.*u3+3.*u2+3.*uq.x+1.,u3)/6.;
    vec4 by=vec4(iv*iv*iv,3.*v3-6.*v2+4.,-3.*v3+3.*v2+3.*uq.y+1.,v3)/6.;
    float cf=0.;
    for(int iy=0;iy<4;iy++){
     float wyb=v4(by,iy);
     for(int ix=0;ix<4;ix++){
      float hn=heightNode(gq+vec2(float(ix-1),float(iy-1)));
      if(hn>uLevel+.5)cf+=v4(bx,ix)*wyb;
     }
    }
    float dSp=(.7937-pow(max(cf,0.),.3333333))*7.56;
    float a5=.32*sample_cliff_a(p)+.17*(sample_cliff_a(p+vec2(2.6,0.))+sample_cliff_a(p-vec2(2.6,0.))+sample_cliff_a(p+vec2(0.,2.6))+sample_cliff_a(p-vec2(0.,2.6)));
    float d5=(1.-a5)*12.;
    return mix(dSp,d5,.14);
   }
   float edgeColCoord(float coord){
    float arc=coord*.00390625;
    return .5+(1.-abs(mod(arc,2.)-1.))*1023.;
   }
   vec4 sourceEdgeOriented(vec2 p,float dist_val,vec2 nrm){
    float row=clamp(64.-dist_val*4.,0.,127.);
    float col_h=edgeColCoord(p.x-.16*nrm.x*p.y);
    float col_v=edgeColCoord(p.y+137.-.16*nrm.y*p.x);
    vec4 eh=textureLod(tGrass,vec2(col_h,256.5+row)*.0009765625,0.);
    vec4 ev=textureLod(tGrass,vec2(col_v,256.5+row)*.0009765625,0.);
    float wh=smoothstep(.22,.68,abs(nrm.y));
    float wv=smoothstep(.22,.68,abs(nrm.x));
    float ah=eh.a*wh,av=ev.a*wv;
    return vec4(mix(eh.rgb,ev.rgb,smoothstep(-.08,.08,av-ah)),max(ah,av));
   }
   float sourceShadowOriented(vec2 p,float dist_val,vec2 nrm){
    float row=clamp(64.-dist_val*4.,0.,127.);
    float col_h=edgeColCoord(p.x-.16*nrm.x*p.y);
    float col_v=edgeColCoord(p.y+137.-.16*nrm.y*p.x);
    float sh=textureLod(tGrass,vec2(col_h,512.5+row)*.0009765625,0.).r;
    float sv=textureLod(tGrass,vec2(col_v,512.5+row)*.0009765625,0.).r;
    return max(sh*smoothstep(.22,.68,abs(nrm.y)),sv*smoothstep(.22,.68,abs(nrm.x)));
   }
   vec3 grassPalette(vec3 rgb,float top){
    if(top<1.5)return rgb;
    if(top>3.5&&top<4.5)return rgb*.85+vec3(70.,65.,35.)/255.;
    if(top<5.5&&top>4.5)return rgb*.96+vec3(35.,40.,15.)/255.;
    if(top<6.5&&top>5.5)return rgb*vec3(1.,1.05,1.)+vec3(8.,18.,5.)/255.;
    if(top<7.5&&top>6.5)return rgb*.82+vec3(5.,5.,3.)/255.;
    if(top<8.5&&top>7.5)return rgb*vec3(.62,.70,.62)+vec3(0.,0.,4.)/255.;
    if(top>8.5)return rgb*vec3(.32,.43,.40)+vec3(2.,4.,5.)/255.;
    float luminance=dot(rgb,vec3(.299,.587,.114));
    if(top<2.5)return mix(rgb*vec3(.52,.70,.66),vec3(.18,.38,.17)*luminance,.3);
    return vec3(.70,.53,.24)*(.55+luminance*.7);
   }
   vec3 tintCustomColor(vec3 base_rgb,vec3 target_rgb){
    float lum=dot(base_rgb,vec3(.299,.587,.114));
    return clamp(target_rgb*clamp((lum-.364)*.75+1.,0.,2.),0.,1.);
   }
   vec3 nodeGrass(vec3 rgb,vec4 n){
    float a=floor(n.a*255.+.5);
    float g0=mod(a,16.),g1=floor(a*.0625);
    vec3 c0=grassPalette(rgb,g0);
    if(g1<.5)return c0;
    float w1=mod(floor(n.b*255.+.5),128.)/127.;
    return mix(c0,grassPalette(rgb,g1),w1);
   }
   vec2 mirrored(vec2 p,float inv_size){return 1.-abs(mod(p*inv_size,2.)-1.);}
   vec3 soilColor(vec2 p){
    return textureLod(tGrass,(vec2(256.5,.5)+mirrored(p,.0078125)*127.)*.0009765625,0.).rgb;
   }
   vec3 landColor(vec2 p,float id){
    if(id<.5)return soilColor(p);
    float t=clamp(floor(id+.5),1.,35.)-1.;
    vec2 origin=t<25.?vec2(mod(t,5.),floor(t*.2))*98.:vec2(512.+mod(t-25.,5.)*98.,256.+floor((t-25.)*.2)*98.);
    return textureLod(tTops,(origin+vec2(1.)+fract(p*.010416667)*96.)/uLandSize,0.).rgb;
   }
   vec4 tile(float row,float mask,vec2 uv){vec2 base=vec2(mod(mask,8.)*96.,row+floor(mask/8.)*96.);
    return textureLod(tAtlas,(base+vec2(.5)+clamp(uv,0.,1.)*95.)/vec2(768.,1152.),0.);}
   vec4 wave(float variant,float frame,vec2 uv){vec4 c=textureLod(tAtlas,(vec2(frame*96.,576.+variant*96.)+.5+fract(uv)*95.)/vec2(768.,1152.),0.);return vec4(c.rgb*c.a,c.a);}
   vec4 surf_strip(float frame,vec2 uv){float col=mod(frame,4.),row=floor(frame*.25);vec2 cuv=vec2(mix(2./512.,510./512.,fract(uv.x)),mix(4./512.,508./512.,clamp(uv.y,0.,1.)));return textureLod(tSurfSheet,(vec2(col,row)+cuv)/vec2(4.,2.),0.);}
   vec2 oriented(vec2 p,float dir){if(dir<1.5)return p;if(dir<2.5)return vec2(-p.y,p.x);if(dir<3.5)return -p;if(dir<4.5)return vec2(p.y,-p.x);if(dir<5.5)return p;if(dir<6.5)return vec2(-p.x,p.y);if(dir<7.5)return vec2(p.x,-p.y);return -p;}
   float coast(vec2 p){return (textureLod(tBeach,(clamp(p/2.,vec2(0.),(uFields.xy-1.))+vec2(.5,.5+uLevel*uFields.y))/vec2(uFields.x,uFields.y*5.),0.).r*255.-128.)*.25;}
   float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    vec4 h=fract(sin(vec4(dot(i,vec2(127.1,311.7)),dot(i+vec2(1.,0.),vec2(127.1,311.7)),dot(i+vec2(0.,1.),vec2(127.1,311.7)),dot(i+1.,vec2(127.1,311.7))))*43758.5453);
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);}
   float feather(float a,float b,float d){float t=clamp((d-a)/(b-a),0.,1.);return t*t*t*(t*(t*6.-15.)+10.);}
   void over(inout vec4 base,vec3 color,float a){a=clamp(a,0.,1.);float alpha=a+base.a*(1.-a);base.rgb=(color*a+base.rgb*base.a*(1.-a))/max(.0001,alpha);base.a=alpha;}
   vec4 swash(float p){
    if(p<.08)return vec4(0.,0.,0.,.35*(1.-smoothstep(0.,.08,p)));
    if(p<.50)return vec4(sin((p-.08)/.42*1.5707963),1.,1.,0.);
    if(p<.56)return vec4(1.,1.,1.,0.);
    if(p<.88){float q=(p-.56)/.32;return vec4(1.-spow(q,1.5),1.-smoothstep(.56,.74,p),1.-.45*smoothstep(0.,1.,q),.35*q);}
    return vec4(0.,0.,0.,.35);
   }
   int style_index(float k){return int(k+.5)-1;}
   bool has_style(float k){int i=style_index(k);return uStyleCount>0&&i>=0&&i<uStyleCount&&i<32;}
   float base_kind(float k){if(k<5.5)return k;if(has_style(k))return uStyleBase[style_index(k)];if(k<6.5)return 1.;if(k<7.5)return 3.;if(k<8.5)return 4.;if(k<9.5)return 2.;if(k<10.5)return 5.;if(k<11.5)return 1.;return 4.;}
   vec3 style_color(float k){if(has_style(k))return uStyle[style_index(k)].rgb;if(k<6.5)return vec3(.212,.620,.510);if(k<7.5)return vec3(.506,.831,.859);if(k<8.5)return vec3(.647,.549,.376);if(k<9.5)return vec3(.604,.788,.878);if(k<10.5)return vec3(.157,.392,.569);if(k<11.5)return vec3(.400,.482,.271);return vec3(.659,.843,.859);}
   float style_speed(float k){if(has_style(k))return uStyle[style_index(k)].a;if(k<5.5)return 1.;if(k<6.5)return .65;if(k<7.5)return 1.55;if(k<8.5)return .8;if(k<9.5)return .4;if(k<10.5)return .75;if(k<11.5)return .35;return 1.9;}

   float bank_fraction(vec3 color){return smoothstep(.01,.10,color.r-color.b)*smoothstep(-.01,.04,color.r-color.g);}
   float water_fraction(vec3 color){
    float high=max(color.r,max(color.g,color.b)),low=min(color.r,min(color.g,color.b));
    float foam=smoothstep(.80,.96,low)*(1.-smoothstep(.04,.15,high-low));
    return (1.-bank_fraction(color))*(1.-foam);
   }
   float bank_hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}

   // Smooth C^inf boulder-foot scallop along shore axis s (period ~24u, zero V-fangs, matching mm0/mm1).
   float stone_foot_scallop(float s){
    float u=s/24.;
    float lobe1=cos(6.2831853*(u-.5)+.55*sin(s*.067+1.3));
    float lobe2=sin(s*.165+.7)*.34+cos(s*.089-.4)*.24;
    return (lobe1*.62+lobe2)*1.46;
   }

   // 2D polygonal chiseled earthen-rock boulders matching mm0.png & mm1.png (zero vertical pleats!).
   vec3 chiseled_boulder_axis(float s,float wallH,float grainLum){
    float splitH=.46+.12*sin(s*.14+.7)+.08*cos(s*.29-1.1);
    float inUpper=1.-smoothstep(splitH-.055,splitH+.055,wallH);
    float hCrev=exp(-sq((wallH-splitH)/.052));
    float ledgeHi=exp(-sq((wallH-(splitH+.085))/.065));

    // Lower boulder course (aligned to 24u foot scallops):
    float sL=s+(wallH-.72)*4.2*sin(s*.08+1.2);
    float uL=sL/24.,iL=floor(uL),fL=uL-iL;
    float hL=bank_hash(vec2(iL,17.3));
    float jL=.14*(hL-.5);
    float sxL=fL-.5-jL;
    float edgeL=min(fL,1.-fL);

    // Upper staggered boulder course (offset by half-stone +12u):
    float sU=s+12.0+(wallH-.24)*3.8*cos(s*.09-.6);
    float uU=sU/22.,iU=floor(uU),fU=uU-iU;
    float hU=bank_hash(vec2(iU,53.9));
    float jU=.14*(hU-.5);
    float sxU=fU-.5-jU;
    float edgeU=min(fU,1.-fU);

    float vJointL=1.-smoothstep(.025,.095,edgeL);
    float vJointU=1.-smoothstep(.025,.098,edgeU);
    float crevice=clamp(max(mix(vJointL,vJointU,inUpper),hCrev*.82),0.,1.);

    // Angular 2D planar fracture facets inside each block (diagonal planes, NOT vertical cylinders):
    float sx=mix(sxL,sxU,inUpper);
    float bh=mix(hL,hU,inUpper);
    float localY=mix((wallH-splitH)/max(1.-splitH,.25),wallH/max(splitH,.25),inUpper);
    float diag=sx*.85+(localY-.48)*(.55+.35*(bh-.5));
    float planeStep=smoothstep(-.16,.16,-diag);
    float diagRidge=exp(-sq(diag/.095))*(1.-crevice);

    vec3 colShade=vec3(.385,.314,.188);
    vec3 colMid=vec3(.535,.445,.258);
    vec3 colSun=vec3(.695,.582,.325);
    vec3 body=mix(colShade,colMid,smoothstep(-.35,.15,-diag+.18*(bh-.5)));
    body=mix(body,colSun,planeStep*(.65+.35*bh));
    body*=(.90+.20*grainLum);
    body+=vec3(.110,.092,.048)*(diagRidge*.55+ledgeHi*.65*(1.-crevice));
    return mix(body,vec3(.225,.172,.110),crevice*.84);
   }

   // Single-course rounded cream-gray river curb stones (rim == 9, matching mm1.png U-moat; zero vertical wood-grain!).
   vec3 curb_stone_axis(float s,float wallH,vec3 pixel){
    float u=s/12.5,idx=floor(u);
    float seed=bank_hash(vec2(idx,31.7));
    float qx=(u-idx-.5)/(.46+seed*.04);
    float qy=(wallH-.50)/.46;
    float dist=length(vec2(qx,qy));
    vec3 body=mix(vec3(.74,.73,.68),vec3(.86,.84,.78),seed);
    float dome=sqrt(max(0.,1.-min(dist*dist,1.)));
    body*=.82+.24*dome+.12*(-qx*.8-(wallH-.45));
    float jointMask=smoothstep(.82,1.02,dist);
    return mix(body,vec3(.30,.32,.28),jointMask);
   }
   vec4 curb_stone_ring(vec2 p,float dRim,float wallH,vec2 rimN,float grassPres,vec3 meadowRef){
    vec2 pCenter=p-rimN*(dRim-2.6);
    vec2 q=pCenter/9.4,gq=floor(q);
    float d1=8.,d2=8.;vec2 id1=gq,fp1=gq+.5;
    for(int iy=-1;iy<=1;iy++){
     for(int ix=-1;ix<=1;ix++){
      vec2 cell=gq+vec2(float(ix),float(iy));
      vec2 jit=vec2(bank_hash(cell+vec2(13.1,7.7)),bank_hash(cell+vec2(41.3,29.9)));
      vec2 fp=cell+.22+.56*jit;
      float d=length(q-fp);
      if(d<d1){d2=d1;d1=d;id1=cell;fp1=fp;}
      else if(d<d2){d2=d;}
     }
    }
    float h1=bank_hash(id1+vec2(5.3,17.9)),h2=bank_hash(id1+vec2(63.1,11.4));
    float dJoint=.5*(d2-d1);
    float uJ=clamp(1.-dJoint/.165,0.,1.);
    float rU=(wallH-.50)/(.44+.05*h1);
    float cobbleR=sqrt(rU*rU+uJ*uJ*.88);
    float cobbleMask=1.-smoothstep(.85,1.01,cobbleR);
    vec2 stoneTang=vec2(-rimN.y,rimN.x);
    float sLocal=clamp(dot(pCenter-fp1*9.4,stoneTang)/4.3,-1.,1.);
    vec2 nXY=rimN*rU*.82+stoneTang*sLocal*.54;
    float domeZ=sqrt(max(.08,1.-min(cobbleR*cobbleR,.92)));
    vec3 sNrm=normalize(vec3(nXY,domeZ));
    float sunDot=clamp(dot(sNrm,normalize(vec3(-.58,-.58,.57))),0.,1.);
    float facet=smoothstep(-.12,.12,rU*.60+sLocal*.40+(h2-.5)*.28);
    vec3 stoneCol=mix(vec3(.70,.69,.64),vec3(.84,.82,.76),h1);
    stoneCol*=mix(.82,1.16,sunDot)*mix(1.05,.93,facet);
    stoneCol+=vec3(.065,.06,.045)*spow(sunDot,3.);
    float sideBevel=smoothstep(.56,.88,wallH);
    stoneCol*=mix(vec3(1.),vec3(.60,.62,.59),sideBevel*.72);
    float rimLine=smoothstep(.76,.96,cobbleR);
    stoneCol=mix(stoneCol,vec3(.28,.30,.27),rimLine*.78);
    vec3 mortarCol=vec3(.22,.25,.22);
    float nM1=.5+.5*sin(p.x*.95+p.y*.72+h1*6.2)*cos(p.x*.58-p.y*1.12);
    float nM2=.5+.5*sin(p.x*2.1-p.y*1.7+h2*5.1);
    float outerNook=(1.-smoothstep(.04,.34,wallH))*(.45+.55*nM1);
    float jointTuft=(1.-smoothstep(.02,.15,dJoint))*(1.-smoothstep(.12,.52,wallH))*step(.48,h2)*(.55+.45*nM2);
    float mossRaw=(max(outerNook*.78*(1.-cobbleMask*.72),jointTuft*1.15)+.16*nM2*outerNook)*grassPres;
    float mossMask=smoothstep(.34,.66,mossRaw)*grassPres;
    vec3 mossBase=mix(meadowRef,vec3(.30,.54,.16),.45);
    vec3 mossHi=mix(meadowRef*1.22,vec3(.48,.74,.22),.45);
    vec3 mossCol=mix(mossBase*.82,mossHi,clamp(.35+.50*sunDot+.25*nM2,0.,1.));
    vec3 col=mix(mortarCol,stoneCol,cobbleMask);
    col=mix(col,mossCol,mossMask*.92);
    float landSide=1.-smoothstep(.46,.66,wallH);
    float cutout=mix(1.,clamp(cobbleMask+mossMask*.94,0.,1.),landSide);
    return vec4(col,cutout);
   }

   float bank_hash3(vec3 p){return fract(sin(dot(p,vec3(127.1,311.7,74.7)))*43758.5453);}

   vec3 stone_bank_3d(vec2 p,float dTrue,float wallH,vec2 outN,float bankId,float grainLum,float pxW){
    vec2 anchor=p-outN*dTrue;
    vec2 tang=vec2(-outN.y,outN.x);
    vec3 pWarp=vec3(
     anchor.x+1.55*sin(dTrue*.13+anchor.y*.068),
     anchor.y+1.55*cos(dTrue*.12-anchor.x*.071),
     dTrue+3.2+1.65*sin(anchor.x*.095-anchor.y*.088)
    );
    vec3 q=pWarp/vec3(19.5,19.5,13.5),gq=floor(q);
    float d1Sq=16.,d2Sq=16.;vec3 id1=gq,fp1=gq+.5;
    for(int iz=-1;iz<=1;iz++){
     for(int iy=-1;iy<=1;iy++){
      for(int ix=-1;ix<=1;ix++){
       vec3 c=gq+vec3(float(ix),float(iy),float(iz));
       vec3 jit=vec3(bank_hash3(c+vec3(13.1,7.7,3.3)),bank_hash3(c+vec3(41.3,29.9,17.1)),bank_hash3(c+vec3(19.7,53.3,31.7)));
       vec3 fp=c+.28+.44*jit;
       vec3 df=q-fp;
       float dSq=dot(df,df);
       if(dSq<d1Sq){d2Sq=d1Sq;d1Sq=dSq;id1=c;fp1=fp;}
       else if(dSq<d2Sq){d2Sq=dSq;}
      }
     }
    }
    float dJoint=.5*(sqrt(d2Sq)-sqrt(d1Sq))*18.0;
    vec3 rel=q-fp1;
    float uSun=dot(rel.xy,vec2(-.8944,-.4472));
    float vUp=-rel.z;
    float bId=bank_hash3(id1+vec3(5.3,17.9,11.1));
    float bId2=bank_hash3(id1+vec3(29.7,43.1,23.5));
    float bId3=bank_hash3(id1+vec3(61.1,13.7,47.9));
    float lipTaper=smoothstep(.65,2.60,dTrue)*(.35+.65*smoothstep(.04,.22,wallH));
    float crevWave=.70+.30*sin(dTrue*.32+dot(p,vec2(.19,-.15))+bId*4.8);
    float crevAA=max(pxW*.88,.36);
    float crevW=.25*crevWave;
    float crevCore=(1.-smoothstep(crevW,crevW+crevAA,dJoint))*lipTaper*(.72+.20*crevWave);
    float chamferAO=(1.-smoothstep(.32,1.95,dJoint))*.20*mix(.45,1.,lipTaper);
    float isUpperRim=smoothstep(.08,.30,vUp)*smoothstep(2.4,4.8,dTrue);
    float isLowerRim=smoothstep(.08,.30,-vUp);
    float topShelf=isUpperRim*smoothstep(.32,.95,dJoint)*(1.-smoothstep(1.35,3.10,dJoint))*(1.-crevCore);
    float botUnder=isLowerRim*(1.-smoothstep(.35,2.10,dJoint))*(1.-crevCore)*.18;
    float arrisLine=.06*(bId-.5)-.20*vUp*(bId2>.5?1.:-1.);
    float sunFace=smoothstep(arrisLine-.09,arrisLine+.09,uSun);
    float arrisHi=exp(-sq((uSun-arrisLine)/.065))*(1.-crevCore);
    float dome=clamp(1.-2.3*sq(uSun-.12)-1.5*sq(vUp-.08),0.,1.);
    float diagVal=uSun*.48+vUp*.78+.16*(bId3-.5);
    float chipStep=smoothstep(-.11,.11,diagVal);
    float gFade=1./(1.+pxW*pxW*.65);
    float fCleav=smoothstep(-.34,.34,.60*sin(dot(p,vec2(.26,-.21))+bId*5.1)+.50*cos(dot(p,vec2(-.18,.29))+bId2*4.3))-.5;
    float mGrain=(.58*sin(dot(p,vec2(.85,-.71)))*cos(dot(p,vec2(-.63,.92)))+.42*sin(dot(p,vec2(1.85,1.43))))*gFade;
    float rockTex=clamp(1.+(grainLum-.46)*.34+fCleav*.14*gFade+mGrain*.05,0.78,1.22);
    vec3 colShade,colMid,colSun,colShelf,colCrev;
    if(bankId>.5&&bankId<1.5){
     colShade=vec3(.258,.216,.168);colMid=vec3(.372,.312,.242);colSun=vec3(.505,.428,.332);
     colShelf=vec3(.598,.512,.404);colCrev=vec3(.122,.098,.074);
    }else if(bankId>2.5&&bankId<3.5){
     colShade=vec3(.376,.380,.386);colMid=vec3(.542,.548,.550);colSun=vec3(.722,.726,.718);
     colShelf=vec3(.838,.840,.830);colCrev=vec3(.168,.174,.182);
    }else if(bankId>3.5&&bankId<4.5){
     colShade=vec3(.424,.294,.190);colMid=vec3(.596,.430,.276);colSun=vec3(.772,.582,.376);
     colShelf=vec3(.876,.710,.490);colCrev=vec3(.182,.122,.078);
    }else if(bankId>6.5&&bankId<7.5){
     colShade=vec3(.362,.380,.350);colMid=vec3(.520,.538,.496);colSun=vec3(.682,.696,.640);
     colShelf=vec3(.792,.806,.746);colCrev=vec3(.150,.182,.128);
    }else{
     colShade=vec3(.415,.338,.204);colMid=vec3(.582,.484,.284);colSun=vec3(.752,.630,.360);
     colShelf=vec3(.852,.724,.442);colCrev=vec3(.205,.156,.098);
    }
    vec3 body=mix(colShade,colMid,clamp(.24+.50*sunFace+.18*(vUp+.45)+.14*chipStep,0.,1.));
    body=mix(body,colSun,clamp(sunFace*(.48+.36*dome+.18*bId2),0.,1.));
    body*=rockTex*(.94+.12*bId);
    body*=(1.-chamferAO-botUnder);
    body=mix(body,colShelf,topShelf*.54);
    body+=(colShelf-colMid)*(arrisHi*.25);
    vec3 outCol=mix(body,colCrev,crevCore);
    if(bankId>6.5&&bankId<7.5){
     float nM1=.5+.5*sin(p.x*.78+p.y*.61+bId*5.8)*cos(p.x*.49-p.y*.89);
     float nM2=.5+.5*sin(p.x*1.95-p.y*1.55+bId2*4.7);
     float crevMoss=(1.-smoothstep(.25,2.20,dJoint))*(.55+.45*nM1);
     float rimMoss=(1.-smoothstep(.8,7.2,dTrue))*(.45+.55*nM1);
     float shelfMoss=topShelf*.85*step(.35,bId2);
     float mossMask=smoothstep(.30,.62,max(max(crevMoss,rimMoss*.85),shelfMoss)+.15*nM2)*(1.-smoothstep(.76,.96,wallH));
     vec3 mossCol=mix(vec3(.18,.36,.12),vec3(.45,.70,.22),clamp(.25+.50*sunFace+.25*nM2,0.,1.));
     outCol=mix(outCol,mossCol,mossMask*.90);
    }
    return outCol;
   }

   vec3 brick_bank_axis(float id,float s,float wallZ){
    vec2 sc=(id>9.5)?vec2(88.,18.):vec2(108.,22.);
    vec3 px=textureLod(tBankBrick,vec2(s/sc.x,wallZ/sc.y+.04),0.).rgb;
    float lum=dot(px,vec3(.299,.587,.114));
    float joint=smoothstep(.16,.34,lum);
    float bevel=smoothstep(.60,.84,lum);
    if(id<5.5){
     vec3 body=px*1.08+vec3(.05,.05,.045)*bevel;
     return mix(vec3(.17,.19,.22),body,mix(.25,1.,joint));
    }
    vec3 baseCol=(id<6.5)?vec3(.68,.31,.21):((id<10.5)?vec3(.56,.36,.21):vec3(.76,.32,.19));
    vec3 mortarCol=(id<6.5)?vec3(.24,.18,.16):((id<10.5)?vec3(.21,.16,.13):vec3(.26,.18,.15));
    vec3 hiCol=mix(baseCol*1.32,vec3(.96,.84,.72),.28);
    vec3 face=baseCol*(.56+.88*lum);
    face=mix(face,hiCol,bevel*.48);
    return mix(mortarCol,face,joint);
   }

   vec3 new_bank_material(float id,vec2 world){
    if(id>9.5)return brick_bank_axis(id,world.x,world.y);
    vec3 pixel=textureLod(tBankGray,world/24.,0.).rgb;
    return curb_stone_axis(world.x,clamp(fract(world.y/12.),.06,.94),pixel);
   }
   vec3 bank_material(vec3 authored,float id,vec2 world){
    if(id<.5||id>11.5||(id>7.5&&id<8.5))return authored;
    if((id>4.5&&id<6.5)||id>9.5)return brick_bank_axis(id,world.x,world.y);
    float shade=clamp(dot(authored,vec3(.299,.587,.114))/.48,.32,1.50);
    if(id>8.5)return new_bank_material(id,world)*mix(1.,shade,.45);
    if(id>1.5&&id<2.5)return vec3(.85,.71,.43)*shade;
    return stone_bank_3d(world,world.y*.55,.45,vec2(0.,1.),id,.5,.42)*mix(1.,shade,.35);
   }
   vec4 shade_water(){
    vec2 grid=clamp(floor(vWorld/16.),vec2(0.),(uFields.zw-1.)),uv=clamp(vWorld/16.-grid,0.,1.);
    vec4 data=floor(textureLod(tWater,(grid+vec2(.5,.5+uLevel*uFields.w))/vec2(uFields.z,uFields.w*5.),0.).rgba*255.+.5);
    float mask=data.r,style=data.g,kind=base_kind(style),dir=data.b;
    vec2 fieldUV=(clamp(vWorld/2.,vec2(0.),(uFields.xy-1.))+vec2(.5,.5+uLevel*uFields.y))/vec2(uFields.x,uFields.y*5.);
    vec4 coastData=textureLod(tBeach,fieldUV,0.);float d=(coastData.r*255.-128.)*.25,fixedD=(coastData.b*255.-128.)*.25;
    float rim=data.a>254.5?-1.:data.a-1.;
    bool beach=(rim>7.5&&rim<8.5)||(rim<-.5&&kind>4.5)||(mask<.5&&d>-14.&&coastData.g>.5);
    if(mask<.5&&!beach)discard;
    if(uWetOnly&&(!beach||d>1.))discard;
    if(abs(receiver(vWorld)-uLevel)>.1)discard;
    float bank=coastData.a>.998?0.:coastData.a;float away=1.-smoothstep(.02,.70,bank);
    vec4 profile=textureLod(tProfile,fieldUV,0.);float reach=profile.r*12.,delay=profile.g*.5-.25;
    float p=fract(uTime/2560.-delay);vec4 motion=swash(p);motion*=away;
    float wetBand=smoothstep(-reach-1.,-reach+.4,d)*(1.-smoothstep(-.3,.5,d));
    if(uWetOnly)return vec4(vec3(1.-wetBand*motion.w*.30),1.);
    float effMask=mask;
    bool canSpill=kind>2.5&&kind<4.5;
    if(!beach&&mask>.5&&mask<14.5&&rim<.5){
     int mi=int(mask+.5);
     vec2 c0=grid*16.+vec2(.05);
     float r0=receiver(c0),r1=receiver(c0+vec2(15.9,0.)),r2=receiver(c0+vec2(15.9,15.9)),r3=receiver(c0+vec2(0.,15.9));
     bool b0=(r0>uLevel+.1)||(canSpill&&r0<uLevel-.1);
     bool b1=(r1>uLevel+.1)||(canSpill&&r1<uLevel-.1);
     bool b2=(r2>uLevel+.1)||(canSpill&&r2<uLevel-.1);
     bool b3=(r3>uLevel+.1)||(canSpill&&r3<uLevel-.1);
     bool w0=(!b0)&&((mi&1)!=0),w1=(!b1)&&((mi&2)!=0),w2=(!b2)&&((mi&4)!=0),w3=(!b3)&&((mi&8)!=0);
     bool d0=(!b0)&&((mi&1)==0),d1=(!b1)&&((mi&2)==0),d2=(!b2)&&((mi&4)==0),d3=(!b3)&&((mi&8)==0);
     int sealed=mi;
     if(!(d0||d1||d2||d3)){
      sealed=15;
     }else{
      if(b0&&(w1||w3)&&!(d1||d3))sealed|=1;
      if(b1&&(w0||w2)&&!(d0||d2))sealed|=2;
      if(b2&&(w1||w3)&&!(d1||d3))sealed|=4;
      if(b3&&(w0||w2)&&!(d0||d2))sealed|=8;
     }
     effMask=float(sealed);
    }
    float cliffSeal=(!beach&&effMask>14.5&&rim<.5)?max(1.-step(14.5,mask),smoothstep(.05,.45,bank)):0.;
    vec4 base=vec4(0.);vec4 shore=vec4(1.);
    vec2 bankUV=uv;float bankShade=1.;
    float d_rim=30.,d_water=30.,footScallop=0.;vec2 bankNrm=vec2(0.,1.);
    float bankPart=0.,waterPart=1.;vec3 bankRgb=vec3(0.);vec3 wSrc=vec3(0.);
    float pxX=abs(dFdx(vWorld.x))+abs(dFdy(vWorld.x));
    float pxY=abs(dFdx(vWorld.y))+abs(dFdy(vWorld.y));
    if(!beach&&uBankRelief>.001){
     vec3 bTop=basin_sdf(vWorld,rim,canSpill);
     d_rim=bTop.x;
     vec2 rimN=length(bTop.yz)>1e-4?normalize(bTop.yz):vec2(0.,1.);
     float aaRim=clamp((abs(rimN.x)*pxX+abs(rimN.y)*pxY)*.78,.68,1.15);
     float outerAlpha=smoothstep(-aaRim,aaRim,d_rim);
     if(outerAlpha<.008)discard;
     float relGain=clamp(uBankRelief,0.,3.0);
     float sideGain=relGain<=1.?relGain:mix(1.,relGain,.45);
     float chanOpen=clamp(d_rim*.12+length(bTop.yz)*26.,.38,1.);
     bool isCurb=(rim>8.5&&rim<9.5);
     bool isBrick=(rim>4.5&&rim<6.5)||rim>9.5;
     bool isSand=(rim>1.5&&rim<2.5);
     if(relGain>1.01&&length(bTop.yz)<=1e-4&&d_rim>20.)chanOpen=1.;
     float cOpen=isCurb?max(chanOpen,.85):(isBrick?max(chanOpen,.74):chanOpen);
     float hDrop=min((isCurb?1.6:(isBrick?12.0:(rim>=.5?9.6:10.2)))*relGain*cOpen,36.0);
     float sSlope=min((isCurb?5.2:(isBrick?6.0:5.4))*sideGain*cOpen,10.6);
     float lSouth=min((isCurb?5.4:(isBrick?6.2:(rim>=.5?4.6:1.40)))*sideGain*cOpen,10.4);
     float d_shift_raw=30.;vec2 shiftGrad=vec2(0.);
     if(d_rim>27.5){
      d_water=30.;
      bankNrm=rimN;
     }else{
      vec3 bShift=basin_sdf(vWorld-vec2(0.,hDrop),rim,canSpill);
      d_shift_raw=bShift.x;shiftGrad=bShift.yz;
      float d_sh=bShift.x-sSlope;
      float d_cap=d_rim-lSouth;
      float mW=min(d_sh,d_cap);
      vec2 gSum=bTop.yz+bShift.yz*.65;
      bankNrm=length(gSum)>1e-4?normalize(gSum):rimN;
      if(mW>18.){
       d_water=mW;
      }else{
       float d_base=mW-log(exp(.85*(mW-d_sh))+exp(.85*(mW-d_cap)))/.85;
       float whS=smoothstep(.18,.72,abs(bankNrm.y));
       float wvS=smoothstep(.18,.72,abs(bankNrm.x));
       float wSumS=max(whS+wvS,1e-4);
       footScallop=(stone_foot_scallop(vWorld.x)*whS+stone_foot_scallop(vWorld.y+53.)*wvS)/wSumS;
       float scBld=mix(.22,1.,smoothstep(-.30,.65,bankNrm.y))*mix(.28,1.,abs(bankNrm.y))*.62;
       float scW=(rim<.5)?(mix(.16,1.,smoothstep(-.30,.65,bankNrm.y))*mix(.24,1.,abs(bankNrm.y))):(isCurb?.22:(isBrick?.06:(isSand?.12:scBld)));
       d_water=d_base-footScallop*scW*chanOpen*clamp(relGain,0.,1.);
      }
     }
     wSrc=tile(0.,15.,fract(vWorld/16.)).rgb;
     base=vec4(wSrc,outerAlpha);
     float aaWat=clamp((abs(bankNrm.x)*pxX+abs(bankNrm.y)*pxY)*.82,.68,1.28);
     waterPart=smoothstep(-aaWat,aaWat,d_water);
     bankPart=1.-waterPart;
     if(bankPart>.001){
      vec3 bMid=vec3(d_rim,0.,0.);
      if(hDrop>16.&&d_rim>12.){
       bMid=basin_sdf(vWorld-vec2(0.,hDrop*.5),rim,canSpill);
       float wMidN=smoothstep(12.,17.,d_rim);
       vec2 gWall=bTop.yz+bMid.yz*(.80*wMidN)+shiftGrad*.65;
       if(length(gWall)>1e-4)bankNrm=normalize(gWall);
      }
      float nyPos=max(bankNrm.y,0.);
      float d_true=d_rim;
      if(hDrop*nyPos>2.&&d_rim>13.){
       if(hDrop*nyPos>18.){
        float d_mid=bMid.x+hDrop*.5*nyPos;
        d_true=mix(d_true,d_mid,smoothstep(15.5,19.5,d_true));
        float d_end=d_shift_raw+hDrop*nyPos;
        float t2=hDrop*.5*nyPos+15.5;
        d_true=mix(d_true,d_end,smoothstep(t2,t2+4.,d_true));
       }else{
        float d_end=d_shift_raw+hDrop*nyPos;
        d_true=mix(d_true,d_end,smoothstep(15.,19.5,d_true));
       }
      }
      float projSpan=mix(lSouth,hDrop+sSlope,nyPos);
      float wallSpan=max(max(d_true-d_water,projSpan),.45);
      float wallH=clamp(d_true/wallSpan,0.,1.);
      float wh=smoothstep(.18,.72,abs(bankNrm.y));
      float wv=smoothstep(.18,.72,abs(bankNrm.x));
      float wSum=max(wh+wv,1e-4);
      vec2 outN=length(bTop.yz)>1e-4?rimN:bankNrm;
      float pxW=clamp(max(pxX,pxY)*.52,.18,.95);
      if(!isCurb&&!isBrick){
       if(isSand){
        float sRip=.5+.5*sin(dot(vWorld,vec2(.32,.19))+1.4*sin(vWorld.x*.09-vWorld.y*.11));
        bankRgb=mix(vec3(.90,.77,.49),vec3(.75,.61,.35),smoothstep(.12,.92,wallH))*(.94+.10*sRip);
       }else{
        vec3 gTex=textureLod(tBankWarm,vec2(fract(vWorld.x/96.),.20+fract(vWorld.y/96.)*.70),0.).rgb*.65+textureLod(tBankGray,vec2(fract(vWorld.x/88.+.31),.20+fract(vWorld.y/88.+.19)*.70),0.).rgb*.35;
        float grainLum=dot(gTex,vec3(.299,.587,.114));
        bankRgb=stone_bank_3d(vWorld,d_true,wallH,outN,max(rim,0.),grainLum,pxW);
       }
      }
      // Sample surrounding ground/plateau surface just outside basin rim for grass overhang vs stone/earth coping:
      vec2 rimOutPt=vWorld-outN*(d_true+2.4);
      vec2 rimNodeUV=(clamp(floor(rimOutPt*.25+.5),vec2(0.),uGrid.xy-1.)+.5)/uGrid.xy;
      vec4 stRim=textureLod(tTerrain,rimNodeUV,0.);
      float hasGrassAtlas=step(.5,textureLod(tGrass,vec2(.05,.05),0.).a);
      float platCt=0.;
      float grassPres=smoothstep(.35,.75,stRim.g)*hasGrassAtlas;
      if(uLevel>.5){
       ivec2 fMax=ivec2(uFields.xy)-ivec2(1);
       ivec2 pTex=clamp(ivec2(floor(rimOutPt*.5+.5)),ivec2(0),fMax);
       pTex.y+=int(floor(uLevel+.5))*int(floor(uFields.y+.5));
       platCt=floor(texelFetch(tBeach,pTex,0).b*255.+.5);
       bool platGrass=(platCt<.5)||(platCt>3.5&&platCt<6.5)||(platCt>79.5&&platCt<89.5);
       grassPres=(platGrass?1.:0.)*hasGrassAtlas;
      }
      float dryPres=1.-grassPres;

      vec3 meadowSample=textureLod(tGrass,(vec2(.5)+mirrored(vWorld,.00390625)*255.)*.0009765625,0.).rgb;
      vec3 meadowRef=(uLevel>.5)?((platCt>.5)?grassPalette(meadowSample,platCt>79.5?platCt-76.:platCt-3.):meadowSample):nodeGrass(meadowSample,stRim);
      if(isCurb){
       vec4 cRing=curb_stone_ring(vWorld,d_true,wallH,outN,grassPres,meadowRef);
       bankRgb=cRing.rgb;
       base.a=outerAlpha*mix(1.,cRing.a,bankPart);
      }else if(isBrick){
       vec3 brH=brick_bank_axis(rim,vWorld.x,d_true);
       vec3 brV=brick_bank_axis(rim,vWorld.y+37.,d_true);
       bankRgb=(brH*wh+brV*wv)/wSum;
      }

      float bSun=clamp(.18*bankNrm.y-.92*bankNrm.x,-1.,1.);
      vec3 bDir=mix(vec3(1.),vec3(1.26,1.18,.98),max(bSun,0.));
      bDir=mix(bDir,vec3(.44,.46,.43),smoothstep(-.04,.65,-bSun));
      if(isCurb){
       vec3 curbTint=mix(vec3(.98,.98,.96),bDir,.18);
       curbTint*=mix(vec3(1.),vec3(.74,.78,.76),smoothstep(.80,.99,wallH)*.42);
       bankRgb*=mix(vec3(1.),curbTint,clamp(relGain,0.,1.));
      }else if(isBrick){
       vec3 brDir=mix(vec3(1.),vec3(1.16,1.10,.98),max(bSun,0.));
       brDir=mix(brDir,vec3(.66,.68,.72),smoothstep(-.05,.65,-bSun));
       float copHi=1.-smoothstep(.35,2.4,d_true);
       float wetFoot=smoothstep(.72,.99,wallH);
       vec3 brTint=brDir*(1.+.16*copHi*(.5+.5*max(bSun,-.1)))+vec3(.045,.040,.030)*copHi;
       brTint*=mix(vec3(1.),vec3(.54,.58,.58),wetFoot*.62);
       bankRgb*=mix(vec3(1.),brTint,clamp(relGain,0.,1.));
       if(grassPres>.005){
        float twX=.55*sin(vWorld.x*.24+.8)+.32*cos(vWorld.x*.13-.4);
        float twY=.55*sin((vWorld.y+31.)*.24+.8)+.32*cos((vWorld.y+31.)*.13-.4);
        float turfReach=max(.42,(.58+.10*(twX*wh+twY*wv)/wSum)*max(chanOpen,.72));
        float solidTurf=1.-smoothstep(turfReach-.42,turfReach+.10,d_true);
        float distFringe=2.35-(d_true-(turfReach-.50))*1.45;
        vec4 gEdge=sourceEdgeOriented(vWorld,distFringe,-outN);
        float tipMask=smoothstep(.46,.72,gEdge.a)*(1.-smoothstep(turfReach+.08,turfReach+.58,d_true));
        float bladeMask=clamp(max(solidTurf,tipMask),0.,1.)*grassPres;
        float underBand=smoothstep(turfReach-.15,turfReach+.35,d_true)*(1.-smoothstep(turfReach+.6,turfReach+1.8,d_true));
        float underSh=clamp(underBand*.34*(1.-bladeMask),0.,.28)*grassPres;
        bankRgb*=mix(vec3(1.),vec3(.42,.40,.38),underSh);
        if(bladeMask>.001){
         vec3 rawGr=mix(meadowSample,gEdge.rgb,smoothstep(turfReach-.8,turfReach+.12,d_true));
         vec3 fCol=(uLevel>.5)?((platCt>.5)?grassPalette(rawGr,platCt>79.5?platCt-76.:platCt-3.):rawGr):nodeGrass(rawGr,stRim);
         vec4 custom=textureLod(tLip,(rimOutPt*.25+.5)/uGrid.xy,0.);
         if(custom.a>.004)fCol=mix(fCol,tintCustomColor(rawGr,custom.rgb/custom.a),custom.a);
         float rimCatch=smoothstep(.12,turfReach-.05,d_true)*bladeMask;
         float sunLip=clamp(.55+.45*max(bSun,bankNrm.y*.55),0.,1.);
         fCol=fCol*mix(vec3(.99,1.,.98),vec3(1.14,1.15,.98),rimCatch*sunLip)+vec3(.085,.115,.016)*rimCatch*sunLip;
         bankRgb=mix(bankRgb,clamp(fCol,0.,1.),bladeMask);
        }
       }
      }else{
       float curbHi=(1.-smoothstep(.05,.24,wallH))*dryPres;
       float lipUnder=smoothstep(.18,.26,wallH)*(1.-smoothstep(.30,.44,wallH))*dryPres;
       float wetStart=mix(.60,.82,grassPres);
       float wetBase=smoothstep(wetStart,.99,wallH);
       float sunBelly=grassPres*smoothstep(.42,.56,wallH)*(1.-smoothstep(.78,.93,wallH));
       vec3 wallTint=bDir;
       if(dryPres>.01&&rim<.5){
        vec3 rimLand;
        if(uLevel>.5){
         if(platCt>7.5&&platCt<8.5)rimLand=textureLod(tTops,vec2(fract(vWorld.x/192.)*254.+769.,fract(vWorld.y/192.)*254.+1.)/uLandSize,0.).rgb;
         else if(platCt>16.5)rimLand=landColor(vWorld,platCt-16.);
         else rimLand=soilColor(vWorld);
        }else{
         rimLand=landColor(vWorld,floor(stRim.b*255.+.5));
        }
        bankRgb=mix(bankRgb,mix(bankRgb,rimLand,.62),(1.-smoothstep(.04,.24,wallH))*dryPres);
       }
       wallTint=wallTint*(1.+.36*curbHi*(.50+.50*max(bSun,-.15))+.22*sunBelly*(.60+.40*max(bSun,0.)))+vec3(.105,.086,.046)*curbHi+vec3(.045,.036,.016)*sunBelly;
       wallTint*=mix(vec3(1.),vec3(.52,.51,.48),lipUnder*.80);
       wallTint*=mix(vec3(1.),vec3(.40,.44,.42),wetBase*mix(.82,.72,grassPres));
       bankRgb*=mix(vec3(1.),wallTint,clamp(relGain,0.,1.));

       if(grassPres>.005){
        float twX=.55*sin(vWorld.x*.24+.8)+.32*cos(vWorld.x*.13-.4)+.18*sin(vWorld.x*.51+1.7);
        float twY=.55*sin((vWorld.y+31.)*.24+.8)+.32*cos((vWorld.y+31.)*.13-.4)+.18*sin((vWorld.y+31.)*.51+1.7);
        float turfWave=(twX*wh+twY*wv)/wSum;
        float baseReach=(rim>=.5?1.15:mix(1.50,2.45,smoothstep(-.35,.55,bankNrm.y)))*max(chanOpen,.68);
        float turfReach=max(.88,baseReach+turfWave*(rim>=.5?.24:.58));
        float solidTurf=1.-smoothstep(turfReach-.75,turfReach+.12,d_true);
        float distFringe=2.35-(d_true-(turfReach-.80))*1.25;
        vec4 gEdge=sourceEdgeOriented(vWorld,distFringe,-outN);
        float tipMask=smoothstep(.42,.68,gEdge.a)*(1.-smoothstep(turfReach+.18,turfReach+1.05,d_true));
        float bladeMask=clamp(max(solidTurf,tipMask),0.,1.)*grassPres;
        float underBand=smoothstep(turfReach-.25,turfReach+.55,d_true)*(1.-smoothstep(turfReach+1.5,turfReach+4.5,d_true));
        float underSh=clamp(underBand*.92*(1.-bladeMask),0.,.86)*grassPres;
        bankRgb*=mix(vec3(1.),vec3(.18,.15,.10),underSh);
        if(bladeMask>.001){
         vec3 rawGr=mix(meadowSample,gEdge.rgb,smoothstep(turfReach-1.2,turfReach+.15,d_true));
         vec3 fCol=(uLevel>.5)?((platCt>.5)?grassPalette(rawGr,platCt>79.5?platCt-76.:platCt-3.):rawGr):nodeGrass(rawGr,stRim);
         vec4 custom=textureLod(tLip,(rimOutPt*.25+.5)/uGrid.xy,0.);
         if(custom.a>.004)fCol=mix(fCol,tintCustomColor(rawGr,custom.rgb/custom.a),custom.a);
         float rimCatch=smoothstep(.20,turfReach-.10,d_true)*bladeMask;
         float sunLip=clamp(.55+.45*max(bSun,bankNrm.y*.55),0.,1.);
         fCol=fCol*mix(vec3(.99,1.,.98),vec3(1.14,1.15,.98),rimCatch*sunLip)+vec3(.085,.115,.016)*rimCatch*sunLip;
         bankRgb=mix(bankRgb,clamp(fCol,0.,1.),bladeMask);
        }
       }
      }
     }
    }else{
     base=tile(beach?192.:0.,beach?15.:effMask,beach?fract(vWorld/16.):uv);
     shore=tile(384.,effMask,bankUV);
     if(!beach&&base.a<.008)discard;
     bankPart=beach?0.:bank_fraction(base.rgb)*(1.-cliffSeal);
     waterPart=clamp(max(water_fraction(base.rgb),cliffSeal),0.,1.)*(1.-bankPart)*(beach?1.:smoothstep(.55,.95,base.a));
     bankRgb=base.rgb*bankShade;
     if(!beach&&rim>=0.&&bankPart>.001)bankRgb=bank_material(bankRgb,rim,vWorld);
     wSrc=base.rgb;
    }
    vec3 waterColor=wSrc*uWaterTint;
    if(style>5.5)waterColor=mix(waterColor,style_color(style)*(.75+dot(wSrc,vec3(.299,.587,.114))*.45),.78);
    base.rgb=mix(bankRgb,waterColor,waterPart);
    float ocean=beach?feather(7.,18.,fixedD):(uBankRelief>.001?mix(.26,1.,smoothstep(0.,4.5,max(d_water,0.)))*waterPart:shore.r*waterPart);
    if(beach){float landFade=min(4.5,max(.55,reach*.45));
     base.a=feather(-landFade,8.,fixedD);
     base.rgb=mix(vec3(.48,.77,.79),base.rgb,feather(3.,16.,fixedD));
    }
    float phase=beach?uTime/160.:(uTime*.008+.22*sin(dot(vWorld,vec2(.013,.009))));
    phase*=style_speed(style);
    float a=mod(floor(phase),8.),b=mod(a+1.,8.),fraction=fract(phase);
    float variant=beach?0.:(kind<2.5?kind-1.:(kind<4.5?kind-1.+(dir>4.5?2.:0.):0.));
    vec2 flow=beach?vWorld/96.:oriented(vWorld/96.,dir);vec4 ripple=mix(wave(variant,a,flow),wave(variant,b,flow),fraction);
    vec4 detail=mix(wave(variant,a,flow*1.71+vec2(.37,.19)),wave(variant,b,flow*1.71+vec2(.37,.19)),fraction);
    ripple=mix(ripple,detail,.14);float gain=(kind>1.5&&kind<2.5)||(kind>3.5&&kind<4.5)?.46:.32;
    gain*=ocean*uRippleGain;base.rgb=base.rgb*(1.-ripple.a*gain)+ripple.rgb*gain;
    if(beach){
     if(uHasSurfSheet){
      // VeVachGodot 4.0 — True 2.5D Animal Crossing & Coral Island Shoreline Shader:
      // 1) Shallow crystal-clear depth fade & 2.5D normal refraction + sun specular glints
      // 2) Approaching 2.5D wavelets with 3D under-crest seabed shadow & emerald subsurface glow
      // 3) Perforated d1 expanding-hole swash blanket + 3D water-lip shadow on sand
      vec2 gD=vec2(coast(vWorld+vec2(4.,0.))-coast(vWorld-vec2(4.,0.)),coast(vWorld+vec2(0.,4.))-coast(vWorld-vec2(0.,4.)));
      vec2 nSh=gD/max(1e-4,length(gD))*clamp(length(gD)/.15,0.,1.);
      float tN=uTime*.000048*style_speed(style);
      vec4 nA=textureLod(tSurfSheet,vWorld/165.+vec2(-tN,tN),0.);
      vec4 nB=textureLod(tSurfSheet,vec2(vWorld.x*.866-vWorld.y*.5,vWorld.x*.5+vWorld.y*.866)/125.+vec2(tN,-tN)+.37,0.);
      vec2 wNrm=(vec2(nA.b,nA.a)-.5)*1.15+(vec2(nB.b,nB.a)-.5)*.95;
      // Beer-Lambert shallow sand transparency (gradual 2.5D depth fade instead of flat cut!)
      float depM=max(0.,fixedD)/13.5;
      base.a=clamp(1.-.82*exp(-depM*1.65),feather(-min(4.5,max(.55,reach*.45)),6.,fixedD)*.35,1.);
      float sunDot=wNrm.x*.62-wNrm.y*.78;
      base.rgb=clamp(base.rgb+vec3(.04,.09,.10)*sunDot*smoothstep(2.,12.,fixedD),0.,1.);
      float glint=smoothstep(.36,.48,sunDot)*smoothstep(.62,.82,nA.r)*smoothstep(12.,26.,fixedD);
      over(base,vec3(.96,.995,1.),glint*.68);
      // Swash timing & 2.5D approaching wavelets
      float pSw=fract((uTime/3200.)*style_speed(style)-delay);
      float r01=pSw<.06?0.:(pSw<.44?spow(sin((pSw-.06)/.38*1.5707963),.92):(pSw<.54?1.:(pSw<.92?.98*spow(cos((pSw-.54)/.38*1.5707963),1.32):0.)));
      float hRad=pSw<.06?.90:(pSw<.44?(.15+.09*(pSw-.06)/.38):(pSw<.54?(.24+.06*(pSw-.44)/.10):(pSw<.92?(.30+.54*spow((pSw-.54)/.38,.85)):.90)));
      float shStr=pSw<.06?0.:(pSw<.44?smoothstep(.03,.20,(pSw-.06)/.38)*.90:(pSw<.54?.88:(pSw<.92?.85*spow(1.-(pSw-.54)/.38,1.15):0.)));
      float rimStr=pSw<.06?0.:(pSw<.44?smoothstep(.02,.18,(pSw-.06)/.38)*.95:(pSw<.54?.90:(pSw<.92?.85*spow(1.-(pSw-.54)/.38,1.55):0.)));
      float lobeW=.55*sin(vWorld.x*.095+vWorld.y*.085+.5)+.45*cos(vWorld.x*.062-vWorld.y*.105-.8);
      float dSw25=d+lobeW*.7+wNrm.x*.9;
      for(int j=0;j<2;j++){
       float uTr=fract(.5*float(j)-.5*((uTime/3200.)*style_speed(style)-delay));
       float posD=24.*spow(uTr,1.22);
       float arcV=smoothstep(.36,.72,.52+.48*sin(vWorld.x*.030-vWorld.y*.035+float(j)*2.4)+wNrm.x*.45);
       float vis=(1.-smoothstep(.56,.94,uTr))*smoothstep(0.,.10,uTr)*arcV;
       float dl=dSw25-posD;
       float underSh=exp(-sq((dl+1.1)/.95))*vis*.18;
       base.rgb*=1.-underSh*vec3(.85,.55,.40);
       float sss=exp(-sq((dl-1.4)/1.9))*vis*.22;
       over(base,vec3(.44,.93,.90),sss);
       float crLip=exp(-sq(dl/(.55+.35*(1.-uTr))))*vis*(.48+.28*(1.-uTr));
       vec2 qW=vWorld+nSh*(.42*clamp(d,0.,34.)-posD*.80);
       vec4 wCut=textureLod(tSurfSheet,qW/120.+float(j)*.37,0.);
       float trEnv=clamp(1.-max(0.,dl)/3.2,0.,1.)*step(0.,dl);
       float trFm=smoothstep(.36+.42*(1.-trEnv),.48+.42*(1.-trEnv),wCut.r)*trEnv*vis*.56;
       over(base,vec3(.965,.992,1.),max(crLip,trFm));
      }
      // Iconic Animal Crossing perforated d1 swash sheet + 3D lip shadow on sand
      float front25=-reach*r01*(.85+.18*(.5+.5*lobeW));
      float swAct=smoothstep(.01,.07,r01)*away;
      float lipSh=exp(-sq((dSw25-(front25-.7))/.62))*shStr*swAct*.20;
      over(base,vec3(.18,.19,.15),lipSh);
      vec2 qSw=vWorld+nSh*(.42*clamp(d,-14.,10.)-front25*.88);
      vec4 swT=textureLod(tSurfSheet,qSw/112.,0.);
      float d1H=min(swT.r,swT.g*1.14);
      float swBody=smoothstep(front25-.35,front25+.45,dSw25)*(1.-smoothstep(1.0,3.8,dSw25))*swAct;
      over(base,vec3(.53,.89,.88),swBody*shStr*.24);
      float effHR=clamp(hRad+smoothstep(front25+.8,3.0,dSw25)*.22,.16,.94);
      float perfFm=smoothstep(effHR,effHR+.11,d1H)*swBody*shStr*.82;
      float leadRim=exp(-sq((dSw25-(front25+.3))/(.65+.22*swT.r)))*rimStr*swAct*.92;
      float acFm=clamp(max(leadRim,perfFm),0.,.94);
      over(base,vec3(.80,.96,.98),smoothstep(.10,.50,acFm)*.42);
      over(base,vec3(.98,.996,1.),acFm*.90);
     }else{
      float grain=noise(vWorld*.85),lobes=noise(vWorld*.23);
      float jitter=(lobes-.5)*.55*motion.x;
      float front=-reach*motion.x+jitter;
      float thickness=1.3*profile.b*3.*(.78+.22*lobes)*motion.y*smoothstep(0.,.20,motion.x);
      float swash_on=motion.y*smoothstep(0.,.18,motion.x);
      float band=smoothstep(front-.4,front+.15,d)*(1.-smoothstep(front+thickness-.2,front+thickness+.6,d))*swash_on;
      over(base,vec3(.92,.975,.985),band*.92);
     }
    }
    if(uLevel<.5&&!uPlan){
     float cShadow=textureLod(tContact,(vWorld/2.+.5)/uFields.xy,0.).r;
     base.rgb*=mix(vec3(1.),vec3(.58,.68,.82),clamp(cShadow*1.25,0.,1.));
    }
    if(!beach&&waterPart>.001&&uBankRelief>.001&&d_water<15.2){
     float bankW=waterPart*(1.-cliffSeal)*clamp(uBankRelief,0.,1.);
     // Layer 1 (mm0/mm1): Dark wet rock-foot crevice grounding stones into water (d_water ~ 0..1.35u)
     float footCrev=(1.-smoothstep(.25,1.38,max(d_water,0.)))*bankW;
     base.rgb=mix(base.rgb,base.rgb*vec3(.24,.40,.38),footCrev*.80);
     // Layer 3 (mm0/mm1): Wide hue-faithful submerged shadow band beneath North & West walls (d_water ~ 2.4..13.4u)
     float sunCast=clamp(dot(bankNrm,vec2(.68,.73)),-1.,1.);
     float shReach=mix(4.8,13.4,.5+.5*sunCast);
     float shStr=mix(.34,.76,.5+.5*sunCast);
     float castDrop=(1.-smoothstep(2.2,mix(3.6,8.2,max(sunCast,0.)),max(d_water,0.)))*max(sunCast,0.)*.22;
     float bankSlope=smoothstep(.85,2.45,d_water)*(1.-smoothstep(2.8,shReach,max(d_water,0.)));
     float depthMix=clamp((bankSlope*shStr+castDrop)*bankW,0.,.76);
     vec3 bankDeep=base.rgb*vec3(.26,.46,.45);
     base.rgb=mix(base.rgb,bankDeep,depthMix);
     // Layer 2 (mm0/mm1): Crisp organic aqua-white meniscus hugging scalloped boulders (d_water ~ 1.05..3.15u)
     float tB=uTime*.001*style_speed(style);
     float wLap=.5+.5*sin(dot(vWorld,vec2(.17,-.13))+1.2*sin(dot(vWorld,vec2(.053,.071)))-tB*1.6);
     float noseBoost=clamp(.5+.32*footScallop,.28,1.);
     float southVis=rim>=.5?1.:mix(.40,1.,smoothstep(-.65,.05,bankNrm.y));
     float menReach=(2.55+.52*wLap)*mix(.82,1.16,noseBoost);
     float bMen=smoothstep(.92,1.50,d_water)*(1.-smoothstep(menReach-.35,menReach+.55,d_water))*bankW*southVis;
     float bCrest=exp(-sq((d_water-1.78)/.46))*bankW*southVis;
     vec3 bMenCol=mix(waterColor,vec3(.90,.99,.97),.74);
     vec3 bCrestCol=mix(waterColor,vec3(.97,1.,.99),.86);
     over(base,bMenCol,bMen*(.68+.14*wLap));
     over(base,bCrestCol,bCrest*(.62+.18*wLap)*mix(.76,1.,noseBoost));
     float bRip=exp(-sq((d_water-(5.4+.70*wLap))/.54))*bankW*southVis*(.11+.09*wLap);
     over(base,bMenCol,bRip);
    }
    if(bank>.005){
     float rawCD=(1.-bank)*12.;
     float cSpline=rawCD<6.2?cliff_spline_dist(vWorld):rawCD;
     float cliffDist=mix(cSpline,rawCD,smoothstep(3.6,5.8,rawCD));
     float aaCliff=clamp(max(pxX,pxY)*.82,.85,1.35);
     float bankClear=(uBankRelief>.001||effMask>14.5||beach)?1.:smoothstep(.10,.60,shore.r);
     float cliffMask=smoothstep(.01,.20,bank)*smoothstep(.04,.35,base.a)*waterPart*(1.-bankPart)*bankClear;
     float footReflect=(1.-smoothstep(.15,1.25,cliffDist))*cliffMask;
     base.rgb=mix(base.rgb,base.rgb*vec3(.26,.40,.50),footReflect*.76);
     float trough=(1.-smoothstep(3.6,12.0,cliffDist))*smoothstep(.55,2.3,cliffDist);
     vec3 abyssal=base.rgb*vec3(.24,.38,.48);
     base.rgb=mix(base.rgb,abyssal,trough*.78*cliffMask);
     float tC=uTime*.001*style_speed(style);
     float wHarm=.5+.5*sin(dot(vWorld,vec2(.19,.15))-tC*1.85+1.35*sin(dot(vWorld,vec2(-.07,.12))+tC*1.05));
     float secDist=6.8+1.0*wHarm;
     float secWave=exp(-sq((cliffDist-secDist)/.48))*((.13+.11*wHarm))*cliffMask;
     over(base,vec3(.76,.96,.98),secWave);
     float nF=noise(vWorld*.38+vec2(tC*.32,-tC*.24));
     float nBub=noise(vWorld*1.25-vec2(tC*.52,tC*.38));
     float lobeC=.5+.5*sin(dot(vWorld,vec2(.16,-.21))+1.55*sin(dot(vWorld,vec2(.061,.083)))+tC*1.45);
     float breathC=.86+.14*sin(tC*2.1+lobeC*3.14159265);
     float foamReach=(1.95+1.15*spow(lobeC,1.2)+.38*(nF-.5))*breathC;
     float innerFoam=smoothstep(.32,1.55,cliffDist);
     float foamEnv=innerFoam*(1.-smoothstep(foamReach-aaCliff,foamReach+aaCliff*.85,cliffDist))*cliffMask;
     float foamBelly=smoothstep(foamReach*.42,foamReach*.88,cliffDist)*foamEnv;
     float laceCut=smoothstep(.32,.72,nBub)*smoothstep(1.10,foamReach,cliffDist);
     float foamTop=foamEnv*(1.-.38*laceCut);
     over(base,vec3(.52,.85,.90),foamBelly*.62);
     over(base,vec3(.95,.995,1.),foamTop*.90);
     float bubblesC=exp(-sq((cliffDist-foamReach-.65)/.65))*smoothstep(.72,.90,nBub)*cliffMask;
     over(base,vec3(.95,.995,1.),bubblesC*.42);
     float glintC=.92+.08*sin(dot(vWorld,vec2(.58,-.43))+tC*3.2);
     float meniscus=smoothstep(.32,1.62,cliffDist)*(1.-smoothstep(1.65,3.30,cliffDist))*cliffMask;
     over(base,vec3(1.),meniscus*.95*glintC);
    }
    if(base.a<.008)discard;
    return base;
   }
vec3 output_rgb(vec3 rgb) {
    if (OUTPUT_IS_SRGB) return rgb;
    return mix(rgb / 12.92, pow((rgb + vec3(.055)) / 1.055, vec3(2.4)), step(vec3(.04045), rgb));
}

void fragment() { vec4 c = shade_water(); ALBEDO = output_rgb(c.rgb); ALPHA = c.a; }

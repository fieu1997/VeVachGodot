shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mul;
uniform vec3 uWaterTint = vec3(1.);
uniform float uRippleGain = 1.;
uniform float uBankRelief = 1.;
uniform sampler2D tBankRelief : filter_linear, repeat_disable;
uniform sampler2D tBankGray : filter_linear, repeat_enable;
uniform sampler2D tBankWarm : filter_linear, repeat_enable;
uniform sampler2D tBankBrick : filter_linear, repeat_enable;
uniform sampler2D tAtlas : filter_linear, repeat_disable;uniform sampler2D tWater : filter_nearest, repeat_disable;uniform sampler2D tTerrain : filter_nearest, repeat_disable;uniform sampler2D tContact : filter_linear, repeat_disable;uniform sampler2D tBeach : filter_linear, repeat_disable;uniform sampler2D tProfile : filter_linear, repeat_disable;uniform vec4 uGrid;uniform vec4 uFields;const bool uWetOnly = true;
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
   float receiver(vec2 p){vec2 c=p/4.,i=floor(c),f=fract(c);
    vec4 h=vec4(heightNode(i),heightNode(i+vec2(1.,0.)),heightNode(i+vec2(1.,1.)),heightNode(i+vec2(0.,1.)));float z=0.;
    for(int k=1;k<=5;k++){vec4 wet=step(vec4(float(k)),h);float m=dot(wet,vec4(1.,2.,4.,8.));if(shape(m,f)>.5)z=float(k);}return z;
   }
   vec4 tile(float row,float mask,vec2 uv){vec2 base=vec2(mod(mask,8.)*96.,row+floor(mask/8.)*96.);
    return textureLod(tAtlas,(base+vec2(.5)+clamp(uv,0.,1.)*95.)/vec2(768.,1152.),0.);}
   vec4 wave(float variant,float frame,vec2 uv){vec4 c=textureLod(tAtlas,(vec2(frame*96.,576.+variant*96.)+.5+fract(uv)*95.)/vec2(768.,1152.),0.);return vec4(c.rgb*c.a,c.a);}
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
   // Style table from water_styles.gd (assets/terrain catalog); constants below are the built-in fallback.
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
   vec3 new_bank_material(float id,vec2 world){
    if(id>9.5){
     vec3 pixel=textureLod(tBankBrick,world/vec2(28.,4.8),0.).rgb;
     vec3 tint=id<10.5?vec3(.52,.32,.18):vec3(.72,.29,.18);
     return tint*(dot(pixel,vec3(.299,.587,.114))/.55);
    }
    float row=floor(world.y/2.6);vec2 cell=vec2(world.x/3.8+mod(row,2.)*.5,world.y/2.6);
    vec2 index=floor(cell);float seed=bank_hash(index);vec2 q=fract(cell)-.5;
    q+=vec2((seed-.5)*.08,(bank_hash(index+vec2(3.,7.))-.5)*.05);q.x+=q.y*(seed-.5)*.35;
    float distance=length(q/vec2(.43+seed*.035,.40+bank_hash(index+vec2(8.,2.))*.045));
    vec3 pixel=textureLod(tBankGray,world/12.,0.).rgb;
    vec3 body=mix(vec3(.68,.68,.62),pixel,.35)*(.80+.20*seed);
    body*=.75+.25*sqrt(max(0.,1.-distance*distance))+.12*(-q.x-q.y);
    return mix(vec3(.24,.25,.23),body,1.-smoothstep(.88,1.04,distance));
   }
   vec3 bank_material(vec3 authored,float id,vec2 world){
    if(id<.5||id>11.5||(id>7.5&&id<8.5))return authored;
    float shade=clamp(dot(authored,vec3(.299,.587,.114))/.52,.28,1.55);
    if(id>8.5)return new_bank_material(id,world)*shade;
    if(id<1.5)return authored*vec3(.66,.64,.62);
    if(id<2.5)return vec3(.85,.71,.43)*shade;
    vec2 uv=world/vec2(48.,28.);
    vec3 material=textureLod(tBankGray,uv,0.).rgb;
    if(id>3.5&&id<4.5)material=textureLod(tBankWarm,uv,0.).rgb;
    if(id>4.5&&id<6.5)material=textureLod(tBankBrick,uv,0.).rgb;
    if(id>5.5&&id<6.5)material=vec3(.62,.30,.20)*(.55+dot(material,vec3(.299,.587,.114))*.75);
    if(id>6.5)material=mix(material,vec3(.27,.40,.20),.35+.10*sin(world.x*.13+world.y*.17));
    return material*shade;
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
    float pSw=fract((uTime/3200.)*style_speed(style)-delay);
    float r01=pSw<.06?0.:(pSw<.44?spow(sin((pSw-.06)/.38*1.5707963),.92):(pSw<.54?1.:(pSw<.92?.98*spow(cos((pSw-.54)/.38*1.5707963),1.32):0.)));
    float wetEnv=pSw<.06?(.22*(1.-pSw/.06)):(pSw<.54?smoothstep(.06,.22,pSw):(pSw<.98?mix(1.,.24,(pSw-.54)/.44):.22));
    float lobeW=.55*sin(vWorld.x*.095+vWorld.y*.085+.5)+.45*cos(vWorld.x*.062-vWorld.y*.105-.8);
    float maxReach=reach*(.85+.18*(.5+.5*lobeW));
    float frontCur=-maxReach*r01;
    float wetBand=smoothstep(-maxReach-1.1,-maxReach+.5,d)*(1.-smoothstep(-.3,.6,d));
    float newlyExposed=smoothstep(frontCur-.6,frontCur+.4,d);
    if(uWetOnly){float wAmt=clamp(wetBand*away*wetEnv*mix(.55,1.,newlyExposed),0.,1.);vec3 wMul=vec3(1.-wAmt*.19,1.-wAmt*.24,1.-wAmt*.33)+vec3(.06,.08,.10)*spow(wAmt,1.6);return vec4(clamp(wMul,0.,1.),1.);}
    vec4 base=tile(beach?192.:0.,beach?15.:mask,beach?fract(vWorld/16.):uv);
    vec2 bankUV=uv;float bankShade=1.;
    if(!beach&&mask>.5&&mask<14.5&&uBankRelief>.001){
     vec2 lookup=(vec2(mod(mask,8.),floor(mask/8.))*96.+.5+uv*95.)/vec2(768.,192.);
     vec3 mapping=textureLod(tBankRelief,lookup,0.).rgb;
     bankUV=mix(uv,mapping.rg,uBankRelief);bankShade=mix(1.,mapping.b,uBankRelief);
     vec4 warped=tile(0.,mask,bankUV);
     base.rgb=mix(base.rgb,warped.rgb,min(1.,warped.a/max(base.a,.001)));
    }
    vec4 shore=tile(384.,mask,bankUV);if(!beach&&base.a<.008)discard;
    float bankPart=beach?0.:bank_fraction(base.rgb);float waterPart=water_fraction(base.rgb);
    base.rgb*=mix(1.,bankShade,bankPart);
    if(!beach&&rim>=0.&&bankPart>.001)base.rgb=mix(base.rgb,bank_material(base.rgb,rim,vWorld),bankPart);
    vec3 waterColor=base.rgb*uWaterTint;
    if(style>5.5)waterColor=mix(waterColor,style_color(style)*(.75+dot(base.rgb,vec3(.299,.587,.114))*.45),.78);
    base.rgb=mix(base.rgb,waterColor,waterPart);
    float ocean=beach?feather(7.,18.,fixedD):shore.r*waterPart;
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
     float grain=noise(vWorld*.85),lobes=noise(vWorld*.23);
     float jitter=(lobes-.5)*.55*motion.x;
     float front=-reach*motion.x+jitter;
     float thickness=1.3*profile.b*3.*(.78+.22*lobes)*motion.y*smoothstep(0.,.20,motion.x);
     base.rgb=mix(base.rgb,vec3(.025,.65,.77),.16*smoothstep(3.,22.,d)*ocean);
     for(int j=0;j<2;j++){float incoming=fract(uTime/2560.+.5*float(j)-delay),swellDistance=3.+28.*(1.-incoming);
      float swell=exp(-sq((d-swellDistance)/2.4))*sin(incoming*3.14159265)*.06*ocean;
      over(base,vec3(.48,.88,.92),swell);}

     float film=feather(front-1.,front+1.4,fixedD)*(1.-feather(-.2,2.8,fixedD))*motion.z;
     over(base,vec3(.30,.73,.79),film*.60);
     float foamShadow=exp(-sq((d-front+.6)/.7))*motion.z*smoothstep(0.,.2,motion.x);
     over(base,vec3(.20,.22,.18),foamShadow*.14);
     float swash_on=motion.y*smoothstep(0.,.18,motion.x);
     float band=smoothstep(front-.4,front+.15,d)*(1.-smoothstep(front+thickness-.2,front+thickness+.6,d))*swash_on;
     over(base,vec3(.92,.975,.985),band*.92);
     float belly=smoothstep(front+thickness*.4,front+thickness*.65,d)*(1.-smoothstep(front+thickness,front+thickness+.65,d))*swash_on;
     over(base,vec3(.50,.80,.85),belly*.44);
     float ridge=exp(-sq((d-front-.15)/.45))*swash_on;
     over(base,vec3(1.),ridge*.82);
     float tail=exp(-sq((d-front-thickness-1.8)/.55))*swash_on*.22;
     over(base,vec3(.91,.98,1.),tail);
     float laceStrength=smoothstep(.50,.56,p)*(1.-smoothstep(.66,.90,p));
     float gate=smoothstep(.35,.72,profile.a);
     float lace=0.;
     for(int i=0;i<3;i++){float position=mix(-reach,front,.30+.25*float(i));lace+=exp(-sq((d-position)/.45))*laceStrength*gate*smoothstep(.34,.75,grain)*.35;}
     float mark=smoothstep(.52,.60,p)*(1.-smoothstep(.60,1.,p));
     float remnant=exp(-sq((d+reach)/.45))*mark*(.12+.40*gate);
     over(base,vec3(.94,.99,1.),lace+remnant);
     float bubbles=exp(-sq((d-front-thickness-1.)/1.8))*smoothstep(.72,.90,grain)*swash_on*.24;
     over(base,vec3(.93,.99,1.),bubbles);
    }
    if(bank>.005){
     float pulse=.72+.28*sin(uTime*.003+dot(vWorld,vec2(.15,.11)));
     base.rgb*=1.-bank*.10*waterPart;
     over(base,vec3(.83,.95,.96),bank*pulse*.48*smoothstep(.01,.25,base.a)*waterPart);
    }
    if(base.a<.008)discard;
    if(uLevel<.5&&!uPlan)base.rgb*=1.-textureLod(tContact,(vWorld/2.+.5)/uFields.xy,0.).r;
    return base;
   }
vec3 output_rgb(vec3 rgb) {
    if (OUTPUT_IS_SRGB) return rgb;
    return mix(rgb / 12.92, pow((rgb + vec3(.055)) / 1.055, vec3(2.4)), step(vec3(.04045), rgb));
}

void fragment() { vec4 c = shade_water(); ALBEDO = output_rgb(c.rgb); ALPHA = c.a; }

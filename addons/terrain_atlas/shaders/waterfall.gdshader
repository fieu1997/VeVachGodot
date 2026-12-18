shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform float uTime=0.0;
uniform sampler2D tTerrain : filter_nearest, repeat_disable;
uniform sampler2D tAtlas : filter_linear, repeat_disable;
uniform vec4 uGrid;
uniform vec4 uStyle[32];
uniform float uStyleBase[32];
uniform int uStyleCount=0;
varying vec3 world_position;
void vertex(){world_position=VERTEX;}
float node_height(vec2 i){return texture(tTerrain,(clamp(i,vec2(0.),uGrid.xy-1.)+.5)/uGrid.xy).r*255.;}
float shape(float m,vec2 f){
 float x=f.x,y=f.y;
 if(m<.5)return 0.;if(m>14.5)return 1.;
 if(m<1.5)return x+y<=.5?1.:0.;if(m<2.5)return x-y>=.5?1.:0.;if(m<3.5)return y<=.5?1.:0.;
 if(m<4.5)return x+y>=1.5?1.:0.;if(m<5.5)return x+y<=.5||x+y>=1.5?1.:0.;if(m<6.5)return x>=.5?1.:0.;
 if(m<7.5)return y-x<=.5?1.:0.;if(m<8.5)return y-x>=.5?1.:0.;if(m<9.5)return x<=.5?1.:0.;
 if(m<10.5)return abs(x-y)>=.5?1.:0.;if(m<11.5)return x+y<=1.5?1.:0.;if(m<12.5)return y>=.5?1.:0.;
 if(m<13.5)return x-y<=.5?1.:0.;return x+y>=.5?1.:0.;
}
bool on_floor(vec2 p,float target_y){
 vec2 i=floor(p/4.),f=fract(p/4.);
 vec4 h=vec4(node_height(i),node_height(i+vec2(1.,0.)),node_height(i+vec2(1.)),node_height(i+vec2(0.,1.)));
 float lvl=floor(target_y/36.+.5);
 float ok_lo=lvl<.5?1.:step(.5,shape(dot(step(vec4(lvl),h),vec4(1.,2.,4.,8.)),f));
 float has_hi=step(.5,shape(dot(step(vec4(lvl+1.),h),vec4(1.,2.,4.,8.)),f));
 return ok_lo>.5&&has_hi<.5;
}
float wf_noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 vec4 h=fract(sin(vec4(dot(i,vec2(127.1,311.7)),dot(i+vec2(1.,0.),vec2(127.1,311.7)),dot(i+vec2(0.,1.),vec2(127.1,311.7)),dot(i+1.,vec2(127.1,311.7))))*43758.5453);
 return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}
int style_index(float k){return int(k+.5)-1;}
bool has_style(float k){int i=style_index(k);return uStyleCount>0&&i>=0&&i<uStyleCount&&i<32;}
vec3 style_color(float k){
 if(has_style(k))return uStyle[style_index(k)].rgb;
 if(k<5.5)return k<3.5?vec3(.259,.647,.753):vec3(.380,.729,.796);
 if(k<6.5)return vec3(.212,.620,.510);if(k<7.5)return vec3(.506,.831,.859);
 if(k<8.5)return vec3(.647,.549,.376);if(k<9.5)return vec3(.604,.788,.878);
 if(k<10.5)return vec3(.157,.392,.569);if(k<11.5)return vec3(.400,.482,.271);
 return vec3(.659,.843,.859);
}
float style_speed(float k){
 if(has_style(k))return uStyle[style_index(k)].a;
 if(k<5.5)return 1.;if(k<6.5)return .65;if(k<7.5)return 1.55;if(k<8.5)return .8;
 if(k<9.5)return .4;if(k<10.5)return .75;if(k<11.5)return .35;return 1.9;
}
vec3 output_rgb(vec3 c){if(OUTPUT_IS_SRGB)return c;return mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(vec3(.04045),c));}
void fragment(){
 float part=floor(COLOR.g*3.+.5),kind=floor(COLOR.r*255.+.5),edge_in=clamp(COLOR.b,0.,1.),clock=uTime*.001;
 float spd=style_speed(kind)*1.35;
 float fall_scale=mix(3.2,12.5,COLOR.a);
 float phase=UV.y*fall_scale-clock*spd;
 float phase_fast=UV.y*fall_scale*1.5-clock*spd*1.65;
 float frame=mod(floor(clock*8.),8.);
 vec4 authored=texture(tAtlas,(vec2(frame*96.,768.)+.5+fract(vec2(UV.x*.35,phase*.16))*95.)/vec2(768.,1152.));
 vec3 tint=style_color(kind);
 vec3 silky_aqua=mix(tint,vec3(.24,.82,.86),.42);
 vec3 deep_recess=tint*vec3(.30,.48,.62);
 vec3 aqua_belly=mix(silky_aqua,vec3(.74,.95,.98),.68);
 vec3 snow_foam=vec3(.99,.998,1.);

 // Straight gravity-true vertical chutes (zero wavy sine-noodle distortion, matching mm0.png & mm1.png)
 float chute_main=.5+.5*sin(UV.x*9.2+sin(UV.x*3.1+1.4)*1.25+sin(phase*3.14159)*.05);
 float chute_fine=.5+.5*sin(UV.x*21.5-.8+sin(UV.x*5.4)*.65);
 float streak_slow=wf_noise(vec2(UV.x*13.5+1.7,phase*1.35));
 float streak_fast=wf_noise(vec2(UV.x*25.0-2.3,phase_fast*1.12));
 float side_feather=smoothstep(.02,.24,edge_in);
 float oval_arch=mix(.08,1.,pow(smoothstep(.04,.88,edge_in),.80));
 float c_w1=.5+.5*sin(UV.x*3.1+.5);
 float c_w2=.5+.5*sin(UV.x*5.6-clock*1.7+1.4);
 float dome=pow(c_w1,.62)*.68+pow(c_w2,.70)*.32;

 vec3 color=silky_aqua;
 float alpha=.0;
 if(part>.5){
  if(!on_floor(world_position.xz,world_position.y))discard;
  if(part<1.5){
   // Part 1: Semicircular 3D cloud-lobed plunge cushion + vivid turquoise aerated halo + concentric ripples & droplets (mm0/mm1)
   float n_boil=wf_noise(vec2(UV.x*3.4+1.7,UV.y*4.8-clock*2.2));
   float cloud_lobe=(.28+.16*dome+.025*(n_boil-.5))*oval_arch;
   float aqua_halo=cloud_lobe+(.12+.04*c_w1)*oval_arch;
   float foam_core=1.-smoothstep(cloud_lobe-.055,cloud_lobe+.028,UV.y);
   float puff_dimple=smoothstep(.06,cloud_lobe*.85,UV.y)*(1.-dome)*(1.-foam_core*.35)*.28;
   float halo_mask=1.-smoothstep(aqua_halo-.06,aqua_halo+.09,UV.y);
   float trough=smoothstep(aqua_halo-.02,aqua_halo+.09,UV.y)*(1.-smoothstep(aqua_halo+.14,aqua_halo+.34,UV.y))*oval_arch;
   float r_coord=(UV.y-cloud_lobe)/max(oval_arch,.45);
   float rip_wave=sin(r_coord*16.-clock*4.2+sin(UV.x*2.1+1.1)*.18);
   float ripples=smoothstep(.56,.95,rip_wave)*smoothstep(.08,.18,r_coord)*(1.-smoothstep(.32,.56,r_coord))*oval_arch;
   float drop_n=wf_noise(vec2(UV.x*14.5-1.3,UV.y*18.-clock*2.8));
   float droplets=smoothstep(.76,.92,drop_n)*smoothstep(cloud_lobe-.01,cloud_lobe+.03,UV.y)*(1.-smoothstep(cloud_lobe+.08,cloud_lobe+.18,UV.y))*oval_arch;
   vec3 turq_halo=mix(silky_aqua,vec3(.44,.90,.95),.62);
   vec3 c_pool=mix(deep_recess,turq_halo,clamp(halo_mask*.95+ripples*.65+.20,0.,1.));
   vec3 c_foam=mix(vec3(.78,.94,.98),snow_foam,clamp(1.-puff_dimple,0.,1.));
   c_pool=mix(c_pool,c_foam,clamp(foam_core,0.,1.));
   c_pool=mix(c_pool,snow_foam,clamp(ripples*.68+droplets*.92,0.,1.));
   color=c_pool;
   alpha=clamp(trough*.26+halo_mask*.82+foam_core*.98+ripples*.52+droplets*.85,0.,.99)*(1.-smoothstep(.84,.99,UV.y))*side_feather;
  }else if(part<2.5){
   // Part 2: Dry ground / rock foot splash — dark wet rock ring + crisp white spray mist
   float n_spray=wf_noise(vec2(UV.x*7.5+2.3,UV.y*7.5-clock*3.1));
   float spray_core=(1.-smoothstep(.08,.44*oval_arch,UV.y))*(.70+.30*n_spray);
   float wet_ring=smoothstep(.04,.16,UV.y)*(1.-smoothstep(.34,.76*oval_arch,UV.y));
   color=mix(vec3(.18,.26,.30),snow_foam,clamp(spray_core*1.15,0.,1.));
   alpha=clamp(wet_ring*.34+spray_core*.82,0.,.92)*(1.-smoothstep(.68,.96,UV.y))*side_feather;
  }else{
   // Part 3: Seamless upper lip drawdown & organic scalloped roll-over into curtain (zero brink hairline!)
   float n_lip=wf_noise(vec2(UV.x*5.2+4.1,UV.y*4.8-clock*2.0));
   float roll_start=.50-.10*dome;
   float gather=smoothstep(.08,.66,UV.y)*(.74+.26*n_lip);
   float brink_crest=smoothstep(roll_start,roll_start+.24,UV.y);
   float brink_fade=1.-smoothstep(.89,.995,UV.y);
   float glint=.92+.08*sin(UV.x*4.4+clock*2.5+1.2);
   color=mix(silky_aqua,aqua_belly,clamp(gather*.90,0.,1.));
   color=mix(color,snow_foam,clamp(gather*.34+brink_crest*glint*.98,0.,1.));
   alpha=clamp(smoothstep(.02,.34,UV.y)*.56+brink_crest*.44,0.,.98)*brink_fade*side_feather;
  }
 }else{
  // Part 0: Silky vertical turquoise waterfall sheet + rounded 2.5D cloud boils rising at foot
  float chute_env=chute_main*.72+chute_fine*.28;
  float ribbon=smoothstep(.34,.82,chute_env)*(.72+.28*streak_slow);
  float foam_threads=smoothstep(.58,.90,chute_env)*smoothstep(.38,.82,streak_slow*.62+streak_fast*.38);
  float roll_len=.09+.11*chute_main+.04*streak_slow;
  float top_roll=(1.-smoothstep(.0,roll_len,UV.y))*(.88+.12*chute_main);
  float boil_top=.88-(.08+.10*dome)*oval_arch;
  float foot_boil=smoothstep(boil_top-.10,boil_top+.02,UV.y);
  float foot_crest=smoothstep(boil_top-.02,boil_top+.05,UV.y);
  float recess_pocket=(1.-smoothstep(.26,.72,chute_env))*smoothstep(.08,.24,UV.y)*(1.-foot_boil);
  color=mix(silky_aqua,deep_recess,recess_pocket*.80);
  color=mix(color,aqua_belly,clamp(ribbon*.84+authored.a*.24+foot_boil*.82,0.,1.));
  color=mix(color,snow_foam,clamp(foam_threads*.92+top_roll*.98+foot_crest*1.04,0.,1.));
  float foot_fuse=1.-smoothstep(.965,.998,UV.y);
  alpha=clamp(.92+ribbon*.08+top_roll*.08+foot_boil*.10-recess_pocket*.07,0.,.99)*foot_fuse*side_feather;
 }
 if(alpha<.008)discard;ALBEDO=output_rgb(color);ALPHA=alpha;
}

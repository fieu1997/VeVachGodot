"""Convert the native shaders without redesigning the source terrain/water logic."""
from pathlib import Path
import re, sys
native=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[2]/'VeVachTuDoNative/app/src/main/assets'
out=Path(__file__).resolve().parents[1]/'addons/terrain_atlas/shaders'
common='''
vec3 output_rgb(vec3 rgb) {
    if (OUTPUT_IS_SRGB) return rgb;
    return mix(rgb / 12.92, pow((rgb + vec3(.055)) / 1.055, vec3(2.4)), step(vec3(.04045), rgb));
}
'''
t=(native/'terrain.frag').read_text()
t=re.sub(r'precision highp float;', '', t).replace('highp ', '').replace('uniform bool uPick;', '')
t=t.replace('uniform sampler2D tContact;', 'uniform sampler2D tContact : filter_linear, repeat_disable;')
t=t.replace('uniform sampler2D tHeight;', 'uniform sampler2D tHeight : filter_nearest, repeat_disable;')
t=t.replace('uniform sampler2D tTops;', 'uniform sampler2D tTops : filter_linear, repeat_disable;')
for name in ['tGrass','tGray','tWarm','tBrick','tLip']:
 t=t.replace('uniform sampler2D '+name+';', 'uniform sampler2D '+name+' : filter_linear, repeat_disable;')
a=t.index('    if (uPick)'); b=t.index('    vec4 color;',a); t=t[:a]+t[b:]
t=t.replace('void main()', 'vec4 shade_terrain()').replace('texture2D(', 'texture(')
t=re.sub(r'gl_FragColor = (.*?);\s*return;', r'return \1;', t, flags=re.S)
t=t.replace('gl_FragColor = vec4(color.rgb, 1.);','return vec4(color.rgb, 1.);')
t=t.replace('varying vec2 vDetails;', '''varying vec2 vDetails;
void vertex() {
    vWorld = vec3(VERTEX.x, VERTEX.z, VERTEX.y);
    vUV = UV;
    vType = CUSTOM0.x;
    vNormal = CUSTOM0.yz;
    vDetails = vec2(CUSTOM0.w, CUSTOM1.x);
}
''')
t='shader_type spatial;\nrender_mode unshaded, cull_disabled;\n'+t+common+'''\nvoid fragment() { vec4 c = shade_terrain(); ALBEDO = output_rgb(c.rgb); }
'''
(out/'terrain.gdshader').write_text(t)
w=(native/'water.frag').read_text().replace('precision highp float;', '').replace('void main()', 'vec4 shade_water()').replace('texture2D(', 'texture(')
for name in ['tAtlas','tContact','tBeach','tProfile']:
 w=w.replace('uniform sampler2D '+name+';', 'uniform sampler2D '+name+' : filter_linear, repeat_disable;')
for name in ['tWater','tTerrain']:
 w=w.replace('uniform sampler2D '+name+';', 'uniform sampler2D '+name+' : filter_nearest, repeat_disable;')
w=w.replace('varying vec2 vWorld;', 'varying vec2 vWorld;\nvoid vertex() { vWorld = VERTEX.xz; }\n')
w=re.sub(r'gl_FragColor=(.*?);return;', r'return \1;', w, flags=re.S)
w=w.replace('gl_FragColor=base;', 'return base;')
for name,mode,wet in [('water','blend_mix',False),('wet_sand','blend_mul',True)]:
 src=w.replace('gain*=ocean;', 'gain*=ocean*uRippleGain;').replace('uniform bool uWetOnly;', 'const bool uWetOnly = '+str(wet).lower()+';')
 src='uniform vec3 uWaterTint = vec3(1.);\nuniform float uRippleGain = 1.;\n'+src
 (out/(name+'.gdshader')).write_text('shader_type spatial;\nrender_mode unshaded, cull_disabled, depth_draw_never, '+mode+';\n'+src+common+'''\nvoid fragment() { vec4 c = shade_water(); ALBEDO = output_rgb(c.rgb * (uWetOnly ? vec3(1.) : uWaterTint)); ALPHA = c.a; }
''')
print('Converted native terrain + water + wet-sand shaders')

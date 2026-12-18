shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;
uniform sampler2D sprite_texture : source_color, filter_linear, repeat_disable;
uniform sampler2D parts_texture : source_color, filter_linear, repeat_disable;
uniform vec2 sheet_size = vec2(1254.0);
uniform vec2 canvas_size = vec2(627.0,815.0);
uniform vec4 body_rect = vec4(0.0,0.0,627.0,627.0);
uniform vec4 rotor_rect = vec4(627.0,0.0,627.0,627.0);
uniform vec2 body_offset = vec2(0.0,180.0);
uniform vec2 pivot = vec2(336.0,380.0);
uniform vec2 rotor_pivot = vec2(315.0,328.0);
// Row-major planar projection: ellipse/shear is applied AFTER rotation.
uniform vec4 plane = vec4(1.0,0.0,0.0,1.0);
uniform float period_seconds = 12.0;
uniform int kind = 0; // 1 foliage, 2 lotus, 3 boat, 4 rune, 5 mechanism
uniform bool ground_projection = false;
uniform bool animation_enabled = true;
uniform float animation_speed = 1.0;
uniform float animation_time = 0.0;
uniform bool wheel_water = false;
uniform int bucket_count = 12;
uniform float wheel_radius = 245.0;
uniform float pickup_angle = 1.13;
uniform float full_angle = 1.73;
uniform float release_angle = 7.00;
uniform float empty_angle = 7.35;
uniform float water_gravity = 520.0;
uniform float water_surface = 639.232;
uniform bool separate_discharge = false;
uniform bool effects_only = false;
uniform bool landing_enabled = false;
uniform bool landing_has_water = false;
uniform sampler2D landing_height : filter_nearest, repeat_disable;
uniform sampler2D landing_water : filter_nearest, repeat_disable;
uniform vec4 landing_grid;
uniform vec4 landing_fields;
uniform mat4 landing_to_world;
uniform mat4 landing_from_world;
const float FOOT_Y = 639.232;
const float MAX_FLIGHT = 8.0;
varying vec3 prop_origin;
varying vec3 prop_right;
varying vec3 prop_up;
varying vec2 prop_pixels;
uniform bool wheel_volume = false;
uniform vec2 axial_depth = vec2(92.0,-26.0);
uniform vec4 body_plane = vec4(0.88,0.05,0.12,1.0);
uniform vec2 body_pivot = vec2(306.0,185.0);
uniform vec2 pour_mouth = vec2(-8.0,4.0);
uniform vec2 pour_velocity = vec2(-72.0,20.0);
uniform float stream_half_width = 11.0;
uniform int wheel_debug = 0; // developer-only: 1–4 wood surfaces, 5 discharge only

varying float object_phase;
void vertex() {
    object_phase = dot(MODEL_MATRIX[3].xz,vec2(0.031,0.047));
    if (ground_projection) {
        vec3 p = VERTEX;
        if (kind == 2 || kind == 3) {
            float phase = object_phase;
            p.y += animation_enabled ? 0.32*sin(animation_time*animation_speed*1.2+phase) : 0.0;
        }
        POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(p,1.0);
    } else {
        vec3 right = INV_VIEW_MATRIX[0].xyz;
        vec3 camera_up = INV_VIEW_MATRIX[1].xyz;
        vec3 camera_back = INV_VIEW_MATRIX[2].xyz;
        vec3 object_scale = vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
        prop_origin=MODEL_MATRIX[3].xyz;prop_right=right;prop_up=camera_up;
        prop_pixels=vec2(abs(VERTEX.x)*2.0*object_scale.x/canvas_size.x,abs(VERTEX.y/max(abs(FOOT_Y-UV.y*canvas_size.y),0.01))*object_scale.y);
        vec3 map_up = normalize(MODEL_MATRIX[1].xyz);
        vec3 world = MODEL_MATRIX[3].xyz + right*VERTEX.x*object_scale.x + camera_up*VERTEX.y*object_scale.y + camera_back*VERTEX.z*object_scale.z;
        vec4 view = VIEW_MATRIX * vec4(world,1.0);
        vec4 silhouette = PROJECTION_MATRIX * view;
        float rise = max(dot(camera_back,map_up),0.0)/max(abs(dot(camera_up,map_up)),0.2);
        float lift = max(VERTEX.y*object_scale.y,0.0)*rise;
        view.z += min(lift,max(-view.z-1.0,0.0)*0.9);
        vec4 upright_depth = PROJECTION_MATRIX * view;
        POSITION = silhouette;
        POSITION.z = upright_depth.z/max(upright_depth.w,0.0001)*silhouette.w;
        if (wheel_volume || effects_only) {
            // The effect is a vertical world plane. Its screen outline agrees
            // with the billboard, but its depth reaches the actual terrain.
            world=prop_origin+right*VERTEX.x*object_scale.x+vec3(0.0,1.0,0.0)*VERTEX.y*object_scale.y/max(abs(camera_up.y),0.05)+camera_back*(effects_only ? 0.03 : 0.0);
            POSITION=PROJECTION_MATRIX*VIEW_MATRIX*vec4(world,1.0);
        }
    }
}

vec4 part(vec2 p,vec4 box) {
    if (p.x<0.0 || p.y<0.0 || p.x>=box.z || p.y>=box.w) return vec4(0.0);
    return texture(parts_texture,(box.xy+p+vec2(0.5))/sheet_size);
}

vec4 over(vec4 front,vec4 back) {
    float alpha = front.a+back.a*(1.0-front.a);
    return vec4((front.rgb*front.a+back.rgb*back.a*(1.0-front.a))/max(alpha,0.0001),alpha);
}
vec2 project_wheel(vec2 v) {
    return vec2(plane.x*v.x+plane.y*v.y,plane.z*v.x+plane.w*v.y);
}
float fill_at(float angle) {
    // Unwrap at pickup, not at 2π. A full bucket must survive the crest and
    // descending half of the wheel without resetting when angle crosses zero.
    float cycle = pickup_angle+mod(angle-pickup_angle,6.28318530718);
    return smoothstep(pickup_angle,full_angle,cycle)*(1.0-smoothstep(release_angle,empty_angle,cycle));
}
// A parcel leaves a MOVING bucket with its tangential velocity. Gravity stays
// vertical in canvas space; the river itself is never rotated with the wheel.
vec2 parcel(float emission,float age,float omega) {
    float angle = release_angle+omega*emission;
    vec2 radial = wheel_radius*vec2(cos(angle),sin(angle));
    vec2 velocity = project_wheel(vec2(-radial.y,radial.x)*omega)+pour_velocity;
    return pivot+project_wheel(radial)+pour_mouth+velocity*age+vec2(0.0,0.5*water_gravity*age*age);
}
float landing_shape(float mask,vec2 f) {
    if (mask<0.5) return 0.0;
    if (mask>14.5) return 1.0;
    if (mask<1.5) return float(f.x+f.y<=0.5);
    if (mask<2.5) return float(f.x-f.y>=0.5);
    if (mask<3.5) return float(f.y<=0.5);
    if (mask<4.5) return float(f.x+f.y>=1.5);
    if (mask<5.5) return float(f.x+f.y<=0.5 || f.x+f.y>=1.5);
    if (mask<6.5) return float(f.x>=0.5);
    if (mask<7.5) return float(f.y-f.x<=0.5);
    if (mask<8.5) return float(f.y-f.x>=0.5);
    if (mask<9.5) return float(f.x<=0.5);
    if (mask<10.5) return float(abs(f.x-f.y)>=0.5);
    if (mask<11.5) return float(f.x+f.y<=1.5);
    if (mask<12.5) return float(f.y>=0.5);
    if (mask<13.5) return float(f.x-f.y<=0.5);
    return float(f.x+f.y>=0.5);
}
float landing_node(vec2 node) {
    return texture(landing_height,(clamp(node,vec2(0.0),landing_grid.xy-1.0)+0.5)/landing_grid.xy).r*255.0;
}
vec2 surface_at(float x) {
    if (!landing_enabled) return vec2(water_surface,1.0);
    vec3 column=prop_origin+prop_right*(x-canvas_size.x*0.5)*prop_pixels.x;
    vec3 map=(landing_from_world*vec4(column,1.0)).xyz;
    if (map.x<0.0 || map.z<0.0 || map.x>=landing_grid.z || map.z>=landing_grid.w) return vec2(FOOT_Y,-1.0);
    vec2 cell=map.xz/4.0;vec2 node=floor(cell);vec2 f=fract(cell);
    vec4 heights=vec4(landing_node(node),landing_node(node+vec2(1.0,0.0)),landing_node(node+vec2(1.0)),landing_node(node+vec2(0.0,1.0)));
    float level=0.0;
    for (int k=1;k<=4;k++) {
        float mask=dot(step(vec4(float(k)),heights),vec4(1.0,2.0,4.0,8.0));
        if (landing_shape(mask,f)>0.5) level=float(k);
    }
    float wet=0.0;
    if (landing_has_water) {
        vec2 tile=clamp(floor(map.xz/16.0),vec2(0.0),landing_fields.zw-1.0);
        float mask=floor(texture(landing_water,(tile+vec2(0.5,0.5+level*landing_fields.w))/vec2(landing_fields.z,landing_fields.w*5.0)).r*255.0+0.5);
        wet=landing_shape(mask,fract(map.xz/16.0));
    }
    vec3 ground=(landing_to_world*vec4(map.x,level*36.0+wet*0.15,map.z,1.0)).xyz;
    return vec2(FOOT_Y-dot(ground-prop_origin,prop_up)/max(prop_pixels.y,0.00001),wet);
}
float flight_to(float emission,float omega,float surface) {
    vec2 origin=parcel(emission,0.0,omega);
    float angle=release_angle+omega*emission;
    float vy=project_wheel(wheel_radius*omega*vec2(-sin(angle),cos(angle))).y+pour_velocity.y;
    return clamp((-vy+sqrt(max(0.0,vy*vy+2.0*water_gravity*(surface-origin.y))))/water_gravity,0.0,MAX_FLIGHT);
}
float lowest_surface() {
    if (!landing_enabled) return water_surface;
    vec3 map=(landing_from_world*vec4(prop_origin,1.0)).xyz;
    vec3 ground=(landing_to_world*vec4(map.x,0.0,map.z,1.0)).xyz;
    return FOOT_Y-dot(ground-prop_origin,prop_up)/max(prop_pixels.y,0.00001);
}
// Find the FIRST intersection, including a cliff ledge. Work is bounded; all
// heights/water come from the same live fields used to draw the terrain.
vec4 impact_at(float emission,float omega) {
    float upper=flight_to(emission,omega,lowest_surface()+0.5);
    float lo=0.0;float hi=upper;
    bool found=false;
    for (int i=1;i<=32;i++) {
        float age=upper*float(i)/32.0;
        vec2 at=parcel(emission,age,omega);vec2 hit=surface_at(at.x);
        if (hit.y>=0.0 && at.y>=hit.x) {hi=age;found=true;break;}
        lo=age;
    }
    if (!found) return vec4(0.0,0.0,0.0,-1.0);
    for (int i=0;i<6;i++) {
        float age=(lo+hi)*0.5;vec2 at=parcel(emission,age,omega);vec2 hit=surface_at(at.x);
        if (hit.y>=0.0 && at.y>=hit.x) hi=age;else lo=age;
    }
    vec2 at=parcel(emission,hi,omega);vec2 hit=surface_at(at.x);
    return vec4(hi,at.x,hit.x,hit.y);
}
vec4 falling_water(vec2 p,float t,float omega) {
    if (p.x < 70.0 || p.x > 350.0) return vec4(0.0);
    float interval = 6.28318530718/(float(bucket_count)*omega);
    float drain = (empty_angle-release_angle)/omega;
    float phase = t-(release_angle-1.57079632679)/omega;
    float elapsed = mod(phase,interval);
    float ribbon = 0.0;
    float core = 0.0;
    // Bounded recent pours cover a fall from a raised cliff, even at x3 speed.
    for (int i=0;i<20;i++) {
        float event_age = elapsed+float(i)*interval;
        if (event_age>drain+MAX_FLIGHT) continue;
        float lo = max(0.0,event_age-drain);
        float hi = min(event_age,MAX_FLIGHT);
        if (hi<=lo) continue;
        vec2 origin = parcel(clamp(event_age,0.0,drain),0.0,omega);
        float age = clamp(sqrt(max(0.0,2.0*(p.y-origin.y)/water_gravity)),lo,hi);
        // Invert the continuous ribbon's vertical coordinate, avoiding particles
        // or per-frame CPU simulation. The monotonic derivative is analytic.
        for (int j=0;j<3;j++) {
            float emission = clamp(event_age-age,0.0,drain);
            float angle = release_angle+omega*emission;
            vec2 at = parcel(emission,age,omega);
            float derivative = max(10.0,pour_velocity.y+(water_gravity+wheel_radius*omega*omega*project_wheel(vec2(cos(angle),sin(angle))).y)*age);
            age = clamp(age-(at.y-p.y)/derivative,lo,hi);
        }
        float emission = event_age-age;
        vec2 at = parcel(emission,age,omega);
        float width = stream_half_width*(0.72+0.28*sin(3.14159265359*clamp(emission/drain,0.0,1.0)));
        if (emission<0.0 || emission>drain || abs(at.y-p.y)>2.0 || abs(p.x-at.x)>width+0.8) continue;
        vec4 hit=impact_at(emission,omega);
        float valid=step(0.0,hit.w)*step(age,hit.x);
        ribbon = max(ribbon,valid*(1.0-smoothstep(width-0.8,width+0.8,abs(p.x-at.x))));
        float moving_glint=0.45+0.55*(0.5+0.5*sin(emission*24.0));
        core = max(core,valid*(1.0-smoothstep(4.0,7.0,abs(p.x-at.x+1.8)))*moving_glint);
    }
    return vec4(mix(vec3(0.09,0.70,0.82),vec3(0.75,0.97,0.94),core*0.82),ribbon*0.94);
}
vec4 wheel_ripples(vec2 p,float t,float omega) {
    vec2 under=surface_at(p.x);
    if (under.y<0.0 || abs(p.y-under.x)>32.0) return vec4(0.0);
    float interval=6.28318530718/(float(bucket_count)*omega);
    float drain=(empty_angle-release_angle)/omega;
    float phase=t-(release_angle-1.57079632679)/omega;
    float life=min(interval,0.85);float ring=0.0;float splash=0.0;float stain=0.0;
    for (int i=0;i<2;i++) {
        float emission=float(i)*0.55*drain;
        vec4 hit=impact_at(emission,omega);
        if (hit.w<0.0) continue;
        float age=mod(phase-emission-hit.x,interval);
        if (age>=life) continue;
        vec2 d=p-hit.yz;float fade=1.0-age/life;
        if (hit.w>0.5) {
            float radius=5.0+28.0*age/life;
            float edge=abs(length(d*vec2(1.0,3.5))-radius);
            ring=max(ring,(1.0-smoothstep(0.8,2.1,edge))*fade);
        } else {
            // Ground receives a small wet footprint and short upward droplets,
            // rather than a water-surface ring floating in the air.
            stain=max(stain,(1.0-smoothstep(5.0,11.0,length(d*vec2(1.0,3.5))))*fade);
            for (int j=0;j<3;j++) {
                float spread=float(j)-1.0;
                vec2 drop=vec2(spread*(3.0+18.0*age),-36.0*age+45.0*age*age);
                if (drop.y>0.0) continue;
                splash=max(splash,(1.0-smoothstep(0.6,1.9,length(d-drop)))*fade);
            }
        }
    }
    vec2 intake=pivot+project_wheel(wheel_radius*vec2(cos(pickup_angle),sin(pickup_angle)));
    vec2 intake_surface=surface_at(intake.x);intake.y=intake_surface.x;
    float scoop=mod(t-(pickup_angle-1.57079632679)/omega,interval);
    if (intake_surface.y>0.5 && scoop<life) {
        float edge=abs(length((p-intake)*vec2(1.0,3.5))-(6.0+22.0*scoop/life));
        ring=max(ring,(1.0-smoothstep(1.0,2.3,edge))*(1.0-scoop/life));
    }
    return over(vec4(vec3(0.69,0.91,0.88),splash*0.75),over(vec4(vec3(0.50,0.86,0.80),ring*0.58),vec4(vec3(0.12,0.24,0.19),stain*0.22)));
}
vec4 water_effects(vec2 p,float t,float omega) {
    if (p.y<460.0 || p.y>lowest_surface()+40.0) return vec4(0.0);
    return over(falling_water(p,t,omega),wheel_ripples(p,t,omega));
}
vec4 bucket_water(vec2 p,vec2 unprojected,float angle) {
    float step_angle = 6.28318530718/float(bucket_count);
    float theta = atan(unprojected.y,unprojected.x);
    float slot = floor((theta-angle-1.57079632679)/step_angle+0.5);
    float bucket_angle = mod(1.57079632679+slot*step_angle+angle,6.28318530718);
    vec2 radial = vec2(cos(bucket_angle),sin(bucket_angle));
    vec2 tangent = vec2(-radial.y,radial.x);
    vec2 local = unprojected-radial*wheel_radius;
    vec2 q = vec2(dot(local,tangent),dot(local,radial));
    float fill = fill_at(bucket_angle);
    vec2 center = pivot+project_wheel(radial*wheel_radius);
    float capacity = abs(project_wheel(radial).y)*14.2+abs(project_wheel(tangent).y)*13.5;
    // The cup rotates, but the free liquid surface remains horizontal.
    float top = center.y+capacity*(1.0-2.0*fill);
    float box = 1.0-smoothstep(-0.7,0.7,max(abs(q.x)-13.5,abs(q.y)-14.2));
    float liquid = box*smoothstep(top-0.7,top+0.7,p.y)*step(0.001,fill);
    float shine = 1.0-smoothstep(0.8,2.0,abs(p.y-top-0.6));
    return vec4(mix(vec3(0.03,0.58,0.74),vec3(0.73,0.96,0.88),shine*0.78),liquid*0.97);
}

// The liquid surface spans the bucket's axial cavity, so a filled bucket reads
// as a volume of water instead of a tiny blue mark on its front plate.
vec4 carried_surface(vec2 p,float angle) {
    float alpha=0.0;float glint=0.0;
    for (int i=0;i<12;i++) {
        float theta=mod(1.57079632679+float(i)*6.28318530718/float(bucket_count)+angle,6.28318530718);
        float fill=fill_at(theta);
        if (fill<0.03) continue;
        vec2 radial=vec2(cos(theta),sin(theta));vec2 tangent=vec2(-radial.y,radial.x);
        vec2 center=pivot+project_wheel(radial*wheel_radius);
        float capacity=abs(project_wheel(radial).y)*14.2+abs(project_wheel(tangent).y)*13.5;
        float top=center.y+capacity*(1.0-2.0*fill);
        float z=(p.y-top)/axial_depth.y;
        if (z<0.06 || z>0.78) continue;
        vec2 at=p-axial_depth*z-center;
        vec2 canonical=vec2(plane.w*at.x-plane.y*at.y,-plane.z*at.x+plane.x*at.y)/(plane.x*plane.w-plane.y*plane.z);
        vec2 q=vec2(dot(canonical,tangent),dot(canonical,radial));
        float inside=1.0-smoothstep(-0.5,0.6,max(abs(q.x)-13.1,abs(q.y)-13.8));
        float fade=smoothstep(0.06,0.12,z)*(1.0-smoothstep(0.70,0.78,z));
        alpha=max(alpha,inside*fade);
        glint=max(glint,inside*(1.0-smoothstep(0.0,1.4,abs(q.y+13.0))));
    }
    return vec4(mix(vec3(0.025,0.57,0.72),vec3(0.66,0.93,0.86),glint*0.65),alpha*0.94);
}

vec2 inverse_plane(vec2 v,vec4 m) {
    return vec2(m.w*v.x-m.y*v.y,-m.z*v.x+m.x*v.y)/(m.x*m.w-m.y*m.z);
}
vec2 inverse_rotation(vec2 v,float angle) {
    return vec2(cos(angle)*v.x+sin(angle)*v.y,-sin(angle)*v.x+cos(angle)*v.y);
}
// Ray intersection with the fixed oblique extrusion. Rotating an already
// flattened ellipse would change the camera angle; only canonical wood rotates.
float sleeve_hit(vec2 u,float radius) {
    vec2 e = inverse_plane(axial_depth,plane);
    float aa = dot(e,e);
    float bb = -2.0*dot(u,e);
    float cc = dot(u,u)-radius*radius;
    float discriminant = bb*bb-4.0*aa*cc;
    if (discriminant<0.0) return -1.0;
    float root = sqrt(discriminant);
    float z = (-bb-root)/(2.0*aa);
    if (z>=0.0 && z<=1.0) return z;
    z = (-bb+root)/(2.0*aa);
    return (z>=0.0 && z<=1.0) ? z : -1.0;
}
vec4 sleeve(vec2 u,float angle) {
    float outer = sleeve_hit(u,248.0);
    float inner = sleeve_hit(u,224.0);
    float z = outer;
    bool hollow = false;
    if (inner>=0.0 && (z<0.0 || inner<z)) { z=inner;hollow=true; }
    float bucket = sleeve_hit(u,268.0);
    if (bucket>=0.0 && (z<0.0 || bucket<z)) {
        vec2 at_bucket = u-inverse_plane(axial_depth,plane)*bucket;
        float theta_bucket = atan(at_bucket.y,at_bucket.x);
        float span=6.28318530718/float(bucket_count);
        float distance_angle=abs(mod(theta_bucket-angle-1.57079632679+span*0.5,span)-span*0.5);
        if (distance_angle<=0.073) {z=bucket;hollow=false;}
    }
    if (z<0.0) return vec4(0.0);
    vec2 at = u-inverse_plane(axial_depth,plane)*z;
    float theta = atan(at.y,at.x);
    vec2 radial = normalize(at);
    // Sample the existing wooden rim; fixed light reveals the axial thickness.
    vec4 grain = part(inverse_rotation(radial*245.0,angle)+rotor_pivot,rotor_rect);
    if (grain.a<0.1) grain.rgb=vec3(0.32,0.12,0.035);
    float light = hollow ? 0.42 : 0.64+0.18*max(dot(radial,normalize(vec2(-0.7,-0.6))),0.0);
    float sector = mod(theta-angle-1.57079632679,6.28318530718/float(bucket_count));
    float seam = 1.0-smoothstep(0.010,0.025,min(sector,6.28318530718/float(bucket_count)-sector));
    float plank = 0.94+0.06*sin(z*25.0+theta*8.0);
    return vec4(grain.rgb*light*mix(1.0,0.42,seam)*plank,1.0);
}
vec2 cup_coordinates(vec2 u,float angle) {
    float span = 6.28318530718/float(bucket_count);
    float theta = atan(u.y,u.x);
    float slot = floor((theta-angle-1.57079632679)/span+0.5);
    vec2 radial = vec2(cos(1.57079632679+slot*span+angle),sin(1.57079632679+slot*span+angle));
    vec2 local = u-radial*wheel_radius;
    return vec2(dot(local,vec2(-radial.y,radial.x)),dot(local,radial));
}
vec4 cup_wood(vec2 u,float angle) {
    vec2 q = cup_coordinates(u,angle);
    float box = 1.0-smoothstep(-0.5,0.5,max(abs(q.x)-19.0,abs(q.y)-23.0));
    if (box<0.01) return vec4(0.0);
    float opening = 1.0-smoothstep(-0.5,0.5,max(abs(q.x)-14.5,abs(q.y)-15.5));
    vec4 wood = part(inverse_rotation(normalize(u)*245.0,angle)+rotor_pivot,rotor_rect);
    if (wood.a<0.1) wood.rgb=vec3(0.37,0.15,0.045);
    float bevel = 1.0-smoothstep(0.4,2.2,abs(q.y+14.0));
    return vec4(wood.rgb*(mix(1.0,0.30,opening)+bevel*0.18),box);
}
vec2 beam_coordinate(vec2 p,vec2 a,vec2 b,float half_width) {
    vec2 axis = normalize(b-a);vec2 q=p-a;
    return vec2(dot(q,axis)/length(b-a),0.5+dot(q,vec2(-axis.y,axis.x))/(half_width*2.0));
}
vec4 timber_beam(vec2 p,vec2 a,vec2 b,float half_width,vec4 source) {
    vec2 uv = beam_coordinate(p,a,b,half_width);
    if (uv.x<0.0 || uv.x>1.0 || uv.y<0.0 || uv.y>1.0) return vec4(0.0);
    vec4 grain = part(source.xy+uv*source.zw,body_rect);
    if (grain.a<0.1) grain.rgb=vec3(0.32,0.14,0.04);
    float bevel=0.78+0.22*smoothstep(0.0,0.14,uv.y);
    grain.rgb*=bevel;grain.a=1.0;return grain;
}
vec4 fixed_front_frame(vec2 p) {
    vec4 post = timber_beam(p,vec2(260.0,320.0),vec2(254.0,624.0),20.0,vec4(94.0,205.0,25.0,270.0));
    vec4 beam = timber_beam(p,vec2(46.0,334.0),pivot,18.0,vec4(76.0,170.0,220.0,26.0));
    vec4 foot = vec4(0.0);
    if (p.x>=228.0 && p.x<=282.0 && p.y>=622.0 && p.y<=640.0) {
        foot=part(vec2(80.0,460.0)+(p-vec2(228.0,622.0))*vec2(1.0,1.0),body_rect);
        foot.a=1.0;
    }
    vec4 bearing=vec4(0.0);
    if (length(p-pivot)<25.0) {
        bearing=part(body_pivot+(p-pivot),body_rect);bearing.a=1.0;
        float edge=1.0-smoothstep(21.0,25.0,length(p-pivot));bearing.rgb*=0.76+0.24*edge;
    }
    return over(bearing,over(foot,over(beam,post)));
}
vec4 volume_wheel(vec2 p,float angle,float clock) {
    vec2 front = inverse_plane(p-pivot,plane);
    vec2 rear = inverse_plane(p-pivot-axial_depth,plane);
    vec2 body = inverse_plane(p-pivot-axial_depth,body_plane)+body_pivot;
    vec4 frame = part(body,body_rect);
    vec4 back = part(inverse_rotation(rear,angle)+rotor_pivot,rotor_rect);
    back.rgb *= 0.64;
    if (wheel_debug==1) return part(inverse_rotation(front,angle)+rotor_pivot,rotor_rect);
    if (wheel_debug==2) return back;
    if (wheel_debug==3) return sleeve(front,angle);
    if (wheel_debug==4) return fixed_front_frame(p);
    if (wheel_debug==5) return wheel_water ? falling_water(p,clock,6.28318530718*animation_speed/period_seconds) : vec4(0.0);
    vec4 far = over(sleeve(front,angle),over(back,frame));
    if (wheel_water) {
        float omega=6.28318530718*animation_speed/period_seconds;
        if (!separate_discharge) far=over(wheel_ripples(p,clock,omega),far);
        far=over(carried_surface(p,angle),far);
    }
    vec4 face=part(inverse_rotation(front,angle)+rotor_pivot,rotor_rect);
    vec4 result=over(cup_wood(front,angle),over(face,far));
    if (wheel_water) result=over(bucket_water(p,front,angle),result);
    result=over(fixed_front_frame(p),result);
    // The bucket opens towards the viewer. The discharged ribbon leaves the
    // front mouth, outside the rotor/support plane, and remains visibly in front.
    if (wheel_water && !separate_discharge) {
        float omega=6.28318530718*animation_speed/period_seconds;
        result=over(falling_water(p,clock,omega),result);
    }
    return result;
}

void fragment() {
    float t = animation_enabled ? animation_time*animation_speed : 0.0;
    vec2 uv = UV;
    float phase = object_phase;
    vec4 texel = vec4(0.0);
    if (kind==5) {
        vec2 p = UV*canvas_size;
        float a = 6.28318530718*t/period_seconds;
        if (effects_only) {
            float omega=6.28318530718*animation_speed/period_seconds;
            texel=wheel_water ? water_effects(p,animation_enabled ? animation_time : 0.0,omega) : vec4(0.0);
        } else if (wheel_volume) {
            texel=volume_wheel(p,a,animation_enabled ? animation_time : 0.0);
        } else {
            vec4 base = part(p-body_offset,body_rect);
            vec2 d = p-pivot;
            float determinant = plane.x*plane.w-plane.y*plane.z;
            vec2 unprojected = vec2(plane.w*d.x-plane.y*d.y,-plane.z*d.x+plane.x*d.y)/determinant;
            vec2 r = vec2(cos(a)*unprojected.x+sin(a)*unprojected.y,-sin(a)*unprojected.x+cos(a)*unprojected.y);
            vec4 rotor = part(r+rotor_pivot,rotor_rect);
            float alpha = rotor.a+base.a*(1.0-rotor.a);
            if (wheel_water) {
                float omega = 6.28318530718*animation_speed/period_seconds;
                float water_time = animation_enabled ? animation_time : 0.0;
                vec4 water = over(falling_water(p,water_time,omega),wheel_ripples(p,water_time,omega));
                // Jets/rings behind the rigid frame; carried water inside rim cups.
                base = over(base,water);
                texel = over(bucket_water(p,unprojected,a),over(rotor,base));
            } else {
                texel = vec4((rotor.rgb*rotor.a+base.rgb*base.a*(1.0-rotor.a))/max(alpha,0.0001),alpha);
            }
        }
    } else {
        if (kind==1 && animation_enabled) {
            float crown = 1.0-smoothstep(0.35,0.74,UV.y);
            uv.x += 0.009*crown*sin(t*0.8+phase+UV.y*3.0);
        } else if (kind==2 && animation_enabled) {
            uv += vec2(sin(t*1.1+phase),cos(t*0.85+phase))*0.003;
        }
        texel = texture(sprite_texture,uv);
        if (kind==4 && animation_enabled) {
            float cyan = step(texel.r*1.25,texel.g)*step(texel.r*1.4,texel.b)*step(0.3,texel.b);
            texel.rgb *= 1.0+cyan*(0.08+0.12*sin(t*1.6+phase));
        }
    }
    ALBEDO = texel.rgb;
    ALPHA = texel.a;
    ALPHA_SCISSOR_THRESHOLD = 0.1;
}

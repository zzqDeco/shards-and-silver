#version 450
#extension GL_GOOGLE_include_directive : require
#include "scene.glsl"
layout(location=0) in vec3 pos;
layout(location=1) in vec3 vertexNormal;
layout(location=5) in vec4 cut;
layout(location=2) in vec4 tint;
layout(location=3) flat in float mat;
layout(location=4) in vec2 atlasUV;
layout(push_constant) uniform Scene {vec4 eye,right,up,front,key,fill;} c;
layout(binding=2) uniform sampler2D sun;
layout(binding=4) uniform sampler2D paint;
layout(location=0) out vec4 outColor;
layout(constant_id=0) const bool BLOCKER=false;
vec3 N;

float hash(vec2 p) {
    vec3 k=fract(p.xyx*vec3(.1031,.1030,.0973));
    k+=dot(k,k.yzx+33.33);
    return fract((k.x+k.y)*k.z);
}
float shade(vec3 p, bool polished) {
    vec3 q=lightSpace(p+.023*N);
    vec2 pixel=1./textureSize(sun,0);
    vec2 uv=q.xy*.5+.5;
    if(any(greaterThan(abs(q.xy),vec2(1.))))return 0.;
    float sum=0.;
    if(polished) {
        // With a near-vertical face a full shadow texel can span half the tile.
        // Smooth the same nine samples continuously as the tile crosses a texel.
        vec2 f=fract(uv/pixel)-.5;
        vec2 weight[3]=vec2[](.5*(.5-f)*(.5-f),.75-f*f,.5*(.5+f)*(.5+f));
        for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++) {
            float edge=texture(sun,uv+pixel*vec2(i,j)).r;
            sum+=weight[i+1].x*weight[j+1].y*smoothstep(.001,.009,q.z-edge);
        }
        return sum*.55;
    }
    // A shallow penumbra softens single-texel steps without losing the seam
    // between a stack of blocks and its footprint on the board.
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++) {
        float edge=texture(sun,uv+pixel*vec2(i,j)).r;
        sum+=smoothstep(.001,.009,q.z-edge);
    }
    return sum/9.;
}
float lamp(vec3 toward,float r) {
    float d2=dot(toward,toward);
    return (.32+.68*max(0.,dot(N,toward)*inversesqrt(d2+.001)))/(1.+d2/(r*r));
}
float lantern(vec3 toward){
    // A hooded lamp lights its immediate bay. Don't accumulate distant
    // lights as a flat orange fill over the whole room.
    float attenuation=1./(1.+dot(toward,toward)*.091);
    return lamp(toward,2.55)*attenuation;
}
// Distance from a light to the visible segment of the camera ray. Clip it
// against the surface, so a flame never shines through a nearer crest.
float haze(vec3 light,vec3 view,float dist,float radius){
    vec3 delta=light-pos;
    float along=dot(delta,view);
    vec3 offset=delta-view*along;
    float h=radius*radius/(dot(offset,offset)+radius*radius);
    return h*h*smoothstep(-radius,0.,along)*smoothstep(0.,radius,dist-along);
}
float moonlight() {
    float fill=0.;
    for(int i=0;i<panes.length();i++) {
        vec3 ray=panes[i]-pos;
        float taper=max(0.,1.-dot(ray,ray)/80.);
        if(taper>0.) fill+=taper*taper*lamp(ray,4.2);
    }
    return fill;
}
float band(float v,float steps){return floor(v*steps+.5)/steps;}

// Woodcut stripes run along the grain. Fade distant detail by the world
// footprint of a fragment. Fixed lattice, no time-dependent grit.
vec3 surface(vec3 p,vec3 base,float span){
    vec2 uv=abs(N.y)>.5?p.xz:(abs(N.x)>.5?p.zy:p.xy);
    float detail=1.-smoothstep(.018,.095,span);
    vec2 cell=floor(uv*38.);
    float grain=hash(cell)-.5;
    if(mat==WOOD || mat==BEAM || mat==OAK) {
        vec2 a=mat==BEAM?uv.yx:uv;
        if(mat==OAK && abs(N.x)>.6) a=uv.yx;
        a=floor(a*50.)*.02;
        float w=a.y*14.+.77*sin(a.x*1.46+a.y*2.63)+.26*sin(a.x*3.8+a.y*5.);
        float rings=.085*band(sin(w),3.)+.034*band(sin(w*1.98+.38),2.);
        float pores=hash(floor(a*vec2(3.,56.)))-.5;
        float scratch=step(.43,pores)*step(.03,grain)*.087;
        base*=1.+rings*(.45+.55*detail)+detail*(.13*pores+.035*grain+scratch);
        if (mat==OAK) {
            float patina=sin(a.x*2.6+sin(a.y*3.7))+sin(a.x*.82-a.y*5.2);
            float wear=band(smoothstep(.7,2.1,patina+pores*.58),4.);
            base*=1.-.17*wear*(.7+.3*detail);
        }
    } else if(mat==STONE || mat==PLASTER) {
        base*=.96+.17*(hash(floor(uv*6.))-.5)+.12*grain*detail;
    } else if(mat==CLOTH) {
        float weave=mod(cell.x+cell.y,2.)-.5;
        base*=1.+(.08*weave+.05*grain)*detail;
    } else if(mat==LEATHER || mat==WAX || mat==FOAM) base*=1.+.075*grain*detail;
    return base;
}
vec3 steel(vec3 base, vec3 light, vec3 view, float shadow){
    vec3 R=reflect(-view,N);
    float rim=1.-abs(dot(view,N));
    float reflected=smoothstep(.74,.97,sin(R.y*8.+R.x*3.1));
    float flash=smoothstep(.84,.985,dot(R,normalize(sunlight)));
    vec3 keyDir=c.key.xyz-pos;
    float fire=smoothstep(.90,.99,dot(R,keyDir*inversesqrt(max(dot(keyDir,keyDir),1e-6))));
    bool gold=mat==BRASS || mat==INLAY;
    vec3 sky=gold ? vec3(.95,.61,.24) : vec3(.47,.70,.98);
    vec3 hot=vec3(1.,.79,.45);
    vec3 polished=base*min(light,vec3(1.18,1.1,1.17));
    float edge=band(.54*rim*rim+.24*reflected,9.);
    vec3 spec=sky*edge + hot*band(.5*flash+.26*fire,7.);
    vec3 metal=polished+spec*(.93-.61*shadow);
    // Roll the brightest bands into a narrow shoulder, preserving engraved edges.
    vec3 excess=max(metal-.76,0.);
    return min(metal,.76)+.23*excess/(.23+excess);
}
vec3 varnish(vec3 view,float shadow,float span) {
    vec3 ray=reflect(-view,N);
    vec3 keyDir=c.key.xyz-pos;
    vec3 fireDir=firePoint-pos;
    float key=dot(ray,keyDir*inversesqrt(max(dot(keyDir,keyDir),1e-6)));
    float fire=dot(ray,fireDir*inversesqrt(max(dot(fireDir,fireDir),1e-6)));
    float light=smoothstep(.81,.995,key)+smoothstep(.95,.998,fire);
    float rim=1.-abs(dot(view,N));
    float grain=hash(floor(pos.xz*vec2(3.,46.)))-.5;
    float ripple=grain*(1.-smoothstep(.025,.08,span));
    float gloss=band(light*(.34+.57*rim+.45*ripple),7.);
    return (gloss*vec3(.34,.19,.072)+rim*rim*vec3(.099,.106,.15))*(1.-shadow*.94);
}
vec3 safeNorm(vec3 v) {
    return v*inversesqrt(max(dot(v,v),1e-6));
}
// A table shadow texel covers several strokes. Approximate the light lost
// behind the lip from the local depth (mm) and the lamp's elevation.
vec3 enamel(vec3 base,vec3 light,vec3 view,float shadow){
    vec3 ray=c.key.xyz-pos;
    vec3 L=safeNorm(ray);
    float depth=clamp(cut.w/.55,0.,1.);
    float exposed=smoothstep(0.,.24,dot(cut.xyz,L)-.19*depth);
    float direct=exposed*max(dot(N,L),0.)*(1.-shadow)*c.key.w/(1.+dot(ray,ray)/3.1);
    float slope=1.-smoothstep(.65,1.,dot(cut.xyz,N));
    float shine=pow(max(dot(N,safeNorm(view+L)),0.),62.);
    vec3 glaze=vec3(1.,.91,.83)*(.22*slope+(.09+.41*slope)*shine);
    return base*light*(.82-.27*depth)+direct*(.23*base+glaze);
}
#include "street.glsl"
void main(){
    float n2=dot(vertexNormal,vertexNormal);
    N=n2>1e-8?vertexNormal*inversesqrt(n2):vec3(0.,1.,0.);
    float span=max(length(dFdx(pos)),length(dFdy(pos)));
    vec3 V=c.eye.xyz-pos;
    float d2=dot(V,V);
    float dist=sqrt(d2);
    vec3 view=d2>1e-12?V*inversesqrt(d2):vec3(0.,0.,1.);
    vec3 rgb=tint.rgb;
    // Painted grain stays attached to moving pieces. The neutral swatch is 204.
    bool painted=any(notEqual(atlasUV,vec2(0.)));
    bool polished=mat==BONE || mat==ENAMEL;
    // Retain discrete painted pixels near the camera. Fade tiny projected
    // stitches and scratches into their base paint before they can shimmer.
    vec2 footprint=fwidth(atlasUV)*vec2(textureSize(paint,0));
    if(painted){
        float visible=1.-smoothstep(1.25,5.,max(footprint.x,footprint.y));
        if(polished) visible*=.09;
        rgb*=mix(vec3(1.),textureLod(paint,atlasUV,0.).rgb/.8,visible);
    }
    float t=c.eye.w;
    // The street has its own lighting, but the air between eye and glass
    // carries the same mist and lantern glow as the surrounding frame.
    if(mat==PANE) rgb=village(view);
    else if(mat==INK) {outColor=tint;return;}
    // Only obstructing game pieces use the blocker specialization pipeline.
    // Keep their footprints and a faint cool edge while leaving the aim line visible.
    else if(BLOCKER) {
        float facing=dot(view,N);
        if(facing<=0.) discard;
        float rim=1.-facing;
        float alpha=tint.a*(.27+1.35*rim*rim)*smoothstep(.12,1.45,dist);
        outColor=vec4(mix(tint.rgb,vec3(.60,.94,.99),.58),alpha);
        return;
    } else if(mat==EMBER) {
        outColor=vec4(mix(tint.rgb,vec3(1.,.76,.32),.12),tint.a);
        return;
    } else if(mat!=LIT){
        vec3 base=painted?rgb:surface(pos,tint.rgb,span);
        float fire=lantern(firePoint-pos)*(4.8+.16*sin(t*6.)+.09*sin(t*11.));
        float bar=0.;
        for(int i=0;i<backLights.length();i++)bar+=lantern(backLights[i]-pos);
        for(int i=0;i<barLights.length();i++)bar+=lantern(barLights[i]-pos);
        float outside=smoothstep(southWall-.15,southWall+.55,pos.z);
        float table=lamp(c.key.xyz-pos,1.76)*c.key.w+lamp(c.fill.xyz-pos,1.72)*c.fill.w;
        table*=1.+.028*sin(t*6.2)+.019*sin(t*13.3);
        float crown=lamp(wheelPoint-pos,3.)*(1.+.04*sin(t*4.3)+.014*sin(t*9.2));
        float shadow=shade(pos,polished);
        float sky=max(0.,dot(N,normalize(sunlight)));
        float rim=max(0.,dot(N,vec3(.48,.49,-.73)));
        float rafters=smoothstep(2.8,5.9,pos.y);
        vec3 ambient=vec3(.178,.195,.34)+rim*vec3(.19,.25,.45);
        vec3 candle=vec3(1.,.735,.364)*(.54*table+1.58*bar+1.14*crown);
        vec3 hearth=vec3(1.,.415,.12)*fire;
        vec3 moon=vec3(.13,.78,1.46)*moonlight();
        vec3 light=ambient+moon+(hearth+sky*vec3(.44,.42,.5)+candle)*(1.-.78*shadow);
        // Diffuse light bounced up from the waxed bar reaches under the
        // keeper's brim, even where it cuts off the overhead lanterns.
        vec3 bounce=barBounce-pos;
        light+=vec3(.79,.52,.29)*max(dot(N,barFacing),0.)/(1.+.63*dot(bounce,bounce));
        vec3 night=vec3(.104,.195,.338)+vec3(.14,.26,.41)*(.45*sky+.65*rim);
        for(int i=0;i<porch.length();i++)night+=vec3(1.28,.60,.19)*lantern(porch[i]-pos);
        light=mix(light,night,outside);
        light*=1.-vec3(.58,.50,.35)*rafters;
        // Shallow carvings share the lamps and the shadow pass with the rest
        // of the room. Keep a softer diffuse step on the polished shell.
        if(!polished) light=mix(light,floor(light*8.+.5)/8.,.52);
        rgb=base*light;
        if(mat==ENAMEL){
            rgb=enamel(base,light,view,shadow);
        } else if(mat==BONE){
            vec3 reflected=reflect(-view,N);
            float key=max(0.,dot(reflected,safeNorm(c.key.xyz-pos)));
            float fill=max(0.,dot(reflected,safeNorm(c.fill.xyz-pos)));
            // The translucent shell diffuses the light around its edge.
            rgb=base*(.58*light+vec3(.399,.4,.355));
            rgb+=vec3(.085,.105,.14)*pow(max(0.,1.-abs(dot(N,view))),4.);
            rgb+=(vec3(.28,.25,.22)*pow(key,32.)+vec3(.18,.2,.24)*pow(fill,32.))*(1.-shadow);
        } else if(mat==METAL || mat==SILVER || mat==BRASS || mat==INLAY) {
            rgb=steel(base,light,view,shadow);
        } else if(mat==OAK) rgb+=varnish(view,shadow,span);
        else if(mat==LEATHER || mat==WAX){
            vec3 keyDir=c.key.xyz-pos;
            float varnish=dot(reflect(-view,N),keyDir*inversesqrt(max(dot(keyDir,keyDir),1e-6)));
            rgb+=vec3(.16,.10,.05)*band(smoothstep(.7,.995,varnish),4.)*(1.-shadow);
        }
        rgb+=vec3(.015,.013,.026);
        vec3 excess=max(rgb-.87,0.);
        rgb=min(rgb,.87)+.13*excess/(.13+excess);
    } else if(tint.b>tint.r+.12 && tint.b>tint.g) {
        rgb*=vec3(.94,1.40,1.36);
    }
    float mist=.16*smoothstep(8.,27.,dist)+.62*smoothstep(c.front.w,46.,dist);
    vec3 air=vec3(.058,.059,.138);
    rgb=mix(rgb,air,mist*(mat==LIT?.38:1.));
    float aura=0.;
    for(int i=0;i<backLights.length();i++)aura+=haze(backLights[i],view,dist,1.28);
    for(int i=0;i<barLights.length();i++)aura+=haze(barLights[i],view,dist,1.29);
    if(c.eye.z>southWall-1.) {
        for(int i=0;i<porch.length();i++)aura+=.76*haze(porch[i],view,dist,.86);
    }
    aura+=1.43*haze(firePoint,view,dist,2.45);
    rgb+=vec3(.57,.214,.026)*aura*(1.-rgb);
    outColor=vec4(rgb,mat==PANE?1.:tint.a);
}

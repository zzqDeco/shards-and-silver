#version 450
#extension GL_GOOGLE_include_directive : require
#include "scene.glsl"
layout(location=0) in vec3 pos;
layout(location=1) in vec3 n;
layout(location=2) in vec4 tint;
layout(location=3) flat in float mat;
layout(push_constant) uniform Scene {vec4 eye,right,up,front,key,fill;} c;
layout(binding=2) uniform sampler2D sun;
layout(location=0) out vec4 outColor;

float hash(vec2 p) {
    vec3 k=fract(p.xyx*vec3(.1031,.1030,.0973));
    k+=dot(k,k.yzx+33.33);
    return fract((k.x+k.y)*k.z);
}
float shade(vec3 p) {
    vec3 q=lightSpace(p+.023*n);
    vec2 pixel=1./textureSize(sun,0);
    vec2 uv=q.xy*.5+.5;
    if(any(greaterThan(abs(q.xy),vec2(1.))))return 0.;
    float sum=0.;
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
    return (.32+.68*max(0.,dot(n,toward)*inversesqrt(d2+.001)))/(1.+d2/(r*r));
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
    vec2 uv=abs(n.y)>.5?p.xz:(abs(n.x)>.5?p.zy:p.xy);
    float detail=1.-smoothstep(.018,.095,span);
    vec2 cell=floor(uv*38.);
    float grain=hash(cell)-.5;
    if(mat==WOOD || mat==BEAM || mat==OAK) {
        vec2 a=mat==BEAM?uv.yx:uv;
        if(mat==OAK && abs(n.x)>.6) a=uv.yx;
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
    vec3 R=reflect(-view,n);
    float rim=1.-abs(dot(view,n));
    float reflected=smoothstep(.74,.97,sin(R.y*8.+R.x*3.1));
    float flash=smoothstep(.84,.985,dot(R,normalize(sunlight)));
    float fire=smoothstep(.90,.99,dot(R,normalize(c.key.xyz-pos)));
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
    vec3 ray=reflect(-view,n);
    float key=dot(ray,normalize(c.key.xyz-pos));
    float fire=dot(ray,normalize(firePoint-pos));
    float light=smoothstep(.81,.995,key)+smoothstep(.95,.998,fire);
    float rim=1.-abs(dot(view,n));
    float grain=hash(floor(pos.xz*vec2(3.,46.)))-.5;
    float ripple=grain*(1.-smoothstep(.025,.08,span));
    float gloss=band(light*(.34+.57*rim+.45*ripple),7.);
    return (gloss*vec3(.34,.19,.072)+rim*rim*vec3(.099,.106,.15))*(1.-shadow*.94);
}
// Project the village at several distances beyond the glass. Using wall
// coordinates keeps the skyline continuous between neighbouring windows.
vec3 village(vec3 view) {
    vec3 across=cross(vec3(0.,1.,0.),n);
    vec2 uv=vec2(dot(pos,across),pos.y-2.6);
    vec2 ray=vec2(dot(-view,across),-view.y)/max(.12,dot(view,n));
    vec2 sky=floor(ray*105.)/105.;
    vec3 color=mix(vec3(.56,.76,.89),vec3(.08,.16,.35),smoothstep(-.27,.45,sky.y));
    if(hash(floor(sky*105.))>.994)color+=.41;
    if(n.x>.9) {
        float moon=length(sky-vec2(.176,.127));
        color+=.16*exp(-10.*moon);
        if(moon<.078)color=vec3(1.,.96,.77);
    }
    vec2 hills=floor((uv+ray*31.)*3.)/3.;
    float ridge=-4.5+1.9*sin(.32*hills.x)+1.4*cos(hills.x*.69)+.38*hash(vec2(hills.x,0.));
    if(hills.y<ridge)color=vec3(.25,.39,.56);
    if(hills.y<ridge-1.1)color=vec3(.19,.30,.45);
    // Slate roofs and warm, recessed windows on the far side of the street.
    vec2 h=floor((uv+ray*8.)*12.)/12.;
    float lot=floor(h.x/3.75);
    vec2 g=vec2(mod(h.x,3.75)-1.875,h.y+2.55+1.47*hash(vec2(3.,lot)));
    float roof=1.86-abs(g.x)*.88;
    if((g.y<roof && abs(g.x)<1.86) || (abs(g.x-.91)<.19 && g.y<1.92)) {
        color=vec3(.10,.15,.25);
        if(g.y<roof-.32 && abs(g.x)<1.57) {
            color=vec3(.20,.24,.33);
            vec2 window=abs(vec2(abs(g.x)-.82,g.y+.91));
            if(window.x<.28 && window.y<.44 && window.x>.04 && window.y>.04)
                color=vec3(1.,.66,.20);
        } else if(g.y>roof-.19)color+=vec3(.13,.20,.24);
    }
    // Near firs slide faster than the distant ridge as the player walks.
    vec2 p=floor((uv+ray*3.5)*16.)/16.;
    float x=mod(p.x+4.75,7.)-3.5;
    float height=p.y+3.5-1.22*hash(vec2(floor((p.x+4.75)/7.),8.));
    float width=(3.55-height)*.33-.22*fract(height*1.28);
    if(abs(x)<width && height>-.71)color=vec3(.056,.129,.19);
    // Amber light catches the cobbles between the cottages and the inn.
    if(p.y< -3.55) {
        vec2 lane=uv-ray*(uv.y+3.55)/min(-.05,ray.y);
        float row=floor(lane.y*5.);
        float stone=hash(vec2(floor(lane.x*2.6+row*.5),row));
        float pool=1.-smoothstep(.0,1.4,abs(mod(lane.x+1.5,3.75)-1.875));
        color=mix(vec3(.085,.13,.21),vec3(.39,.25,.17),pool*.68)*(stone*.35+.78);
    }
    float glaze=.14+.25*pow(1.-abs(dot(n,view)),3.);
    float streak=abs(fract(uv.x*.41-uv.y*.141+.1*ray.x)-.5);
    if(streak<.014 || (streak>.048 && streak<.056))color+=.09;
    return mix(color,tint.rgb,glaze);
}
void main(){
    float span=max(length(dFdx(pos)),length(dFdy(pos)));
    vec3 V=c.eye.xyz-pos;
    float dist=length(V);
    vec3 view=V/dist;
    vec3 rgb=tint.rgb;
    float t=c.eye.w;
    if(mat==PANE){outColor=vec4(village(view),1.);return;}
    if(mat==INK) {outColor=tint;return;}
    // Only obstructing game pieces have translucent surfaces. Keep their
    // footprints and a faint cool edge while leaving the aim line visible.
    if(tint.a<.2) {
        float facing=dot(view,n);
        float rim=1.-facing;
        float alpha=facing>0.?tint.a*(.27+1.35*rim*rim)*smoothstep(.12,1.45,dist):0.;
        outColor=vec4(mix(tint.rgb,vec3(.60,.94,.99),.58),alpha);
        return;
    }
    if(mat==EMBER) {
        outColor=vec4(mix(tint.rgb,vec3(1.,.76,.32),.12),tint.a);
        return;
    }
    if(mat!=LIT){
        vec3 base=surface(pos,tint.rgb,span);
        float fire=lantern(firePoint-pos)*(4.8+.16*sin(t*6.)+.09*sin(t*11.));
        float bar=0.;
        for(int i=0;i<backLights.length();i++)bar+=lantern(backLights[i]-pos);
        for(int i=0;i<barLights.length();i++)bar+=lantern(barLights[i]-pos);
        float outside=smoothstep(southWall-.15,southWall+.55,pos.z);
        float table=lamp(c.key.xyz-pos,1.76)*c.key.w+lamp(c.fill.xyz-pos,1.72)*c.fill.w;
        table*=1.+.028*sin(t*6.2)+.019*sin(t*13.3);
        float crown=lamp(wheelPoint-pos,3.)*(1.+.04*sin(t*4.3)+.014*sin(t*9.2));
        float shadow=shade(pos);
        float sky=max(0.,dot(n,normalize(sunlight)));
        float rim=max(0.,dot(n,vec3(.48,.49,-.73)));
        float rafters=smoothstep(2.8,5.9,pos.y);
        vec3 ambient=vec3(.178,.195,.34)+rim*vec3(.19,.25,.45);
        vec3 candle=vec3(1.,.735,.364)*(.54*table+1.58*bar+1.14*crown);
        vec3 hearth=vec3(1.,.415,.12)*fire;
        vec3 moon=vec3(.13,.78,1.46)*moonlight();
        vec3 light=ambient+moon+(hearth+sky*vec3(.44,.42,.5)+candle)*(1.-.78*shadow);
        // Diffuse light bounced up from the waxed bar reaches under the
        // keeper's brim, even where it cuts off the overhead lanterns.
        vec3 bounce=barBounce-pos;
        light+=vec3(.79,.52,.29)*max(-n.x,0.)/(1.+.63*dot(bounce,bounce));
        vec3 night=vec3(.104,.195,.338)+vec3(.14,.26,.41)*(.45*sky+.65*rim);
        night+=vec3(1.28,.60,.19)*(lantern(porch[0]-pos)+lantern(porch[1]-pos));
        light=mix(light,night,outside);
        light*=1.-vec3(.58,.50,.35)*rafters;
        light=mix(light,floor(light*8.+.5)/8.,.52);
        rgb=base*light;
        if(mat==METAL || mat==SILVER || mat==BRASS || mat==INLAY) {
            rgb=steel(base,light,view,shadow);
        } else if(mat==OAK) rgb+=varnish(view,shadow,span);
        else if(mat==LEATHER || mat==WAX){
            float varnish=dot(reflect(-view,n),normalize(c.key.xyz-pos));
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
    if(c.eye.z>17.) {
        for(int i=0;i<2;i++)aura+=.76*haze(porch[i],view,dist,.86);
    }
    aura+=1.43*haze(firePoint,view,dist,2.45);
    rgb+=vec3(.57,.214,.026)*aura*(1.-rgb);
    outColor=vec4(rgb,tint.a);
}

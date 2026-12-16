#version 450
#extension GL_GOOGLE_include_directive : require
#include "scene.glsl"
layout(location=0) in vec2 uv;
layout(location=1) in vec4 tint;
layout(location=2) flat in float mat;
layout(push_constant) uniform Scene {vec4 eye,right,up,front,key,fill;} c;
layout(binding=0) uniform sampler2D picture;
layout(binding=1) uniform sampler2D letters;
layout(binding=3) uniform sampler2D sceneDepth;
layout(location=0) out vec4 outColor;

// Reverse the world projection. Opposite samples cancel on flat surfaces,
// leaving short contact shadows where furniture meets the floor or a wall.
float depthAt(vec2 p){return nearPlane/(1.-texture(sceneDepth,p).r/depthScale);}
float occlusion(vec2 stepUV,float z,float footprint){
    float dz=z-depthAt(uv+stepUV);
    return dz*inversesqrt(dz*dz+footprint*footprint)*(1.-smoothstep(.14,.46,abs(dz)));
}
float contact(vec2 pixel) {
    float z=depthAt(uv);
    float sum=0.;
    const vec2 taps[4]=vec2[](vec2(3.,0.),vec2(0.,3.),vec2(6.,6.),vec2(-6.,6.));
    for(int i=0;i<4;i++){
        vec2 p=taps[i]*pixel;
        float size=length(taps[i])*z/(c.right.w*viewCenter.y);
        sum+=max(0.,occlusion(p,z,size)+occlusion(-p,z,size));
    }
    return 1.-.096*sum;
}
vec3 radiance(vec2 offset){
    vec3 l=texture(picture,uv+offset).rgb;
    return l*smoothstep(.64,.99,dot(l,vec3(.46,.48,.06)));
}
void main(){
    if(mat<-.5){
        vec2 pixel=1./textureSize(picture,0);
        vec4 surface=texture(picture,uv);
        vec3 rgb=surface.rgb*mix(1.,contact(pixel),surface.a);
        vec3 glow=vec3(0.);
        for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
            glow+=radiance(pixel*vec2(i,j)*3.);
            glow+=radiance(pixel*vec2(i,j)*8.)*.5;
        }
        rgb+=glow*.014*(1.-.70*rgb);
        vec2 q=uv*2.-1.;
        rgb*=1.-.145*dot(q,q);
        rgb*=1.-c.up.w*(1.-smoothstep(.15,.45,uv.x))*smoothstep(.15,.63,abs(q.y))*.40;
        outColor=vec4(rgb,1.);
    }else if(mat>.5){
        vec2 base=vec2(mod(mat,fontColumns),floor(mat/fontColumns));
        float a=texture(letters,(base+uv)/fontColumns).r;
        outColor=vec4(tint.rgb,tint.a*a);
    }else outColor=tint;
}

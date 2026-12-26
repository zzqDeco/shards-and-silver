#version 450
#extension GL_GOOGLE_include_directive : require
#include "scene.glsl"
#ifdef INSTANCED
#include "mesh.glsl"
#endif
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec4 color;
layout(location=3) in float material;
layout(location=4) in vec2 texcoord;
layout(location=0) out vec3 pos;
layout(location=1) out vec3 n;
layout(location=2) out vec4 tint;
layout(location=3) flat out float mat;
layout(location=4) out vec2 atlasUV;
layout(location=5) out vec4 cut;
layout(push_constant) uniform Scene {vec4 eye,right,up,front,key,fill;} c;
const float tileDepthMm=16.5;
const float tileMm=.0125;
void main(){
    cut=vec4(0.);
#ifdef INSTANCED
    mat3 basis;
    pos=meshPoint(position,material,basis);
    n=meshNormal(normal,basis);
    // Project the cut depth in tile space, before the table transform.
    if(material==ENAMEL) cut=vec4(normalize(basis[1]),tileDepthMm-position.y/tileMm);
    // Asset alpha tags the dye channel. Instance alpha is the actual opacity.
    tint=vec4(color.a==0. ? color.rgb*dye.rgb : color.rgb,dye.a);
#else
    pos=position; n=normal; tint=color;
#endif
    vec3 d=pos-c.eye.xyz;
    float z=dot(d,c.front.xyz);
    gl_Position=vec4(dot(d,c.right.xyz)*c.right.w*(viewSize.y/viewSize.x),-dot(d,c.up.xyz)*c.right.w,(z-nearPlane)*depthScale,z);
    gl_Position.xy*=viewScale;
    mat=material; atlasUV=texcoord;
}

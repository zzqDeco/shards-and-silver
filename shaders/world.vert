#version 450
#extension GL_GOOGLE_include_directive : require
#include "scene.glsl"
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
layout(push_constant) uniform Scene {vec4 eye,right,up,front,key,fill;} c;
void main(){
    vec3 d=position-c.eye.xyz;
    float z=dot(d,c.front.xyz);
    gl_Position=vec4(dot(d,c.right.xyz)*c.right.w*(viewSize.y/viewSize.x),-dot(d,c.up.xyz)*c.right.w,(z-nearPlane)*depthScale,z);
    gl_Position.xy*=viewScale;
    pos=position; n=normal; tint=color; mat=material; atlasUV=texcoord;
}

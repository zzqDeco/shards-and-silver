#version 450
#extension GL_GOOGLE_include_directive : require
#include "scene.glsl"
#ifdef INSTANCED
#include "mesh.glsl"
#endif
layout(location=0) in vec3 position;
layout(location=3) in float mat;
void main(){
    // Particles, drawn shadows, windows and flames do not occlude the room.
    bool casts = mat!=LIT && mat!=INK && mat!=EMBER && mat!=PANE;
#ifdef INSTANCED
    mat3 basis;
    vec3 p=meshPoint(position,mat,basis);
#else
    vec3 p=position;
#endif
    gl_Position = casts ? vec4(lightSpace(p),1.) : vec4(0.,0.,2.,1.);
}

#version 450
#extension GL_GOOGLE_include_directive : require
#include "scene.glsl"
layout(location=0) in vec3 position;
layout(location=3) in float mat;
void main(){
    // Particles, drawn shadows, windows and flames do not occlude the room.
    bool casts = mat!=LIT && mat!=INK && mat!=EMBER && mat!=PANE;
    gl_Position = casts ? vec4(lightSpace(position),1.) : vec4(0.,0.,2.,1.);
}

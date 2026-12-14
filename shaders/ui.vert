#version 450
layout(location=0) in vec3 position;
layout(location=1) in vec3 texcoord;
layout(location=2) in vec4 color;
layout(location=3) in float material;
layout(location=0) out vec2 uv;
layout(location=1) out vec4 tint;
layout(location=2) flat out float mat;
void main(){
    gl_Position=vec4(position.xy/vec2(640.,360.)-1.,0.,1.);
    if(material>=0.)gl_Position.xy*=vec2(1280./1600.,720./864.);
    uv=texcoord.xy; tint=color; mat=material;
}

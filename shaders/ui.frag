#version 450
layout(location=0) in vec2 uv;
layout(location=1) in vec4 tint;
layout(location=2) flat in float mat;
layout(push_constant) uniform Scene {vec4 eye,right,up,front,key,fill;} c;
layout(binding=0) uniform sampler2D picture;
layout(binding=1) uniform sampler2D letters;
layout(location=0) out vec4 outColor;
void main(){
    if(mat<-.5){
        vec3 rgb=texture(picture,uv).rgb;
        vec3 glow=vec3(0.);
        for(int j=-2;j<=2;j++)for(int i=-2;i<=2;i++) {
            vec3 l=texture(picture,uv+vec2(i,j)/vec2(230.,130.)).rgb;
            glow+=l*smoothstep(.68,1.,dot(l,vec3(.37,.55,.08)));
        }
        rgb+=glow*.018;
        vec2 q=uv*2.-1.;
        rgb*=1.-.235*dot(q,q);
        rgb*=1.-c.up.w*(1.-smoothstep(.13,.67,uv.x))*.74;
        outColor=vec4(rgb,1.);
    }else if(mat>.5){
        vec2 base=vec2(mod(mat,50.),floor(mat/50.));
        float a=texture(letters,(base+uv)/50.).r;
        outColor=vec4(tint.rgb,tint.a*a);
    }else outColor=tint;
}

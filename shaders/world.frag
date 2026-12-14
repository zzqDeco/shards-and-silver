#version 450
layout(location=0) in vec3 pos;
layout(location=1) in vec3 n;
layout(location=2) in vec4 tint;
layout(location=3) flat in float mat;
layout(push_constant) uniform Scene {vec4 eye,right,up,front,key,fill;} c;
layout(location=0) out vec4 outColor;
float hash(vec3 p){
    p=fract(p*.1031); p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
float lamp(vec3 to,float power){
    float r=dot(to,to);
    return power*(.37+.63*max(0.,dot(n,normalize(to))))/(1.+.42*r);
}
void main(){
    vec3 p=floor(pos*23.)/23.;
    vec3 v=normalize(c.eye.xyz-pos);
    float t=c.eye.w;
    vec3 base=tint.rgb;
    float d=length(c.eye.xyz-pos);
    float h=hash(floor(p*22.));
    float noise=(h-.5)*.072;
    if(mat==1. || mat==5.){
        vec3 wood=mat==5.?p.yxz:p;
        float w=abs(n.z)>.7?wood.y:wood.z;
        float str=sin(wood.x*1.55+sin(wood.x*3.+w)*.24+w*23.+sin(w*5.)*1.7);
        float fibre=hash(floor(vec3(wood.x*2.,wood.y*25.,wood.z*24.)));
        base*=.96+.075*floor(str*1.95)+.09*(fibre-.5);
        if(fibre>.93 && str<-.38)base*=.66;
    }
    if(mat==6.)base*=.88+.18*hash(floor(p*6.));
    vec3 key=c.key.xyz-p;
    vec3 fill=c.fill.xyz-p;
    float a=lamp(key,c.key.w*(1.+.055*sin(t*6.2)+.028*sin(t*13.3)));
    float b=lamp(fill,c.fill.w*(1.+.05*sin(t*8.9)));
    float sky=max(0.,dot(n,normalize(vec3(0.48,.79,-.52))));
    float bounce=max(0.,dot(n,normalize(vec3(-.44,.65,.59))));
    vec3 light=vec3(.32,.255,.33)+vec3(.48,.46,.53)*sky+vec3(.39,.29,.22)*bounce;
    light+=a*vec3(1.,.61,.24)+b*vec3(1.,.67,.34);
    light=floor(light*7.+.5)/7.;
    vec3 rgb=base*(light+noise)+vec3(.016,.007,.042);
    if(mat==2.){
        vec3 refl=reflect(-v,n);
        float spec=pow(max(0.,dot(refl,normalize(vec3(-.5,.74,.46)))),9.);
        float rim=pow(1.-abs(dot(n,v)),3.);
        float band=sin(9.*refl.y+refl.x*4.);
        rgb=base*(min(light,vec3(1.28,1.2,1.28))+noise)+vec3(.02,.014,.047);
        rgb+=vec3(.23,.37,.55)*(.44*step(.65,band)+.7*rim+.35*step(.92,band));
        rgb+=vec3(1.,.8,.43)*(.30*step(.32,spec)+.29*step(.82,spec)+.15*step(.79,dot(refl,normalize(key))));
    }
    if(mat==2.) rgb=min(rgb,vec3(.99,.93,.85)+vec3(0.,.04,.15)*step(base.r,base.b));
    if(mat==3. || mat==4.)rgb=base;
    if(mat!=4.){
        float fog=smoothstep(c.front.w,c.front.w+15.,d);
        rgb=mix(rgb,vec3(.115,.064,.105),.86*fog);
    }
    outColor=vec4(rgb,tint.a);
}

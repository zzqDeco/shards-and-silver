#include "bridge.h"
#define SOKOL_IMPL
#include "sokol_audio.h"
#include "sokol_time.h"
#include <atomic>
#include <algorithm>
#include <cmath>
#include <cstdio>

namespace {
struct Voice {float freq=0, amp=0, decay=0, noise=0, bend=0, t=0, delay=0;};
struct Event {int id;float amp;};
Event events[64];
std::atomic_uint writer{0},reader{0};
std::atomic_bool muted{false};
Voice notes[24];
int nextVoice=0;
uint32_t rng=70013;
float rate=48000;
void note(float f,float a,float decay,float noise,float slide=0,float delay=0){
    notes[nextVoice++%24]={f,a,decay,noise,slide,0,delay};
}
void trigger(Event e){
    float a=e.amp*.12f;
    switch(e.id){
        case 0:note(442,a,17,.02);note(663,a*.6,12,0,0,.055);break;
        case 1:note(213,a,23,.84,-931);note(122,a,11,0,-222);break;
        case 2:note(890,a,17,.12);note(1368,a*.4,11,.01);note(202,a*.9,27,.55);break;
        case 3:note(238,a,22,.38);note(326,a,35,.69);break;
        case 4:note(330,a,7,.08,-325);note(114,a,14,.38,0,.21);break;
        case 5:note(392,a,6,.012);note(494,a*.77,5,0,0,.13);note(587,a,6,0,0,.24);break;
        case 6:note(88,a,19,.47);note(527,a*.41,36,.075,0,.053);break;
    }
}
void mix(float *out,int frames,int channels){
    auto r=reader.load();
    while(r!=writer.load()){trigger(events[r]);r=(r+1)%64;}
    reader.store(r);
    for(int i=0;i<frames;i++){
        float sum=0;
        for(auto &n:notes){
            if(n.amp<.00008f)continue;
            if(n.delay>0){n.delay-=1/rate;continue;}
            rng=rng*1664525u+1013904223u;
            const float noise=(float(rng>>8)/8388608.f-1)*n.noise;
            const float tone=sinf(6.2831853f*(n.freq+n.bend*n.t*.5f)*n.t);
            sum+=n.amp*(tone+noise)*std::min(1.f,n.t*720);
            n.amp*=1-n.decay/rate; n.t+=1/rate;
        }
        for(int c=0;c<channels;c++)out[i*channels+c]=muted.load()?0.f:std::clamp(sum,-.4f,.4f);
    }
}
}
void sound_mute(int m){muted=m!=0;}
void sound(int id,float amp){
    unsigned i=writer.load();
    if((i+1)%64==reader.load())return;
    events[i]={id,amp};writer.store((i+1)%64);
}
void sound_init(){
    saudio_desc desc{};desc.sample_rate=48000;desc.buffer_frames=512;desc.num_channels=1;
    desc.stream_cb=mix;
    saudio_setup(&desc);
    printf("sokol_audio valid=%d sample_rate=%d\n",saudio_isvalid(),saudio_sample_rate());
}
void sound_close(){saudio_shutdown();}

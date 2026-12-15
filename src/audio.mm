#include "bridge.h"
#define SOKOL_IMPL
#include "sokol_audio.h"
#include "sokol_time.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>

namespace {
struct Voice {float freq, amp, decay, noise, bend, delay, t;};
struct Event {int id; float amp;};
Event events[64];
std::atomic_uint writer{0}, reader{0};
std::atomic_bool muted{false};
Voice notes[32];
unsigned nextVoice=0;
uint32_t rng=70013;
float rate=48000;

void note(float hz,float gain,float decay,float noise,float slide=0,float delay=0) {
    notes[nextVoice++%32]={hz,gain,decay,noise,slide,delay,0};
}
void trigger(Event e){
    const float a=e.amp*.102f;
    const float pitch=.89f+.19f*e.amp;
    switch(e.id){
        case 0: // brass latch
            note(442,a,17,.02); note(663,a*.6,12,0,0,.055); break;
        case 1: // the slip and scrape of a crest
            note(213,a,23,.84,-931); note(122,a,11,0,-222);
            note(443,a*.35,14,.18,-471,.021); break;
        case 2: // struck silver
            note(1318*pitch,a,13,.04); note(2197*pitch,a*.45,11,.01);
            note(317,a*.8,39,.7); note(2639*pitch,a*.24,14,.02,0,.021); break;
        case 3: // splitting oak
            note(196*pitch,a,23,.49,-210); note(467*pitch,a*.7,44,.84);
            note(143*pitch,a*.57,33,.56,-65,.037); break;
        case 4:
            note(330,a,7,.08,-325); note(114,a,14,.38,0,.21); break;
        case 5:
            note(392,a,6,.012); note(494,a*.77,5,0,0,.13); note(587,a,6,0,0,.24); break;
        case 6:
            note(88,a,19,.47); note(527,a*.41,36,.075,0,.053); break;
        case 7: // the innkeeper's two coins
            note(1568,a*.78,12,.06); note(2396,a*.43,18,.09);
            note(1976,a*.85,10,.03,0,.082); note(2964,a*.4,17,.05,0,.082);
            note(134,a*.5,44,.53,0,.113); break;
        case 8: // hollow tankard, then a glug
            note(108*pitch,a,16,.22,-70); note(515*pitch,a*.69,23,.09);
            note(327,a*.5,24,.18,1343,.048); note(439,a*.29,39,.3,2077,.089); break;
        case 9: // two heavy enamelled crests
            note(164*pitch,a*1.2,23,.25,-310); note(535*pitch,a*.74,17,.09);
            note(1092*pitch,a*.46,23,.18); break;
        case 10: // tension notches
            note(321+490*e.amp,.022f,40,.19,368); note(145,.014f,54,.37); break;
        case 11: // ringing steel
            note(769*pitch,a*.9,9,.03,-48); note(1742*pitch,a*.37,7,.08);
            note(3176*pitch,a*.32,22,.15); note(230,a*.67,49,.81); break;
    }
}
void mix(float *out,int frames,int channels){
    auto r=reader.load();
    while(r!=writer.load()){trigger(events[r]);r=(r+1)%64;}
    reader.store(r);
    const bool silent=muted.load();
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
        for(int c=0;c<channels;c++)out[i*channels+c]=silent?0.f:std::clamp(sum,-.4f,.4f);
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
    if(!saudio_isvalid()){
        fprintf(stderr,"Shards audio: sokol_audio could not open an output device.\n");
        return;
    }
    rate=float(saudio_sample_rate());
    printf("sokol_audio valid=1 sample_rate=%d\n",int(rate));
}
void sound_close(){saudio_shutdown();}
extern "C" void sound_offline(float* data,int count){mix(data,count,1);}

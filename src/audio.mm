#include "bridge.h"
#define SOKOL_IMPL
#include "sokol_audio.h"
#include "sokol_time.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>

namespace {
struct Voice {float freq, amp, decay, noise, bend, delay, t, pan;};
constexpr int storyCount=4;
struct Event {
    int id;
    float amp;
    int story=-1;
    float seconds=0;
    const uint8_t *pcm=nullptr;
    int frames=0;
};
constexpr float tau=6.2831853f;

float random01();
float noise() { return random01()*2-1; }

// Damped resonances for the door hinge and chair legs.
struct Resonance {
    float a=0, b=0, u=0, v=0;
    void tune(float hz,float width,float dt) {
        const float r=expf(-.5f*tau*width*dt);
        a=r*cosf(tau*hz*dt);
        b=r*sinf(tau*hz*dt);
    }
    float tick(float x) {
        const float next=a*u-b*v+x;
        v=b*u+a*v;
        u=next;
        return v;
    }
};

}
#include "ambience.h"
namespace {
// A heavy hinge sticks and releases in uneven grains. A chair leg produces
// a shorter, rougher scrape with a separate thud as the weight settles.
struct Friction {
    float age=1, grain=0, gain=0;
    bool chair=false;
    Resonance wood{}, hinge{};
    float tick(float dt) {
        const float u=age/(chair?.49f:.98f);
        if(u>=1)return 0;
        age+=dt;
        grain-=dt;
        const float arc=4*u*(1-u);
        float drive=noise()*(chair?.087f:.023f);
        if(grain<=0){
            grain=chair?.003f+.006f*random01():.004f+.014f*(1-arc)+.009f*random01();
            const float hz=(chair ? 168.f-48*u : 137.f+96*arc)+noise()*14;
            wood.tune(hz,chair?81:39,dt);
            hinge.tune(hz*2.63f,chair?118:74,dt);
            drive+=.91f*noise();
        }
        return gain*arc*(wood.tick(drive)+.36f*hinge.tick(drive));
    }
};
// Short, non-looping sources. Only the audio thread touches their playheads
// and filters. Keep their random grains independent of footsteps and wind.
struct Accent {
    float age=0, duration=0, end=0, grain=0;
    const uint8_t *pcm=nullptr;
    int frames=0;
    bool pouring=false, landed=false;
    uint32_t seed=1729;
    Resonance body{},rim{},edge{};
    float scatter(){
        seed=seed*1664525u+1013904223u;
        return float(seed>>8)/16777216.f;
    }
    void start(Event e,float dt){
        *this={};
        pcm=e.pcm;
        frames=e.frames;
        pouring=e.story==1;
        duration=e.seconds;
        end=duration+(pcm?0.f:.12f);
        if(!pcm){
            body.tune(pouring?242:142,pouring?106:39,dt);
            rim.tune(pouring?1950:667,pouring?840:59,dt);
            if(pouring)grain=.022f;
            else edge.tune(1583,70,dt);
        }
    }
    float liquid(float dt,float u){
        // The narrowing air column rises under a noisy stream. Small bubbles
        // break at irregular intervals, thinning to drips as the jug rights.
        const float flow=std::clamp(std::min(age*15,(duration-age)*10),0.f,1.f);
        float pop=0;
        if((grain-=dt)<=0 && age<duration+.067f){
            grain=(.002f+.013f*scatter())*(2-flow);
            body.tune(242+218*u+31*scatter(),110,dt);
            edge.tune((476+1090*scatter())*(1+.31f*u),37+62*scatter(),dt);
            pop=(.008f+.022f*scatter())*(.48f+.52f*flow);
        }
        const float stream=(scatter()-.5f)*flow*sqrtf(48000*dt);
        return body.tick(.0037f*stream+.39f*pop)+rim.tick(.009f*stream)+edge.tick(pop);
    }
    float slide(float dt,float u){
        // A foot ring catching wood grain, followed by the base settling.
        const float speed=4*u*(1-u);
        float rub=.0012f*(scatter()-.5f)*speed*sqrtf(48000*dt);
        if((grain-=dt)<=0){
            grain=(.0008f+.005f*scatter())/(.23f+speed);
            rub+=(scatter()-.5f)*.035f*speed;
        }
        float contact=age==0?.62f:0.f;
        if(!landed && age>=duration){contact=1;landed=true;}
        return body.tick(.78f*rub+.054f*contact)+rim.tick(.54f*rub+.029f*contact)
            +edge.tick(.39f*rub+.015f*contact);
    }
    float tick(float dt){
        const float u=std::min(1.f,age/duration);
        float x=0;
        if(pcm){
            const float pos=16000*age;
            const int i=int(pos);
            if(i+1<frames){
                const float a=sample(pcm,i);
                const float fade=std::min({1.f,age*10,(duration-age)*4});
                x=.15f*fade*(a+(sample(pcm,i+1)-a)*(pos-i));
            }
        }else x=pouring?liquid(dt,u):slide(dt,u);
        const float release=std::min(1.f,(end-age)*40);
        age+=dt;
        return x*release;
    }
};
struct SpotSound : Spatial {
    Accent accent;
    void start(Event e,float dt){
        accent.start(e,dt);
        prepare(dt);
        gain=target.gain;side=target.side;air=target.air;
        lp[0]=lp[1]=0;
        std::fill_n(history,128,0.f);
    }
};
struct Mixer {
    Room room;
    SpotSound story[storyCount];
    Friction friction;
    Event events[64];
    std::atomic_uint writer{0}, reader{0};
    std::atomic_bool muted{false};
    std::atomic<float> sampleRate{48000}, openness{0};
    Voice notes[32];
    unsigned nextVoice=0;
    uint32_t rng=70013;
} mixer;

float random01() {
    mixer.rng=mixer.rng*1664525u+1013904223u;
    return float(mixer.rng>>8)/16777216.f;
}

void note(float hz,float gain,float decay,float noise,float slide=0,float delay=0,float pan=0) {
    mixer.notes[mixer.nextVoice++%32]={hz,gain,decay,noise,slide,delay,0,pan};
}
// The table is fixed relative to the listener. Each group of four matches
// riichi_motion.Cue, starting at home, then right, opposite and left.
void riichi(Event e) {
    const int seat=e.id%4;
    constexpr float pans[]{0,.63f,0,-.63f};
    const float pan=pans[seat];
    const float a=e.amp*(seat==2?.073f:.092f);
    const float pitch=1+.036f*noise();
    auto clack=[&](float gain,float tune,float delay){
        // Fast ceramic rim, lower bone resonance, then a softer felt impact.
        note(2480*pitch*tune,a*.46f*gain,128,.39f,-590,delay,pan);
        note(1078*pitch*tune,a*.79f*gain,71,.19f,-460,delay+.001f,pan);
        note(296*tune,a*.67f*gain,43,.56f,-330,delay+.004f,pan);
    };
    switch((e.id-20)/4){
        case 0:
            note(390,a*.36f,36,1.8f,-380,0,pan);
            clack(.69f,1.24f,.012f);
            break;
        case 1:
            clack(1,1,0);
            clack(.33f,.86f,.041f);
            break;
        case 2: case 3:
            clack(.96f,.94f,0);
            clack(.78f,1.13f,.049f);
            clack(.64f,1.04f,.09f);
            if(e.id>=32)clack(.97f,.72f,.159f);
            break;
        case 4:
            note(782,a*.71f,16,.006f);
            note(1173,a*.53f,12,.01f,0,.075f);
            break;
    }
}

void trigger(Event e,float dt){
    if(e.story>=0){
        if(e.story==0){
            for(auto &s:mixer.story)
                s.accent.end=std::min(s.accent.end,s.accent.age+.025f);
        }else mixer.story[e.story-1].start(e,dt);
        return;
    }
    if(e.id>=20 && e.id<40)return riichi(e);
    const float a=e.amp*.102f;
    const float pitch=.89f+.19f*e.amp;
    switch(e.id){
        case 0: // brass latch
            note(442,a,17,.02); note(663,a*.6,12,0,0,.055); break;
        case 1: { // The leather gives first, then the brass rim skates on oak.
            const float pull=std::clamp((e.amp-.4687f)/.46945f,0.f,1.f);
            note(482+224*pull,a*.62f,52,.68f,-1500);
            note(1340+334*pull,a*(.11f+.21f*pull),34,.06f,-76,.002f);
            note(224-52*pull,a*(.28f+.57f*pull),32-17*pull,.82f,-530,.006f);
            note(118,a*.73f*pull,15,.12f,-171,.013f);
            break;
        }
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
        case 12: // lift the iron latch
            note(186,a*.75,28,.43,-411); note(987,a*.43,23,.17,37,.034);
            note(370,a*.49,29,.39,-267,.103); break;
        case 13:
            mixer.friction={0,0,a*.43f,false};
            note(121,a*.29,16,.18,-60); break;
        case 14: // oak against the doorstop
            note(86,a,11,.11,-53); note(181,a*.76,17,.23,-188);
            note(280,a*.28,24,.37,-142,.065); break;
        case 15:
            mixer.friction={0,0,a*.34f,true};
            note(125,a*.28,20,.3,-98); note(93,a*.77,14,.13,-71,.519);
            note(183,a*.46,19,.22,-22,.568); note(311,a*.19,33,.45,11,.69); break;
        case 16: { // leather heel, then toe
            const float heel=104+noise()*12;
            note(heel,a*.84,23,.27,-113); note(heel*1.91f,a*.54,31,.22,-87,.011);
            note(heel*1.47f,a*.46,19,.41,-96,.094f+noise()*.013f); break;
        }
    }
}
void mix(float *out,int frames,int channels){
    const float dt=1/mixer.sampleRate.load(), door=mixer.openness.load();
    auto r=mixer.reader.load();
    while(r!=mixer.writer.load()){trigger(mixer.events[r],dt);r=(r+1)%64;}
    mixer.reader.store(r);
    const bool silent=mixer.muted.load();
    mixer.room.prepare(dt,frames);
    for(auto &s:mixer.story)if(s.accent.age<s.accent.end)s.prepare(dt);
    for(int i=0;i<frames;i++){
        Stereo near{};
        for(auto &s:mixer.story)if(s.accent.age<s.accent.end){
            const Stereo p=s.place(s.accent.tick(dt),dt);
            near.l+=p.l;near.r+=p.r;
        }
        const Stereo bed=mixer.room.tick(door,dt,near);
        float sum=mixer.friction.tick(dt), side=0;
        for(auto &n:mixer.notes){
            if(n.amp<.00008f)continue;
            if(n.delay>0){n.delay-=dt;continue;}
            const float tone=sinf(tau*(n.freq+n.bend*n.t*.5f)*n.t);
            const float value=n.amp*(tone+noise()*n.noise)*std::min(1.f,n.t*720);
            sum+=value;
            side+=value*n.pan;
            n.amp*=1-n.decay*dt; n.t+=dt;
        }
        for(int c=0;c<channels;c++){
            const float room=channels==1?.5f*(bed.l+bed.r):(c==0?bed.l:bed.r);
            out[i*channels+c]=silent?0.f:std::clamp(sum+room+(channels==1?0.f:(c==0?-side:side)),-.4f,.4f);
        }
    }
}
}
extern "C" void sound_door(float open){mixer.openness=open;}
extern "C" void sound_source(int id,const uint8_t *pcm,int frames,float gain,float pan,float clarity){
    auto &source=mixer.room.sources[id];
    if(!source.pcm.load(std::memory_order_relaxed)){
        source.length=frames-1;
        source.interval=3.5f+id*2.4f;
        source.seed=uint32_t(id)*112097u;
        source.pcm.store(pcm,std::memory_order_release);
    }
    source.volume=gain;
    source.pan=pan;
    source.clarity=clarity;
}
void sound_mute(int m){mixer.muted=m!=0;}
static void enqueue(Event e){
    unsigned i=mixer.writer.load();
    if((i+1)%64==mixer.reader.load())return;
    mixer.events[i]=e;mixer.writer.store((i+1)%64);
}
void sound(int id,float amp){enqueue({id,amp});}
extern "C" void sound_story_position(int id,float gain,float pan,float clarity){
    if(id<1 || id>storyCount)return;
    auto &s=mixer.story[id-1];
    s.volume=gain;s.pan=pan;s.clarity=clarity;
}
extern "C" void sound_story_start(int id,float seconds,const uint8_t *clip,int frames){
    if(id<0 || id>storyCount || (id && !(seconds>0)))return;
    enqueue({0,0,id,seconds,clip,frames});
}
void sound_init(){
    saudio_desc desc{};desc.sample_rate=48000;desc.buffer_frames=512;desc.num_channels=2;
    desc.stream_cb=mix;
    saudio_setup(&desc);
    if(!saudio_isvalid()){
        fprintf(stderr,"Shards audio: sokol_audio could not open an output device.\n");
        return;
    }
    mixer.sampleRate=float(saudio_sample_rate());
    printf("sokol_audio valid=1 sample_rate=%d\n",saudio_sample_rate());
}
void sound_close(){saudio_shutdown();}
#ifdef SHARDS_TEST
extern "C" void sound_offline(float* data,int count){mix(data,count,2);}
#endif

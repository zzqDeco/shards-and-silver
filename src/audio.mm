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
constexpr float tau=6.2831853f;

float random01();
float noise() { return random01()*2-1; }

// A damped resonator. Only syllable onsets and friction grains retune it.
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

// Fragments of conversation from different tables. Each speaker phrases
// two to six soft vowels, varying the pitch and breath from pulse to pulse.
struct Talker {
    float base, rest, age=0, duration=0, pitch=0, pulse=0, slope=0, stress=0;
    int left=0;
    Resonance mouth{}, throat{};
    float tick(float dt) {
        if(rest>0){rest-=dt;return 0;}
        if(age>=duration) {
            if(!left) {
                left=2+int(random01()*5);
                rest=.17f+random01()*.97f;
                return 0;
            }
            constexpr float vowels[][2]={{460,870},{590,1470},{355,1100},{730,1210},{460,1870}};
            const auto &vowel=vowels[int(random01()*5)];
            const float size=.84f+.0011f*base+.08f*noise();
            throat.tune(vowel[0]*size,128,dt);
            mouth.tune(vowel[1]*size,215,dt);
            age=0;
            duration=.096f+.167f*random01();
            pitch=base*(1+.12f*noise());
            slope=--left ? base*noise()*.22f : -base*.17f;
            stress=.52f+.48f*random01();
        }
        const float env=std::min({1.f,age*31,(duration-age)*19});
        float excite=.083f*noise();
        pulse-=(pitch+slope*age/duration)*dt;
        if(pulse<=0) {
            pulse+=1+.048f*noise();
            excite+=.58f+.12f*noise();
        }
        age+=dt;
        return env*stress*(throat.tick(excite)+.35f*mouth.tick(excite));
    }
};

struct Room {
    Talker voices[7]={{104,0},{135,.13f},{185,.21f},{117,.37f},{161,.54f},{202,.67f},{92,.8f}};
    float reflection[4096]{};
    unsigned at=0;
    float gain=1, open=0, air=0, draft=0, flame=0, pop=0, nextPop=.57f, pressure=0;
    float tick(float door,float roomGain,float dt) {
        gain+=(roomGain-gain)*dt*6;
        open+=(door-open)*dt*36;
        air+=(noise()-air)*dt*1740;
        draft+=(air-draft)*dt*229;
        flame+=(noise()-flame)*dt*3410;
        nextPop-=dt;
        if(nextPop<=0){
            nextPop=.038f+random01()*.69f;
            pop=.007f+.012f*random01();
        }
        pop*=1-155*dt;
        const float night=.016f*(air-draft);
        const float hearth=.006f*flame+pop*noise();
        float crowd=0;
        for(auto &v:voices)crowd+=v.tick(dt);
        const float early=reflection[(at+1651)%4096];
        const float late=reflection[at];
        reflection[at]=crowd+.21f*early;
        at=(at+1)%4096;
        const float conversation=.011f*(.70f*crowd+.47f*early+.38f*late);
        // Remove the slow offset of the vocal pulses. A trace of the crowd
        // carries through the door even before the latch is lifted.
        pressure+=(conversation-pressure)*dt*410;
        return (1-open)*night+gain*((.06f+.94f*open)*(conversation-pressure)+open*hearth);
    }
};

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
struct Mixer {
    Room room;
    Friction friction;
    Event events[64];
    std::atomic_uint writer{0}, reader{0};
    std::atomic_bool muted{false};
    std::atomic<float> sampleRate{48000}, openness{0}, ambience{1};
    Voice notes[32];
    unsigned nextVoice=0;
    uint32_t rng=70013;
} mixer;

float random01() {
    mixer.rng=mixer.rng*1664525u+1013904223u;
    return float(mixer.rng>>8)/16777216.f;
}

void note(float hz,float gain,float decay,float noise,float slide=0,float delay=0) {
    mixer.notes[mixer.nextVoice++%32]={hz,gain,decay,noise,slide,delay,0};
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
        case 6: // sabatons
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
    auto r=mixer.reader.load();
    while(r!=mixer.writer.load()){trigger(mixer.events[r]);r=(r+1)%64;}
    mixer.reader.store(r);
    const bool silent=mixer.muted.load();
    const float dt=1/mixer.sampleRate.load(), door=mixer.openness.load();
    const float ambience=mixer.ambience.load();
    for(int i=0;i<frames;i++){
        float sum=mixer.room.tick(door,ambience,dt)+mixer.friction.tick(dt);
        for(auto &n:mixer.notes){
            if(n.amp<.00008f)continue;
            if(n.delay>0){n.delay-=dt;continue;}
            const float tone=sinf(tau*(n.freq+n.bend*n.t*.5f)*n.t);
            sum+=n.amp*(tone+noise()*n.noise)*std::min(1.f,n.t*720);
            n.amp*=1-n.decay*dt; n.t+=dt;
        }
        for(int c=0;c<channels;c++)out[i*channels+c]=silent?0.f:std::clamp(sum,-.4f,.4f);
    }
}
}
extern "C" void sound_room(float amount,int seated){
    mixer.openness=amount;
    mixer.ambience=seated?.22f:.64f;
}
void sound_mute(int m){mixer.muted=m!=0;}
void sound(int id,float amp){
    unsigned i=mixer.writer.load();
    if((i+1)%64==mixer.reader.load())return;
    mixer.events[i]={id,amp};mixer.writer.store((i+1)%64);
}
void sound_init(){
    saudio_desc desc{};desc.sample_rate=48000;desc.buffer_frames=512;desc.num_channels=1;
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
extern "C" void sound_offline(float* data,int count){mix(data,count,1);}
#endif

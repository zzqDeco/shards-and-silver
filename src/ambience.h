#pragma once
// Room-space field recordings. The game thread publishes one target per
// source. Only the audio callback advances the playheads and delay lines.
namespace {
struct Stereo { float l,r; };
float sample(const uint8_t *data,int index) {
    const uint8_t *p=data+2*index;
    return int16_t(p[0]|uint16_t(p[1])<<8)*(1.f/32768);
}
// Both looping voices and brief counter sounds pass through the same ears.
struct Spatial {
    std::atomic<float> volume{},pan{},clarity{};
    float gain=0,side=0,air=0;
    float history[128]{}, lp[2]{};
    unsigned at=0;
    struct Target { float gain,side,air; };
    Target target{};
    void prepare(float dt) {
        target={volume.load(),pan.load(),1-expf(-tau*(300+6550*clarity.load())*dt)};
    }
    Stereo place(float x,float dt,float activity=1){
        gain+=(activity*target.gain-gain)*dt*13;
        side+=(target.side-side)*dt*29;
        air+=(target.air-air)*dt*12;
        history[at]=x;
        // A lateral source arrives at the far ear later, darker and softer.
        const float lag=side*0.00054f/dt;
        const float l=std::max(0.f,side),r=std::max(0.f,-side);
        lp[0]+=(delay(std::max(0.f,lag))-lp[0])*air*(1-.59f*l);
        lp[1]+=(delay(std::max(0.f,-lag))-lp[1])*air*(1-.59f*r);
        at=(at+1)&127;
        return {gain*lp[0]*sqrtf(.5f-.42f*side),gain*lp[1]*sqrtf(.5f+.42f*side)};
    }
    float delay(float frames) const {
        const unsigned i=unsigned(frames);
        const float a=history[(at-i)&127],b=history[(at-i-1)&127];
        return a+(b-a)*(frames-i);
    }
};
struct Emitter : Spatial {
    std::atomic<const uint8_t*> pcm{nullptr};
    int length=0;
    float cursor=0;
    // Conversational groups take turns and pause independently. Their
    // timing is separate from the fireplace, the clip loop and game SFX.
    float interval=0,activity=1,level=1;
    uint32_t seed=0;
    bool pause=false;
    void prepare(float dt,int frames) {
        if(!pcm.load(std::memory_order_acquire))return;
        if(seed && (interval-=dt*frames)<=0){
            seed=1664525u*seed+1013904223u;
            const float chance=float(seed>>8)/16777216.f;
            pause=!pause;
            interval=pause ? 1.3f+2.4f*chance : 4.1f+6.7f*chance;
            level=pause ? .17f+.14f*chance : .88f+.17f*chance;
        }
        Spatial::prepare(dt);
    }
    Stereo tick(float dt){
        const auto *data=pcm.load(std::memory_order_acquire);
        if(!data)return {};
        // Crossfade each recording into its own head over 0.75 seconds.
        constexpr int overlap=12000;
        const int i=int(cursor);
        auto read=[&](int n){
            const float x=sample(data,n);
            return x+(sample(data,n+1)-x)*(cursor-i);
        };
        float x=read(i);
        if(i>=length-overlap) {
            const int j=i-(length-overlap);
            const float t=float(j)/overlap;
            const float u=t*t*(3-2*t);
            x=x*sqrtf(1-u)+read(j)*sqrtf(u);
        }
        cursor+=16000*dt;
        if(cursor>=length)cursor-=length-overlap;
        activity+=(level-activity)*dt*2.4f;
        return place(x,dt,activity);
    }
};

struct Room {
    Emitter sources[5];
    float reflection[8192]{};
    unsigned at=0,early=0,late=0;
    float open=0,air=0,draft=0;
    void prepare(float dt,int frames){
        early=unsigned(.023f/dt);
        late=unsigned(.039f/dt);
        for(auto &source:sources)source.prepare(dt,frames);
    }
    Stereo tick(float door,float dt,Stereo result){
        open+=(door-open)*dt*18;
        air+=(noise()-air)*dt*1740;
        draft+=(air-draft)*dt*229;
        const float night=.016f*(air-draft)*(1-open);
        for(auto &source:sources){
            const auto pair=source.tick(dt);
            result.l+=pair.l; result.r+=pair.r;
        }
        // Soft early reflections from timber and stone, short enough that
        // the next laugh or crackle remains localisable.
        const float a=reflection[(at-early)&8191];
        const float b=reflection[(at-late)&8191];
        reflection[at&8191]=.5f*(result.l+result.r)+.16f*b;
        ++at;
        result.l+=night+.13f*a+.06f*b;
        result.r+=night+.06f*a+.13f*b;
        return result;
    }
};
}

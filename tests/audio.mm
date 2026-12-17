// Exercise the game mixer without opening an output device.
#include "../src/audio.mm"
#include <cstdlib>
#include <new>
extern "C" void sound_listener(const Camera*,float,float);
extern "C" void sound_story(int,float,float,float,float,float);
namespace {
Camera camera={{7.68f,2.75f,13.6f},{1,0,0},{0,1,0},{0,0,-1}};

struct Level { float peak; double rms, mean; };
Level measure(int blocks) {
    float buffer[1024], peak=0;
    double energy=0, sum=0;
    for(int j=0;j<blocks;++j) {
        sound_offline(buffer,512);
        for(float x:buffer) {
            if(!std::isfinite(x) || std::abs(x)>.4001f)std::abort();
            peak=std::max(peak,std::abs(x));
            sum+=x;
            energy+=x*x;
        }
    }
    return {peak,std::sqrt(energy/(blocks*1024)),sum/(blocks*1024)};
}
}
// Compare the same samples at several listener poses. These room positions
// are independent references taken from the drawn hearth and occupied benches.
struct Spot { const char *name; float x,z; };
const Spot spots[]={{"hearth",5.32f,-12.74f},{"snug",-8.78f,13.98f},{"bar",10.5f,-1.94f},
                    {"rear pair",-6.974f,-10.901f},{"far stool",10.5f,-10.23f}};
Camera heading(float x,float z,float yaw) {
    return {{x,2.75f,z},{cosf(yaw),0,sinf(yaw)},{0,1,0},{sinf(yaw),0,-cosf(yaw)}};
}

struct Reading {double l,r,energy,brightness,peak;};
Reading stereo(int blocks){
    double l=0,r=0,high=0;
    float last=0,peak=0;
    for(int b=0;b<blocks;b++){
        float frames[1024];
        sound_offline(frames,512);
        for(int i=0;i<1024;i+=2){
            const float a=frames[i],c=frames[i+1],m=a+c;
            peak=std::max({peak,std::abs(a),std::abs(c)});
            l+=a*a;r+=c*c;
            high+=(m-last)*(m-last);last=m;
        }
    }
    return {l,r,l+r,high/(l+r),peak};
}
Reading isolate(int index,float range,float yaw){
    const auto &spot=spots[index];
    const auto cam=heading(spot.x-range,spot.z,yaw);
    auto &room=mixer.room;
    room.~Room();
    new(&room) Room{};
    sound_listener(&cam,1,0);
    for(int j=0;j<5;j++)if(j!=index)room.sources[j].volume=0;
    measure(70);
    return stereo(180);
}
bool spatial(){
    for(int j=0;j<5;j++){
        const auto right=isolate(j,4,0),left=isolate(j,4,tau/2);
        const auto front=isolate(j,4,tau/4),rear=isolate(j,4,-tau/4);
        const auto far=isolate(j,19,tau/4);
        const double r=10*log10(right.r/right.l),l=10*log10(left.r/left.l);
        const double fall=10*log10(front.energy/far.energy);
        const double shadow=10*log10(front.brightness/rear.brightness);
        printf("%s R/L %.2f dB -> %.2f dB, near/far %.2f dB, front/back HF %.2f dB\n",
               spots[j].name,r,l,fall,shadow);
        if(!(r>6 && l< -6 && fall>5 && shadow>1 && std::abs(10*log10(front.r/front.l))<.3))return false;
    }
    // A listener continuously rotates across both ears through loop boundaries.
    for(float rate:{44100.f,48000.f,96000.f}){
        mixer.sampleRate=rate;
        for(int j=0;j<5;j++)mixer.room.sources[j].cursor=mixer.room.sources[j].length-3100;
        for(int block=0;block<188;block++){
            auto cam=heading(7,-8,block*.034f);
            sound_listener(&cam,1,0);
            if(measure(1).peak>.08f)return false;
        }
        for(auto &e:mixer.room.sources)if(e.cursor>=e.length-3100)return false;
    }
    mixer.sampleRate=48000;
    return true;
}
// Isolate the counter and the two real laughs, including their reflections.
// Each replay of a cue should begin at the listener's current bearing.
bool story(){
    const auto cam=heading(0,0,0);
    sound_listener(&cam,1,0);
    for(auto &s:mixer.room.sources)s.volume=0;
    measure(80);
    for(float rate:{44100.f,48000.f,96000.f}){
        mixer.sampleRate=rate;
        for(int cue:{1,2,3,4}){
            for(float x:{3.f,-3.f}){
                sound_story(cue,x,2.75f,0,1,.60f);
                const auto s=stereo(int(rate*.48f/512));
                if(!(s.peak>.009 && s.peak<.10 && (x>0?s.r>4*s.l:s.l>4*s.r)))return false;
                sound_story(0,0,0,0,0,0);
                measure(48);
                if(measure(4).peak>.0001f)return false;
            }
        }
    }
    mixer.sampleRate=48000;
    sound_mute(1);
    sound_story(3,0,2.75f,-2,1,0);
    if(measure(18).peak!=0)return false;
    sound_mute(0);
    if(measure(80).peak<.01f)return false;
    measure(120);
    return measure(8).peak<.0001f;
}
// Optional stereo recording for headphone review. Walk to the hearth, turn
// around, then pass the conversing patrons next to the counter.
bool record(const char *path){
    auto *out=fopen(path,"wb");
    if(!out)return false;
    for(int i=0;i<60*18;i++){
        const float t=i/60.f;
        const float z=13.6f-23.3f*std::clamp((t-1)/6,0.f,1.f)+11.7f*std::clamp((t-11)/4,0.f,1.f);
        const float yaw=(tau/2)*std::clamp((t-7.8f)/2.2f,0.f,1.f)+(tau/2)*std::clamp((t-15)/2,0.f,1.f);
        auto cam=heading(7.42f,z,yaw);
        sound_listener(&cam,std::min(1.f,t),0);
        float buf[1600];
        sound_offline(buf,800);
        if(fwrite(buf,sizeof(buf),1,out)!=1){fclose(out);return false;}
    }
    return fclose(out)==0;
}
bool tableCues(){
    // Use the offline mixer, without microphone or system output capture.
    for(int bank=20;bank<40;bank+=4)for(int seat=0;seat<4;++seat){
        sound(bank+seat,.91f);
        float buf[1024];
        double l=0,r=0;
        float peak=0;
        for(int i=0;i<45;++i){
            sound_offline(buf,512);
            for(int j=0;j<1024;j+=2){
                l+=buf[j]*buf[j];
                r+=buf[j+1]*buf[j+1];
                peak=std::max({peak,std::abs(buf[j]),std::abs(buf[j+1])});
            }
        }
        if(peak<.01f || peak>=.4f)return false;
        if(bank<36 && ((seat==1 && r<4*l) || (seat==3 && l<4*r)))return false;
        if((seat%2==0 || bank==36) && std::abs(l-r)>.03*(l+r))return false;
        measure(80);
    }
    sound_mute(1);
    sound(33,.91f);
    const bool silent=measure(80).peak==0;
    sound_mute(0);
    return silent;
}
int main(int argc,char **argv) {
    if(argc==2)return record(argv[1])?0:11;
    if(!tableCues())return 12;
    puts("PASS four seats, draw, discard, call, kan, private chime, pan, peak and mute");
    const auto night=measure(375);
    sound_listener(&camera,1,0);
    measure(30); // let the door crossfade
    const auto tavern=measure(750);
    printf("Night %.1f dBFS, tavern %.1f dBFS, tavern peak %.1f dBFS\n",
        20*std::log10(night.rms),20*std::log10(tavern.rms),20*std::log10(tavern.peak));
    if(night.rms<.0005 || tavern.rms<2*night.rms || tavern.rms>.007 ||
       tavern.peak>.045 || std::abs(tavern.mean)>.00015)return 1;
    sound_listener(&camera,1,1);
    measure(90);
    const auto table=measure(750);
    printf("Table %.1f dBFS, change from bar %.1f dB\n",20*std::log10(table.rms),20*std::log10(table.rms/tavern.rms));
    if(table.rms<.0004 || table.rms>tavern.rms*.42)return 7;
    sound(3,1);
    if(measure(130).peak<.01f)return 8;
    sound_listener(&camera,0,0);
    measure(30);
    if(measure(180).rms>1.4*night.rms)return 2;

    double loud[17];
    for(int id:{0,1,2,3,4,5,8,9,10,11,12,13,14,15,16}) {
        sound(id,1);
        const auto level=measure(210);
        if(level.peak<.01f)return 3;
        loud[id]=level.rms;
    }
    for(int id:{2,3,8,9,11,12,13,14,15,16}) {
        sound(id,.35f);
        const auto soft=measure(210);
        if(soft.rms<=night.rms || soft.rms>=loud[id]*.55)return 4;
    }
    sound_mute(1);
    sound_listener(&camera,1,0);
    sound(13,1);
    sound(5,1);
    if(measure(90).peak!=0)return 5;
    sound_mute(0);
    if(measure(100).rms<.001)return 6;
    if(!spatial())return 9;
    if(!story())return 10;
    puts("PASS directional pour, tankard and two recorded laughs, cancellation, finite playback and mute");
    puts("PASS positioned hearth and four voice groups, rotation, distance, rear filtering, 44.1/48/96k loop crossfades");
    puts("PASS 15 cues, night/room crossfade, impact and movement levels, offline PCM, mute and resume");
    return 0;
}

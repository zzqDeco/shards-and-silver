// Exercise the game mixer without opening an output device.
#include "../src/audio.mm"
#include <cstdlib>
namespace {
struct Level { float peak; double rms, mean; };
Level measure(int blocks) {
    float buffer[512], peak=0;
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
    return {peak,std::sqrt(energy/(blocks*512)),sum/(blocks*512)};
}
}
int main() {
    const auto night=measure(375);
    sound_room(1,0);
    measure(30); // let the door crossfade
    const auto tavern=measure(750);
    printf("Night %.1f dBFS, tavern %.1f dBFS, tavern peak %.1f dBFS\n",
        20*std::log10(night.rms),20*std::log10(tavern.rms),20*std::log10(tavern.peak));
    if(night.rms<.0005 || tavern.rms<2*night.rms || tavern.rms>.007 ||
       tavern.peak>.045 || std::abs(tavern.mean)>.00015)return 1;
    sound_room(1,1);
    measure(90);
    const auto table=measure(750);
    printf("Table %.1f dBFS, change from bar %.1f dB\n",20*std::log10(table.rms),20*std::log10(table.rms/tavern.rms));
    if(table.rms<.0004 || table.rms>tavern.rms*.42)return 7;
    sound(3,1);
    if(measure(130).peak<.01f)return 8;
    sound_room(0,0);
    measure(30);
    if(measure(180).rms>1.4*night.rms)return 2;

    double loud[17];
    for(int id=0;id<17;++id) {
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
    sound_room(1,0);
    sound(13,1);
    sound(5,1);
    if(measure(90).peak!=0)return 5;
    sound_mute(0);
    if(measure(100).rms<.001)return 6;
    puts("PASS 17 cues, night/room crossfade, impact and movement levels, offline PCM, mute and resume");
}

// Exercise the exact stream callback without opening or unmuting an output device.
#include "../src/audio.mm"
int main() {
    float buffer[512];
    for(int i=0;i<7;++i) {
        sound(i,1);
        float peak=0;
        for(int j=0;j<210;++j) {
            mix(buffer,512,1);
            for(float sample:buffer) {
                if(!std::isfinite(sample) || std::abs(sample)>.4001f)return 1;
                peak=std::max(peak,std::abs(sample));
            }
        }
        if(peak<.01f)return 2;
    }
    sound_mute(1);
    sound(5,1);
    mix(buffer,512,1);
    for(float sample:buffer)if(sample!=0)return 3;
    puts("PASS seven audio cues, bounded samples and mute");
}

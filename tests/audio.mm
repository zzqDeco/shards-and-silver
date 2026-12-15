// Test the recording and game audio path without opening a device.
#include "../src/audio.mm"
int main() {
    float buffer[512];
    float peaks[12]{};
    double energy[12]{};
    for(int i=0;i<12;++i) {
        sound(i,1);
        for(int j=0;j<210;++j) {
            sound_offline(buffer,512);
            for(float sample:buffer) {
                if(!std::isfinite(sample) || std::abs(sample)>.4001f)return 1;
                peaks[i]=std::max(peaks[i],std::abs(sample));
                energy[i]+=sample*sample;
            }
        }
        if(peaks[i]<.01f)return 2;
    }
    for(int id:{2,3,8,9,11}) {
        sound(id,.35f);
        double soft=0;
        for(int block=0;block<210;block++) {
            sound_offline(buffer,512);
            for(float sample:buffer)soft+=sample*sample;
        }
        if(!(soft>0 && soft<energy[id]*.3))return 3;
    }
    sound_mute(1);
    sound(5,1);
    mix(buffer,512,1);
    for(float sample:buffer)if(sample!=0)return 4;
    puts("PASS twelve cues including five impact timbres, quiet/loud response, offline PCM and mute");
}

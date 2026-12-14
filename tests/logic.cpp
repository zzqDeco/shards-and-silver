#include "bridge.h"
#include <cstdio>
void sound(int,float){}
void sound_mute(int){}
int main(){
    physics_init();
    int e=game_test();
    printf("test result = %d\n",e);
    physics_close();return e;
}

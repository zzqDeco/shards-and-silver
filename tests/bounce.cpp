#include "bridge.h"
#include <cstdio>
int main() {
    physics_init();
    body_add(0,0,-.2,0,11,.4,7,0,0,.32,.02);
    int token=body_add(1,0,.11,2,.4,.2,0,0,1,.2,.4);
    int coin=body_add(1,0,.08,0,.3,.14,0,0,.55,.27,.4);
    body_launch(token,0,-6);
    int active=1,i=0;
    while(active && i++<1500) active=physics_step();
    Pose p;body_read(coin,&p);
    printf("coin z=%.3f y=%.3f peak=%.2f steps=%d active=%d\n",p.z,p.y,impact(),i,active);
    physics_close();
    return !(p.z<-.1 && !active);
}

#include "bridge.h"
#include <cmath>
#include <cstdio>
#include <initializer_list>

struct Shot {
    float spin, speed, coinZ;
    Hit contact;
    int steps;
};

static bool settle() {
    for (int i=0;i<180;++i) if (!physics_step()) return true;
    return false;
}

static int startTable(float x) {
    physics_clear();
    body_add(0,0,-.2f,0,14.25f,.4f,9.05f,0,0,.34f,.02f);
    return body_add(1,x,.11f,2,.36f,.2f,.36f,0,1.15f,.195f,.53f);
}

static bool placeMug(float x,float yaw) {
    const int crest=startTable(x);
    // A carried mug may overlap a piece without entering the simulation.
    const int cup=body_add(2,x,.485f,2,.392f,.97f,.392f,0,.98f,.45f,.26f);
    if (!settle()) return false;
    Pose p;
    body_read(crest,&p);
    if (std::abs(p.x-x)>.001f || std::abs(p.z-2)>.001f) return false;
    body_place(cup,0,.485f,0,yaw);
    body_place(cup,0,.485f,0,yaw);
    body_read(cup,&p);
    if (p.speed || body_spin(cup) || p.y!=.485f || std::abs(p.qy-std::sin(yaw/2))>.0001f) return false;
    body_launch(crest,0,-5,0,0);
    for (int i=0;i<120;++i) physics_step();
    body_read(cup,&p);
    printf("placed cup id=%d strike x=%.3f displacement=(%.3f,%.3f)\n",cup,x,p.x,p.z);
    return std::hypot(p.x,p.z)>.1f;
}

static Shot play(float offset) {
    const int crest=startTable(0);
    const int coin=body_add(1,0,.08f,0,.283f,.132f,.283f,0,.5f,.29f,.42f);
    if (!settle()) return {};
    body_launch(crest,0,-5,offset,0);
    Pose p;
    body_read(crest,&p);
    Shot shot{body_spin(crest),p.speed,0,{},0};
    for(int step=1;step<=1200;++step) {
        const int active=physics_step();
        Hit hits[8];
        const int count=body_hits(hits);
        for(int i=0;i<count;++i) {
            const Hit &h=hits[i];
            if(((h.a==crest && h.b==coin)||(h.b==crest && h.a==coin)) && h.speed>shot.contact.speed)
                shot.contact=h;
        }
        if(!active) {
            shot.steps=step;
            break;
        }
    }
    body_read(coin,&p);
    shot.coinZ=p.z;
    const auto &h=shot.contact;
    printf("strike=%+.3f speed=%.3f spin=%+.3f hit=(%.3f,%.3f,%.3f) normalZ=%+.3f closing=%.3f coinZ=%.3f sleep=%d\n",
           offset,shot.speed,shot.spin,h.x,h.y,h.z,h.nz,h.speed,shot.coinZ,shot.steps);
    return shot;
}

int main() {
    physics_init();
    const Shot center=play(0),left=play(-.21f),right=play(.21f);
    // At x=.78 the disc clears the barrel (.36 + .392) and clips only the lug.
    const bool mugMoved=placeMug(0,-.24f) && placeMug(.78f,0);
    physics_clear();
    for(int i=0;i<65;i++) {
        int id=body_add(0,float(i),0,0,.2f,.2f,.2f,0,0,.3f,.2f);
        if(id!=(i==64?-1:i))return 5;
    }
    physics_close();
    physics_close();
    puts("PASS full body table reports -1 and tears down without an invalid handle");
    for(const Shot &shot:{center,left,right}) {
        if(std::abs(shot.speed-5)>.001f || !shot.steps || shot.coinZ>-.1f) return 1;
        const auto &h=shot.contact;
        if(h.speed<1 || std::abs(h.nz)<.8f || std::abs(h.z-.283f)>.08f) return 2;
    }
    if(std::abs(center.spin)>.001f || left.spin>=-1 || right.spin<=1 || std::abs(left.spin+right.spin)>.001f) return 3;
    if (!mugMoved) return 4;
    puts("PASS same linear speed, centred and mirrored angular impulse, coin contact, mug placement and sleep");
}

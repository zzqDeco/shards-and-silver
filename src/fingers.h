#pragma once
#include "bridge.h"
#include "touch_menu.h"
#include <array>

inline bool menuPress(uint32_t mask,PointerSample p){
    if(mask==touch_menu::anywhere)return true;
    for(const auto &r:touch_menu::targets)
        if((mask&r.bit) && p.x>=r.left && p.x<r.right && p.y>=r.top && p.y<r.bottom)return true;
    return false;
}

// Stop polling on a full batch. The next frame begins with the last point
// of this one, preserving every segment even across a fast swipe and return.
struct PointerBatch {
    std::array<PointerSample,256> points;
    size_t count=0;
    void clear(){count=0;}
    bool full() const {return count==points.size();}
};

// The samples belong to exactly one drag. A menu takeover can start
// another press in the same event pump, without a preceding release.
inline void point(Input& in,PointerBatch& samples,PointerSample p,int state){
    const PointerSample previous{in.x,in.y};
    in.x=p.x;in.y=p.y;
    if(state==1){
        samples.clear();
        in.down=in.pressed=1;
        in.pressX=in.x;in.pressY=in.y;
    }else if(in.down){
        if(!samples.count)samples.points[samples.count++]=previous;
        samples.points.at(samples.count++)=p;
    }
    if(state==2){in.down=0;in.released=1;}
}

// Drags keep their owner across the screen. A fresh button press can
// take over a held menu touch, and the previous lift then has no effect.
struct Fingers {
    int64_t stick=-1, pointer=-1;
    bool active() const { return stick!=-1 || pointer!=-1; }
    void releaseStick(Input& in) {
        stick=-1;
        in.stickHeld=0;
    }
    void cancel(Input& in) {
        releaseStick(in);
        pointer=-1;
        in.down=in.pressed=in.released=0;
        in.cancel=1;
    }
    bool route(Input& in,int64_t id,bool begin,bool end,bool walking,float x,float y,bool menuPress=false) {
        if(begin) {
            if(walking && x<278 && y>404) {
                if(stick!=-1)return false;
                stick=id;
                in.stickHeld=1;
                in.stickStartX=x;in.stickStartY=y;
            } else if(pointer==-1 || menuPress) pointer=id;
        }
        if(id==stick) {
            in.stickX=x;in.stickY=y;
            if(end)releaseStick(in);
            return false;
        }
        if(id!=pointer)return false;
        if(end)pointer=-1;
        return true;
    }
};

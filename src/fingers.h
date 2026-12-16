#pragma once
#include "bridge.h"

// Each finger keeps its role across the whole screen until it lifts.
// Outside the hall there is only one pointer for menus and shots.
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
    bool route(Input& in,int64_t id,bool begin,bool end,bool walking,float x,float y) {
        if(begin) {
            if(walking && x<278 && y>404) {
                if(stick!=-1)return false;
                stick=id;
                in.stickHeld=1;
                in.stickStartX=x;in.stickStartY=y;
            } else if(pointer==-1) pointer=id;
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

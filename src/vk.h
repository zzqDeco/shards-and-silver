#pragma once
#include "bridge.h"
#include <algorithm>

// The HUD is centered on the cropped image. Map touches from the whole
// UIKit view through the very same pixel rectangle used by the final blit.
struct Presentation {
    static constexpr int width=1600, height=864;
    int w,h,cropW,cropH,dw,dh,x,y;
    Presentation(int w=1280,int h=720):w(w),h(h) {
        const double ratio=double(w)/h;
        cropW=std::clamp(int(720*ratio+1)&~1,1280,width);
        cropH=std::clamp(int(1280/ratio+1)&~1,720,height);
        dw=std::min(w,h*width/720);
        dh=std::min(h,w*height/1280);
        x=(w-dw)/2;
        y=(h-dh)/2;
    }
    PointerSample logical(float u,float v) const {
        return {640+((u*w-x)/dw-.5f)*cropW,360+((v*h-y)/dh-.5f)*cropH};
    }
};
const Presentation& vk_presentation();
struct SDL_Window;
void vk_start(SDL_Window *win);
Vertex *vk_begin();
void vk_frame(const Frame &f, const char *capture);
void vk_stop();
#ifdef SHARDS_TEST
void vk_test_recovery();
#endif

#pragma once
#include "bridge.h"
#include "game_constants.h"
#include <algorithm>

// The HUD is centered on the cropped image. Map touches from the whole
// UIKit view through the very same pixel rectangle used by the final blit.
struct Presentation {
    static constexpr int width=view_size::fullWidth, height=view_size::fullHeight;
    int w,h,cropW,cropH,dw,dh,x,y;
    Presentation(int pixelW=view_size::width,int pixelH=view_size::height):
        w(std::max(1,pixelW)),h(std::max(1,pixelH)) {
        const double ratio=double(w)/h;
        cropW=int(std::clamp<double>(view_size::height*ratio+1,view_size::width,width))&~1;
        cropH=int(std::clamp<double>(view_size::width/ratio+1,view_size::height,height))&~1;
        // Even a one-pixel strip needs a non-empty blit and inverse mapping.
        dw=std::clamp<int64_t>(int64_t(h)*width/view_size::height,1,w);
        dh=std::clamp<int64_t>(int64_t(w)*height/view_size::width,1,h);
        x=(w-dw)/2;
        y=(h-dh)/2;
    }
    PointerSample logical(float u,float v) const {
        return {view_size::cx+((u*w-x)/dw-.5f)*cropW,view_size::cy+((v*h-y)/dh-.5f)*cropH};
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

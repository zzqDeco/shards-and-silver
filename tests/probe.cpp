#include "vk.h"
#include <SDL.h>
#include <SDL_vulkan.h>
#include <cstdio>
int main() {
    if(SDL_Init(SDL_INIT_VIDEO)||SDL_Vulkan_LoadLibrary(nullptr)) {puts(SDL_GetError());return 2;}
    auto w=SDL_CreateWindow("Shards & Silver | Vulkan",SDL_WINDOWPOS_CENTERED,SDL_WINDOWPOS_CENTERED,960,540,SDL_WINDOW_VULKAN);
    if(!w){puts(SDL_GetError()); return 3;}
    vk_start(w);
    for(int i=0;i<15;i++){SDL_PumpEvents();vk_begin();vk_frame({},nullptr);}
    vk_stop(); SDL_DestroyWindow(w); SDL_Quit();
}

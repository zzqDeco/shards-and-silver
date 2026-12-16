#pragma once
#include "bridge.h"
struct SDL_Window;
void vk_start(SDL_Window *win);
Vertex *vk_begin();
void vk_frame(const Frame &f, const char *capture);
void vk_stop();
#ifdef SHARDS_TEST
void vk_test_recovery();
#endif

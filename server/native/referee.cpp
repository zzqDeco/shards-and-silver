#include "bridge.h"
#include <cstdio>

extern "C" void referee_start(unsigned layout);
extern "C" void referee_tick(const void *move, void *snapshot);
void sound(int, float) {}

int main() {
    int layout = std::getchar();
    if (layout != 0 && layout != 1) return 2;
    physics_init();
    referee_start(layout);
    alignas(16) unsigned char move[44], snapshot[1684];
    while (std::fread(move, sizeof(move), 1, stdin) == 1) {
        referee_tick(move, snapshot);
        if (!std::fwrite(snapshot, sizeof(snapshot), 1, stdout) || std::fflush(stdout)) break;
    }
    physics_close();
    return 0;
}

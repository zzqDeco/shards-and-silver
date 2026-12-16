#include "bridge.h"
#include <cstdio>

extern "C" int referee_start(unsigned layout);
extern "C" int referee_tick(const void *move, void *snapshot);
void sound(int, float) {}

int main() {
    int layout = std::getchar();
    if (layout != 0 && layout != 1) return 2;
    physics_init();
    int result = referee_start(layout);
    alignas(16) unsigned char move[44], snapshot[1684];
    while (!result && std::fread(move, sizeof(move), 1, stdin) == 1) {
        result = referee_tick(move, snapshot);
        if (result) break;
        if (!std::fwrite(snapshot, sizeof(snapshot), 1, stdout) || std::fflush(stdout)) break;
    }
    physics_close();
    return result ? 3 : 0;
}

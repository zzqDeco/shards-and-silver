#include "bridge.h"
#include "game_constants.h"
#include <array>
#include <csignal>
#include <cstdio>

extern "C" int referee_start(unsigned layout);
extern "C" int referee_tick(const void *move, void *snapshot);
void sound(int, float) {}

// Private protocol shared with referee.go. Reject incompatible workers before
// authorizing the table. Payloads are the same wire structs as the client.
using Header = std::array<unsigned char, 8>;
static Header header(unsigned char kind, unsigned size) {
    return {'S', 'R', 2, kind, static_cast<unsigned char>(size),
            static_cast<unsigned char>(size >> 8), wire::version, 0};
}

static bool send(unsigned char kind, const void *payload, unsigned size) {
    const auto h = header(kind, size);
    return std::fwrite(h.data(), 1, h.size(), stdout) == h.size() &&
           std::fwrite(payload, 1, size, stdout) == size && std::fflush(stdout) == 0;
}

static int play(unsigned char layout) {
    if (referee_start(layout)) return 3;
    if (!send('R', &layout, 1)) return 4;
    alignas(16) unsigned char move[wire::moveBytes], snapshot[wire::snapshotBytes];
    for (;;) {
        Header h;
        auto n = std::fread(h.data(), 1, h.size(), stdin);
        if (!n && std::feof(stdin) && !std::ferror(stdin)) return 0;
        if (n != h.size()) return 2;
        const bool skip = h == header('K', 0);
        if (!skip && (h != header('M', sizeof(move)) ||
                      std::fread(move, 1, sizeof(move), stdin) != sizeof(move))) return 2;
        if (referee_tick(skip ? nullptr : move, snapshot)) return 3;
        if (!send('F', snapshot, sizeof(snapshot))) return 4;
    }
}

int main() {
    std::signal(SIGPIPE, SIG_IGN);
    Header h;
    unsigned char layout;
    if (std::fread(h.data(), 1, h.size(), stdin) != h.size() || h != header('S', 1) ||
        std::fread(&layout, 1, 1, stdin) != 1 || layout > 1) {
        std::fputs("referee: invalid start frame\n", stderr);
        return 2;
    }
    try {
        physics_init();
        int status = play(layout);
        physics_close();
        if (status) std::fprintf(stderr, "referee: worker error %d\n", status);
        return status;
    } catch (...) {
        std::fputs("referee: physics exception\n", stderr);
        return 3;
    }
}

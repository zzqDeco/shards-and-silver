#pragma once
#include "game_constants.h"
#include <cstdint>
#include <algorithm>

namespace ui_font {
constexpr uint32_t side=40, width=columns*side, capacity=columns*columns;
struct Atlas {
    unsigned char *pixels;
    uint32_t used,uploaded;

    // Each region covers a contiguous run of complete tiles in one row.
    template<typename Copy> void upload(Copy copy) {
        while(uploaded<used){
            const uint32_t col=uploaded%columns;
            const uint32_t count=std::min(used-uploaded,columns-col);
            copy(col*side,uploaded/columns*side,count*side);
            uploaded+=count;
        }
    }
};
extern Atlas atlas;
void open(void *pixels);
void close();
}
extern "C" int glyph(uint32_t code);

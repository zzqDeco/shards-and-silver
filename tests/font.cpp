#include "font.h"
#include <cassert>
#include <cstdio>
#include <vector>

int main() {
    using namespace ui_font;
    std::vector<unsigned char> pixels(width*width);
    open(pixels.data());
    int first=glyph('A');
    assert(first==2 && glyph(0x9152)>first);
    assert(glyph(0x10ffff)==1);
    auto upload=[](){
        uint32_t bytes=0;
        atlas.upload([&](uint32_t x,uint32_t y,uint32_t w){
            assert(x+w<=width && y+side<=width);
            bytes+=w*side;
        });
        return bytes;
    };
    assert(upload()==4*side*side && !upload());
    assert(glyph('A')==first && !upload());
    assert(glyph(0x5e97)>first && upload()==1600);
    const auto supplementary=glyph(0x1f37a);
    assert(supplementary>=1);
    for(unsigned code=0x4e00;atlas.used<capacity && code<=0x9fff;code++)glyph(code);
    assert(atlas.used==capacity && glyph('B')==1 && glyph('A')==first);
    assert(upload()==width*width-5*side*side);
    close();
    printf("PASS CoreText U+1F37A tile=%d, missing and full atlas, incremental 1600 bytes and reused 0 bytes\n",supplementary);
}

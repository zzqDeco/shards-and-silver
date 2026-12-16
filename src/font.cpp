#include "font.h"
#include <cmath>
#include <CoreText/CoreText.h>
#include <CoreGraphics/CoreGraphics.h>
#include <cstdio>
#include <cstring>
#include <unordered_map>

namespace ui_font {
Atlas atlas;
struct Fonts {
    CTFontRef face,latin;
    std::unordered_map<uint32_t,int> indices;
    bool full=false;
} fonts;

void open(void *pixels) {
    fonts.face=CTFontCreateWithName(CFSTR("PingFangSC-Semibold"),33,nullptr);
    fonts.latin=CTFontCreateWithName(CFSTR("Georgia-Bold"),32,nullptr);
    atlas={static_cast<unsigned char*>(pixels),2,0};
    // Tile zero is reserved for solid UI, tile one is the missing glyph.
    for(uint32_t y=0;y<side;y++){
        auto row=atlas.pixels+y*width;
        std::memset(row,0,side*2);
        if(y>=5 && y<35)for(uint32_t x=8;x<32;x++)
            if(x<11 || x>=29 || y<8 || y>=32)row[x+side]=255;
    }
}
void close() {
    if(fonts.face)CFRelease(fonts.face);
    if(fonts.latin)CFRelease(fonts.latin);
    fonts={};
    atlas={};
}
static bool draw(uint32_t code) {
    // Plane-end noncharacters can map to a system LastResort hex box.
    if((code&0xffff)>=0xfffe)return false;
    UniChar chars[2]{};
    const auto length=CFStringGetSurrogatePairForLongCharacter(code,chars)?2:1;
    CTFontRef font=code<128?fonts.latin:fonts.face;
    CTFontRef fallback=nullptr;
    CGGlyph g[2]{};
    if(!CTFontGetGlyphsForCharacters(font,chars,g,length)) {
        auto text=CFStringCreateWithCharacters(nullptr,chars,length);
        fallback=CTFontCreateForString(font,text,CFRangeMake(0,length));
        CFRelease(text);
        if(!fallback)return false;
        if(!CTFontGetGlyphsForCharacters(fallback,chars,g,length)) {
            CFRelease(fallback);
            return false;
        }
        font=fallback;
    }
    unsigned char tile[side*side]{};
    auto cs=CGColorSpaceCreateDeviceGray();
    auto ctx=CGBitmapContextCreate(tile,side,side,8,side,cs,kCGImageAlphaNone);
    CGColorSpaceRelease(cs);
    CGContextSetGrayFillColor(ctx,1,1);
    CGContextSetShouldSmoothFonts(ctx,false);
    auto b=CTFontGetBoundingRectsForGlyphs(font,kCTFontOrientationHorizontal,g,nullptr,1);
    CGPoint pt{std::round(20-CGRectGetMidX(b)),code<128?8.0:std::round(20-CGRectGetMidY(b))};
    CTFontDrawGlyphs(font,g,&pt,1,ctx);
    CGContextRelease(ctx);
    if(fallback)CFRelease(fallback);
    const uint32_t x=atlas.used%columns*side,y=atlas.used/columns*side;
    for(uint32_t r=0;r<side;r++)std::memcpy(atlas.pixels+(y+r)*width+x,tile+r*side,side);
    return true;
}
}

extern "C" int glyph(uint32_t code) {
    using namespace ui_font;
    if(!atlas.pixels || !fonts.face || !fonts.latin)return 1;
    if(code>0x10ffff || (code>=0xd800 && code<=0xdfff))return 1;
    auto found=fonts.indices.find(code);
    if(found!=fonts.indices.end())return found->second;
    if(atlas.used==capacity){
        if(!fonts.full)std::fputs("Shards UI glyph atlas full, using placeholder\n",stderr);
        fonts.full=true;
        return 1;
    }
    const int id=draw(code)?int(atlas.used++):1;
    fonts.indices.emplace(code,id);
    return id;
}

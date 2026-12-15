#include <cmath>
#include <CoreText/CoreText.h>
#include <CoreGraphics/CoreGraphics.h>
#include <cstdint>
#include <cstdlib>
#include <cstdio>
#include <unordered_map>

// One grayscale coverage atlas. Its only consumer is the Vulkan UI pipeline.
unsigned char *letters;
bool dirtyLetters;
extern "C" int glyph(uint32_t code) {
    static CTFontRef face=CTFontCreateWithName(CFSTR("PingFangSC-Semibold"),33,nullptr);
    static CTFontRef latin=CTFontCreateWithName(CFSTR("Georgia-Bold"),32,nullptr);
    static std::unordered_map<uint32_t,int> map;
    auto it=map.find(code);
    if(it!=map.end()) return it->second;
    int id=int(map.size())+1;
    if(id>=2500) {
        std::fputs("Shards UI glyph atlas is full\n",stderr);
        std::abort();
    }
    UniChar uni=static_cast<UniChar>(code); CGGlyph g=0;
    CTFontRef font=code<128?latin:face;
    if(!CTFontGetGlyphsForCharacters(font,&uni,&g,1)) {
        std::fprintf(stderr,"Shards UI missing glyph U+%04X\n",code);
        std::abort();
    }
    const int x=id%50*40,y=id/50*40;
    auto cs=CGColorSpaceCreateDeviceGray();
    auto ctx=CGBitmapContextCreate(letters+y*2000+x,40,40,8,2000,cs,kCGImageAlphaNone);
    CGColorSpaceRelease(cs);
    CGContextSetGrayFillColor(ctx,1,1);
    CGContextSetShouldSmoothFonts(ctx,false);
    auto b=CTFontGetBoundingRectsForGlyphs(font,kCTFontOrientationHorizontal,&g,nullptr,1);
    CGPoint pt{std::round(20-CGRectGetMidX(b)),code<128?8.0:std::round(20-CGRectGetMidY(b))};
    CTFontDrawGlyphs(font,&g,&pt,1,ctx);
    CGContextRelease(ctx);
    map[code]=id; dirtyLetters=true;
    return id;
}

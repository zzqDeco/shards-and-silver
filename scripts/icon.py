#!/usr/bin/env python3
"""Draw the innkeeper's visor from pixel rows at each app icon resolution."""
from pathlib import Path
import struct
import zlib
import json

root = Path(__file__).resolve().parent.parent
tiles = [
    ".............rrRRRRrr...........",
    "...........rRRFFffFfRRrr........",
    "..........rRFfrr...rRFFRr.......",
    "..........rFrr.......rRFr.......",
    "..........rRr.........rRr.......",
    "..........rrr..........rr.......",
    ".........bbGGb.........r........",
    "........bGYYYGb.................",
    ".......ddssGGdsssdd.............",
    ".....dsSSWWGGWSSsssdd...........",
    "....dsSWWSSGYSsssssccd..........",
    "...dsSSWWssGYssssscsccd.........",
    "...dssSSsssGYcssssscccd.........",
    "..bGGGGGGGGYYGGGGGGGGGGb........",
    "..bYYYYYYYYWWYYYYYYGGGGb........",
    "..bddddddddYGddddddddddb........",
    "..bGd.....dGGd.......dGb........",
    "..bGdFYYYYdGGdYYYYYF.dGb........",
    "..bddddddddGGddddddddddb........",
    "...dWWSSSSsGGssssssccsd.........",
    "...dWSdSdSsGGssdsdsdccd.........",
    "...dWSdSdSsGGssdsdsdccd.........",
    "....WSdSdSsGGssdsdsdcd..........",
    "....sSdSdSsGGssdsdsdcd..........",
    ".....ssSSssGGsssscccd...........",
    "......ccsssGGccccccd............",
    "........dddGGdddd...............",
    "...........bb...................",
]
colors = dict(r=0x96332f,R=0xe8492d,F=0xff8b40,f=0xffc356,b=0x653921,G=0xd68a37,
              Y=0xffda7b,W=0xfff8db,S=0xcedfec,s=0x859ebf,c=0x445674,d=0x1a1724)
def block(tag, data):
    return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
def png(size):
    def row(y):
        pixels=bytearray([0])
        for i in range(size):
            x=i*36//size
            k=x-5
            value=0x231524 if (x//5+y//5)%2 else 0x281928
            if min(x,y,35-x,35-y)==1:value=0x995935
            if 4<=y<32 and 0<=k<len(tiles[y-4]):value=colors.get(tiles[y-4][k],value)
            pixels.extend(value.to_bytes(3,'big'))
        return pixels
    rows=[row(j) for j in range(36)]
    data=b''.join(rows[i*36//size] for i in range(size))
    return b'\x89PNG\r\n\x1a\n'+block(b'IHDR',struct.pack('>2I5B',size,size,8,2,0,0,0))+block(b'IDAT',zlib.compress(data,9))+block(b'IEND',b'')
assets=root/'ios/Assets.xcassets'
base=assets/'AppIcon.appiconset'
base.mkdir(parents=True,exist_ok=True)
(base/'Crest.png').write_bytes(png(1024))
info={'author':'xcode','version':1}
(assets/'Contents.json').write_text(json.dumps({'info':info},indent=2)+'\n')
(base/'Contents.json').write_text(json.dumps({'images':[{'filename':'Crest.png','idiom':'universal','platform':'ios','size':'1024x1024'}],'info':info},indent=2)+'\n')
icons=root/'build/Crest.iconset'
icons.mkdir(parents=True,exist_ok=True)
for n in (16,32,128,256,512):
    for scale in (1,2):
        suffix='@2x' if scale==2 else ''
        (icons/f'icon_{n}x{n}{suffix}.png').write_bytes(png(n*scale))

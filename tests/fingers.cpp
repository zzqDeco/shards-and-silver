#include "../src/fingers.h"
#include "../src/vk.h"
#include <cmath>
#include <cassert>
#include <cstdio>
#include <initializer_list>
#include <climits>

static void viewport() {
    // Real point locations on the 956 x 440 pt simulator, sampled independently
    // of the inverse transform, including the trim of the stand-up button.
    const Presentation phone(2868,1320);
    const auto stand=phone.logical(713.f/956,399.f/440);
    assert(std::abs(stand.x-1024.5f)<.3f && std::abs(stand.y-652.91f)<.1f);
    const auto back=phone.logical(133.f/956,33.f/440);
    assert(std::abs(back.x-76)<1 && std::abs(back.y-54)<.1f);
    const Presentation wide(2601,1080), tall(1280,1101);
    assert(wide.x==100 && wide.dw==2400 && tall.y==118 && tall.dh==864);
    assert(std::abs(wide.logical(340.f/2601,81.f/1080).x)<.001f);
    assert(std::abs(tall.logical(.5f,190.f/1101).y)<.001f);
    assert(wide.logical(0,.5f).x<0 && tall.logical(.5f,0).y<0);
    for(auto size : {Presentation(1,100),Presentation(100,1),Presentation(0,0),
                     Presentation(INT_MAX,1),Presentation(1,INT_MAX)}) {
        assert(size.dw>=1 && size.dh>=1 && size.dw<=size.w && size.dh<=size.h);
        const auto a=size.logical(0,0), b=size.logical(1,1);
        assert(std::isfinite(a.x) && std::isfinite(a.y) && std::isfinite(b.x) && std::isfinite(b.y));
        assert(b.x>a.x && b.y>a.y);
    }
}
static void touchTargets(){
    assert(menuPress(touch_menu::anywhere,{400,380}));
    for(const auto &r:touch_menu::targets){
        assert(!menuPress(0,{r.left,r.top}));
        assert(menuPress(r.bit,{r.left,r.top}));
        assert(!menuPress(r.bit,{r.right,r.top}));
        assert(!menuPress(r.bit,{r.left,r.bottom}));
    }
}
static void longSwipe(){
    PointerBatch samples;
    Input in{};
    point(in,samples,{0,50},1);
    const size_t last=2*samples.points.size()+7;
    size_t next=1,segments=0;
    while(next<=last){
        samples.clear();
        while(!samples.full() && next<=last){
            point(in,samples,{float(next),50},next==last?2:0);
            ++next;
        }
        assert(samples.points[0].x==float(segments));
        for(size_t i=1;i<samples.count;++i){
            ++segments;
            assert(samples.points[i].x==float(segments));
        }
        assert(in.released==(next>last));
    }
    assert(segments==last && !in.down);
}
int main(){
    viewport();
    touchTargets();
    longSwipe();
    for(bool moveFirst : {true,false})for(bool liftMoveFirst : {true,false}){
        Fingers f;
        Input in{};
        auto move=[&]{assert(!f.route(in,101,true,false,true,128,580));};
        auto look=[&]{assert(f.route(in,202,true,false,true,900,315));};
        if(moveFirst){move();look();}else{look();move();}
        assert(in.stickHeld && in.stickStartX==128 && f.pointer==202);
        // Crossing the screen never swaps fingers. Ignore an extra touch.
        assert(!f.route(in,303,true,false,true,145,561));
        assert(!f.route(in,303,true,false,true,800,321));
        assert(!f.route(in,101,false,false,true,590,275));
        assert(f.route(in,202,false,false,true,100,611));
        assert(in.stickX==590 && in.stickY==275);
        if(liftMoveFirst){
            assert(!f.route(in,101,false,true,true,590,275));
            assert(!in.stickHeld && f.route(in,202,false,false,true,280,480));
            assert(f.route(in,202,false,true,true,280,480));
        }else{
            assert(f.route(in,202,false,true,true,100,611));
            assert(!f.route(in,101,false,false,true,145,501));
            assert(in.stickHeld && in.stickY==501);
            assert(!f.route(in,101,false,true,true,145,501));
        }
        assert(!f.active());
        look();move();
        in.down=in.pressed=1;
        f.cancel(in);
        assert(!f.active() && !in.stickHeld && !in.down && !in.pressed && !in.released && in.cancel);
        assert(!f.route(in,202,false,true,true,982,311));
        assert(!f.route(in,101,false,true,true,104,455));
        // Menus and the table retain the entire screen for their pointer.
        assert(f.route(in,303,true,false,false,128,580));
        assert(f.route(in,303,false,true,false,128,580));
    }
    Fingers fingers;
    Input input{};
    PointerBatch samples;
    assert(fingers.route(input,1,true,false,false,343,595));
    point(input,samples,{343,595},1);
    point(input,samples,{382,610},0);
    assert(samples.count==2);
    assert(fingers.route(input,2,true,false,false,1024,608,true));
    point(input,samples,{1024,608},1);
    assert(!samples.count && input.pressX==1024 && input.pressY==608);
    assert(!fingers.route(input,1,false,true,false,343,595));
    assert(fingers.pointer==2 && fingers.route(input,2,false,true,false,1024,608));
    point(input,samples,{1024,608},2);
    assert(samples.count==2 && samples.points[0].x==1024 && samples.points[1].x==1024);
    // The replacement is restricted to button presses. A second finger
    // cannot take control of a held shot or cause it to fire.
    assert(fingers.route(input,3,true,false,false,680,305));
    assert(!fingers.route(input,4,true,false,false,1044,565));
    assert(!fingers.route(input,4,false,true,false,1044,565));
    assert(fingers.route(input,3,false,true,false,680,305));
    puts("PASS drawable crop, phone touch coordinates and menu ownership");
    puts("PASS two-finger routing, both press and lift orders, crossing, cancellation and menu");
    puts("PASS generated touch edges and continuous swipe across three input batches");
}

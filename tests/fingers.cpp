#include "../src/fingers.h"
#include <cassert>
#include <cstdio>
#include <initializer_list>

int main(){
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
    puts("PASS two-finger routing, both press and lift orders, crossing, cancellation and menu");
}

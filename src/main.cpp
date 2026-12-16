#include "vk.h"
#include "fingers.h"
#include <vector>
#ifdef SHARDS_TEST
#include "../tests/probe.h"
#endif
#include "abi.h"
#include "sokol_time.h"
#include <SDL.h>
#include <SDL_vulkan.h>
#include <SDL_syswm.h>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <filesystem>
#include <fstream>
#include <cmath>
#include <stdexcept>
#if __APPLE__
#include <TargetConditionals.h>
#endif
#if TARGET_OS_IPHONE
bool attachGameWindow(SDL_Window *);
#endif
extern "C" void account_window(void *);
extern "C" void account_bounds(float,float,float,float);
extern "C" int game_at_door();
extern "C" void net_close();
extern "C" void relay_close();
namespace {
struct Viewport {
    int w=1280,h=720;
    PointerSample logical(float x,float y) const { return vk_presentation().logical(x/w,y/h); }
} view;
void adjust(SDL_Window *win){
    int width,height;
    SDL_GetWindowSize(win,&width,&height);
    if(width<=0 || height<=0)return;
    view.w=width; view.h=height;
}
void point(Input& in,std::vector<PointerSample>& samples,PointerSample p,int state){
    const PointerSample previous{in.x,in.y};
    in.x=p.x;in.y=p.y;
    if(state==1){
        in.down=in.pressed=1;
        in.pressX=in.x;in.pressY=in.y;
    }else if(in.down){
        if(samples.empty())samples.push_back(previous);
        samples.push_back({in.x,in.y});
    }
    if(state==2){in.down=0;in.released=1;}
}
// SDL's relative mode hides and confines the cursor. Always leave it before
// tearing down the window, including when a renderer error unwinds main.
struct MouseLook {
    bool active=false;
    void set(bool enable) {
        if(enable==active)return;
        if(SDL_SetRelativeMouseMode(enable?SDL_TRUE:SDL_FALSE)!=0)
            throw std::runtime_error(SDL_GetError());
        SDL_ShowCursor(enable?SDL_DISABLE:SDL_ENABLE);
        active=enable;
    }
    ~MouseLook(){
        if(active){
            SDL_SetRelativeMouseMode(SDL_FALSE);
            SDL_ShowCursor(SDL_ENABLE);
        }
    }
};
#ifdef SHARDS_TEST
#include "../tests/session.inl"
#endif
}
int main(int argc,char **argv) try {
    setbuf(stdout,nullptr);
    bool silent=false,windowed=false;
    for(int i=1;i<argc;i++){
        if(!strcmp(argv[i],"--window"))windowed=true;
        if(!strcmp(argv[i],"--silent"))silent=true;
    }
#ifdef SHARDS_TEST
    Session session(argc,argv);
    const bool background=!TARGET_OS_IPHONE;
    windowed=background;
    if(background)SDL_SetHint(SDL_HINT_MAC_BACKGROUND_APP,"1");
#else
    constexpr bool background=false;
#endif
#ifdef KOSMIC
    auto base=SDL_GetBasePath();
    if(!base)throw std::runtime_error(SDL_GetError());
    std::string file=std::string(base)+"libkosmickrisp_icd.json";
    SDL_free(base);
    setenv("VK_DRIVER_FILES",file.c_str(),1);
    printf("Vulkan ICD pinned: KosmicKrisp\n");
#else
    puts("Vulkan ICD: MoltenVK");
#endif
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR,"2");
    SDL_SetHint(SDL_HINT_ORIENTATIONS,"LandscapeLeft LandscapeRight");
    // Only the embedded account editors own the soft keyboard.
    SDL_SetHint(SDL_HINT_ENABLE_SCREEN_KEYBOARD,"0");
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS,"0");
    SDL_SetHint(SDL_HINT_MOUSE_TOUCH_EVENTS,"0");
    if(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_EVENTS)||SDL_Vulkan_LoadLibrary(nullptr))
        throw std::runtime_error(SDL_GetError());
    // SDL2 enables the Cocoa field editor on video init. Movement uses
    // physical scancodes and must never start an IME composition.
    SDL_StopTextInput();
    Uint32 flags=SDL_WINDOW_VULKAN|SDL_WINDOW_ALLOW_HIGHDPI|((background||TARGET_OS_IPHONE)?SDL_WINDOW_HIDDEN:SDL_WINDOW_SHOWN);
    if(!windowed)flags|=SDL_WINDOW_FULLSCREEN_DESKTOP;
    SDL_Window *win=SDL_CreateWindow("Shards & Silver",SDL_WINDOWPOS_CENTERED_DISPLAY(0),SDL_WINDOWPOS_CENTERED_DISPLAY(0),1280,720,flags);
    if(!win)throw std::runtime_error(SDL_GetError());
#if TARGET_OS_IPHONE
    if(!attachGameWindow(win))throw std::runtime_error(SDL_GetError());
#endif
    vk_start(win);
#if TARGET_OS_IPHONE
    // SDL replaces its initial view when creating the Vulkan surface.
    SDL_ShowWindow(win);
#endif
    SDL_SysWMinfo info{};
    SDL_VERSION(&info.version);
    if(!SDL_GetWindowWMInfo(win,&info))throw std::runtime_error(SDL_GetError());
#if TARGET_OS_IPHONE
    account_window(info.info.uikit.window);
#else
    account_window(info.info.cocoa.window);
#endif
    adjust(win);
    printf("window=%dx%d fullscreen=%d\n",view.w,view.h,!windowed);
    physics_init();
    stm_setup();
    Input input{};
    std::vector<PointerSample> samples;
#ifdef SHARDS_TEST
    ObservedFrame frame{};
#else
    Frame frame{};
#endif
    input.touch=TARGET_OS_IPHONE;
#ifdef SHARDS_TEST
    session.start();
    input.touch=session.touch;
    if(session.replay){vk_test_recovery();enable_replay();}
    const bool offline=session.film;
    silent=true;
#else
    constexpr bool offline=false;
#endif
    if(!offline){
        if(silent)sound_mute(1);
        sound_init();
    }
    uint64_t last=stm_now();
    bool quit=false,hidden=false;
    Fingers fingers;
    SDL_Event e;
    bool deferredPress=false;
    MouseLook look;
    auto releaseInput=[&]{
        look.set(false);
        fingers.cancel(input);
        input.keys=0;
        input.lookX=input.lookY=input.wheel=0;
        samples.clear();
    };
    while(!quit && !frame.quit) {
        input.pressed=input.released=input.keys=0;
        input.lookX=input.lookY=input.wheel=0;
        samples.clear();
#ifdef SHARDS_TEST
        if(session.before(frame))break;
#endif
        const bool entry=game_at_door()!=0;
        bool snap=false;
        while(deferredPress||SDL_PollEvent(&e)){
            // Finish the current release with its own press coordinates first.
            deferredPress=input.released&&(e.type==SDL_FINGERDOWN||
                (e.type==SDL_MOUSEBUTTONDOWN&&e.button.button==SDL_BUTTON_LEFT));
            if(deferredPress)break;
            switch(e.type){
                case SDL_QUIT:case SDL_APP_TERMINATING:quit=true;break;
                case SDL_APP_WILLENTERBACKGROUND:hidden=true;releaseInput();break;
                case SDL_APP_DIDENTERFOREGROUND:hidden=false;break;
                case SDL_WINDOWEVENT:
                    if(e.window.event==SDL_WINDOWEVENT_SIZE_CHANGED || e.window.event==SDL_WINDOWEVENT_DISPLAY_CHANGED)adjust(win);
                    if(e.window.event==SDL_WINDOWEVENT_MINIMIZED)hidden=true;
                    if(e.window.event==SDL_WINDOWEVENT_RESTORED)hidden=false;
                    if(e.window.event==SDL_WINDOWEVENT_FOCUS_LOST || e.window.event==SDL_WINDOWEVENT_HIDDEN || hidden)
                        releaseInput();
                    break;
                case SDL_KEYDOWN:
                    if(entry||e.key.repeat)break;
                    switch(e.key.keysym.sym){
                        case SDLK_ESCAPE:input.keys|=1;break;
                        case SDLK_RETURN:case SDLK_SPACE:input.keys|=2;break;
                        case SDLK_e:input.keys|=16;break;
                        case SDLK_m:input.keys|=4;break;
                        case SDLK_h:case SDLK_SLASH:input.keys|=8;break;
                        case SDLK_F12:snap=true;break;
#if !TARGET_OS_IPHONE
                        case SDLK_q:quit=true;break;
                        case SDLK_f:case SDLK_F11:
                            releaseInput();
                            windowed=!windowed;
                            if(SDL_SetWindowFullscreen(win,windowed?0:SDL_WINDOW_FULLSCREEN_DESKTOP)!=0)throw std::runtime_error(SDL_GetError());
                            adjust(win);
                            break;
#endif
                    }break;
                case SDL_MOUSEWHEEL:
                    input.wheel+=e.wheel.preciseY*(e.wheel.direction==SDL_MOUSEWHEEL_FLIPPED?-1.f:1.f);
                    break;
                case SDL_MOUSEMOTION:
#ifdef SHARDS_TEST
                    if(e.motion.which!=replayMouse)break;
#endif
                    if(e.motion.which==SDL_TOUCH_MOUSEID||fingers.active())break;
                    if(look.active){
                        input.lookX+=e.motion.xrel;
                        input.lookY+=e.motion.yrel;
                    }else if(!input.released)point(input,samples,view.logical(e.motion.x,e.motion.y),0);
                    break;
                case SDL_MOUSEBUTTONDOWN:case SDL_MOUSEBUTTONUP:
#ifdef SHARDS_TEST
                    if(e.button.which!=replayMouse)break;
#endif
                    if(look.active||e.button.which==SDL_TOUCH_MOUSEID||fingers.active())break;
                    if(e.button.button==SDL_BUTTON_RIGHT&&e.type==SDL_MOUSEBUTTONDOWN)input.cancel=1;
                    if(e.button.button==SDL_BUTTON_LEFT)point(input,samples,view.logical(e.button.x,e.button.y),e.type==SDL_MOUSEBUTTONDOWN?1:2);
                    break;
                case SDL_FINGERDOWN:case SDL_FINGERMOTION:case SDL_FINGERUP: {
                    const auto &f=e.tfinger;
                    const auto p=vk_presentation().logical(f.x,f.y);
                    const bool begin=e.type==SDL_FINGERDOWN,end=e.type==SDL_FINGERUP;
                    const bool menu=begin && fingers.pointer!=-1 && game_menu_press(p.x,p.y);
                    if(fingers.route(input,f.fingerId,begin,end,frame.walkTouch,p.x,p.y,menu))
                        point(input,samples,p,begin?1:end?2:0);
                    break;
                }
            }
        }
        if(quit)break;
        if(hidden){SDL_Delay(70);continue;}
        const auto* keys=SDL_GetKeyboardState(nullptr);
        const auto flagsNow=SDL_GetWindowFlags(win);
        const bool focused=(flagsNow&SDL_WINDOW_INPUT_FOCUS)&&!(flagsNow&(SDL_WINDOW_MINIMIZED|SDL_WINDOW_HIDDEN));
        input.turn=input.lift=0;
        if(focused && !entry){
            input.keys|=keys[SDL_SCANCODE_W]<<6|keys[SDL_SCANCODE_A]<<7|keys[SDL_SCANCODE_S]<<8|keys[SDL_SCANCODE_D]<<9;
            input.turn=keys[SDL_SCANCODE_RIGHT]-keys[SDL_SCANCODE_LEFT];
            input.lift=keys[SDL_SCANCODE_UP]-keys[SDL_SCANCODE_DOWN];
        }
        input.dt=std::min(.067f,float(stm_sec(stm_laptime(&last))));
#ifdef SHARDS_TEST
        if(session.replay){
            if(SDL_IsTextInputActive() || SDL_EventState(SDL_TEXTEDITING,SDL_QUERY)==SDL_ENABLE)
                throw std::runtime_error("Gameplay started text composition");
            input.dt=1.f/session.fps;
            input.touch=syntheticTouch;
        }
#endif
        frame.vertices=vk_begin();
        if(!frame.vertices){
            releaseInput();
            SDL_Delay(16);
            continue;
        }
        input.samples=samples.data();
        input.sampleCount=samples.size();
        if(entry){
            const auto &viewport=vk_presentation();
            const auto start=viewport.logical(0,0), end=viewport.logical(1,1);
            account_bounds(start.x,start.y,end.x,end.y);
        }
        game_update(&input,&frame);
        if(entry && !game_at_door()){
            SDL_StopTextInput();
            releaseInput();
        }
        if(frame.failure)throw std::runtime_error(frame.failure);
        if(!frame.walkTouch)fingers.releaseStick(input);
        const bool showMenu=look.active && !frame.mouseLook && focused && !frame.quit;
        look.set(!background && focused && frame.mouseLook);
        if(showMenu)SDL_WarpMouseInWindow(win,view.w/2,view.h/2);
        input.cancel=0;
#ifdef SHARDS_TEST
        observe(&frame,&frame.camera);
        session.present(frame,input);
#else
        std::string path;
        if(snap){
            if(auto dir=SDL_GetPrefPath("Ember","Shards")){
                path=std::string(dir)+"snapshot.ppm";SDL_free(dir);
            }
        }
        vk_frame(frame,path.empty()?nullptr:path.c_str());
#endif
    }
    if(look.active){
        look.set(false);
        SDL_PumpEvents(); // Cocoa updates its cursor rectangles on the next pump.
    }
    relay_close();net_close();if(!offline)sound_close();physics_close();vk_stop();SDL_DestroyWindow(win);SDL_Quit();
    return 0;
} catch(const std::exception &error) {
    fprintf(stderr,"Shards & Silver: %s\n",error.what());
    SDL_Quit();
    return EXIT_FAILURE;
}

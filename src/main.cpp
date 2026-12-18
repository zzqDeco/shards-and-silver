#include "vk.h"
#include "fingers.h"
#ifdef SHARDS_TEST
#include "../tests/probe.h"
#include "probe_abi.h"
#include <sys/resource.h>
#endif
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
#include <functional>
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
extern "C" const char *game_background(float dt);
void platform_frame(const std::function<void()> &step);
extern "C" void net_close();
extern "C" void relay_close();
namespace {
struct Viewport {
    int w=view_size::width,h=view_size::height;
    PointerSample logical(float x,float y) const { return vk_presentation().logical(x/w,y/h); }
} view;
void adjust(SDL_Window *win){
    int width,height;
    SDL_GetWindowSize(win,&width,&height);
    if(width<=0 || height<=0)return;
    view.w=width; view.h=height;
}
// Construct before MouseLook so that the cursor is restored first. Stop
// CoreAudio before the static mixer can be destroyed, even on exceptions.
struct Runtime {
    SDL_Window *window=nullptr;
    bool renderer=false,physics=false,audio=false;
    ~Runtime() {
        if(audio)sound_close();
        relay_close();
        net_close();
        if(physics)physics_close();
        if(renderer){
            // Waiting for a lost device can fail during exception unwinding.
            try { vk_stop(); }
            catch(const std::exception &e) { fprintf(stderr,"Vulkan shutdown: %s\n",e.what()); }
        }
        if(window)SDL_DestroyWindow(window);
        SDL_Quit();
    }
};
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
    Runtime runtime;
    if(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_EVENTS)||SDL_Vulkan_LoadLibrary(nullptr))
        throw std::runtime_error(SDL_GetError());
    // SDL2 enables the Cocoa field editor on video init. Movement uses
    // physical scancodes and must never start an IME composition.
    SDL_StopTextInput();
    Uint32 flags=SDL_WINDOW_VULKAN|SDL_WINDOW_ALLOW_HIGHDPI|((background||TARGET_OS_IPHONE)?SDL_WINDOW_HIDDEN:SDL_WINDOW_SHOWN);
    if(!windowed)flags|=SDL_WINDOW_FULLSCREEN_DESKTOP;
    SDL_Window *win=SDL_CreateWindow("Shards & Silver",SDL_WINDOWPOS_CENTERED_DISPLAY(0),SDL_WINDOWPOS_CENTERED_DISPLAY(0),view_size::width,view_size::height,flags);
    if(!win)throw std::runtime_error(SDL_GetError());
    runtime.window=win;
#if TARGET_OS_IPHONE
    if(!attachGameWindow(win))throw std::runtime_error(SDL_GetError());
#endif
    vk_start(win);
    runtime.renderer=true;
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
    runtime.physics=true;
    stm_setup();
    Input input{};
    PointerBatch samples;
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
    const bool offline=session.film || session.profile.enabled;
    silent=true;
#else
    constexpr bool offline=false;
#endif
    if(!offline){
        if(silent)sound_mute(1);
        sound_init();
        runtime.audio=true;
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
        deferredPress=false;
        input.keys=0;
        input.lookX=input.lookY=input.wheel=0;
        input.samples=nullptr;
        input.sampleCount=0;
        samples.clear();
    };
    auto skipFrame=[&](Uint32 delay){
        releaseInput();
        if(const char *failure=game_background(input.dt))throw std::runtime_error(failure);
        SDL_Delay(delay);
    };
    const std::function<void()> step=[&]{
        input.pressed=input.released=input.keys=0;
        input.lookX=input.lookY=input.wheel=0;
        samples.clear();
#ifdef SHARDS_TEST
        if(session.before(frame)){
            if(session.profile.enabled)session.profile.finish(session.dir);
            quit=true;
            return;
        }
        if(session.replay)input.touch=syntheticTouch;
#endif
        const bool entry=game_at_door()!=0;
        bool snap=false;
        while(!samples.full() && (deferredPress||SDL_PollEvent(&e))){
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
                    const bool menu=begin && fingers.pointer!=-1 && (entry||menuPress(frame.menuMask,p));
                    const bool walking=begin && input.touch && frame.walkTouch;
                    if(fingers.route(input,f.fingerId,begin,end,walking,p.x,p.y,menu))
                        point(input,samples,p,begin?1:end?2:0);
                    break;
                }
            }
        }
        if(quit)return;
        input.dt=std::min(.067f,float(stm_sec(stm_laptime(&last))));
        const auto flagsNow=SDL_GetWindowFlags(win);
        const bool obscured=flagsNow&(SDL_WINDOW_MINIMIZED|SDL_WINDOW_HIDDEN);
        if(hidden || (obscured && !background))return skipFrame(50);
        const auto* keys=SDL_GetKeyboardState(nullptr);
        const bool focused=(flagsNow&SDL_WINDOW_INPUT_FOCUS)&&!obscured;
        input.turn=input.lift=0;
        if(focused && !entry){
            input.keys|=keys[SDL_SCANCODE_W]<<6|keys[SDL_SCANCODE_A]<<7|keys[SDL_SCANCODE_S]<<8|keys[SDL_SCANCODE_D]<<9;
            input.turn=keys[SDL_SCANCODE_RIGHT]-keys[SDL_SCANCODE_LEFT];
            input.lift=keys[SDL_SCANCODE_UP]-keys[SDL_SCANCODE_DOWN];
        }
#ifdef SHARDS_TEST
        if(session.replay){
            if(SDL_IsTextInputActive() || SDL_EventState(SDL_TEXTEDITING,SDL_QUERY)==SDL_ENABLE)
                throw std::runtime_error("Gameplay started text composition");
            input.dt=1.f/session.fps;
        }
        if(session.profile.enabled)session.profile.begin=stm_now();
#endif
        frame.vertices=vk_begin();
        if(!frame.vertices)return skipFrame(16);
#ifdef SHARDS_TEST
        if(session.profile.enabled)session.profile.acquired=stm_now();
#endif
        const auto &viewport=vk_presentation();
        input.viewWidth=viewport.cropW;
        input.viewHeight=viewport.cropH;
        input.samples=samples.points.data();
        input.sampleCount=samples.count;
        if(entry){
            const auto start=viewport.logical(0,0), end=viewport.logical(1,1);
            account_bounds(start.x,start.y,end.x,end.y);
        }
#ifdef SHARDS_TEST
        if(session.profile.enabled)session.profile.update=stm_now();
#endif
        game_update(&input,&frame);
#ifdef SHARDS_TEST
        if(session.profile.enabled)session.profile.updated=stm_now();
#endif
        if(entry!=(game_at_door()!=0)){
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
    };
    while(!quit && !frame.quit)platform_frame(step);
    if(look.active){
        look.set(false);
        SDL_PumpEvents(); // Cocoa updates its cursor rectangles on the next pump.
    }
    return 0;
} catch(const std::exception &error) {
    fprintf(stderr,"Shards & Silver: %s\n",error.what());
    return EXIT_FAILURE;
}

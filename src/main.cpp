#include "vk.h"
#include "sokol_time.h"
#include <SDL.h>
#include <SDL_vulkan.h>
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
extern "C" void net_test_loopback();
extern "C" void net_close();
namespace {
int lanTest=0;
bool reverse=false,film=false,second=false,tour=false,asTouch=false,windowed=false,switchTest=false;
int w,h;
float scale,left,top;
void adjust(SDL_Window *win){
    SDL_GetWindowSize(win,&w,&h);
    scale=std::min(w/1280.f,h/720.f);
    left=(w-1280*scale)/2;top=(h-720*scale)/2;
}
void point(Input& in,float x,float y,int state){
    const float previousX=in.x,previousY=in.y;
    in.x=(x-left)/scale;in.y=(y-top)/scale;
    if(state==1){
        in.down=in.pressed=1;
        in.pressX=in.x;in.pressY=in.y;
        in.cancelHit=0;in.maxTravel2=0;
    }else if(in.down){
        // SDL may deliver a complete excursion and return between two draws.
        const float dx=in.x-in.pressX,dy=in.y-in.pressY;
        in.maxTravel2=std::max(in.maxTravel2,dx*dx+dy*dy);
        in.cancelHit|=cancel_hit(in.pressX,previousX,previousY,in.x,in.y);
    }
    if(state==2){in.down=0;in.released=1;}
}
#include "tour.inl"
struct Recording {
    std::string dir;
    std::ofstream timeline,audio;
    int count=0;
    explicit Recording(const std::string& root){
        if(!film)return;
        dir=root+"sequence/";
        std::filesystem::create_directories(dir);
        timeline.exceptions(std::ios::badbit|std::ios::failbit);
        audio.exceptions(std::ios::badbit|std::ios::failbit);
        timeline.open(dir+"timeline.csv");
        audio.open(dir+"mix.f32",std::ios::binary);
        timeline<<"frame,seconds,state,player,shots,press,release,power,top,impact,eyeX,eyeY,eyeZ,crestX,crestY,vertices\n";
    }
    void capture(const Frame& frame,const Input& in,const std::string& still){
        float samples[800]; // 48 kHz, 60 frames/s
        sound_offline(samples,800);
        audio.write(reinterpret_cast<const char*>(samples),sizeof(samples));
        timeline<<count<<','<<count/60.f<<','<<frame.state<<','<<frame.player<<','<<frame.shots<<','
            <<in.pressed<<','<<in.released<<','<<frame.power<<','<<frame.topView<<','<<frame.contact
            <<','<<frame.eyeX<<','<<frame.eyeY<<','<<frame.eyeZ<<','<<frame.pawnX<<','<<frame.pawnY<<','<<frame.count<<'\n';
        char name[32];
        snprintf(name,sizeof(name),"%05d.ppm",count++);
        const auto path=dir+name;
        vk_frame(frame,path.c_str());
        if(!still.empty())std::filesystem::copy_file(path,still,std::filesystem::copy_options::overwrite_existing);
    }
};
}
int main(int argc,char **argv) {
    setbuf(stdout,nullptr);
    bool silent=false;
    for(int i=1;i<argc;i++){
        if(!strcmp(argv[i],"--lan-host-test"))lanTest=1;
        if(!strcmp(argv[i],"--lan-guest-test"))lanTest=2;
        if(!strcmp(argv[i],"--tour"))tour=true;
        if(!strcmp(argv[i],"--reverse"))reverse=tour=true;
        if(!strcmp(argv[i],"--film"))film=tour=true;
        if(!strcmp(argv[i],"--second"))second=true;
        if(!strcmp(argv[i],"--touch"))asTouch=true;
        if(!strcmp(argv[i],"--switch-test"))switchTest=tour=true;
        if(!strcmp(argv[i],"--window"))windowed=true;
        if(!strcmp(argv[i],"--silent"))silent=true;
    }
    if(lanTest){tour=true;net_test_loopback();}
#ifdef KOSMIC
    auto base=SDL_GetBasePath();
    if(!base)return 3;
    std::string file=std::string(base)+"libkosmickrisp_icd.json";
    SDL_free(base);
    setenv("VK_DRIVER_FILES",file.c_str(),1);
    printf("Vulkan ICD pinned: KosmicKrisp\n");
#else
    puts("Vulkan ICD: MoltenVK");
#endif
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR,"2");
    SDL_SetHint(SDL_HINT_ORIENTATIONS,"LandscapeLeft LandscapeRight");
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS,"0");
    SDL_SetHint(SDL_HINT_MOUSE_TOUCH_EVENTS,"0");
    const bool background=tour&&windowed&&!switchTest;
    if(background)SDL_SetHint(SDL_HINT_MAC_BACKGROUND_APP,"1");
    if(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_EVENTS)||SDL_Vulkan_LoadLibrary(nullptr)) {
        fprintf(stderr,"SDL Vulkan error: %s\n",SDL_GetError());return 2;
    }
    Uint32 flags=SDL_WINDOW_VULKAN|SDL_WINDOW_ALLOW_HIGHDPI|(background?SDL_WINDOW_HIDDEN:SDL_WINDOW_SHOWN);
    if(!windowed)flags|=SDL_WINDOW_FULLSCREEN_DESKTOP;
    SDL_Window *win=SDL_CreateWindow("Shards & Silver",SDL_WINDOWPOS_CENTERED_DISPLAY(0),SDL_WINDOWPOS_CENTERED_DISPLAY(0),1280,720,flags);
    if(!win){fprintf(stderr,"window: %s\n",SDL_GetError());return 3;}
    adjust(win);
    printf("window=%dx%d fullscreen=%d touch-tour=%d\n",w,h,!!(flags&SDL_WINDOW_FULLSCREEN_DESKTOP),asTouch);
    vk_start(win);physics_init();
    stm_setup();
    if(!film){
        if(silent||tour)sound_mute(1);
        sound_init();
    }
    uint64_t last=stm_now();
    bool quit=false,hidden=false;
    Input input{};Frame frame{};Tour runner;
    input.touch=TARGET_OS_IPHONE || asTouch;
    Recording recording(runner.dir);
    SDL_FingerID finger=-1;
    SDL_Event e;
    bool deferredPress=false;
    int old=-1;
    while(!quit && !frame.quit) {
        input.pressed=input.released=input.keys=0;
        input.wheel=0;
        if(runner.step(frame)){
            if(reverse){printf("reverse complete frames=%d\n",runner.frames);break;}
            if(lanTest){printf("LAN tour complete frames=%d\n",runner.frames);break;}
            printf("tour complete frames=%d replay=1 returned=1\n",runner.frames);
#if TARGET_OS_IPHONE
            auto result=fopen((runner.dir+"verified.txt").c_str(),"w");
            if(result){fprintf(result,"Vulkan frames=%d complete=1 replay=1 returned=1 touch-events=%d\n",runner.frames-1,asTouch);fclose(result);}
            tour=false;
#else
            break;
#endif
        }
        bool snap=false;
        while(deferredPress||SDL_PollEvent(&e)){
            // Finish the current release with its own press coordinates first.
            deferredPress=input.released&&(e.type==SDL_FINGERDOWN||
                (e.type==SDL_MOUSEBUTTONDOWN&&e.button.button==SDL_BUTTON_LEFT));
            if(deferredPress)break;
            switch(e.type){
                case SDL_QUIT:case SDL_APP_TERMINATING:quit=true;break;
                case SDL_APP_WILLENTERBACKGROUND:hidden=true;input.cancel=1;input.down=0;finger=-1;break;
                case SDL_APP_DIDENTERFOREGROUND:hidden=false;break;
                case SDL_WINDOWEVENT:
                    if(e.window.event==SDL_WINDOWEVENT_SIZE_CHANGED || e.window.event==SDL_WINDOWEVENT_DISPLAY_CHANGED)adjust(win);
                    if(e.window.event==SDL_WINDOWEVENT_MINIMIZED)hidden=true;
                    if(e.window.event==SDL_WINDOWEVENT_RESTORED)hidden=false;
                    if(e.window.event==SDL_WINDOWEVENT_FOCUS_LOST){
                        input.cancel=1;input.down=0;finger=-1;
                    }
                    break;
                case SDL_KEYDOWN:
                    if(e.key.repeat)break;
                    switch(e.key.keysym.sym){
                        case SDLK_ESCAPE:input.keys|=1;break;
                        case SDLK_RETURN:case SDLK_SPACE:input.keys|=2;break;
                        case SDLK_v:case SDLK_TAB:input.keys|=32;break;
                        case SDLK_m:input.keys|=4;break;
                        case SDLK_h:case SDLK_SLASH:input.keys|=8;break;
                        case SDLK_F12:snap=true;break;
#if !TARGET_OS_IPHONE
                        case SDLK_q:quit=true;break;
                        case SDLK_f:case SDLK_F11:
                            windowed=!windowed;
                            if(SDL_SetWindowFullscreen(win,windowed?0:SDL_WINDOW_FULLSCREEN_DESKTOP)!=0)throw std::runtime_error(SDL_GetError());
                            adjust(win);
                            if(switchTest)printf("after switch window=%dx%d fullscreen=%d\n",w,h,!!(SDL_GetWindowFlags(win)&SDL_WINDOW_FULLSCREEN_DESKTOP));
                            input.cancel=1;
                            break;
#endif
                    }break;
                case SDL_MOUSEWHEEL:
                    input.wheel+=e.wheel.preciseY*(e.wheel.direction==SDL_MOUSEWHEEL_FLIPPED?-1.f:1.f);
                    break;
                case SDL_MOUSEMOTION:
                    if(tour&&e.motion.which!=replayMouse)break;
                    if(e.motion.which!=SDL_TOUCH_MOUSEID&&finger==-1&&!input.released)point(input,e.motion.x,e.motion.y,0);
                    break;
                case SDL_MOUSEBUTTONDOWN:case SDL_MOUSEBUTTONUP:
                    if(tour&&e.button.which!=replayMouse)break;
                    if(e.button.which==SDL_TOUCH_MOUSEID||finger!=-1)break;
                    if(e.button.button==SDL_BUTTON_RIGHT&&e.type==SDL_MOUSEBUTTONDOWN)input.cancel=1;
                    if(e.button.button==SDL_BUTTON_LEFT)point(input,e.button.x,e.button.y,e.type==SDL_MOUSEBUTTONDOWN?1:2);
                    break;
                case SDL_FINGERDOWN:case SDL_FINGERMOTION:case SDL_FINGERUP:
                    if(e.type==SDL_FINGERDOWN && finger==-1)finger=e.tfinger.fingerId;
                    if(finger!=e.tfinger.fingerId)break;
                    point(input,e.tfinger.x*w,e.tfinger.y*h,e.type==SDL_FINGERDOWN?1:e.type==SDL_FINGERUP?2:0);
                    if(e.type==SDL_FINGERUP)finger=-1;
                    break;
            }
        }
        if(quit)break;
        if(hidden){SDL_Delay(70);continue;}
        const auto* keys=SDL_GetKeyboardState(nullptr);
        if(second&&frame.state==0)input.keys|=64;
        input.turn=keys[SDL_SCANCODE_RIGHT]-keys[SDL_SCANCODE_LEFT];
        input.lift=keys[SDL_SCANCODE_UP]-keys[SDL_SCANCODE_DOWN];
        input.tour=tour;
        input.dt=tour?1.f/runner.fps:std::min(.067f,float(stm_sec(stm_laptime(&last))));
        frame.vertices=vk_begin();
        game_update(&input,&frame);
        input.cancel=0;
        if(tour&&old!=frame.state){
            printf("scene=%d round=%d player=%d shots=%d\n",frame.state,frame.round+1,frame.player,frame.shots);old=frame.state;
        }
        std::string path=runner.capture(frame);
        if(snap){
            if(auto dir=SDL_GetPrefPath("Ember","Shards")){
                path=std::string(dir)+"snapshot.ppm";SDL_free(dir);
            }
        }
        if(film){
            recording.capture(frame,input,path);
            if((reverse && frame.player!=0 && runner.previous==4 && runner.age>runner.at(1.92f)) ||
               (frame.state==6 && runner.previous==6 && runner.age>runner.at(2.4f))){
                printf("recorded %d frames @60Hz\n",recording.count);
                break;
            }
        }else vk_frame(frame,path.empty()?nullptr:path.c_str());
    }
    net_close();if(!film)sound_close();physics_close();vk_stop();SDL_DestroyWindow(win);SDL_Quit();
    return 0;
}

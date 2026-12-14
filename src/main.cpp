#include "vk.h"
#include "sokol_time.h"
#include <SDL.h>
#include <SDL_vulkan.h>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <cmath>
#include <stdexcept>
#if __APPLE__
#include <TargetConditionals.h>
#endif
extern "C" void net_test_loopback();
extern "C" void net_close();
namespace {
int lanTest=0;
bool tour=false,asTouch=false,windowed=false,switchTest=false;
int w,h;
float scale,left,top;
void adjust(SDL_Window *win){
    SDL_GetWindowSize(win,&w,&h);
    scale=std::min(w/1280.f,h/720.f);
    left=(w-1280*scale)/2;top=(h-720*scale)/2;
}
void point(Input& in,float x,float y,int state){
    in.x=(x-left)/scale;in.y=(y-top)/scale;
    if(state==1){in.down=1;in.pressed=1;in.pressX=in.x;in.pressY=in.y;}
    if(state==2){in.down=0;in.released=1;}
}
void push(float x,float y,int state){
    SDL_Event e{};
    if(asTouch){
        e.type=state==1?SDL_FINGERDOWN:state==2?SDL_FINGERUP:SDL_FINGERMOTION;
        e.tfinger.x=(left+x*scale)/w;e.tfinger.y=(top+y*scale)/h;
        e.tfinger.fingerId=17;e.tfinger.touchId=9;
    }else{
        e.type=state==1?SDL_MOUSEBUTTONDOWN:state==2?SDL_MOUSEBUTTONUP:SDL_MOUSEMOTION;
        if(state==0){e.motion.x=int(left+x*scale);e.motion.y=int(top+y*scale);}
        else {e.button.x=int(left+x*scale);e.button.y=int(top+y*scale);e.button.button=SDL_BUTTON_LEFT;}
    }
    SDL_PushEvent(&e);
}
void click(float x,float y){push(x,y,1);push(x,y,2);}
struct Tour {
    int age=0,previous=-1,frames=0,joined=0;
    bool replay=false,returning=false;
    std::string dir;
    Tour(){
        if(!tour)return;
#if TARGET_OS_IPHONE
        auto path=SDL_GetPrefPath("Ember","Shards");
        dir=path;SDL_free(path);
#else
        dir="captures/";
#endif
    }
    bool step(const Frame &f){
        if(!tour)return false;
        if(++frames>4000)throw std::runtime_error("Tour stalled");
        if(previous!=f.state){age=0;previous=f.state;}
        age++;
        if(switchTest && (frames==3||frames==93)){
            SDL_Event key{};key.type=SDL_KEYDOWN;key.key.keysym.sym=SDLK_f;SDL_PushEvent(&key);
        }
        switch(f.state){
            case 0: if(returning)return true;
                    if(age==10)click(346,488); break;
            case 1:
                if(lanTest && f.capture==6)throw std::runtime_error("LAN tour failed");
                if(lanTest==1){
                    if(age==4)click(461,606);
                    if(f.capture==4 && ++joined==6)click(882,391);
                }else if(lanTest==2){
                    if(age==4)click(819,606);
                    if(age>=7&&age<17){
                        const int sequence[]={10,10,0,0,1,2,3,4,5,11};
                        int i=sequence[age-7];
                        click(476+(i%3)*164,320+(i/3)*74);
                    }
                }else if(age==16)click(882,391);
                break;
            case 2: break;
            case 3: if(replay && age==6){click(76,54);returning=true;}break;
            case 4: if(f.player==(lanTest==2?1:0)){
                        if(age==3)push(660,370,1);
                        if(age>=4&&age<13)push(660+(f.shots%4-1)*5*(age-3),370+11*(age-3),0);
                        if(age==13)push(660+(f.shots%4-1)*43,478,2);
                    }break;
            case 6: if(age==21)click(640,541);break;
            case 7: if(lanTest!=0 && age==11)return true; if(age==17){click(640,520);replay=true;}break;
        }
        return false;
    }
    std::string capture(const Frame &f){
        if(!tour||previous!=f.state)return "";
        if(lanTest){
            if(f.state==7 && age==5)return dir+(lanTest==1?"lan-host.ppm":"lan-guest.ppm");
            return "";
        }
        const char *name=nullptr;
        if(f.state==0&&age==5)name="01-tavern";
        if(f.state==1&&age==14)name="02-tables";
        if(f.state==2&&age==37)name="03-seat";
        if(f.state==3&&age==49)name="04-knights";
        if(f.state==4&&f.shots==0&&age==1)name="05-table";
        if(f.state==4&&f.shots==0&&age==11)name="06-aim";
        if(f.state==5&&f.shots==1&&age==6)name="07-shot";
        if(f.state==6&&f.round==0&&age==18)name="08-round";
        if(f.state==7&&age==12)name="09-finish";
        if(f.state==3&&replay&&age==3)name="10-replay";
        return name?dir+name+".ppm":"";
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
    if(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_EVENTS)||SDL_Vulkan_LoadLibrary(nullptr)) {
        fprintf(stderr,"SDL Vulkan error: %s\n",SDL_GetError());return 2;
    }
    Uint32 flags=SDL_WINDOW_VULKAN|SDL_WINDOW_SHOWN|SDL_WINDOW_ALLOW_HIGHDPI;
    if(!windowed)flags|=SDL_WINDOW_FULLSCREEN_DESKTOP;
    SDL_Window *win=SDL_CreateWindow("Shards & Silver",SDL_WINDOWPOS_CENTERED_DISPLAY(0),SDL_WINDOWPOS_CENTERED_DISPLAY(0),1280,720,flags);
    if(!win){fprintf(stderr,"window: %s\n",SDL_GetError());return 3;}
    adjust(win);
    printf("window=%dx%d fullscreen=%d touch-tour=%d\n",w,h,!!(flags&SDL_WINDOW_FULLSCREEN_DESKTOP),asTouch);
    vk_start(win);physics_init();
    stm_setup();
    if(silent||tour)sound_mute(1);
    sound_init();
    uint64_t last=stm_now();
    bool quit=false,hidden=false;
    Input input{};Frame frame{};Tour runner;
    SDL_FingerID finger=-1;
    int old=-1;
    while(!quit && !frame.quit) {
        input.pressed=input.released=input.cancel=input.keys=0;
        if(runner.step(frame)){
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
        SDL_Event e;
        bool snap=false;
        while(SDL_PollEvent(&e)){
            switch(e.type){
                case SDL_QUIT:case SDL_APP_TERMINATING:quit=true;break;
                case SDL_APP_WILLENTERBACKGROUND:hidden=true;break;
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
                        case SDLK_RETURN:case SDLK_SPACE:case SDLK_1:input.keys|=2;break;
                        case SDLK_2:input.keys|=16;break;
                        case SDLK_m:input.keys|=4;break;
                        case SDLK_h:case SDLK_SLASH:input.keys|=8;break;
                        case SDLK_F12:snap=true;break;
#if !TARGET_OS_IPHONE
                        case SDLK_q:quit=true;break;
                        case SDLK_f:case SDLK_F11:
                            windowed=!windowed;
                            SDL_SetWindowFullscreen(win,windowed?0:SDL_WINDOW_FULLSCREEN_DESKTOP);adjust(win);break;
#endif
                    }break;
                case SDL_MOUSEMOTION:
                    if(e.motion.which!=SDL_TOUCH_MOUSEID&&finger==-1&&!input.released)point(input,e.motion.x,e.motion.y,0);
                    break;
                case SDL_MOUSEBUTTONDOWN:case SDL_MOUSEBUTTONUP:
                    if(e.button.which==SDL_TOUCH_MOUSEID||finger!=-1)break;
                    if(e.button.button==SDL_BUTTON_RIGHT)input.cancel=1;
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
        input.dt=tour?1.f/15:std::min(.067f,float(stm_sec(stm_laptime(&last))));
        frame.vertices=vk_begin();
        game_update(&input,&frame);
        if(old!=frame.state){
            printf("scene=%d round=%d player=%d shots=%d\n",frame.state,frame.round+1,frame.player,frame.shots);old=frame.state;
        }
        std::string path=runner.capture(frame);
        if(snap){
            if(auto dir=SDL_GetPrefPath("Ember","Shards")){
                path=std::string(dir)+"snapshot.ppm";SDL_free(dir);
            }
        }
        vk_frame(frame,path.empty()?nullptr:path.c_str());
    }
    net_close();sound_close();physics_close();vk_stop();SDL_DestroyWindow(win);SDL_Quit();
    return 0;
}

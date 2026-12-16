// Replay through the same SDL event queue as a real finger or mouse. The only
// positions known in advance are menu controls. World hits use the live view.
constexpr Uint32 replayMouse=0x5353;
void push(float x,float y,int state){
    SDL_Event e{};
    if(asTouch){
        e.type=state==1?SDL_FINGERDOWN:state==2?SDL_FINGERUP:SDL_FINGERMOTION;
        e.tfinger.x=(left+x*scale)/w;
        e.tfinger.y=(top+y*scale)/h;
        e.tfinger.fingerId=17;
        e.tfinger.touchId=9;
    }else{
        e.type=state==1?SDL_MOUSEBUTTONDOWN:state==2?SDL_MOUSEBUTTONUP:SDL_MOUSEMOTION;
        int px=int(std::round(left+x*scale)),py=int(std::round(top+y*scale));
        if(state==0){
            e.motion.which=replayMouse;
            e.motion.x=px;e.motion.y=py;
        }else{
            e.button.which=replayMouse;
            e.button.x=px;e.button.y=py;e.button.button=SDL_BUTTON_LEFT;
        }
    }
    if(SDL_PushEvent(&e)<0)throw std::runtime_error(SDL_GetError());
}
void click(float x,float y){push(x,y,1);push(x,y,2);}
void key(SDL_Keycode code){
    SDL_Event e{};
    e.type=SDL_KEYDOWN;
    e.key.keysym.sym=code;
    if(SDL_PushEvent(&e)<0)throw std::runtime_error(SDL_GetError());
}

struct Tour {
    int age=0,previous=-1,frames=0,impact=0;
    bool replay=false,returning=false,fell=false;
    float x=0,y=0,dx=0,dy=0;
    const int fps=film || (TARGET_OS_IPHONE && !lanTest) ? 60 : 15;
    std::string dir;
    Tour(){
        if(!tour)return;
#if TARGET_OS_IPHONE
        auto path=SDL_GetPrefPath("Ember","Shards");
        if(!path)throw std::runtime_error(SDL_GetError());
        dir=std::string(path)+"v3/";
        SDL_free(path);
#else
        dir="captures/v3/";
#endif
        if(second)dir+="left/";
        if(reverse)dir+="reverse/";
        std::filesystem::create_directories(dir);
    }
    int at(float seconds)const{return int(std::round(seconds*fps));}
    void toggle(){
        if(asTouch)click(1070,54); else key(SDLK_v);
    }
    float pad() const { return x<450?1125:155; }
    void verifyCancel(const Frame &f,int serial){
        if(!f.canShoot||f.shots!=serial||f.power!=0)throw std::runtime_error("Cancelled gesture advanced turn or kept power");
    }
    // Exercise cancellation through SDL, including a release outside the pad.
    void cancelDemo(const Frame &f){
        if(age==at(4.6f)){
            x=f.pawnX;y=f.pawnY;
            push(x,y,1);
        }
        if(age>at(4.6f)&&age<=at(5.3f)){
            float t=float(age-at(4.6f))/(at(5.3f)-at(4.6f));
            push(x-t*56,y+t*94,0);
        }
        if(age==at(5.5f)&&f.power<=0)throw std::runtime_error("Cancel test missed crest");
        if(age>at(5.5f)&&age<=at(6.1f)){
            float t=float(age-at(5.5f))/(at(6.1f)-at(5.5f));
            push((1-t)*(x-56)+t*pad(),(1-t)*(y+94)+t*542,0);
        }
        if(age==at(6.45f))push(x-58,y+89,0);
        if(age==at(6.75f))push(x-58,y+89,2);
        if(age==at(7.42f)){
            verifyCancel(f,0);
            printf("cancel: pad locked, exit and release, serial=0\n");
            if(!asTouch)click(f.pawnX,f.pawnY);
        }
        if(asTouch)return;
        if(age==at(8.46f)){
            if(f.power<=0)throw std::runtime_error("Precision click missed crest");
            click(pad(),542);
        }
        if(age==at(9.2f)){
            verifyCancel(f,0);
            printf("cancel: precision click, serial=0\n");
        }
    }
    void guestControls(const Frame &f) {
        if(age==at(2.2f)||age==at(3.7f)){
            x=f.pawnX+.29f*f.pawnR;y=f.pawnY;
            push(x,y,1);
        }
        if(age==at(2.33f)||age==at(3.83f))push(x-38,y+67,0);
        if(age==at(2.6f))key(SDLK_h);
        if(age==at(2.73f))push(x-38,y+67,2);
        if(age==at(3.f))click(640,590);
        if(age==at(4.f))push(x,y,2);
        if(age==at(4.33f)) {
            verifyCancel(f,1);
            x=f.pawnX;y=f.pawnY;
            push(x,y,1);
        }
        if(age==at(4.6f))push(x-30,y+73,0);
        if(age==at(4.9f)){
            if(f.power<=0)throw std::runtime_error("Guest pad test missed crest");
            push(pad(),542,0);
        }
        if(age==at(5.3f))push(x-30,y+73,2);
        if(age==at(5.6f)){
            verifyCancel(f,1);
            printf("LAN guest help and drag cancellation verified at serial 1\n");
        }
    }
    int openingPress() const { return at(lanTest||reverse?5.f:asTouch?7.8f:9.55f); }
    void aim(const Frame &f){
        const bool firstGuest=lanTest==2&&f.shots==1;
        if(firstGuest && age<at(5.8f)){guestControls(f);return;}
        const bool opening=f.shots==0;
        const int elapsed=age-(firstGuest?at(5.8f):0);
        // Start seated, visit the overhead camera and deliberately return
        // before pressing. Later shots test off-centre input in the map view.
        if(opening && (elapsed==at(1.8f)||elapsed==at(3.5f)))toggle();
        if(!opening && elapsed==at(1.2f) && !f.topView)toggle();
        if(opening && !lanTest && !reverse)cancelDemo(f);
        const int press=opening?openingPress():at(2.35f);
        const int pull=at(opening?1.15f:.42f);
        const int lift=press+at(opening?1.9f:.7f);
        if(elapsed==press){
            const bool fromAbove=!opening;
            if(!f.canShoot || bool(f.topView)!=fromAbove)
                throw std::runtime_error("Tour: local crest or camera not ready");
            x=f.pawnX+(opening?0.f:.36f*f.pawnR);
            y=f.pawnY;
            // Retreat both humans in the second LAN fixture. The computer
            // must collect the silver without taking even its first shot.
            const bool retreat=lanTest&&second&&f.round==0;
            if(opening||retreat){
                // Aim for the nearer stack or back over the table edge, using
                // the perspective derivative at the actual pressed point.
                const Camera &c=f.camera;
                auto dot=[retreat](const float *a){
                    if(retreat)return lanTest==1?a[2]:-a[2];
                    if(reverse)return .19f*a[0]+a[2];
                    return (second?.04f:.30f)*a[0]-a[2];
                };
                dx=(x-640)*dot(c.front)-360*c.right[3]*dot(c.right);
                dy=(y-360)*dot(c.front)+360*c.right[3]*dot(c.up);
            }else{
                dx=x-(f.shots%2?742:535);
                dy=y-355;
            }
            const float factor=(opening||retreat?171.f:83.f)/std::hypot(dx,dy);
            dx*=factor;dy*=factor;
            printf("tour press shot=%d pos=%.1f,%.1f pull=%.1f,%.1f top=%d\n",f.shots,x,y,dx,dy,f.topView);
            push(x,y,1);
        }
        if(elapsed>press && elapsed<=press+pull){
            const float t=float(elapsed-press)/pull;
            const float s=t*t*(3-2*t);
            push(x+s*dx,y+s*dy,0);
        }
        if(elapsed==lift){
            if(f.power<=0)throw std::runtime_error("Tour: pull missed crest");
            printf("tour release shot=%d power=%.3f\n",f.shots,f.power);
            push(x+dx,y+dy,2);
        }
        if(elapsed>lift+at(3))throw std::runtime_error("Tour: release never resolved");
    }
    bool step(const Frame &f){
        if(!tour)return false;
        if(++frames>at(420))throw std::runtime_error("Tour stalled");
        if(previous!=f.state){age=0;previous=f.state;}
        age++;
        if(switchTest && (frames==3||frames==at(6.2f)))key(SDLK_f);
        switch(f.state){
            case 0: if(returning)return true;
                    if(age==at(1.6f))click(lanTest?442:196,614);
                    break;
            case 1:
                if(lanTest && f.capture==6)throw std::runtime_error("LAN tour failed");
                if(lanTest==1){
                    // Don't fast-forward the lobby timeout during a simulator cold launch.
                    if(f.capture==1)SDL_Delay(1000/fps);
                    if(age==4)click(461,606);
                }else if(lanTest==2){
                    if(age==4)click(819,606);
                    if(age>=7&&age<17){
                        const int sequence[]={10,10,0,0,1,2,3,4,5,11};
                        int i=sequence[age-7];
                        click(476+(i%3)*164,320+(i/3)*74);
                    }
                }
                break;
            case 4:
                if(reverse && f.player!=0){
                    if(!fell)throw std::runtime_error("Tour: reverse shot stayed on table");
                    return age==at(1.95f);
                }
                if(replay){
                    if(age==at(1)){click(76,54);returning=true;}
                }else if(f.player==(lanTest==2?1:0))aim(f);
                break;
            case 6: if(lanTest!=2 && age==at(2.8f))click(640,541);break;
            case 7:
                if(lanTest && age==at(1))return true;
                if(age==at(1.8f)){click(640,520);replay=true;}
                break;
        }
        return false;
    }
    std::string capture(const Frame &f){
        if(!tour)return "";
        if(lanTest){
            if(lanTest==2 && previous==f.state) {
                if(f.state==2 && age%5==0)return dir+"guest-walk-"+std::to_string(age)+".ppm";
                if(f.state==9 && age==7)return dir+"guest-ready.ppm";
                if(f.state==4 && f.shots==1 && age==at(2.07f))return dir+"guest-table.ppm";
                if(f.state==4 && f.shots==1 && age==at(2.67f))return dir+"guest-help.ppm";
                if(f.state==4 && f.shots==1 && age==at(3.93f))return dir+"guest-cancel.ppm";
                if(f.state==4 && f.shots==1 && age==at(5.1f))return dir+"guest-pad.ppm";
                if(f.state==4 && f.shots==1 && age==at(8.7f))return dir+"guest-aim.ppm";
            }
            if(f.state==7 && age==5)return dir+(lanTest==1?"lan-host.ppm":"lan-guest.ppm");
            return "";
        }
        if(reverse && f.dropped && !fell){
            fell=true;
            printf("reverse drop frames=%d\n",frames);
            return dir+"10-fall.ppm";
        }
        if(f.state==5 && f.shots==1 && previous==4)return dir+"08-release.ppm";
        if(previous!=f.state)return "";
        const char *name=nullptr;
        switch(f.state){
            case 0: if(age==at(.9f))name="01-tavern";break;
            case 8:
                if(age==at(.75f))name="01b-toss";
                if(age==at(.98f))name="01c-payment";
                if(age==at(2.31f))name="01ca-grip";
                if(age==at(2.65f))name="01d-tankard";
                break;
            case 1: if(age==at(.55f))name="02-tables";break;
            case 2:
                if(age==at(1.25f))name="03-walk";
                if(age==at(2.92f))name="03-seat";
                if(age==at(3.22f))name="03b-served";
                break;
            case 9: if(age==at(.42f))name="03c-wait";if(age==at(1.1f))name="03d-matched";break;
            case 3:
                if(age==at(1.86f))name="04-knights";
                if(age==at(2.72f))name="04b-falcon";
                if(age==at(3.14f))name="04c-falcon-served";
                if(age==at(4.08f))name="04d-raven";
                if(age==at(4.52f))name="04e-raven-served";
                break;
            case 4:
                if(replay && age==at(.85f))name="17-replay";
                if(f.shots==0){
                    if(age==at(1.55f))name="05-table";
                    if(age==at(3.15f))name="06-overhead";
                    if(!reverse){
                        if(age==at(5.4f))name="06a-drag";
                        if(age==at(6.26f))name="06b-cancel";
                        if(age==at(6.61f))name="06c-locked";
                        if(age==at(7.28f))name="06d-return";
                        if(!asTouch && age==at(8.3f))name="06e-precision";
                        if(!asTouch && age==at(9.3f))name="06f-reset";
                    }
                    if(age==openingPress())name="07-press";
                    if(age==openingPress()+at(1.5f))name="07-aim";
                }
                if(f.shots==1){
                    if(age==at(.55f))name="11-transfer";
                    if(age==at(1.8f))name="12-opponent";
                }
                break;
            case 5:
                if(f.shots==1){
                    if(age==at(.13f))name="09-follow";
                    if(reverse){
                        if(age==at(.08f))name="09-edge";
                        break;
                    }
                    if(f.contact && !impact){name="10-impact";impact=age;}
                    if(impact && age==impact+at(.12f))name="10b-burst";
                    if(age==at(.7f))name="10-chain";
                }
                if(f.shots==2 && age==at(.27f))name="13-reply";
                break;
            case 6:
                if(f.round==0){
                    if(age==at(.85f))name="14-awards";
                    if(age==at(2.25f))name="15-round";
                }
                break;
            case 7: if(age==at(1.2f))name="16-finish";break;
        }
        return name?dir+name+".ppm":"";
    }
};

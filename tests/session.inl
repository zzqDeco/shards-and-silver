// Compiled only into Shards-test. The manual desk has two operations on
// the client: enqueue normal SDL input and request a visible frame.
extern "C" void net_test_loopback();
bool syntheticTouch;
// Replay through the same SDL event queue as a real finger or mouse. The only
// positions known in advance are menu controls. World hits use the live view.
constexpr Uint32 replayMouse=0x5353;
void push(float x,float y,int state){
    SDL_Event e{};
    if(syntheticTouch){
        e.type=state==1?SDL_FINGERDOWN:state==2?SDL_FINGERUP:SDL_FINGERMOTION;
        e.tfinger.x=(view.left+x*view.scale)/view.w;
        e.tfinger.y=(view.top+y*view.scale)/view.h;
        e.tfinger.fingerId=17;
        e.tfinger.touchId=9;
    }else{
        e.type=state==1?SDL_MOUSEBUTTONDOWN:state==2?SDL_MOUSEBUTTONUP:SDL_MOUSEMOTION;
        int px=int(std::round(view.left+x*view.scale)),py=int(std::round(view.top+y*view.scale));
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
void click(ui::Point p){click(p.x,p.y);}
void key(SDL_Keycode code){
    SDL_Event e{};
    e.type=SDL_KEYDOWN;
    e.key.keysym.sym=code;
    if(SDL_PushEvent(&e)<0)throw std::runtime_error(SDL_GetError());
}

enum Phase { Bar, Code, Walk, Sit, Aim, Roll, Round, Final, Pay, Wait, Door, Return, Setting };
struct Session {
    bool touch=TARGET_OS_IPHONE,replay=true,host=false,second=false,film=false;
    int shortRoom=0;
    bool rematch=false,restarted=false,left=false,back=false,first=true,exitGuest=false;
    int age=0,frames=0,previous=-1,oldShot=-1,aimAge=0,keypad=0;
    int fps=15,practiceAge=0,retryAge=0;
    bool discover=false,tour=false,ranked=false,relay=false,loss=false;
    float x=0,y=0,dx=0,dy=0;
    std::string dir;
    std::ofstream timeline,audio;
    explicit Session(int argc,char **argv) {
        for(int i=1;i<argc;i++){
            std::string arg=argv[i];
            if(arg=="--desk"){replay=false;dir=argv[++i];}
            else if(arg=="--out")dir=argv[++i];
            else if(arg=="--tour"){tour=true;film=true;host=true;}
            else if(arg=="--ranked")ranked=true;
            else if(arg=="--relay")relay=true;
            else if(arg=="--relay-loss")loss=true;
            else if(arg=="--discover")discover=true;
            else if(arg=="--host")host=true;
            else if(arg=="--film")film=true;
            else if(arg=="--second")second=true;
            else if(arg=="--duo")shortRoom=2;
            else if(arg=="--trio")shortRoom=3;
            else if(arg=="--touch")touch=true;
            else if(arg=="--rematch")rematch=true;
            else if(arg=="--leave")exitGuest=true;
        }
        syntheticTouch=touch;
        if(replay)net_test_loopback();
        if(film)fps=30;
    }
    void start(){
#if TARGET_OS_IPHONE
        auto folder=SDL_GetPrefPath("Ember","Shards");
        if(!folder)throw std::runtime_error(SDL_GetError());
        dir=std::string(folder)+"v5";
        SDL_free(folder);
#endif
        if(dir.empty())throw std::runtime_error("Specify --out or --desk");
        dir+="/";
        std::filesystem::create_directories(dir);
        if(!film)return;
        std::filesystem::create_directories(dir+"sequence");
        timeline.exceptions(std::ios::failbit|std::ios::badbit);
        audio.exceptions(std::ios::failbit|std::ios::badbit);
        timeline.open(dir+"timeline.csv");
        timeline<<"frame,seconds,phase,player,round,shots,press,release,power,impact,precision,eyeX,eyeY,eyeZ,crestX,crestY,placed\n";
        audio.open(dir+"mix.f32",std::ios::binary);
    }
    // An image response is generated only for commands, never in idle frames.
    bool answer=false;
    bool desk(){
        // One outstanding command per process. A reply is published after
        // the corresponding input has gone through the normal render loop.
        std::ifstream file(dir+"input");
        if(!file)return false;
        std::string action;
        file>>action;
        if(action=="quit")return true;
        if(action=="view"){}
        else if(action=="cancel")key(SDLK_ESCAPE);
        else if(action=="fire")key(SDLK_SPACE);
        else {
            float a,b;
            if(!(file>>a>>b))throw std::runtime_error("Expected screen coordinates");
            if(action=="digit"){
                if(!(a>=0 && a<12))throw std::runtime_error("Expected keypad index");
                click(ui::keys[int(a)]);
            }
            else if(action=="click")click(a,b);
            else if(action=="down")push(a,b,1);
            else if(action=="move")push(a,b,0);
            else if(action=="up")push(a,b,2);
            else throw std::runtime_error("Invalid desk input");
        }
        std::filesystem::remove(dir+"input");
        answer=true;
        return false;
    }
    int at(float seconds) const {return int(std::round(seconds*fps));}
    void aim(const ObservedFrame &f){
        ++aimAge;
        if(restarted)return;
        if(!first && f.round==0){
            if(aimAge==at(1.58f))click(f.pawnX,f.pawnY);
            if(aimAge==at(1.95f)){
                if(!f.precision)throw std::runtime_error("Tap missed precision mode");
                click(ui::rim.x+45,ui::rim.y+16);
            }
            if(aimAge==at(2.14f))click(ui::powerBar);
            if(aimAge==at(2.28f))click(ui::more);
            if(aimAge==at(2.85f)){
                if(!f.precision || std::abs(f.power-.53f)>.001f)throw std::runtime_error("Precision trim lost");
                printf("Input release seat=%d serial=%d power=%.4f precision\n",f.local,f.shots,f.power);
                click(ui::flick);
            }
            if(aimAge>at(6.f))throw std::runtime_error("Precision release not accepted");
            return;
        }
        const auto pad=x<ui::padThreshold?ui::cancelRight:ui::cancelLeft;
        if(first){
            if(aimAge==at(1.9f)){x=f.pawnX;y=f.pawnY;push(x,y,1);}
            if(aimAge==at(2.1f))push(x-36,y+81,0);
            if(aimAge==at(2.65f)){
                if(f.power==0)throw std::runtime_error("Did not acquire crest");
                push(pad.x,pad.y,0);
            }
            if(aimAge==at(3.05f))push(x-36,y+81,0);
            if(aimAge==at(3.24f))push(x-36,y+81,2);
            if(aimAge==at(3.6f)){
                if(f.power!=0)throw std::runtime_error("Cancellation retained power");
                printf("Cancelled seat=%d serial=%d\n",f.local,f.shots);
            }
            // Esc and release in one input frame must never leave a guest's
            // seat or let the host apply a second, unintended shot.
            if(aimAge==at(3.8f)){x=f.pawnX;y=f.pawnY;push(x,y,1);}
            if(aimAge==at(3.9f))push(x+22,y+65,0);
            if(aimAge==at(4.24f)){
                if(f.power==0)throw std::runtime_error("Missing pull before Escape");
                key(SDLK_ESCAPE);push(x+22,y+65,2);
            }
            if(aimAge==at(4.52f)){
                if(f.power!=0)throw std::runtime_error("Escape retained power");
                printf("Escape cancelled seat=%d serial=%d\n",f.local,f.shots);
            }
        }
        // Reproduce a fixed laboratory gesture. No move selection or
        // prediction is performed. Subsequent pulls stay at the seat.
        int start=at(first?4.95f:1.55f);
        int duration=at(first?.78f:.41f);
        if(aimAge==start){
            x=f.pawnX+.22f*f.pawnR;y=f.pawnY;
            dx=0;dy=47;
            if(first&&host){
                const Camera &c=f.camera;
                auto project=[&](const float *a){return (second?.35f:.30f)*a[0]-a[2];};
                dx=(x-640)*project(c.front)-360*c.right[3]*project(c.right);
                dy=(y-360)*project(c.front)+360*c.right[3]*project(c.up);
                float length=std::hypot(dx,dy);
                dx*=157/length;dy*=157/length;
            }else if(!first){
                dx=(x-640)*.095f;dy=(y-360)*.095f;
                dy+=dy>0?24:-24;
            }
            printf("Input press seat=%d serial=%d pos=%.2f,%.2f\n",f.local,f.shots,x,y);
            push(x,y,1);
        }
        if(aimAge>start&&aimAge<=start+duration){
            float t=float(aimAge-start)/duration;
            push(x+dx*t,y+dy*t,0);
        }
        if(aimAge==start+duration+at(.34f)){
            if(f.power<=0)throw std::runtime_error("Release missed crest");
            printf("Input release seat=%d serial=%d power=%.4f\n",f.local,f.shots,f.power);
            push(x+dx,y+dy,2);
        }
        if(aimAge>start+duration+at(5))throw std::runtime_error("Release not accepted");
    }
    // A short single-client walk for stereo and camera review. Like the
    // multiplayer replay it only submits SDL events to the running game.
    bool visit(const ObservedFrame &f){
        auto swipe=[&](float start,float duration,float from,float to){
            int firstFrame=at(start),lastFrame=at(start+duration);
            if(age==firstFrame)push(from,344,1);
            if(age>firstFrame && age<lastFrame) {
                float u=float(age-firstFrame)/(lastFrame-firstFrame);
                push(from+(to-from)*u*u*(3-2*u),344,0);
            }
            if(age==lastFrame)push(to,344,2);
        };
        if(f.state==Bar){
            if(back)return age>at(.85f);
            if(age==at(.7f))click(395,632);
            if(age==at(3.1f)||age==at(4.32f))click(ui::chat);
            if(age==at(5.81f))click(ui::stand);
            swipe(6.61f,1.01f,567,833);
            if(age==at(7.80f))push(140,565,1);
            if(age==at(7.90f))push(136,487,0);
            if(age==at(10.78f))push(136,487,2);
            swipe(10.92f,1.0f,613,771);
            swipe(12.48f,2.81f,1040,242);
            if(age==at(15.68f))click(640,632);
            if(age==at(22.65f))click(ui::host);
            if(age==at(21.7f)){
                if(f.inn!=6)throw std::runtime_error("Route to online table blocked");
                click(ui::join);
            }
        }
        if(f.state==Wait && f.range<0)throw std::runtime_error("Local table exposed the LAN lobby");
        if(f.state==Wait && f.range==Aim){
            practiceAge++;
            if(practiceAge==at(.78f)){x=f.pawnX;y=f.pawnY;push(x,y,1);}
            if(practiceAge>at(.78f)&&practiceAge<at(1.75f)){
                float k=float(practiceAge-at(.78f))/at(.97f);
                push(x+30*k,y+176*k,0);
            }
            if(practiceAge==at(1.75f))push(x+30,y+176,2);
            if(practiceAge==at(2.84f))click(ui::back);
        }
        if(f.state==Return)back=true;
        if(frames>at(48))throw std::runtime_error("Tour stalled");
        return false;
    }
    bool before(const ObservedFrame &f){
        if(!replay)return desk();
        if(!frames)return false;
        if(frames>at(480))throw std::runtime_error("Client stalled");
        if(f.state!=previous || f.shots!=oldShot){
            if(aimAge)first=false;
            aimAge=0;age=0;previous=f.state;oldShot=f.shots;
            printf("Phase=%d seat=%d round=%d turn=%d shots=%d placed=%d\n",f.state,f.local,f.round+1,f.player,f.shots,f.placed);
        }
        age++;
        if(tour)return visit(f);
        syntheticTouch=touch || f.state==Bar;
        switch(f.state){
        case Bar:
            if(back){
                if(age==at(1.2f)){
                    printf("Journey complete frames=%d restarted=%d\n",frames,restarted);
                    return true;
                }
            }else if(age==at(1.f))push(140,530,1);
            // Walk up the clear east aisle with the virtual stick. The
            // initial yaw is -0.88. Release, then tap a nearby stool.
            else if(age==at(1.f)+1)push(202,479,0);
            else if(age==at(1.67f))push(202,479,2);
            else if(age==at(1.9f))click(640,360);
            else if(age==at(3.4f))click(ui::chat);
            else if(age==at(4.1f))click(ui::chat);
            else if(ranked&&age==at(4.52f))click(ui::chat);
            else if(age==at(4.8f))click(ui::stand);
            else if(age==at(5.6f))push(140,530,1);
            else if(age==at(5.6f)+1)push(relay?62:202,relay?510:479,0);
            else if(!relay && age==at(7.24f))push(89,468,0);
            else if(age==at(relay?5.91f:7.65f))push(89,468,2);
            else if(age==at(7.75f))click(640,360);
            else if(age==at(8.63f)&&(host||relay)&&second)click(ui::layout);
            else if(age==at(8.8f)&&!discover)click((host||relay)&&!ranked?ui::host:ui::join);
            else if(ranked&&age==at(9.8f))click(ui::host);
            else if(discover&&age>=at(8.8f)&&f.rooms>0)click(505,324);
            if(age==at(7.75f))printf("Approach x=%.2f z=%.2f\n",f.eyeX,f.eyeZ);
            if(age==at(9.5f))printf("Floor mode=%d rooms=%d\n",f.inn,f.rooms);
            if(age>at(14))throw std::runtime_error("Table or discovery missing");
            break;
        case Code:
            if(!host && f.capture==2 && age>3){
                const int keys[]={10,10,0,0,2,2,3,4,5,11,0,1,11};
                if(keypad==10 && f.retry){
                    if(++retryAge<at(.5f))break;
                    printf("Retry after rejection on same keypad\n");
                    click(640,208); // Replace only the middle digit.
                    keypad++;
                    break;
                }
                if(keypad<13)click(ui::keys[keys[keypad++]]);
            }
            break;
        case Wait:
            if(host&&f.range==Aim && practiceAge<3){
                if(!practiceAge){x=f.pawnX;y=f.pawnY;push(x,y,1);}
                if(practiceAge==1)push(x+22,y+92,0);
                if(practiceAge==2)push(x+22,y+92,2);
                practiceAge++;
            }
            if(loss && practiceAge==3 && age>=at(6.f))click(ui::back);
            if(host&&shortRoom&&f.shortRoom==shortRoom)click(ui::duo);
            if(!film)SDL_Delay(20);
            break;
        case Setting:
            if(age==at(.65f))click(ui::next);
            break;
        case Aim:
            if(restarted){
                if(!f.live)age=0;
                if(exitGuest && f.local==1 && age==at(1.4f))click(ui::back);
                if(!exitGuest && host && age==at(1.6f))click(ui::back);
            }else if(f.canShoot)aim(f);
            break;
        case Round: if(host&&age==at(2.35f))click(ui::next);break;
        case Final:
            left=true;
            if((host||ranked)&&age==at(2.f))click(rematch?ui::rematch:ui::leave);
            break;
        case Return:
            if(!left && !loss)throw std::runtime_error("Left before settlement");
            back=true;
            break;
        }
        if(left && f.state==Aim && !restarted){
            if(f.shots || f.round)throw std::runtime_error("Rematch not reset");
            restarted=true;
        }
        return false;
    }
    const char* snapshot(const ObservedFrame &f) const {
        if(previous!=f.state) {
            if(f.state==Wait)return "09-lobby";
            if(f.state==Roll && f.shots==1)return "13-release";
            return nullptr;
        }
        switch(f.state){
        case Door:
            if(age==2)return "00-street";
            if(age==at(1.26f))return "01-latch";
            if(age==at(1.65f))return "02-push";
            if(age==at(2.18f))return "03-open";
            if(age==at(2.87f))return "04-turn";
            if(age==at(3.18f))return "04-inside";
            if(age==at(3.65f))return "04-counter";
            if(age==at(4.05f))return "04-stools";
            if(age==at(4.53f))return "04-seat";
            break;
        case Bar:
            if(age==at(.75f))return back?"23-bar":"05-bar";
            if(age==at(3.1f))return "05-seat";
            if(age==at(3.8f))return "05-talk";
            if(age==at(4.5f))return "05-gift";
            if(ranked&&age==at(4.74f))return "05-claimed";
            if(ranked&&age==at(9.6f))return "05-rank";
            if(age==at(8.6f))return "05-lan";
            break;
        case Code: if(f.retry&&retryAge==1)return "05-retry";break;
        case Wait:
            if(age==at(.92f))return "09-page";
            if(age==at(1.46f))return "09-lay";
            if(age==at(2.35f))return "09-ready";
            if(age==at(3.21f))return "09-practice";
            break;
        case Pay:
            if(age==at(1.04f))return "06-coin";
            if(age==at(2.25f))return "06-grip";
            if(age==at(2.34f))return "06-pass";
            if(age==at(2.62f))return "06-receive";
            if(age==at(3.25f))return "06-lift";
            break;
        case Walk:
            if(age==at(.78f))return "07-rise";
            if(age==at(1.63f))return "07-turn";
            if(age==at(1.92f))return "07-aisle";
            if(age==at(2.42f))return "07-table";
            if(age==at(2.91f))return "08-place";
            if(age==at(3.21f))return "08-seated";
            break;
        case Sit:
            if(age==at(.23f))return "10-arrive";
            if(age==at(.62f))return "10-first";
            if(age==at(1.36f))return "10-seating";
            if(age==at(2.17f))return "10-both";
            break;
        case Setting:
            if(left){
                if(age==at(.61f))return "19-redraw";
                if(age==at(2.25f))return "19-redress";
                if(age==at(3.07f))return "19-rebuild";
                return nullptr;
            }
            if(age==at(.61f))return "10a-belt";
            if(age==at(.91f))return "10a-grip";
            if(age==at(1.54f))return "10b-raise";
            if(age==at(1.93f))return "10b-reach";
            if(age==at(2.24f))return "10c-set";
            if(age==at(2.5f))return "10d-release";
            if(age==at(2.79f))return "10e-wood";
            if(age==at(3.16f))return "10e-silver";
            if(age==at(3.66f))return "10f-crest";
            if(age==at(4.24f))return "10g-ready";
            break;
        case Aim:
            if(restarted&&age==at(.8f))return "19-rematch";
            if(first&&aimAge==at(1.36f))return "11-seat";
            if(first&&aimAge==at(2.87f))return "11-cancel";
            if(first&&aimAge==at(5.83f))return "12-aim";
            if(!first&&aimAge==at(1.4f)&&f.round==0)return "15-seat";
            if(!first&&f.precision&&aimAge==at(2.63f)&&f.round==0)return "15-fine";
            break;
        case Roll:
            if(f.shots==1&&age==at(.2f))return "13-follow";
            if(f.shots==1&&f.contact)return "14-impact";
            break;
        case Round: if(age==at(1.83f))return f.round==0?"16-awards":f.round==1?"17-awards":"18-awards";break;
        case Final: if(age==at(.85f))return "19-final";break;
        case Return:
            if(age==at(.5f))return "20-rise";
            if(age==at(1.65f))return "20-stand";
            if(age==at(2.6f))return "21-aisle";
            if(age==at(3.7f))return "21-turn";
            if(age==at(5.1f))return "22-stool";
            break;
        }
        return nullptr;
    }
    void present(const ObservedFrame &f,const Input &input){
        if(!replay){
            vk_frame(f,answer?(dir+"pending.ppm").c_str():nullptr);
            if(answer){
                std::filesystem::rename(dir+"pending.ppm",dir+"view.ppm");
                answer=false;
            }
            SDL_Delay(14);
            return;
        }
        // Fast playback must stay within the real relay's frame budget.
        if(relay && f.state!=Bar && f.state!=Door && f.state!=Walk)SDL_Delay(31);
        auto name=snapshot(f);
        auto still=name?dir+name+".ppm":"";
        if(film && (host || first)){
            float samples[3200];
            sound_offline(samples,1600);
            audio.write(reinterpret_cast<const char*>(samples),sizeof(samples));
            timeline<<frames<<','<<frames/30.f<<','<<f.state<<','<<f.player<<','<<f.round+1<<','<<f.shots<<','
                    <<input.pressed<<','<<input.released<<','<<f.power<<','<<f.contact<<','<<f.precision<<','
                    <<f.eyeX<<','<<f.eyeY<<','<<f.eyeZ<<','<<f.pawnX<<','<<f.pawnY<<','<<f.placed<<'\n';
            char file[48];snprintf(file,sizeof(file),"sequence/%05d.ppm",frames);
            vk_frame(f,(dir+file).c_str());
            if(name)std::filesystem::copy_file(dir+file,still,std::filesystem::copy_options::overwrite_existing);
        }else vk_frame(f,name?still.c_str():nullptr);
        frames++;
    }
};

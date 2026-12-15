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

enum Phase { Bar, Code, Walk, Sit, Aim, Roll, Round, Final, Pay, Wait, Door, Return, Setting };
struct Session {
    bool touch=TARGET_OS_IPHONE,replay=true,host=false,second=false,duo=false,film=false;
    bool rematch=false,restarted=false,left=false,back=false,first=true,exitGuest=false;
    int age=0,frames=0,previous=-1,oldShot=-1,aimAge=0,keypad=0;
    int fps=15;
    float x=0,y=0,dx=0,dy=0;
    std::string dir;
    std::ofstream timeline,audio;
    explicit Session(int argc,char **argv) {
        for(int i=1;i<argc;i++){
            std::string arg=argv[i];
            if(arg=="--desk"){replay=false;dir=argv[++i];}
            else if(arg=="--out")dir=argv[++i];
            else if(arg=="--host")host=true;
            else if(arg=="--film")film=true;
            else if(arg=="--second")second=true;
            else if(arg=="--duo")duo=true;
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
        dir=std::string(folder)+"v4";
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
        timeline<<"frame,seconds,phase,player,round,shots,press,release,power,impact,top,eyeX,eyeY,eyeZ,crestX,crestY,placed\n";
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
        else if(action=="overhead")key(SDLK_v);
        else if(action=="cancel")key(SDLK_ESCAPE);
        else if(action=="fire")key(SDLK_SPACE);
        else {
            float a,b;
            if(!(file>>a>>b))throw std::runtime_error("Expected screen coordinates");
            if(action=="click")click(a,b);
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
    void aim(const Frame &f){
        ++aimAge;
        if(restarted)return;
        auto pad=[&]{return x<450?1125:155;};
        if(first){
            if(aimAge==at(1.9f)){x=f.pawnX;y=f.pawnY;push(x,y,1);}
            if(aimAge==at(2.1f))push(x-36,y+81,0);
            if(aimAge==at(2.65f)){
                if(f.power==0)throw std::runtime_error("Did not acquire crest");
                push(pad(),542,0);
            }
            if(aimAge==at(3.05f))push(x-36,y+81,0);
            if(aimAge==at(3.24f))push(x-36,y+81,2);
            if(aimAge==at(3.6f)){
                if(f.power!=0)throw std::runtime_error("Cancellation retained power");
                printf("Cancelled seat=%d serial=%d\n",f.local,f.shots);
            }
        }
        // Reproduce a fixed laboratory gesture. No move selection or
        // prediction is performed. Subsequent pulls exercise overhead input.
        if(!first && !f.topView && aimAge==at(.36f))key(SDLK_v);
        int start=at(first?4.1f:1.55f);
        int duration=at(first?.78f:.41f);
        if(aimAge==start){
            x=f.pawnX+.22f*f.pawnR;y=f.pawnY;
            dx=0;dy=47;
            if(first&&host){
                const Camera &c=f.camera;
                auto project=[&](const float *a){return (second?.04f:.30f)*a[0]-a[2];};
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
    bool before(const Frame &f){
        if(!replay)return desk();
        if(!frames)return false;
        if(frames>at(480))throw std::runtime_error("Client stalled");
        if(f.state!=previous || f.shots!=oldShot){
            if(aimAge)first=false;
            aimAge=0;age=0;previous=f.state;oldShot=f.shots;
            printf("Phase=%d seat=%d round=%d turn=%d shots=%d placed=%d\n",f.state,f.local,f.round+1,f.player,f.shots,f.placed);
        }
        age++;
        switch(f.state){
        case Bar:
            if(back){
                if(age==at(1.2f)){
                    printf("Journey complete frames=%d restarted=%d\n",frames,restarted);
                    return true;
                }
            }else if(host&&second&&age==at(.54f))click(155,530);
            else if(age==at(1.2f))click(host?196:442,614);
            break;
        case Code:
            if(!host && f.capture==2 && age>3 && keypad<10){
                const int keys[]={10,10,0,0,1,2,3,4,5,11};
                int i=keys[keypad++];
                click(476+(i%3)*164,320+(i/3)*74);
            }
            break;
        case Wait:
            if(host&&duo&&f.duo)click(640,594);
            if(!film)SDL_Delay(20);
            break;
        case Setting:
            if(age==at(.65f))click(640,541);
            if(age==at(.92f))key(SDLK_v);
            break;
        case Aim:
            if(restarted){
                if(!f.live)age=0;
                if(exitGuest && f.local==1 && age==at(1.4f))click(76,54);
                if(!exitGuest && host && age==at(1.6f))click(76,54);
            }else if(f.canShoot)aim(f);
            break;
        case Round: if(host&&age==at(2.35f))click(640,541);break;
        case Final:
            left=true;
            if(host&&age==at(2.f))click(640,rematch?520:595);
            break;
        case Return:
            if(!left)throw std::runtime_error("Left before settlement");
            back=true;
            break;
        }
        if(left && f.state==Aim && !restarted){
            if(f.shots || f.round)throw std::runtime_error("Rematch not reset");
            restarted=true;
        }
        return false;
    }
    const char* snapshot(const Frame &f) const {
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
            if(age==at(3.18f))return "04-inside";
            break;
        case Bar: if(age==at(.75f))return back?"23-bar":"05-bar";break;
        case Pay:
            if(age==at(1.04f))return "06-coin";
            if(age==at(2.25f))return "06-grip";
            if(age==at(2.34f))return "06-pass";
            if(age==at(2.62f))return "06-receive";
            if(age==at(3.25f))return "06-lift";
            break;
        case Walk:
            if(age==at(.78f))return "07-screen";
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
            if(left)return age==at(4.3f)?"19-redress":nullptr;
            for(int i=0;i<3;i++){
                const char *const poses[][4]={{"10a-belt","10a-grip","10a-raise","10a-set"},
                                             {"10b-belt","10b-grip","10b-raise","10b-set"},
                                             {"10c-belt","10c-grip","10c-raise","10c-set"}};
                float t=i*2.32f;
                if(age==at(t+.61f))return poses[i][0];
                if(age==at(t+.99f))return poses[i][1];
                if(age==at(t+1.54f))return poses[i][2];
                if(age==at(t+2.27f))return poses[i][3];
            }
            if(age==at(7.08f))return "10d-open";
            if(age==at(7.32f))return "10d-red";
            if(age==at(7.53f))return "10d-blue";
            if(age==at(7.78f))return "10d-silver";
            if(age==at(8.56f))return "10e-toss";
            if(age==at(9.45f))return "10f-wood";
            if(age==at(10.4f))return "10g-ready";
            break;
        case Aim:
            if(restarted&&age==at(.8f))return "19-rematch";
            if(first&&aimAge==at(1.36f))return "11-seat";
            if(first&&aimAge==at(2.87f))return "11-cancel";
            if(first&&aimAge==at(4.98f))return "12-aim";
            if(!first&&aimAge==at(1.4f)&&f.round==0)return "15-map";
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
    void present(const Frame &f,const Input &input){
        if(!replay){
            vk_frame(f,answer?(dir+"pending.ppm").c_str():nullptr);
            if(answer){
                std::filesystem::rename(dir+"pending.ppm",dir+"view.ppm");
                answer=false;
            }
            SDL_Delay(14);
            return;
        }
        auto name=snapshot(f);
        auto still=name?dir+name+".ppm":"";
        if(film && (host || first)){
            float samples[1600];
            sound_offline(samples,1600);
            audio.write(reinterpret_cast<const char*>(samples),sizeof(samples));
            timeline<<frames<<','<<frames/30.f<<','<<f.state<<','<<f.player<<','<<f.round+1<<','<<f.shots<<','
                    <<input.pressed<<','<<input.released<<','<<f.power<<','<<f.contact<<','<<f.topView<<','
                    <<f.eyeX<<','<<f.eyeY<<','<<f.eyeZ<<','<<f.pawnX<<','<<f.pawnY<<','<<f.placed<<'\n';
            char file[48];snprintf(file,sizeof(file),"sequence/%05d.ppm",frames);
            vk_frame(f,(dir+file).c_str());
            if(name)std::filesystem::copy_file(dir+file,still,std::filesystem::copy_options::overwrite_existing);
        }else vk_frame(f,name?still.c_str():nullptr);
        frames++;
    }
};

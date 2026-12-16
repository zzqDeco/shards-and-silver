// One listening table, two independent non-blocking TCP streams. The socket
// determines the seat, never a player number supplied by a client.
#include <arpa/inet.h>
#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

namespace {
constexpr uint16_t port=43672;
constexpr uint32_t protocol=0x53535607;
using Clock=std::chrono::steady_clock;
using namespace std::chrono_literals;
#ifdef SHARDS_TEST
bool testOnly=false;
#else
constexpr bool testOnly=false;
#endif
bool host=false;
int listener=-1;
uint32_t address,pin;

bool configure(int fd){
    int on=1;
    return fcntl(fd,F_SETFL,O_NONBLOCK)==0 &&
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&on,sizeof(on))==0 &&
        setsockopt(fd,IPPROTO_TCP,TCP_NODELAY,&on,sizeof(on))==0;
}
uint32_t chooseAddress(){
    if(testOnly)return INADDR_LOOPBACK;
    ifaddrs *list=nullptr;
    if(getifaddrs(&list)!=0)return 0;
    uint32_t result=0;
    for(auto p=list;p;p=p->ifa_next){
        if(!p->ifa_addr || p->ifa_addr->sa_family!=AF_INET ||
           !(p->ifa_flags&IFF_UP) || strncmp(p->ifa_name,"en",2)) continue;
        auto a=ntohl(reinterpret_cast<sockaddr_in*>(p->ifa_addr)->sin_addr.s_addr);
        if(a>>24==10 || a>>20==0xac1 || a>>16==0xc0a8){
            result=a;
            if(!strcmp(p->ifa_name,"en0"))break;
        }
    }
    freeifaddrs(list);
    return result;
}
bool transient(){return errno==EAGAIN || errno==EWOULDBLOCK || errno==EINTR;}

struct Peer {
    int fd=-1;
    int role=0;
    bool connecting=false,lost=false;
    // One frame in flight, plus room for the final departure notice.
    uint8_t rx[2048],tx[2*sizeof(rx)];
    size_t got=0,remaining=0,offset=0;
    Clock::time_point received,sent;

    void drop(){
        if(fd>=0)close(fd);
        *this=Peer{};
    }
    void flush(){
        if(!remaining)return;
        auto n=send(fd,tx+offset,remaining,0);
        if(n>0){offset+=size_t(n);remaining-=size_t(n);}
        else if(n==0 || !transient())lost=true;
    }
    void write(const void *p,size_t size,bool final=false){
        // In-flight bytes belong to one complete record. Skip newer poses
        // until these drain. The guest repeats any unacknowledged release.
        if(remaining && !final)return;
        if(!remaining)offset=0;
        if(size>sizeof(tx)-offset-remaining){lost=true;return;}
        memcpy(tx+offset+remaining,p,size);
        remaining+=size;sent=Clock::now();
        flush();
    }
    int read(void *p,size_t size){
        if(size>sizeof(rx) || size<=got)return -1;
        // Drain already buffered fragments of this record before yielding.
        while(got<size){
            auto n=recv(fd,rx+got,size-got,0);
            if(n<=0)return n<0 && transient()?0:-1;
            got+=size_t(n);
        }
        memcpy(p,rx,size);got=0;received=Clock::now();
        return 1;
    }
} peers[2];
}

#ifdef SHARDS_TEST
extern "C" void net_test_loopback(){testOnly=true;}
#endif
extern "C" void net_drop(int slot){peers[slot].drop();}
extern "C" int net_promote(){
    // The first connection may still be completing its handshake. Only
    // transfer the other live stream after the first socket has gone.
    if(peers[0].fd>=0)return 0;
    peers[0]=peers[1];
    peers[0].role=2;
    peers[1]=Peer{};
    return 1;
}
extern "C" void net_drain(){
    if(listener>=0){close(listener);listener=-1;}
    for(auto &p:peers)if(p.fd>=0){
        // An immediate close can reset a slower peer still reading the
        // preceding frames. Keep its socket until the return walk ends.
        if(!p.role || p.lost)p.drop();
        else p.flush();
    }
}
extern "C" int net_lock(){
    // A third player may have connected on the same frame as a duo click.
    // Finish the login before committing the number of seats.
    for(auto &p:peers)if(p.fd>=0 && !p.role)return 0;
    close(listener);
    listener=-1;
    return 1;
}
extern "C" void net_close(){
    if(listener>=0)close(listener);
    listener=-1;
    for(auto &p:peers)p.drop();
}
extern "C" int net_open(int server,uint32_t code){
    net_close();host=server!=0;
    address=chooseAddress();
    if(!address)return -1;
    sockaddr_in addr{};addr.sin_family=AF_INET;addr.sin_port=htons(port);addr.sin_len=sizeof(addr);
    int fd=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);
    if(fd<0)return -1;
    if(!configure(fd)){close(fd);return -1;}
    if(host){
        listener=fd;addr.sin_addr.s_addr=htonl(address);
        int on=1;
        if(setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&on,sizeof(on)) ||
           bind(fd,(sockaddr*)&addr,sizeof(addr)) || listen(fd,2)){net_close();return -1;}
        pin=testOnly?123456:100000+arc4random_uniform(900000);
        return int((address&255)*1000000+pin);
    }
    auto &p=peers[0];
    p.fd=fd;
    const auto last=code/1000000;
    if(last==0 || last>254){net_close();return -1;}
    pin=code%1000000;
    addr.sin_addr.s_addr=htonl((address&0xffffff00)|last);
    if(connect(fd,(sockaddr*)&addr,sizeof(addr))<0 && errno!=EINPROGRESS){net_close();return -1;}
    p.connecting=true;p.received=Clock::now();
    return 0;
}
extern "C" int net_accept(){
    sockaddr_in peer{};socklen_t n=sizeof(peer);
    int fd=accept(listener,(sockaddr*)&peer,&n);
    if(fd<0)return transient() || errno==ECONNABORTED?0:-1;
    if((ntohl(peer.sin_addr.s_addr)>>8)==(address>>8) && configure(fd)){
        for(auto &p:peers)if(p.fd<0){
            p.fd=fd;p.received=Clock::now();
            return 1;
        }
    }
    close(fd);
    return 0;
}
// 0 = empty or logging in, -1 = disconnected, 2/3 = authenticated role.
extern "C" int net_status(int slot){
    auto &p=peers[slot];
    if(p.fd<0)return 0;
    const auto now=Clock::now();
    if(now-p.received>(p.role?18s:8s) || (p.remaining && now-p.sent>8s))return -1;
    if(p.connecting){
        pollfd event{p.fd,POLLOUT,0};
        const int ready=poll(&event,1,0);
        if(ready<=0)return ready==0 || errno==EINTR?0:-1;
        int err=0;socklen_t len=sizeof(err);
        if(getsockopt(p.fd,SOL_SOCKET,SO_ERROR,&err,&len)||err)return -1;
        p.connecting=false;
        const uint32_t login[]={protocol,pin};
        p.write(login,sizeof(login));
    }
    p.flush();
    if(p.lost)return -1;
    if(p.role)return p.role;
    uint32_t hello[2];
    int received=p.read(hello,sizeof(hello));
    if(received<=0)return received;
    if(hello[0]!=protocol)return -1;
    if(host){
        if(hello[1]!=pin)return -1;
        p.role=slot+2;
        const uint32_t ok[]={protocol,uint32_t(p.role)};
        p.write(ok,sizeof(ok));
    }else{
        if(hello[1]!=2 && hello[1]!=3)return -1;
        p.role=int(hello[1]);
    }
    printf("LAN authenticated role=%s loopback=%d protocol=%u seat=%d\n",host?"host":"guest",testOnly,protocol&255,p.role-1);
    return p.role;
}
extern "C" void net_write(int slot,const void *p,unsigned n,int final){peers[slot].write(p,n,final!=0);}
extern "C" int net_read(int slot,void *p,unsigned n){return peers[slot].read(p,n);}

// One opt-in two-player table. The host is authoritative, the guest sends
// an aim, contact offset and release. No discovery, relay or external service.
#include <arpa/inet.h>
#include <cerrno>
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
// Version 6 peers share the larger boards, new crest radius and last-survivor rule.
constexpr uint32_t protocol=0x53535606;
bool testOnly=false;
int listener=-1,remote=-1;
uint32_t address,pin,hello[2];
bool host=false,linked=false,connecting=false,lost=false;
size_t got=0,remaining=0,offset=0;
uint8_t tx[2048],rx[2048];
bool configure(int fd){
    int on=1;
    return fd>=0 && fcntl(fd,F_SETFL,O_NONBLOCK)==0 &&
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
void flush(){
    if(!remaining)return;
    auto n=send(remote,tx+offset,remaining,0);
    if(n>0){offset+=size_t(n);remaining-=size_t(n);}
    else if(n==0 || (errno!=EAGAIN && errno!=EWOULDBLOCK && errno!=EINTR))lost=true;
}
bool readOne(void *payload,size_t size){
    if(size>sizeof(rx) || size<=got){lost=true;return false;}
    auto n=recv(remote,rx+got,size-got,0);
    if(n>0)got+=size_t(n);
    else if(n==0 || (errno!=EAGAIN && errno!=EWOULDBLOCK && errno!=EINTR))lost=true;
    if(got<size)return false;
    memcpy(payload,rx,size);got=0;return true;
}
}
extern "C" void net_test_loopback(){testOnly=true;}
extern "C" void net_close(){
    if(listener>=0)close(listener);
    if(remote>=0)close(remote);
    remote=listener=-1;got=remaining=offset=0;linked=connecting=lost=false;
}
extern "C" int net_open(int server,uint32_t code){
    net_close();host=server!=0;
    address=chooseAddress();
    if(!address)return -1;
    sockaddr_in addr{};addr.sin_family=AF_INET;addr.sin_port=htons(port);addr.sin_len=sizeof(addr);
    int fd=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);
    if(!configure(fd)){if(fd>=0)close(fd);return -1;}
    if(host){
        listener=fd;addr.sin_addr.s_addr=htonl(address);
        int on=1;
        if(setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&on,sizeof(on)) ||
           bind(fd,(sockaddr*)&addr,sizeof(addr)) || listen(fd,1)){net_close();return -1;}
        if(testOnly)puts("LAN lobby listening");
        pin=testOnly?123456:100000+arc4random_uniform(900000);
        return int((address&255)*1000000+pin);
    }
    remote=fd;
    const auto last=code/1000000;
    if(last==0||last>254){net_close();return -1;}
    pin=code%1000000;
    addr.sin_addr.s_addr=htonl((address&0xffffff00)|last);
    if(connect(fd,(sockaddr*)&addr,sizeof(addr))<0 && errno!=EINPROGRESS){net_close();return -1;}
    connecting=true;return 0;
}
extern "C" int net_status(){
    if(lost)return -1;
    if(linked){flush();return lost?-1:1;}
    if(host && remote<0){
        sockaddr_in peer{};socklen_t n=sizeof(peer);
        int fd=accept(listener,(sockaddr*)&peer,&n);
        if(fd<0)return (errno==EAGAIN || errno==EWOULDBLOCK || errno==EINTR)?0:-1;
        if((ntohl(peer.sin_addr.s_addr)>>8)!=(address>>8)){close(fd);return 0;}
        if(!configure(fd)){close(fd);return -1;}
        remote=fd;
    }
    if(connecting){
        pollfd p{remote,POLLOUT,0};
        const int ready=poll(&p,1,0);
        if(ready<=0)return (ready==0 || errno==EINTR)?0:-1;
        int err=0;socklen_t len=sizeof(err);
        if(getsockopt(remote,SOL_SOCKET,SO_ERROR,&err,&len)||err)return -1;
        connecting=false;
        const uint32_t login[]={protocol,pin};
        memcpy(tx,login,sizeof(login));remaining=sizeof(login);offset=0;
    }
    flush();
    if(readOne(hello,sizeof(hello))){
        if(hello[0]!=protocol || hello[1]!=(host?pin:1))return -1;
        if(host){
            close(listener);listener=-1;
            const uint32_t ok[]={protocol,1};
            memcpy(tx,ok,sizeof(ok));remaining=sizeof(ok);offset=0;flush();
        }
        linked=true;
        printf("LAN authenticated role=%s loopback=%d protocol=%u\n",host?"host":"guest",testOnly,protocol&255);
        return 1;
    }
    return lost?-1:0;
}
extern "C" void net_write(const void *p,unsigned n){
    // While a previous packet is still being flushed, the next update will
    // supply fresher poses or repeat the same unacknowledged guest release.
    if(remaining)return;
    if(n>sizeof(tx)){
        fprintf(stderr,"LAN packet exceeds send buffer (%u bytes)\n",n);
        lost=true;
        return;
    }
    memcpy(tx,p,n);remaining=n;offset=0;flush();
}
extern "C" int net_read(void *p,unsigned n){
    return readOne(p,n);
}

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
#include <dns_sd.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

namespace {
constexpr uint16_t port=43672;
// Versioned records, including both sides of the handshake. Body fields
// use the same little-endian Apple ABI; length always excludes this header.
enum class Packet : uint8_t { hello=1, seat, move, table };
struct Header {
    uint32_t magic;
    uint16_t bytes;
    Packet kind;
    uint8_t version;
};
static_assert(sizeof(Header)==8);
constexpr uint32_t magic=0x53534c4e;
// The playable bounds and starting layouts are shared client constants.
constexpr uint8_t version=10;
using Clock=std::chrono::steady_clock;
using namespace std::chrono_literals;
#ifdef SHARDS_TEST
bool testOnly=false;
#endif
bool configure(int fd){
    int on=1;
    return fcntl(fd,F_SETFL,O_NONBLOCK)==0 &&
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&on,sizeof(on))==0 &&
        setsockopt(fd,IPPROTO_TCP,TCP_NODELAY,&on,sizeof(on))==0;
}
uint32_t localInterface=0;
uint32_t chooseAddress(){
#ifdef SHARDS_TEST
    if(testOnly){localInterface=kDNSServiceInterfaceIndexLocalOnly;return INADDR_LOOPBACK;}
#endif
    ifaddrs *list=nullptr;
    if(getifaddrs(&list)!=0)return 0;
    uint32_t result=0;
    for(auto p=list;p;p=p->ifa_next){
        if(!p->ifa_addr || p->ifa_addr->sa_family!=AF_INET ||
           !(p->ifa_flags&IFF_UP) || strncmp(p->ifa_name,"en",2)) continue;
        auto a=ntohl(reinterpret_cast<sockaddr_in*>(p->ifa_addr)->sin_addr.s_addr);
        if(a>>24==10 || a>>20==0xac1 || a>>16==0xc0a8){
            result=a;
            localInterface=if_nametoindex(p->ifa_name);
            if(!strcmp(p->ifa_name,"en0"))break;
        }
    }
    freeifaddrs(list);
    return result;
}
// The LAN table is an open invitation. Advertise its existing short code
// on the same interface used by the TCP listener, only until seats lock.
struct Discovery {
    DNSServiceRef advert=nullptr,browser=nullptr;
    uint32_t rooms[32]{};
    bool failed=false;
    static void closeRef(DNSServiceRef &ref) {
        if(ref)DNSServiceRefDeallocate(ref);
        ref=nullptr;
    }
    void stop() {
        closeRef(browser);
        closeRef(advert);
        *this={};
    }
    static const char *service() {
#ifdef SHARDS_TEST
        if(testOnly)return "_ssplaytest._tcp";
#endif
        return "_shardstable._tcp";
    }
    void publish(uint32_t code) {
        char name[48];
        snprintf(name,sizeof(name),"Shards-v%u-%09u",version,code);
        DNSServiceRef ref=nullptr;
        if(DNSServiceRegister(&ref,0,localInterface,name,service(),"local.",nullptr,htons(port),0,nullptr,nullptr,nullptr)==0)
            advert=ref;
    }
    static void event(DNSServiceRef,DNSServiceFlags flags,uint32_t,DNSServiceErrorType err,
                      const char *name,const char*,const char*,void *data) {
        auto &self=*static_cast<Discovery*>(data);
        if(err){self.failed=true;return;}
        unsigned v,code;
        char trailing;
        if(sscanf(name,"Shards-v%3u-%9u%c",&v,&code,&trailing)!=2 || v!=version ||
            code<1100000 || code>=255000000 || code%1000000<100000)return;
        uint32_t *free=nullptr;
        for(auto &n:self.rooms){
            if(n==code){if(!(flags&kDNSServiceFlagsAdd))n=0;return;}
            if(!n&&!free)free=&n;
        }
        if(free && (flags&kDNSServiceFlagsAdd))*free=code;
    }
    int list(uint32_t *out,int max) {
        if(!browser && !failed){
            DNSServiceRef ref=nullptr;
            if(!chooseAddress() || DNSServiceBrowse(&ref,0,localInterface,service(),"local.",event,this)!=0)
                failed=true;
            else browser=ref;
        }
        if(failed)return -1;
        pollfd fd{DNSServiceRefSockFD(browser),POLLIN,0};
        if(poll(&fd,1,0)>0 && DNSServiceProcessResult(browser)!=0)failed=true;
        if(failed)return -1;
        int n=0;
        for(auto code:rooms)if(code && n<max)out[n++]=code;
        return n;
    }
} discovery;
bool transient(){return errno==EAGAIN || errno==EWOULDBLOCK || errno==EINTR;}

struct Peer {
    int fd=-1;
    int role=0;
    bool connecting=false,lost=false;
    // The receive cursor spans any number of short reads. Reserve a final
    // record so the reason for leaving follows every accepted snapshot.
    static constexpr size_t payload=4096;
    static constexpr size_t record=sizeof(Header)+payload;
    uint8_t rx[record],tx[16*record];
    size_t got=0,remaining=0,offset=0;
    Clock::time_point received,progress;

    void drop(){
        if(fd>=0)close(fd);
        *this=Peer{};
    }
    void flush(){
        if(!remaining)return;
        auto n=send(fd,tx+offset,remaining,0);
        if(n>0){offset+=size_t(n);remaining-=size_t(n);progress=Clock::now();}
        else if(n==0 || !transient())lost=true;
    }
    void write(Packet kind,const void *data,size_t size,bool final=false){
        const size_t total=sizeof(Header)+size;
        const size_t limit=sizeof(tx)-(final?0:record);
        if(size>payload || total+remaining>limit) {
            fprintf(stderr,"LAN seat %d exceeded send queue (%zu bytes pending)\n",role,remaining);
            lost=true;
            return;
        }
        if(!remaining){offset=0;progress=Clock::now();}
        else if(offset+remaining+total>sizeof(tx)){
            memmove(tx,tx+offset,remaining);
            offset=0;
        }
        Header h{htonl(magic),htons(uint16_t(size)),kind,version};
        auto *target=tx+offset+remaining;
        memcpy(target,&h,sizeof(h));
        memcpy(target+sizeof(h),data,size);
        remaining+=total;
        flush();
    }
    int read(Packet kind,void *data,size_t size){
        if(size>payload)return -1;
        while(got<sizeof(Header)+size) {
            const auto target=got<sizeof(Header)?sizeof(Header):sizeof(Header)+size;
            auto n=recv(fd,rx+got,target-got,0);
            if(n<=0)return n<0 && transient()?0:-1;
            got+=size_t(n);
            if(got==sizeof(Header)){
                Header h;
                memcpy(&h,rx,sizeof(h));
                if(ntohl(h.magic)!=magic || h.version!=version || h.kind!=kind || ntohs(h.bytes)!=size)return -1;
            }
        }
        memcpy(data,rx+sizeof(Header),size);
        got=0;received=Clock::now();
        return 1;
    }
};
struct Table {
    bool host=false;
    int listener=-1;
    uint32_t address=0,pin=0;
    Peer peers[2];
} table;

}

#ifdef SHARDS_TEST
extern "C" void net_test_loopback(){testOnly=true;}
#endif
extern "C" int net_browse(uint32_t *out,int count){
    if(!count){discovery.stop();return 0;}
    return discovery.list(out,count);
}
extern "C" void net_drop(int slot){table.peers[slot].drop();}
extern "C" int net_promote(){
    // The first connection may still be completing its handshake. Only
    // transfer the other live stream after the first socket has gone.
    if(table.peers[0].fd>=0)return 0;
    table.peers[0]=table.peers[1];
    table.peers[0].role=2;
    table.peers[1]=Peer{};
    return 1;
}
extern "C" void net_drain(){
    discovery.stop();
    if(table.listener>=0){close(table.listener);table.listener=-1;}
    for(auto &p:table.peers)if(p.fd>=0){
        // An immediate close can reset a slower peer still reading the
        // preceding frames. Keep its socket until the return walk ends.
        if(!p.role || p.lost)p.drop();
        else p.flush();
    }
}
extern "C" int net_lock(){
    // A third player may have connected on the same frame as a duo click.
    // Finish the login before committing the number of seats.
    for(auto &p:table.peers)if(p.fd>=0 && !p.role)return 0;
    discovery.stop();
    close(table.listener);
    table.listener=-1;
    return 1;
}
extern "C" void net_close(){
    discovery.stop();
    if(table.listener>=0)close(table.listener);
    table.listener=-1;
    for(auto &p:table.peers)p.drop();
}
extern "C" int net_open(int server,uint32_t code){
    net_close();table.host=server!=0;
    table.address=chooseAddress();
    if(!table.address)return -1;
    sockaddr_in addr{};addr.sin_family=AF_INET;addr.sin_port=htons(port);addr.sin_len=sizeof(addr);
    int fd=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);
    if(fd<0)return -1;
    if(!configure(fd)){close(fd);return -1;}
    if(table.host){
        table.listener=fd;addr.sin_addr.s_addr=htonl(table.address);
        int on=1;
        if(setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&on,sizeof(on)) ||
           bind(fd,(sockaddr*)&addr,sizeof(addr)) || listen(fd,2)){net_close();return -1;}
        table.pin=100000+arc4random_uniform(900000);
#ifdef SHARDS_TEST
        if(testOnly)table.pin=123456;
#endif
        const uint32_t room=(table.address&255)*1000000+table.pin;
        discovery.publish(room);
        return int(room);
    }
    auto &p=table.peers[0];
    p.fd=fd;
    const auto last=code/1000000;
    if(last==0 || last>254){net_close();return -1;}
    table.pin=code%1000000;
    addr.sin_addr.s_addr=htonl((table.address&0xffffff00)|last);
    if(connect(fd,(sockaddr*)&addr,sizeof(addr))<0 && errno!=EINPROGRESS){net_close();return -1;}
    p.connecting=true;p.received=Clock::now();
    return 0;
}
extern "C" int net_accept(){
    sockaddr_in peer{};socklen_t n=sizeof(peer);
    int fd=accept(table.listener,(sockaddr*)&peer,&n);
    if(fd<0)return transient() || errno==ECONNABORTED?0:-1;
    if((ntohl(peer.sin_addr.s_addr)>>8)==(table.address>>8) && configure(fd)){
        for(auto &p:table.peers)if(p.fd<0){
            p.fd=fd;p.received=Clock::now();
            return 1;
        }
    }
    close(fd);
    return 0;
}
// 0 = empty or logging in, -1 = disconnected, 2/3 = authenticated role.
extern "C" int net_status(int slot){
    auto &p=table.peers[slot];
    if(p.fd<0)return 0;
    const auto now=Clock::now();
    if(now-p.received>(p.role?18s:8s) || (p.remaining && now-p.progress>8s))return -1;
    if(p.connecting){
        pollfd event{p.fd,POLLOUT,0};
        const int ready=poll(&event,1,0);
        if(ready<=0)return ready==0 || errno==EINTR?0:-1;
        int err=0;socklen_t len=sizeof(err);
        if(getsockopt(p.fd,SOL_SOCKET,SO_ERROR,&err,&len)||err)return -1;
        p.connecting=false;
        const uint32_t login=htonl(table.pin);
        p.write(Packet::hello,&login,sizeof(login));
    }
    p.flush();
    if(p.lost)return -1;
    if(p.role)return p.role;
    uint32_t value;
    int received=p.read(table.host?Packet::hello:Packet::seat,&value,sizeof(value));
    if(received<=0)return received;
    value=ntohl(value);
    if(table.host){
        if(value!=table.pin)return -1;
        p.role=slot+2;
        const uint32_t ok=htonl(p.role);
        p.write(Packet::seat,&ok,sizeof(ok));
    }else{
        if(value!=2 && value!=3)return -1;
        p.role=int(value);
    }
    printf("LAN authenticated role=%s protocol=%u seat=%d\n",table.host?"host":"guest",version,p.role-1);
    return p.role;
}
extern "C" void net_write(int slot,const void *p,unsigned n,int final){table.peers[slot].write(table.host?Packet::table:Packet::move,p,n,final!=0);}
extern "C" int net_read(int slot,void *p,unsigned n){return table.peers[slot].read(table.host?Packet::move:Packet::table,p,n);}

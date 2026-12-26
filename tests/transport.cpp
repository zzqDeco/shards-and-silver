// Exercise the production byte stream with local socket pairs. No port,
// LAN address or real game session participates in these tests.
#include "../src/lan.cpp"
#include "game_constants.h"
#include <cassert>
#include <array>
#include <algorithm>

static int channel(Peer &local) {
    int fds[2];
    assert(!socketpair(AF_UNIX,SOCK_STREAM,0,fds));
    for(int fd:fds)assert(fcntl(fd,F_SETFL,O_NONBLOCK)==0);
    local.fd=fds[0];local.received=Clock::now();
    return fds[1];
}

static void addressing() {
    const Network small{0xc0a8012a,0xffffff00};
    assert(!small.host(0xc0a80100) && !small.host(0xc0a801ff) && !small.host(0xc0a8022a));
    assert(destination(small,35,0)==0xc0a80123); // Legacy manual code.
    assert(!validCode(99999) && !validCode(256100000));
    for(const Network local : {Network{0x0a180421,0xffff0000},Network{0x0a180421,0xfffffc00}}) {
        assert(!local.host(local.address&local.mask));
        assert(!local.host(local.address|~local.mask));
        for(const uint32_t host : {0x0a180500u,0x0a1806ffu}) {
            const uint32_t code=(host&255)*1000000+638249;
            assert(validCode(code) && local.host(host));
            char name[48];
            snprintf(name,sizeof(name),"Shards-v%u-%09u",version,code);
            Discovery found;
            Discovery::event(nullptr,kDNSServiceFlagsAdd,0,0,name,nullptr,nullptr,&found);
            assert(found.rooms[0]==code);
            auto txt=addressRecord(host);
            Discovery::address(nullptr,0,0,0,nullptr,nullptr,htons(port),txt.size(),txt.data(),&found);
            assert(found.resolved && destination(local,code/1000000,found.resolvedAddress)==host);
            assert(!destination(local,code/1000000,host^1));
            assert(!destination(local,code/1000000,host^0x10000));
            Discovery::event(nullptr,0,0,0,name,nullptr,nullptr,&found);
            assert(!found.rooms[0]);
        }
    }
    const Network campus{0x0a180421,0xfffffc00};
    assert(!campus.host(0x0a18082a));
    // Reject a registration error, malformed address or unexpected port.
    Discovery found;
    Discovery::registered(nullptr,0,kDNSServiceErr_NameConflict,nullptr,nullptr,nullptr,&found);
    assert(found.failed);
    const auto txt=addressRecord(0x0a180500);
    Discovery::address(nullptr,0,0,0,nullptr,nullptr,htons(port+1),txt.size(),txt.data(),&found);
    Discovery::address(nullptr,0,0,0,nullptr,nullptr,htons(port),3,txt.data(),&found);
    assert(!found.resolvedAddress);
    table.host=true;
    assert(!net_lock());
    int fds[2];
    assert(!socketpair(AF_UNIX,SOCK_STREAM,0,fds));
    table.listener=fds[0];
    assert(net_lock() && !net_lock());
    close(fds[1]);
    puts("PASS Bonjour code/address roundtrip on /16 and /22 including .0 and .255, subnet boundaries, single listener close");
}
static void handshake() {
    table.host=true;table.pin=491307;
    int owner=channel(table.peers[0]);
    table.peers[0].role=2;
    for(int fault=0;fault<5;fault++){
        int peer=channel(table.peers[1]);
        Header h{htonl(magic),htons(4),Packet::hello,version};
        auto value=htonl(table.pin);
        if(fault==0)h.version--;
        if(fault==1)h.kind=Packet::move;
        if(fault==2)h.bytes=htons(7);
        if(fault==3)value++;
        for(size_t i=0;i<sizeof(h);i++){
            assert(send(peer,reinterpret_cast<char*>(&h)+i,1,0)==1);
            if(i+1<sizeof(h))assert(net_status(1)==0);
        }
        assert(send(peer,&value,4,0)==4);
        assert(net_status(1)==(fault==4?3:-1));
        assert(net_status(0)==2);
        if(fault<4){net_drop(1);close(peer);continue;}
        net_drop(0);
        assert(net_promote(1,0)==1 && net_status(0)==2);
        close(peer);
    }
    close(owner);net_close();
    puts("PASS fragmented hello, wrong version/type/length/PIN isolated, new admission and promotion");
}

static void eastSeatReply() {
    for(const uint8_t eastKey : {uint8_t(0),uint8_t(2),uint8_t(3)}) {
        for(int slot=0;slot<3;slot++) {
            table.host=true;table.pin=491307;table.east=eastKey;
            int guestFd=channel(table.peers[slot]);
            Header hello{htonl(magic),htons(4),Packet::hello,version};
            const uint32_t pin=htonl(table.pin);
            assert(send(guestFd,&hello,sizeof(hello),0)==sizeof(hello));
            assert(send(guestFd,&pin,sizeof(pin),0)==sizeof(pin));
            assert(net_status(slot)==slot+2);

            Header replyHeader{};
            uint32_t seatWord=0;
            assert(recv(guestFd,&replyHeader,sizeof(replyHeader),0)==sizeof(replyHeader));
            assert(recv(guestFd,&seatWord,sizeof(seatWord),0)==sizeof(seatWord));
            assert(ntohl(replyHeader.magic)==magic && replyHeader.version==version &&
                   replyHeader.kind==Packet::seat && ntohs(replyHeader.bytes)==4);
            const uint32_t expected=(uint32_t(eastKey)<<8)|uint32_t(slot+2);
            assert(ntohl(seatWord)==expected);
            close(guestFd);net_close();

            table.host=false;table.east=0;
            int hostFd=channel(table.peers[0]);
            assert(send(hostFd,&replyHeader,sizeof(replyHeader),0)==sizeof(replyHeader));
            assert(send(hostFd,&seatWord,sizeof(seatWord),0)==sizeof(seatWord));
            assert(net_status(0)==int(expected));
            assert(table.east==eastKey && table.peers[0].role==slot+2);
            assert(net_status(0)==slot+2);
            close(hostFd);net_close();
        }
    }
    for(const uint32_t bad : {0x10002u,0x0201u,0x0205u}) {
        table.host=false;table.east=0;
        int hostFd=channel(table.peers[0]);
        Header replyHeader{htonl(magic),htons(4),Packet::seat,version};
        const uint32_t seatWord=htonl(bad);
        assert(send(hostFd,&replyHeader,sizeof(replyHeader),0)==sizeof(replyHeader));
        assert(send(hostFd,&seatWord,sizeof(seatWord),0)==sizeof(seatWord));
        assert(net_status(0)==-1);
        close(hostFd);net_close();
    }
    puts("PASS East (table.east << 8) | role seat reply on host/guest and invalid seat rejection");
}

static void stream() {
    Peer sender{},reader{};
    reader.fd=channel(sender); sender.role=2;
    int capacity=2048;
    assert(!setsockopt(sender.fd,SOL_SOCKET,SO_SNDBUF,&capacity,sizeof(capacity)));
    std::array<uint8_t,wire::snapshotBytes> data{},received{};
    for(unsigned i=1;i<=24;i++) {
        data.fill(i);
        sender.write(Packet::table,data.data(),data.size(),i==24);
    }
    assert(sender.remaining && !sender.lost);
    unsigned next=1;
    for(int tick=0;tick<200 && next<=24;tick++) {
        sender.flush();
        int status=reader.read(Packet::table,received.data(),received.size());
        assert(status!=-1);
        if(status==1) {
            assert(std::all_of(received.begin(),received.end(),[=](uint8_t b){return b==next;}));
            next++;
        }
    }
    assert(next==25 && !sender.remaining && !sender.lost);
    puts("PASS 24 queued snapshots including final departure, ordered and byte exact after backpressure");
    for(int i=0;i<100 && !sender.lost;i++) sender.write(Packet::table,data.data(),data.size());
    assert(sender.lost);
    puts("PASS bounded queue reports stalled peer instead of dropping a record");
    sender.drop();reader.drop();
}
int main(){addressing();handshake();eastSeatReply();stream();}

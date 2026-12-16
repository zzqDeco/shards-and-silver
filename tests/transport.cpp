// Exercise the production byte stream with local socket pairs. No port,
// LAN address or real game session participates in these tests.
#include "../src/lan.cpp"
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

static void stream() {
    Peer sender{},reader{};
    reader.fd=channel(sender); sender.role=2;
    int capacity=2048;
    assert(!setsockopt(sender.fd,SOL_SOCKET,SO_SNDBUF,&capacity,sizeof(capacity)));
    std::array<uint8_t,1684> data{},received{};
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
int main(){handshake();stream();}

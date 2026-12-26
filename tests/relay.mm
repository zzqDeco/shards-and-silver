// Drive the real decoder, timeout and authentication completion paths. No
// network tasks, app windows or on-disk credentials participate in this test.
#define SHARDS_TEST
#include "../src/relay.mm"
#include <cassert>
#include "editors.inl"

@interface RelayFixture : SSRelay
- (BOOL)feed:(const void *)bytes count:(size_t)count;
- (void)configureCasual:(uint8_t)key;
- (void)queueDeparture;
- (BOOL)hasSession;
@end

@implementation RelayFixture
- (instancetype)init {
    if ((self = [super init])) {
        ranked=YES;
        inbox[0]=[NSMutableArray array];
    }
    return self;
}
- (void)configureCasual:(uint8_t)key {
    ranked=NO;
    tableKey=key;
    for (auto &queue : inbox) queue=[NSMutableArray array];
}
- (BOOL)feed:(const void *)bytes count:(size_t)count {
    if ([self accept:[NSData dataWithBytes:bytes length:count]]) return YES;
    [self stop];
    return NO;
}
- (void)queueDeparture {
    ranked=NO;
    seat=1;
    outbox=[NSMutableArray arrayWithObject:[NSData data]];
    session=[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration
                                         delegate:self delegateQueue:nil];
}
- (BOOL)hasSession { return session!=nil; }
@end

static RelayFixture *seated() {
    RelayFixture *visit=[RelayFixture new];
    uint8_t role[11]={'S',2,12};
    assert([visit feed:role count:sizeof(role)]);
    assert([visit status]==5 && [visit matchID]==12);
    return visit;
}

static void receipts() {
    uint32_t fields[6]={7};
    RelayFixture *visit=seated();
    uint8_t snapshot[wire::snapshotBytes]={};
    assert([visit feed:snapshot count:sizeof(snapshot)]);
    assert([visit read:0 into:snapshot length:sizeof(snapshot)]==1);
    assert([visit progress:fields]==0 && fields[0]==7);
    uint8_t legacy[13]={'T'};
    assert([visit feed:legacy count:sizeof(legacy)]);
    assert([visit progress:fields]==2 && fields[0]==0 && fields[5]==0);

    visit=seated();
    uint8_t detailed[18]={'T',10,0,0,0,21,0,0,0,4,0,0,0,8,17};
    assert([visit feed:detailed count:sizeof(detailed)]);
    assert([visit feed:snapshot count:sizeof(snapshot)]);
    [visit stop];
    assert([visit status]==5);
    assert([visit read:0 into:snapshot length:sizeof(snapshot)]==1);
    assert([visit progress:fields]==2);
    assert(fields[0]==10 && fields[1]==21 && fields[2]==4 && fields[3]==8 && fields[4]==17 && fields[5]==1);

    visit=seated();
    detailed[13]=0x80;
    assert(![visit feed:detailed count:sizeof(detailed)]);
    assert([visit progress:fields]==-1 && fields[1]==21);
    puts("PASS delayed, zero-valued and detailed receipts, close after final frame, invalid forfeiture mask");
}

static void lifecycle() {
    RelayFixture *visit=[RelayFixture new];
    [visit open:nil layout:0 operation:'U' reference:12];
    assert([visit status]==-1 && ![visit hasSession]);
    visit=[RelayFixture new];
    [visit expireHello];
    assert([visit status]==-1);
    visit=seated();
    [visit expireHello];
    assert([visit status]==5);
    [visit stop];
    uint8_t frame[wire::snapshotBytes]={};
    assert([visit status]==5 && [visit read:0 into:frame length:sizeof(frame)]==-1);
    visit=seated();
    uint8_t pause[2]={'P',1};
    assert([visit feed:pause count:2]);
    pause[1]=0;
    assert([visit feed:pause count:2]);
    uint32_t fields[6]={};
    assert([visit progress:fields]==1 && [visit progress:fields]==0);
    for (char reply : {'D','X','U'}) {
        visit=[RelayFixture new];
        assert(![visit feed:&reply count:1]);
        assert([visit status]==(reply=='U' ? -1 : -2));
    }

    visit=[RelayFixture new];
    [visit queueDeparture];
    [visit leave];
    assert([visit hasSession]);
    for(int i=0;i<200 && [visit hasSession];++i)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    assert(![visit hasSession]);
    puts("PASS missing URL, hello deadline, pause boundary, terminal vs transient errors, bounded departure drain");
}

static void privateHands() {
    auto makeHand = [](uint8_t key, uint8_t seatNum) {
        NSMutableData *buf=[NSMutableData dataWithLength:512];
        auto *p=(uint8_t *)buf.mutableBytes;
        memcpy(p,"MJ\x01",3);
        p[3]=key;
        p[20]=seatNum;
        p[21]=0x5a;
        return buf;
    };

    // Ranked seat 2 with tableKey=7: matching 512-byte MJ\x01 frame is accepted and readable.
    RelayFixture *visit=[RelayFixture new];
    uint8_t role[11]={'S',2,12,0,0,0,0,0,0,0,7};
    assert([visit feed:role count:sizeof(role)]);
    NSData *good=makeHand(7,2);
    assert([visit feed:good.bytes count:good.length]);
    uint8_t out[512]={};
    assert([visit read:0 into:out length:sizeof(out)]==1 && memcmp(out,good.bytes,sizeof(out))==0);

    // Ranked seat 1 also receives private hands.
    visit=[RelayFixture new];
    uint8_t role1[11]={'S',1,12,0,0,0,0,0,0,0,7};
    assert([visit feed:role1 count:sizeof(role1)]);
    NSData *seat1Good=makeHand(7,1);
    assert([visit feed:seat1Good.bytes count:seat1Good.length]);
    assert([visit read:0 into:out length:sizeof(out)]==1 && memcmp(out,seat1Good.bytes,sizeof(out))==0);

    // Casual host (seat 1, !ranked) accepts matching 512-byte MJ\x01 private hand on slot 0,
    // while rejecting mismatched key/seat/size.
    visit=[RelayFixture new];
    [visit configureCasual:7];
    uint8_t casualSeat1[2]={'S',1};
    assert([visit feed:casualSeat1 count:sizeof(casualSeat1)]);
    assert([visit feed:seat1Good.bytes count:seat1Good.length]);
    assert([visit read:0 into:out length:sizeof(out)]==1 && memcmp(out,seat1Good.bytes,sizeof(out))==0);
    NSData *casualWrongSeat=makeHand(7,2);
    assert(![visit feed:casualWrongSeat.bytes count:casualWrongSeat.length]);

    // Wrong tableKey rejected.
    visit=[RelayFixture new];
    assert([visit feed:role count:sizeof(role)]);
    NSData *wrongKey=makeHand(8,2);
    assert(![visit feed:wrongKey.bytes count:wrongKey.length]);

    // Wrong seat rejected.
    visit=[RelayFixture new];
    assert([visit feed:role count:sizeof(role)]);
    NSData *wrongSeat=makeHand(7,3);
    assert(![visit feed:wrongSeat.bytes count:wrongSeat.length]);

    // Wrong magic rejected.
    visit=[RelayFixture new];
    assert([visit feed:role count:sizeof(role)]);
    NSMutableData *wrongMagic=[good mutableCopy];
    ((uint8_t *)wrongMagic.mutableBytes)[2]=2;
    assert(![visit feed:wrongMagic.bytes count:wrongMagic.length]);

    // Wrong sizes (511 and 513 bytes) rejected.
    visit=[RelayFixture new];
    assert([visit feed:role count:sizeof(role)]);
    assert(![visit feed:good.bytes count:511]);
    visit=[RelayFixture new];
    assert([visit feed:role count:sizeof(role)]);
    uint8_t oversize[513]={};
    memcpy(oversize,good.bytes,512);
    assert(![visit feed:oversize count:sizeof(oversize)]);

    puts("PASS 512-byte MJ\\x01 private hand frame acceptance and key/seat/magic/size rejection");
}

static void credentialLoss() {
    assert(!testLoginRoot);
    RelayFixture *visit=[RelayFixture new];
    assert(![visit feed:"I" count:1]);
    current=visit;
    request={0,'R',10,false,false};
    playerSession=@"session-only";
    assert(relay_status()==-3 && !account_signed_in());

    playerSession=@"old";
    deviceToken=@"synthetic";
    renewing=true;
    assert(relay_status()==0);
    renewed(visit,deviceToken,503,nil);
    assert(!renewing && relay_status()==-1 && account_signed_in() && deviceToken);

    request={0,'U',12,false,false};
    renewing=true;
    renewed(visit,deviceToken,401,nil);
    assert(!renewing && !deviceToken && !account_signed_in() && relay_status()==-3);

    // The test intentionally supplies no storage. A rejected login still
    // clears memory while the failed local deletion remains retryable.
    assert(pendingRemoval && status==ClearFailed);
    pendingRemoval=nil;
    status=Ready;
    playerSession=@"new-login";
    deviceToken=@"other-device";
    renewed(visit,@"synthetic",401,nil);
    assert(account_signed_in() && [playerSession isEqual:@"new-login"]);
    request.retried=true;
    assert(relay_status()==-3 && !account_signed_in() && !deviceToken);

    // Overlapping relay_open() during renewing must reconnect immediately with the fresh session.
    NSString *dev=[@"d" stringByPaddingToLength:43 withString:@"e" startingAtIndex:0];
    NSString *fresh=[@"s" stringByPaddingToLength:43 withString:@"t" startingAtIndex:0];
    NSString *fresh2=[@"u" stringByPaddingToLength:43 withString:@"v" startingAtIndex:0];
    pendingRemoval=nil;
    status=Ready;
    playerSession=@"old";
    deviceToken=dev;
    RelayFixture *rejected=[RelayFixture new];
    RelayFixture *replacement=[RelayFixture new];
    current=replacement;
    request={0,'P',0,false,false};
    renewing=true;
    renewed(rejected,dev,200,@{@"session":fresh});
    assert(!renewing && [playerSession isEqual:fresh] && request.retried &&
           current!=nil && current!=replacement);

    // A casual ('S') socket opened during renewing must not be torn down.
    RelayFixture *casual=[RelayFixture new];
    current=casual;
    request={0,'S',0,false,false};
    renewing=true;
    renewed(rejected,dev,200,@{@"session":fresh2});
    assert(!renewing && [playerSession isEqual:fresh2] && !request.retried && current==casual);

    // Closing the relay during renewing updates playerSession without reconnecting.
    relay_close();
    renewing=true;
    renewed(rejected,dev,200,@{@"session":fresh});
    assert(!renewing && [playerSession isEqual:fresh] && current==nil);

    clearLogin();
    status=Ready;
    puts("PASS expired queue session, transient refresh failure, 401, account switch, second rejection and renewal coalescing");
}

int main() {
    @autoreleasepool {
        testEditors();
        receipts();
        lifecycle();
        privateHands();
        credentialLoss();
    }
}

// Drive the real decoder, timeout and authentication completion paths. No
// network tasks, app windows or on-disk credentials participate in this test.
#define SHARDS_TEST
#include "../src/relay.mm"
#include <cassert>
#include "editors.inl"

@interface RelayFixture : SSRelay
- (BOOL)feed:(const void *)bytes count:(size_t)count;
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
    relay_close();
    puts("PASS expired queue session, transient refresh failure, 401, account switch and second rejection");
}

int main() {
    @autoreleasepool {
        testEditors();
        receipts();
        lifecycle();
        credentialLoss();
    }
}

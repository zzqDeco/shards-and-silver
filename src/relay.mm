#import <Foundation/Foundation.h>

static NSString *playerSession;
// Non-secret, single-use hint returned by the server after authentication.
// Rejoining still requires the session and an exact match on the server.
static uint64_t resumeMatch;
static uint32_t resumeLayout, resumeRole;
extern "C" uint64_t account_resume(uint32_t *layout,uint32_t *role) {
    *layout=resumeLayout;
    *role=resumeRole;
    const auto match=resumeMatch;
    resumeMatch=0;
    return match;
}

static NSURL *endpoint() {
    NSString *url = [NSProcessInfo.processInfo.environment objectForKey:@"SHARDS_ONLINE_URL"];
    if (!url.length) url = [NSBundle.mainBundle objectForInfoDictionaryKey:@"ShardsOnlineURL"];
    if (!url.length) return nil;
    NSURL *u = [NSURL URLWithString:url];
    if (!u.host.length || u.user || u.password || u.query || u.fragment ||
        ![u.path isEqualToString:@"/shards/v1/play"]) return nil;
#ifdef SHARDS_TEST
    if ([u.scheme isEqualToString:@"ws"] && [u.host isEqualToString:@"127.0.0.1"]) return u;
#endif
    return [u.scheme isEqualToString:@"wss"] ? u : nil;
}

// The game thread owns the active relay. Each asynchronous callback retains
// only its own visit, so a late close cannot affect the next trip to the table.
@interface SSRelay : NSObject <NSURLSessionTaskDelegate> {
    NSURLSession *session;
    NSURLSessionWebSocketTask *socket;
    NSMutableArray<NSData *> *inbox[3];
    NSMutableArray<NSData *> *outbox;
    int seat, waiting;
    BOOL failed, leaving, ranked, paused, single, ended, login;
    uint64_t game;
    uint32_t receipt[6];
}
- (void)open:(NSURL *)url layout:(uint8_t)layout operation:(uint8_t)op reference:(uint64_t)ref;
- (int)status;
- (void)send:(NSData *)data;
- (int)read:(int)slot into:(void *)dst length:(unsigned)n;
- (void)leave;
@end

@implementation SSRelay

- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))complete {
    complete(nil);
}

- (void)open:(NSURL *)url layout:(uint8_t)layout operation:(uint8_t)op reference:(uint64_t)ref {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPShouldSetCookies = NO;
    config.URLCredentialStorage = nil;
    config.timeoutIntervalForRequest = 12;
    session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil];
    for (auto &queue : inbox) queue = [NSMutableArray array];
    outbox = [NSMutableArray array];
    if (op!='S') {
        NSURLComponents *rankedURL=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        rankedURL.path=@"/shards/v1/ranked";
        url=rankedURL.URL;
    }
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:url];
    if (op!='S' && playerSession)
        [request setValue:[@"Bearer " stringByAppendingString:playerSession] forHTTPHeaderField:@"Authorization"];
    if (op=='R'||op=='U') [request setValue:@"2" forHTTPHeaderField:@"X-Shards-Results"];
    socket = [session webSocketTaskWithRequest:request];
    socket.maximumMessageSize = 1684;
    [socket resume];
    ranked = op == 'R' || op == 'U';
    single = op == 'P' || op == 'G';
    uint8_t hello[12] = {'S',op,11,layout};
    memcpy(hello+4, &ref, 8);
    [self send:[NSData dataWithBytes:hello length:op == 'P' || op == 'S' ? 4 : 12]];
    [self receive];
}

- (void)finish {
    [socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    [session invalidateAndCancel];
}

- (void)stop {
    failed = YES;
    [self finish];
}

- (BOOL)accept:(NSData *)data {
    const auto *b = (const uint8_t *)data.bytes;
    if ((single || ranked) && data.length == 1 && b[0]=='I') {login=YES;return NO;}
    if (single) {
        if (data.length != 98 || b[0] != 'A') return NO;
        [inbox[0] addObject:data];
        return YES;
    }
    if (ranked && data.length == 1 && b[0] == 'D') {
        ended = YES;
        return NO;
    }
    if (seat == 0) {
        if (data.length < 2 || b[1] == 0) return NO;
        if (b[0] == 'W' && data.length == 2 && b[1] <= 3) waiting = b[1];
        else if (b[0] == 'S' && data.length == (ranked ? 10 : 2) && b[1] <= 4) {
            if (ranked) {
                memcpy(&game,b+2,8);
                if (!game) return NO;
            }
            seat = b[1];
        } else return NO;
        return YES;
    }
    if (ranked && (data.length == 13 || data.length == 18) && b[0] == 'T') {
        memcpy(receipt,b+1,12);
        if (data.length == 18) {
            receipt[3]=b[13];
            memcpy(&receipt[4],b+14,4);
            receipt[5]=1;
        }
        paused=NO;
        return YES;
    }
    if (ranked && data.length == 2 && b[0] == 'P') {
        paused = b[1] != 0;
        return YES;
    }
    unsigned slot = 0;
    if (seat == 1 && !ranked) {
        if (data.length != 44 || (b[0] < 2 || b[0] > 4)) return NO;
        slot = b[0]-2;
    } else if (data.length != 1684) return NO;
    if (inbox[slot].count >= 64) return NO;
    [inbox[slot] addObject:data];
    return YES;
}

- (void)receive {
    [socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *msg,NSError *error){
        @synchronized(self) {
            if (self->leaving || self->failed) return;
            if (error || ![self accept:msg.data]) {
                [self stop];
                return;
            }
            if (!self->single) [self receive];
        }
    }];
}

- (void)flush {
    if (failed) return;
    if (!outbox.count) {
        if (leaving) [self finish];
        return;
    }
    auto *msg = [[NSURLSessionWebSocketMessage alloc] initWithData:outbox.firstObject];
    [socket sendMessage:msg completionHandler:^(NSError *error) {
        @synchronized(self) {
            if (error) { [self stop]; return; }
            [self->outbox removeObjectAtIndex:0];
            [self flush];
        }
    }];
}

- (void)send:(NSData *)data {
    @synchronized(self) {
        if (failed || leaving) return;
        if (outbox.count >= 64) { [self stop]; return; }
        [outbox addObject:data];
        if (outbox.count == 1) [self flush];
    }
}

- (int)status {
    @synchronized(self) { return login ? -3 : failed ? -1 : (seat ? seat+3 : waiting); }
}

- (int)read:(int)slot into:(void *)dst length:(unsigned)n {
    @synchronized(self) {
        NSData *data = inbox[slot].firstObject;
        if (login) return -3;
        if (!data) return ended ? -2 : failed ? -1 : 0;
        if (data.length != n) return -1;
        [data getBytes:dst length:n];
        [inbox[slot] removeObjectAtIndex:0];
        return 1;
    }
}

- (uint64_t)matchID {
    @synchronized(self) { return game; }
}
- (int)progress:(uint32_t *)dst {
    @synchronized(self) { memcpy(dst,receipt,sizeof(receipt)); return paused; }
}

- (void)leave {
    @synchronized(self) {
        leaving = YES;
        if (!seat || !outbox.count) [self finish];
    }
}
@end

#include "account.inl"

static SSRelay *current;
static struct {
    unsigned layout,op;
    uint64_t reference;
    bool retried;
} request;

static void connectRelay() {
    [current leave];
    current=[SSRelay new];
    [current open:endpoint() layout:request.layout operation:request.op reference:request.reference];
}

// The authority sends I only before accepting a hello. Retry that original
// hello once, never an accepted move, a socket close or an ambiguous error.
static int authenticated(int result) {
    if(result!=-3)return result;
    if(!deviceToken){playerSession=nil;return -3;}
    if(request.retried)return -1;
    if(renewing)return 0;
    renewing=true;
    SSRelay *rejected=current;
    NSString *device=deviceToken;
    accountPost(@"login",@{},device,^(NSInteger http,NSDictionary *reply){
        if(deviceToken!=device)return; // signed out or switched during the request
        renewing=false;
        if(http==401){
            forgetDevice(device);
            clearLogin();
            status=Ready;
            return;
        }
        if(current==rejected)request.retried=true;
        if(http!=200 || !validToken(reply[@"session"]))return;
        playerSession=reply[@"session"];
        if(current==rejected)connectRelay();
    });
    return 0;
}

extern "C" int relay_configured() {
    static const bool available = endpoint() != nil;
    return available;
}
extern "C" void relay_open(unsigned layout, unsigned op, uint64_t reference) {
    if(renewing && current && op=='U' && request.op==op && request.reference==reference)return;
    request={layout,op,reference,false};
    connectRelay();
}
extern "C" uint64_t relay_match() { return [current matchID]; }
extern "C" int relay_progress(uint32_t *dst) { return [current progress:dst]; }
extern "C" int relay_status() { return authenticated([current status]); }
extern "C" int relay_read(int slot,void *p,unsigned n) {
    return authenticated([current read:slot into:p length:n]);
}
extern "C" void relay_write(const void *p,unsigned n) {
    @autoreleasepool { [current send:[NSData dataWithBytes:p length:n]]; }
}
extern "C" void relay_close() {
    [current leave];
    current = nil;
}

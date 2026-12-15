#import <Foundation/Foundation.h>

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
    NSMutableArray<NSData *> *inbox[2];
    NSMutableArray<NSData *> *outbox;
    int seat, waiting;
    BOOL failed, leaving;
}
- (void)open:(NSURL *)url layout:(uint8_t)layout;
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

- (void)open:(NSURL *)url layout:(uint8_t)layout {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPShouldSetCookies = NO;
    config.URLCredentialStorage = nil;
    config.timeoutIntervalForRequest = 12;
    session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil];
    inbox[0] = [NSMutableArray array];
    inbox[1] = [NSMutableArray array];
    outbox = [NSMutableArray array];
    socket = [session webSocketTaskWithURL:url];
    socket.maximumMessageSize = 1544;
    [socket resume];
    const uint8_t hello[] = {'S','S',10,layout};
    [self send:[NSData dataWithBytes:hello length:sizeof(hello)]];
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
    if (seat == 0) {
        if (data.length != 2 || b[1] == 0) return NO;
        if (b[0] == 'W' && b[1] <= 2) waiting = b[1];
        else if (b[0] == 'S' && b[1] <= 3) seat = b[1];
        else return NO;
        return YES;
    }
    unsigned slot = 0;
    if (seat == 1) {
        if (data.length != 44 || (b[0] != 2 && b[0] != 3)) return NO;
        slot = b[0]-2;
    } else if (data.length != 1544) return NO;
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
            [self receive];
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
    @synchronized(self) { return failed ? -1 : (seat ? seat+2 : waiting); }
}

- (int)read:(int)slot into:(void *)dst length:(unsigned)n {
    @synchronized(self) {
        NSData *data = inbox[slot].firstObject;
        if (!data) return failed ? -1 : 0;
        if (data.length != n) return -1;
        [data getBytes:dst length:n];
        [inbox[slot] removeObjectAtIndex:0];
        return 1;
    }
}

- (void)leave {
    @synchronized(self) {
        leaving = YES;
        if (!seat || !outbox.count) [self finish];
    }
}
@end

static SSRelay *current;

extern "C" int relay_configured() {
    static const bool available = endpoint() != nil;
    return available;
}
extern "C" void relay_open(unsigned layout) {
    current = [SSRelay new];
    [current open:endpoint() layout:layout];
}
extern "C" int relay_status() { return [current status]; }
extern "C" int relay_read(int slot,void *p,unsigned n) {
    return [current read:slot into:p length:n];
}
extern "C" void relay_write(const void *p,unsigned n) {
    @autoreleasepool { [current send:[NSData dataWithBytes:p length:n]]; }
}
extern "C" void relay_close() {
    [current leave];
    current = nil;
}

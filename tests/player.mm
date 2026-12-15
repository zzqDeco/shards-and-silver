// Exercises the same native HTTP and WebSocket requests as both Apple builds.
// Only the loopback test service is allowed. Never print the response body.
#define SHARDS_TEST
#include "../src/relay.mm"

static void require(bool value,const char *stage) {
    if (!value) {fprintf(stderr,"Account probe failed at %s\n",stage);exit(1);}
}
static void pump(){
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}
static NSDictionary *submit(NSString *op,NSDictionary *json,NSInteger want) {
    __block NSInteger code=-1;
    __block NSDictionary *received=nil;
    accountPost(op,json,^(NSInteger status,NSDictionary *body) {
        code=status;
        received=body;
    });
    for (int i=0;i<1400 && code<0;i++)pump();
    require(code==want,op.UTF8String);
    return received;
}
static uint64_t profile(char op,uint64_t period,int balance,bool claimed) {
    uint8_t b[98]={};
    relay_open(0,op,period);
    int result=0;
    for(int i=0;i<500 && !result;i++){
        pump();
        result=relay_read(0,b,sizeof(b));
    }
    relay_close();
    if(balance<0){
        require(result==-3 && !account_signed_in(),"signed out");
        return 0;
    }
    require(result==1 && b[0]=='A',"authenticated profile");
    require(bool(b[1]&1)==claimed && atoi((const char *)b+26)==balance,"server balance");
    uint64_t day;
    memcpy(&day,b+2,8);
    return day;
}

int main(){
    @autoreleasepool {
        require([endpoint().host isEqual:@"127.0.0.1"] && [endpoint().scheme isEqual:@"ws"],"loopback");
        profile('P',0,-1,false);
        NSDictionary *input=@{@"name":@"probe",@"password":@"one isolated test value"};
        NSDictionary *first=submit(@"register",input,200);
        playerSession=first[@"session"];
        uint64_t day=profile('P',0,10,false);
        profile('G',day,40,true);
        profile('G',day,40,true);
        submit(@"logout",@{},204);
        profile('P',0,-1,false);
        playerSession=submit(@"login",input,200)[@"session"];
        profile('P',0,40,true);
        NSDictionary *next=submit(@"recover",@{@"name":@"probe",@"password":@"another isolated value",
            @"recovery":first[@"recovery"]},200);
        profile('P',0,-1,false);
        playerSession=next[@"session"];
        profile('P',0,40,true);
        submit(@"logout",@{},204);
        puts("PASS native Apple account transport, gift deduplication, login, recovery and logout");
    }
}

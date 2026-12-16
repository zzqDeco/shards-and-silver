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
static void expectStatus(Status expected) {
    for(int i=0;i<1400 && account_status()==Sending;i++)pump();
    require(account_status()==expected,"account response");
}
static NSString *confirmReceipt(){
    expectStatus(SaveCode);
    require(!account_signed_in() && issuedCode.length==32,"code required before entry");
    NSString *code=issuedCode;
    account_acknowledge();
    require(account_signed_in() && !issuedCode,"code cleared on entry");
    return code;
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
        NSString *password=NSUUID.UUID.UUIDString;
        account_page(Register);
        submitCredentials(@"invalid user",password,nil);
        expectStatus(InvalidName);
        submitCredentials(@"probe",@"short",nil);
        expectStatus(InvalidPassword);
        submitCredentials(@"probe",password,nil);
        submitCredentials(@"probe",password,nil);
        NSString *code=confirmReceipt();
        uint64_t day=profile('P',0,10,false);
        profile('G',day,40,true);
        profile('G',day,40,true);
        account_logout();
        require(!account_signed_in(),"local logout");
        expectStatus(Ready);
        profile('P',0,-1,false);
        account_page(Login);
        submitCredentials(@"probe",password,nil);
        expectStatus(Ready);
        profile('P',0,40,true);
        NSString *old=playerSession;
        playerSession=nil;
        account_page(Recover);
        NSString *replacement=NSUUID.UUID.UUIDString;
        submitCredentials(@"probe",replacement,@"");
        expectStatus(InvalidCode);
        submitCredentials(@"probe",replacement,code);
        require(![confirmReceipt() isEqual:code],"code rotation");
        NSString *renewed=playerSession;
        playerSession=old;
        profile('P',0,-1,false);
        playerSession=renewed;
        profile('P',0,40,true);
        account_logout();
        expectStatus(Ready);
        puts("PASS native Apple account transport, gift deduplication, login, recovery and logout");
    }
}

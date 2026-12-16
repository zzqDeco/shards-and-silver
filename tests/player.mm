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
    for(int i=0;i<1400 && (account_status()==Sending || account_status()==Restoring);i++)pump();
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

static void privateFile(){
    NSURL *file=loginFile();
    require(file!=nil,"storage path");
    struct stat st;
    require(!lstat(file.fileSystemRepresentation,&st) && (st.st_mode&0777)==0600 && st.st_size==43,"private file");
    require(!lstat(file.URLByDeletingLastPathComponent.fileSystemRepresentation,&st) && (st.st_mode&0777)==0700,"private directory");
    NSNumber *excluded;
    require([file getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] && excluded.boolValue,"no backup");
    bool unavailable;
    require([loadDevice(file,unavailable) isEqual:deviceToken] && ![playerSession isEqual:deviceToken],"device token only");
}

int main(int argc,char **argv){
    @autoreleasepool {
        require([endpoint().host isEqual:@"127.0.0.1"] && [endpoint().scheme isEqual:@"ws"],"loopback");
        NSString *folder=NSProcessInfo.processInfo.environment[@"SHARDS_TEST_LOGIN_PATH"];
        require([folder isAbsolutePath],"test-only storage");
        testLoginRoot=[NSURL fileURLWithPath:folder isDirectory:YES];
        if(argc==2){
            account_restore();
            if(!strcmp(argv[1],"offline")){
                expectStatus(RetryRestore);
                require(!account_signed_in(),"no unverified access");
                privateFile();
                return 0;
            }
            expectStatus(Ready);
            if(!strcmp(argv[1],"signed-out")){
                require(!account_signed_in(),"no resurrection");
                return 0;
            }
            require(account_signed_in(),"cold start");
            privateFile();
            profile('P',0,40,true);
            if(!strcmp(argv[1],"logout")){
                account_logout();
                expectStatus(Ready);
                require(![NSFileManager.defaultManager fileExistsAtPath:loginFile().path],"deleted on logout");
            }
            return 0;
        }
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
        privateFile();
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
        NSString *revoked=deviceToken;
        clearLogin();
        account_page(Recover);
        NSString *replacement=NSUUID.UUID.UUIDString;
        submitCredentials(@"probe",replacement,@"");
        expectStatus(InvalidCode);
        submitCredentials(@"probe",replacement,code);
        require(![confirmReceipt() isEqual:code],"code rotation");
        NSString *replacementDevice=deviceToken;
        clearLogin();
        require(saveDevice(revoked),"stale file fixture");
        account_restore();
        expectStatus(Ready);
        require(!account_signed_in() && ![NSFileManager.defaultManager fileExistsAtPath:loginFile().path],"revoked file cleared");
        require(saveDevice(replacementDevice),"current file fixture");
        account_restore();
        expectStatus(Ready);
        require(account_signed_in(),"device restored after recovery");
        // Force the same I response as a server restart on an open app.
        playerSession=old;
        profile('P',0,40,true);
        require(![playerSession isEqual:old],"reauthenticated in place");
        privateFile();
        puts("PASS native account, private file, gift deduplication, recovery and session renewal");
    }
}

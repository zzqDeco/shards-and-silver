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
    for(int i=0;i<1400 && (account_status()==Sending || account_status()==Restoring || account_status()==LogoutUnconfirmed);i++)pump();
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
    uint8_t b[wire::accountBytes]={};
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

static void storageTransitions(){
    NSURL *dir=testLoginRoot;
    testLoginRoot=nil;
    account_restore();
    require(status==Ready && !playerSession,"fresh launch without a private folder");
    require(rememberLogin()==SessionOnly,"older service");
    NSString *fixture=[@"a" stringByPaddingToLength:43 withString:@"b" startingAtIndex:0];
    deviceToken=fixture;
    require(rememberLogin()==SaveFailed,"unavailable storage");
    testLoginRoot=dir;
    require(saveDevice(fixture),"fixture persisted");
    NSURL *file=loginFile();
    require(file.lastPathComponent.length==64 &&
            [originKey([NSURL URLWithString:@"wss://example.org:443/shards/v1/play"]) isEqual:
             originKey([NSURL URLWithString:@"wss://EXAMPLE.org/shards/v1/play"])],"canonical origin");
    NSURL *old=[dir URLByAppendingPathComponent:legacyName(endpoint())];
    require(!rename(file.fileSystemRepresentation,old.fileSystemRepresentation),"prepare old filename");
    privateFile();
    require(access(old.fileSystemRepresentation,F_OK)!=0 && errno==ENOENT,"upgrade consumed legacy file");
    testLoginRoot=nil;
    rejectLogin();
    require(status==ClearFailed && !playerSession && !deviceToken,"pending removal");
    testLoginRoot=dir;
    account_logout();
    require(status==Ready && access(file.fileSystemRepresentation,F_OK)!=0 && errno==ENOENT,"retry removal");
}

// No HTTP, app preferences or real account material. Exercise the same file
// replacement and account-selection paths as sign-in and cold restoration.
static void lessonTransitions() {
    testLoginRoot=[testLoginRoot URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSString *fixture=[@"_" stringByPaddingToLength:43 withString:@"x" startingAtIndex:0];
    const auto restore=[] {
        clearLogin();
        bool unavailable;
        NSString *stamp=nil;
        deviceToken=loadDevice(loginFile(),unavailable,&stamp);
        require(deviceToken && stamp && !unavailable,"lesson file identity");
        playerSession=@"fixture";
        status=Ready;
        openLesson(nil,stamp,false);
    };
    playerSession=@"fixture";
    deviceToken=fixture;
    status=SaveCode;
    openLesson(@"first",nil,true);
    lesson_save(7);
    require(!lesson_load(),"lesson waits for acknowledgement");
    status=rememberLogin();
    require(status==Ready && lesson_load()==1,"registration starts lesson");
    privateFile();
    for(int chapter=2;chapter<=7;chapter++) {
        lesson_save(chapter);
        restore();
        require(lesson_load()==chapter,"lesson resumed");
    }
    lesson_save(8);
    lesson_save(-1);
    require(lesson_load()==7,"invalid chapters ignored");
    clearLogin();
    lesson_save(2);
    require(!lesson_load(),"signed out lesson hidden");
    playerSession=@"fixture";
    openLesson(@"second",nil,false);
    require(!lesson_load(),"existing account starts without lesson");
    lesson_save(4);
    deviceToken=fixture;
    require(rememberLogin()==Ready,"another account at the same path");
    restore();
    require(lesson_load()==4,"second account restored");
    openLesson(@"FIRST",nil,false);
    require(lesson_load()==7,"same account after login or recovery");
    require(saveDevice(fixture),"legacy login without account link");
    restore();
    require(!lesson_load(),"legacy login never inherits a replaced file's chapter");
    lesson_save(3);
    restore();
    require(lesson_load()==3,"manual replay on a legacy login");
    [lessonPreferences() setObject:@42 forKey:lessonKey];
    restore();
    require(!lesson_load(),"ignore invalid local chapter");
    require(forgetDevice(deviceToken),"clean fixture");
    clearLogin();
    puts("PASS offline lesson registration, resume, switched accounts, legacy replays and bounds");
}

int main(int argc,char **argv){
    @autoreleasepool {
        require([endpoint().host isEqual:@"127.0.0.1"] && [endpoint().scheme isEqual:@"ws"],"loopback");
        NSString *folder=NSProcessInfo.processInfo.environment[@"SHARDS_TEST_LOGIN_PATH"];
        require([folder isAbsolutePath],"test-only storage");
        testLoginRoot=[NSURL fileURLWithPath:folder isDirectory:YES];
        if(argc==2){
            if(!strcmp(argv[1],"lessons")){
                lessonTransitions();
                return 0;
            }
            account_restore();
            if(!strcmp(argv[1],"offline")){
                expectStatus(RetryRestore);
                require(!account_signed_in(),"no unverified access");
                privateFile();
                // Switch a disposable copy, preserving the real fixture for restart.
                testLoginRoot=[testLoginRoot URLByAppendingPathComponent:@"offline"];
                require(saveDevice(deviceToken),"offline copy");
                account_logout();
                require(account_status()==LogoutUnconfirmed && !playerSession && !deviceToken,"offline switch does not block");
                account_page(Register);
                for(int i=0;i<20;i++)pump();
                require(status==Ready && page==Register,"late logout did not reset another form");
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
        storageTransitions();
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
        require(lesson_load()==1,"registered account tutorial");
        lesson_save(4);
        privateFile();
        uint64_t day=profile('P',0,10,false);
        profile('G',day,40,true);
        profile('G',day,40,true);
        account_logout();
        require(!account_signed_in() && !lesson_load(),"local logout");
        expectStatus(Ready);
        profile('P',0,-1,false);
        account_page(Login);
        submitCredentials(@"probe",password,nil);
        expectStatus(Ready);
        require(lesson_load()==4,"login preserves chapter");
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
        require(lesson_load()==4,"recovery preserves chapter");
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

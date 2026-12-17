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

static void writeRawFile(NSURL *file,const char *bytes,size_t len) {
    int fd=open(file.fileSystemRepresentation,O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC|O_NOFOLLOW,0600);
    require(fd>=0,"create test fixture");
    if(len)require(write(fd,bytes,len)==ssize_t(len),"write test fixture");
    require(close(fd)==0,"close test fixture");
}

static void gatewayTransition(NSString *fixture) {
    NSString *current=@"wss://game.example:9445/shards/v1/play";
    NSString *previous=@"wss://game.example/shards/v1/play";
    NSURL *target=[NSURL URLWithString:current];
    NSURL *source=previousGameServer(target,current,previous);
    require(source && ![originKey(source) isEqual:originKey(target)],"distinct game ports");
    require(!previousGameServer(target,current,nil),"no implicit transfer");
    require(!previousGameServer(target,current,@"wss://other.example/shards/v1/play"),"no host change");
    require(!previousGameServer(target,current,@"wss://game.example:8444/shards/v1/play"),"no other port");
    require(!previousGameServer(target,previous,previous),"no runtime override");
    require(!previousGameServer(source,previous,current),"no downgrade");
    require(!previousGameServer(target,current,@"wss://game.example/other"),"no path change");
    require(previousGameServer(target,current,@"wss://game.example:443/shards/v1/play")!=nil,"explicit HTTPS port");
    NSURL *from=[testLoginRoot URLByAppendingPathComponent:originKey(source)];
    NSURL *to=[testLoginRoot URLByAppendingPathComponent:originKey(target)];
    NSURL *original=loginFile();
    require(!rename(original.fileSystemRepresentation,from.fileSystemRepresentation),"stage old grant");
    struct stat before,after;
    require(!lstat(from.fileSystemRepresentation,&before),"old file present");
    require([loginPath(testLoginRoot,target,nil) isEqual:to] &&
            access(to.fileSystemRepresentation,F_OK)!=0,"no migration without opt-in");
    require([loginPath(testLoginRoot,target,source) isEqual:to],"transfer path");
    bool unavailable;
    require([loadDevice(to,unavailable) isEqual:fixture] &&
            !lstat(to.fileSystemRepresentation,&after) && before.st_ino==after.st_ino &&
            access(from.fileSystemRepresentation,F_OK)!=0,"one private grant moved intact");
    require(!symlink(to.fileSystemRepresentation,from.fileSystemRepresentation),"stage alias");
    require([loginPath(testLoginRoot,target,source) isEqual:to] &&
            [loadDevice(to,unavailable) isEqual:fixture],"new login takes priority");
    require(!rename(to.fileSystemRepresentation,original.fileSystemRepresentation),"restore fixture");
    bool migUnavail=true;
    require([loginPath(testLoginRoot,target,source,&migUnavail) isEqual:to] && !migUnavail,"symlink legacy keeps destination");
    require(!lstat(from.fileSystemRepresentation,&after) && S_ISLNK(after.st_mode) &&
            access(to.fileSystemRepresentation,F_OK)!=0,"refuse linked source");
    unlink(from.fileSystemRepresentation);

    // Corrupt/0-byte legacyName(server) must be skipped so valid originKey(previous) migrates.
    NSURL *corruptLegacy=[testLoginRoot URLByAppendingPathComponent:legacyName(target)];
    writeRawFile(corruptLegacy,"",0);
    require(!rename(original.fileSystemRepresentation,from.fileSystemRepresentation),"stage originKey previous");
    migUnavail=true;
    require([loginPath(testLoginRoot,target,source,&migUnavail) isEqual:to] && !migUnavail,"skip 0-byte legacy to originKey previous");
    require([loadDevice(to,unavailable) isEqual:fixture] &&
            access(from.fileSystemRepresentation,F_OK)!=0,"migrated originKey previous past 0-byte legacy");
    unlink(corruptLegacy.fileSystemRepresentation);

    // Corrupt legacyName(server) and 0-byte originKey(previous) must be skipped so valid legacyName(previous) migrates.
    NSURL *oldLegacy=[testLoginRoot URLByAppendingPathComponent:legacyName(source)];
    NSString *badToken=[@"!" stringByPaddingToLength:43 withString:@"!" startingAtIndex:0];
    writeRawFile(corruptLegacy,badToken.UTF8String,43);
    writeRawFile(from,"",0);
    require(!rename(to.fileSystemRepresentation,oldLegacy.fileSystemRepresentation),"stage legacyName previous");
    migUnavail=true;
    require([loginPath(testLoginRoot,target,source,&migUnavail) isEqual:to] && !migUnavail,"skip corrupt candidates to legacyName previous");
    require([loadDevice(to,unavailable) isEqual:fixture] &&
            access(oldLegacy.fileSystemRepresentation,F_OK)!=0,"migrated legacyName previous");
    unlink(corruptLegacy.fileSystemRepresentation);
    unlink(from.fileSystemRepresentation);
    require(!rename(to.fileSystemRepresentation,original.fileSystemRepresentation),"restore fixture after candidate loop");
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
    gatewayTransition(fixture);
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

    // A symlink legacy file must not break loginFile() or cause SaveFailed lockout.
    NSURL *symLegacy=[dir URLByAppendingPathComponent:legacyName(endpoint())];
    require(!symlink("/dev/null",symLegacy.fileSystemRepresentation),"stage symlink legacy");
    bool migUnavail=true;
    NSURL *dest=loginFile(&migUnavail);
    require(dest!=nil && !migUnavail,"symlink legacy does not fail loginFile");
    struct stat st;
    require(!lstat(symLegacy.fileSystemRepresentation,&st) && S_ISLNK(st.st_mode) &&
            access(dest.fileSystemRepresentation,F_OK)!=0,"symlink legacy not migrated");
    require(saveDevice(fixture),"saveDevice succeeds despite symlink legacy");
    bool unavail=true;
    require([loadDevice(dest,unavail) isEqual:fixture] && !unavail,"saved token readable alongside symlink legacy");
    unlink(dest.fileSystemRepresentation);
    unlink(symLegacy.fileSystemRepresentation);

    // Locked/unreadable legacy candidate sets migrationUnavailable -> account_restore enters RetryRestore.
    NSURL *lockedDir=[dir URLByAppendingPathComponent:@"locked-legacy"];
    testLoginRoot=lockedDir;
    require(saveDevice(fixture),"stage token for locked legacy");
    NSURL *lockedDest=loginFile();
    NSURL *lockedLegacy=[lockedDir URLByAppendingPathComponent:legacyName(endpoint())];
    require(!rename(lockedDest.fileSystemRepresentation,lockedLegacy.fileSystemRepresentation),"move to legacy");
    require(!chmod(lockedLegacy.fileSystemRepresentation,0000),"lock legacy candidate");
    migUnavail=false;
    require([loginFile(&migUnavail) isEqual:lockedDest] && migUnavail,"locked legacy sets migrationUnavailable");
    clearLogin();
    status=Ready;
    account_restore();
    require(status==RetryRestore && !playerSession && !deviceToken,"locked legacy triggers RetryRestore");
    require(!chmod(lockedLegacy.fileSystemRepresentation,0600),"unlock legacy candidate");
    migUnavail=true;
    require([loginFile(&migUnavail) isEqual:lockedDest] && !migUnavail,"unlocked legacy migrates");
    require([loadDevice(lockedDest,unavail) isEqual:fixture] && !unavail,"unlocked legacy token intact");
    unlink(lockedDest.fileSystemRepresentation);
    rmdir(lockedDir.fileSystemRepresentation);

    // RetryRestore on an unreadable 0000 token file must not deadlock Switch account (account_logout).
    NSURL *unreadableDir=[dir URLByAppendingPathComponent:@"unreadable-token"];
    testLoginRoot=unreadableDir;
    require(saveDevice(fixture),"stage unreadable token");
    NSURL *unreadableFile=loginFile();
    require(!chmod(unreadableFile.fileSystemRepresentation,0000),"make token unreadable");
    clearLogin();
    status=Ready;
    account_restore();
    require(status==RetryRestore && !playerSession && !deviceToken,"unreadable token enters RetryRestore");
    account_logout();
    require(status==Ready && !playerSession && !deviceToken && !pendingRemoval && !pendingRemovalFile,
            "switch account escapes RetryRestore deadlock");
    require(access(unreadableFile.fileSystemRepresentation,F_OK)!=0 && errno==ENOENT,
            "unreadable token file unlinked");

    // If directory permissions block unlink during RetryRestore switch, ClearFailed retries cleanly.
    require(saveDevice(fixture),"stage stuck unreadable token");
    require(!chmod(unreadableFile.fileSystemRepresentation,0000),"make stuck token unreadable");
    clearLogin();
    status=Ready;
    account_restore();
    require(status==RetryRestore && !deviceToken,"stuck token enters RetryRestore");
    require(!chmod(unreadableDir.fileSystemRepresentation,0500),"freeze directory for unlink failure");
    account_logout();
    require(status==ClearFailed && pendingRemovalFile!=nil && !pendingRemoval,"failed unlink enters ClearFailed");
    account_page(Register);
    account_acknowledge();
    account_restore();
    require(status==ClearFailed && page==Login,"guards preserve ClearFailed");
    require(!chmod(unreadableDir.fileSystemRepresentation,0700),"thaw directory for retry");
    account_logout();
    require(status==Ready && !pendingRemovalFile &&
            access(unreadableFile.fileSystemRepresentation,F_OK)!=0 && errno==ENOENT,
            "ClearFailed retry unlinks unreadable token");
    rmdir(unreadableDir.fileSystemRepresentation);

    testLoginRoot=dir;
    clearLogin();
    status=Ready;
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
    // Guard nil endpoints and preserve checkpoints across the :443 -> :9445 transfer.
    require(lessonPrefixFor(nil)==nil,"nil endpoint has nil lesson prefix");
    openLessonFor(nil,nil,@"first",nil,true);
    require(lessonKey==nil && !lesson_load(),"nil prefix does not crash or leak chapter");
    NSURL *oldServer=[NSURL URLWithString:@"wss://games.example.org/shards/v1/play"];
    NSURL *newServer=[NSURL URLWithString:@"wss://games.example.org:9445/shards/v1/play"];
    NSURL *transferred=previousGameServer(newServer,newServer.absoluteString,oldServer.absoluteString);
    require([transferred.absoluteString isEqual:oldServer.absoluteString],"previous server matched");
    NSString *oldPrefix=lessonPrefixFor(oldServer);
    NSString *newPrefix=lessonPrefixFor(newServer);
    openLessonFor(oldPrefix,nil,@"migrated",nil,true);
    lesson_save(5);
    [lessonPreferences() setObject:@{@"same-inode":lessonKey} forKey:oldPrefix];
    openLessonFor(newPrefix,oldPrefix,nil,@"same-inode",false);
    require(lesson_load()==5,"restored device migrates lesson across port transfer");
    openLessonFor(newPrefix,oldPrefix,@"MIGRATED",nil,false);
    require(lesson_load()==5,"manual login migrates lesson across port transfer");
    require(forgetDevice(deviceToken),"clean fixture");
    clearLogin();
    puts("PASS offline lesson registration, resume, switched accounts, legacy replays, port migration and bounds");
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
        // ClearFailed retry after failed offline /logout must still revoke on server once permissions return.
        account_page(Login);
        submitCredentials(@"probe",password,nil);
        expectStatus(Ready);
        privateFile();
        NSString *stuckToken=deviceToken;
        NSURL *stuckFile=loginFile();
        NSString *realURL=NSProcessInfo.processInfo.environment[@"SHARDS_ONLINE_URL"];
        require(!chmod(testLoginRoot.fileSystemRepresentation,0000),"lock login directory");
        setenv("SHARDS_ONLINE_URL","ws://127.0.0.1:1/shards/v1/play",1);
        account_logout();
        require(status==ClearFailed && [pendingRemoval isEqual:stuckToken] && [unrevokedBearer isEqual:stuckToken],
                "offline ClearFailed retains unrevoked bearer");
        for(int i=0;i<25;i++)pump();
        require(status==ClearFailed && [unrevokedBearer isEqual:stuckToken],
                "failed offline logout preserves unrevoked bearer");
        setenv("SHARDS_ONLINE_URL",realURL.UTF8String,1);
        require(!chmod(testLoginRoot.fileSystemRepresentation,0700),"restore login directory permissions");
        account_logout();
        require(status==LogoutUnconfirmed && !pendingRemoval && !unrevokedBearer &&
                access(stuckFile.fileSystemRepresentation,F_OK)!=0 && errno==ENOENT,
                "ClearFailed retry deletes file and dispatches logout");
        expectStatus(Ready);
        require(saveDevice(stuckToken),"stage token to verify revocation");
        account_restore();
        expectStatus(Ready);
        require(!account_signed_in() && access(stuckFile.fileSystemRepresentation,F_OK)!=0 && errno==ENOENT,
                "ClearFailed retry revoked token on server");

        // ClearFailed with an online server revokes in the background while staying in ClearFailed until unlinked.
        account_page(Login);
        submitCredentials(@"probe",password,nil);
        expectStatus(Ready);
        privateFile();
        stuckToken=deviceToken;
        stuckFile=loginFile();
        require(!chmod(testLoginRoot.fileSystemRepresentation,0500),"make directory read-only");
        account_logout();
        require(status==ClearFailed && [pendingRemoval isEqual:stuckToken],"online ClearFailed preserves local retry");
        for(int i=0;i<200 && unrevokedBearer;i++)pump();
        require(status==ClearFailed && !unrevokedBearer,"background logout cleared unrevoked bearer");
        require(!chmod(testLoginRoot.fileSystemRepresentation,0700),"restore directory write permission");
        account_logout();
        require(status==Ready && !pendingRemoval &&
                access(stuckFile.fileSystemRepresentation,F_OK)!=0 && errno==ENOENT,
                "ClearFailed retry finishes Ready when already revoked");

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

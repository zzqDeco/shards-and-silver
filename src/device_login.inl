// Scope the device token to this app, server and OS user. The Mac app is
// unsandboxed. Other processes running as that user can still read this file.
// Never store passwords, recovery codes, play sessions or player profiles.
#include <CommonCrypto/CommonDigest.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#ifdef SHARDS_TEST
static NSURL *testLoginRoot;
#endif

static bool validToken(id token) {
    if(![token isKindOfClass:NSString.class] || [token length]!=43)return false;
    static NSCharacterSet *invalid=[NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"].invertedSet;
    return [token rangeOfCharacterFromSet:invalid].location==NSNotFound;
}

// A bounded, case-insensitive-filesystem-safe key for a WSS origin.
// The validated endpoint always has the same path.
static NSString *originKey(NSURL *server) {
    NSInteger port=server.port ? server.port.integerValue : ([server.scheme isEqual:@"wss"] ? 443 : 80);
    NSString *origin=[NSString stringWithFormat:@"%@://%@:%ld",server.scheme.lowercaseString,server.host.lowercaseString,(long)port];
    NSData *data=[origin dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,digest);
    char name[sizeof(digest)*2];
    const char *hex="0123456789abcdef";
    for(unsigned i=0;i<sizeof(digest);i++){
        name[i*2]=hex[digest[i]>>4];
        name[i*2+1]=hex[digest[i]&15];
    }
    return [[NSString alloc] initWithBytes:name length:sizeof(name) encoding:NSASCIIStringEncoding];
}

static NSString *legacyName(NSURL *server) {
    NSString *base64=[[server.absoluteString dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    return [base64 stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
}

// A change of port normally means a different server. Allow exactly the
// signed, same-host move from the shared HTTPS listener to the game gateway.
// A runtime endpoint override cannot opt a device into the transfer.
static NSURL *previousGameServer(NSURL *active, NSString *bundled, NSString *previous) {
    if(!previous.length || ![active.absoluteString isEqual:bundled] ||
       ![active.scheme isEqual:@"wss"] || ![active.port isEqual:@9445])return nil;
    NSURLComponents *source=[NSURLComponents componentsWithURL:active resolvingAgainstBaseURL:NO];
    source.port=nil;
    if(![source.string isEqual:previous])source.port=@443;
    return [source.string isEqual:previous] ? source.URL : nil;
}

static NSString *loadDevice(NSURL *file,bool &unavailable);

static NSURL *loginPath(NSURL *folder,NSURL *server,NSURL *previous) {
    NSURL *file=[folder URLByAppendingPathComponent:originKey(server)];
    struct stat st;
    if(!lstat(file.fileSystemRepresentation,&st) || errno!=ENOENT)return file;
    // Exact legacy names matter on case-insensitive filesystems. Move the
    // inode once, retaining protection and backup exclusions. Never copy it.
    NSArray *names=[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil];
    NSArray *candidates=previous ? @[legacyName(server),originKey(previous),legacyName(previous)]
                                 : @[legacyName(server)];
    for(NSString *name in candidates) {
        if(![names containsObject:name])continue;
        NSURL *old=[folder URLByAppendingPathComponent:name];
        bool unavailable;
        if(!loadDevice(old,unavailable))return unavailable ? nil : file;
        if(renamex_np(old.fileSystemRepresentation,file.fileSystemRepresentation,RENAME_EXCL) &&
           errno!=EEXIST)return nil;
        break;
    }
    return file;
}

static NSURL *loginFile() {
    NSURL *server=endpoint();
    if(!server)return nil;
#ifdef SHARDS_TEST
    if(!testLoginRoot || ![server.host isEqual:@"127.0.0.1"])return nil;
    NSURL *folder=testLoginRoot;
#else
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *root=[fm URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask
                   appropriateForURL:nil create:YES error:nil];
    NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
    if(!bundle.length)return nil;
    NSURL *folder=[root URLByAppendingPathComponent:[bundle stringByAppendingString:@".login"] isDirectory:YES];
#endif
    if(!folder)return nil;
    if(mkdir(folder.fileSystemRepresentation,0700) && errno!=EEXIST)return nil;
    struct stat st;
    if(lstat(folder.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode) ||
       st.st_uid!=geteuid() || (st.st_mode&077)!=0)return nil;
    if(![folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil])return nil;
    NSBundle *app=NSBundle.mainBundle;
    NSURL *previous=previousGameServer(server,[app objectForInfoDictionaryKey:@"ShardsOnlineURL"],
                                      [app objectForInfoDictionaryKey:@"ShardsPreviousOnlineURL"]);
    return loginPath(folder,server,previous);
}

static NSString *loadDevice(NSURL *file,bool &unavailable) {
    unavailable=false;
    if(!file)return nil;
    int fd=open(file.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if(fd<0) {
        unavailable=errno!=ENOENT;
        return nil;
    }
    struct stat st;
    char data[43];
    NSString *token=nil;
    if(!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_uid==geteuid() &&
       st.st_nlink==1 && (st.st_mode&077)==0 && st.st_size==sizeof(data)) {
        if(read(fd,data,sizeof(data))==sizeof(data))
            token=[[NSString alloc] initWithBytes:data length:sizeof(data) encoding:NSASCIIStringEncoding];
        else unavailable=true;
    }
    close(fd);
    return validToken(token) ? token : nil;
}

static bool saveDevice(NSString *token) {
    if(!validToken(token))return false;
    NSURL *file=loginFile();
    if(!file)return false;
    NSURL *temp=[file.URLByDeletingLastPathComponent URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    const char *path=temp.fileSystemRepresentation;
    int fd=open(path,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);
    if(fd<0)return false;
    bool ok=[temp setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
#if TARGET_OS_IPHONE
    ok=ok && [NSFileManager.defaultManager setAttributes:@{NSFileProtectionKey:NSFileProtectionComplete}
                                             ofItemAtPath:temp.path error:nil];
#endif
    // The only payload is a fixed-size ASCII grant. Never publish a short write.
    ok=ok && write(fd,token.UTF8String,43)==43 && fsync(fd)==0;
    if(close(fd)==0 && ok && !rename(path,file.fileSystemRepresentation))return true;
    unlink(path);
    return false;
}

static bool forgetDevice(NSString *token) {
    NSURL *file=loginFile();
    bool unavailable;
    NSString *saved=loadDevice(file,unavailable);
    if(!file || unavailable)return false;
    // Another running Mac client may have signed in to a different account.
    if(![saved isEqual:token])return true;
    return unlink(file.fileSystemRepresentation)==0 || errno==ENOENT;
}

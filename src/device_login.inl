// Scope the device token to this app, server and OS user. The Mac app is
// unsandboxed. Other processes running as that user can still read this file.
// Never store passwords, recovery codes, play sessions or player profiles.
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
    NSString *origin=[[server.absoluteString dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    return [folder URLByAppendingPathComponent:[origin stringByReplacingOccurrencesOfString:@"/" withString:@"_"]];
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
    NSData *data=[token dataUsingEncoding:NSASCIIStringEncoding];
    NSDataWritingOptions options=NSDataWritingWithoutOverwriting;
#if TARGET_OS_IPHONE
    options|=NSDataWritingFileProtectionComplete;
#endif
    if(![data writeToURL:temp options:options error:nil])return false;
    if(chmod(temp.fileSystemRepresentation,0600)==0 &&
       [temp setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil] &&
       rename(temp.fileSystemRepresentation,file.fileSystemRepresentation)==0)return true;
    unlink(temp.fileSystemRepresentation);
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

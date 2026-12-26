// Included by relay.mm. The play session stays in memory. Use native secure
// text fields so the game never receives passwords through its input stream.
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#else
#import <AppKit/AppKit.h>
#endif

#include "device_login.inl"
#include <functional>

// The main loop is a C++ translation unit. Drain temporary native objects
// even on skipped frames, without changing how SDL builds the entry point.
void platform_frame(const std::function<void()> &step) {
    @autoreleasepool { step(); }
}

static NSString *deviceToken;
static bool renewing;

// All account requests share the game endpoint's origin and rejection of
// redirects. Never store credentials in defaults, cookies or URL parameters.
static void accountPost(NSString *op, NSDictionary *body, NSString *bearer,
                        void (^finish)(NSInteger,NSDictionary *)) {
    NSURL *url=endpoint();
    if(!url){finish(0,nil);return;}
    NSURLComponents *parts=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    parts.scheme=[parts.scheme isEqual:@"wss"] ? @"https" : @"http";
    parts.path=[@"/shards/v1/account/" stringByAppendingString:op];
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:parts.URL];
    req.HTTPMethod=@"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    if(bearer)
        [req setValue:[@"Bearer " stringByAppendingString:bearer] forHTTPHeaderField:@"Authorization"];
    else
        [req setValue:@"1" forHTTPHeaderField:@"X-Shards-Remember"];
    req.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:nullptr];
    NSURLSessionConfiguration *cfg=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.URLCredentialStorage=nil;
    cfg.HTTPCookieStorage=nil;
    cfg.URLCache=nil;
    cfg.timeoutIntervalForRequest=12;
    cfg.timeoutIntervalForResource=20;
    NSURLSession *connection=[NSURLSession sessionWithConfiguration:cfg delegate:[SSRelay new] delegateQueue:nil];
    [[connection dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *response,NSError *error) {
        id value=data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nullptr] : nil;
        NSInteger status=error ? 0 : ((NSHTTPURLResponse *)response).statusCode;
        dispatch_async(dispatch_get_main_queue(),^{
            finish(status,[value isKindOfClass:NSDictionary.class] ? value : nil);
        });
    }] resume];
    [connection finishTasksAndInvalidate];
}

// Only the text editors are native. The tavern renders the form and its
// controls. Never pass the password or recovery code through the game HUD.
#if TARGET_OS_IPHONE
using Editor = UITextField;
using Surface = UIView;
#else
using Editor = NSTextField;
using Surface = NSView;
#endif

#include "game_constants.h"
using namespace login_ui;

static __weak Surface *surface;
static Editor *editors[3];
static Page page;
static Status status;
static NSString *issuedCode;
static CGFloat left,top,scaleX,scaleY;

extern "C" int account_signed_in() { return playerSession!=nil && status==Ready; }
extern "C" int account_status() { return status; }

// The server does not return an account ID. A manual login identifies the
// account by its case-insensitive name. A restored login must match the
// same private file before it may reuse that account's chapter.
static NSString *lessonKey;
static int lessonChapter;
static auto lessonPreferences() {
#ifdef SHARDS_TEST
    static NSMutableDictionary *isolated=[NSMutableDictionary dictionary];
    return isolated;
#else
    return NSUserDefaults.standardUserDefaults;
#endif
}
static NSString *lessonPrefixFor(NSURL *server) {
    return server ? [NSString stringWithFormat:@"ShardsLesson.%@.",originKey(server)] : nil;
}
static NSString *lessonPrefix() {
    return lessonPrefixFor(endpoint());
}
static NSString *previousLessonPrefix(NSURL *server) {
    if(!server)return nil;
    NSBundle *app=NSBundle.mainBundle;
    NSURL *previous=previousGameServer(server,[app objectForInfoDictionaryKey:@"ShardsOnlineURL"],
                                       [app objectForInfoDictionaryKey:@"ShardsPreviousOnlineURL"]);
    return lessonPrefixFor(previous);
}
static void openLessonFor(NSString *prefix,NSString *prevPrefix,NSString *name,NSString *stamp,bool registered) {
    if(!prefix) {
        lessonKey=nil;
        lessonChapter=0;
        return;
    }
    auto prefs=lessonPreferences();
    if(name) {
        lessonKey=[prefix stringByAppendingString:localDigest([prefix stringByAppendingString:name.lowercaseString])];
        if(prevPrefix && ![prefs objectForKey:lessonKey]) {
            NSString *oldKey=[prevPrefix stringByAppendingString:localDigest([prevPrefix stringByAppendingString:name.lowercaseString])];
            id oldStored=[prefs objectForKey:oldKey];
            if([oldStored isKindOfClass:NSNumber.class])[prefs setObject:oldStored forKey:lessonKey];
        }
    } else {
        id link=[prefs objectForKey:prefix];
        id saved=stamp && [link isKindOfClass:NSDictionary.class] ? link[stamp] : nil;
        // Older grants have no name association. Keep manual replays local
        // to that file, even if another account later uses the same path.
        lessonKey=[saved isKindOfClass:NSString.class] && [saved hasPrefix:prefix] ? saved :
            (stamp ? [prefix stringByAppendingString:stamp] : nil);
        if(prevPrefix && stamp && lessonKey && ![prefs objectForKey:lessonKey]) {
            id oldLink=[prefs objectForKey:prevPrefix];
            id oldSaved=[oldLink isKindOfClass:NSDictionary.class] ? oldLink[stamp] : nil;
            NSString *oldKey=[oldSaved isKindOfClass:NSString.class] && [oldSaved hasPrefix:prevPrefix] ? oldSaved :
                [prevPrefix stringByAppendingString:stamp];
            id oldStored=[prefs objectForKey:oldKey];
            if([oldStored isKindOfClass:NSNumber.class]) {
                [prefs setObject:oldStored forKey:lessonKey];
                [prefs setObject:@{stamp:lessonKey} forKey:prefix];
            }
        }
    }
    if(registered && lessonKey)[prefs setObject:@1 forKey:lessonKey];
    id stored=lessonKey ? [prefs objectForKey:lessonKey] : nil;
    NSInteger chapter=[stored isKindOfClass:NSNumber.class] ? [stored integerValue] : 0;
    lessonChapter=chapter>=0 && chapter<=7 ? int(chapter) : 0;
}
static void openLesson(NSString *name,NSString *stamp,bool registered) {
    NSURL *server=endpoint();
    openLessonFor(lessonPrefixFor(server),previousLessonPrefix(server),name,stamp,registered);
}
extern "C" int lesson_load() {
    return account_signed_in() ? lessonChapter : 0;
}
extern "C" void lesson_save(int checkpoint) {
    if(!account_signed_in() || !lessonKey || checkpoint<0 || checkpoint>7 || checkpoint==lessonChapter)return;
    [lessonPreferences() setObject:@(checkpoint) forKey:lessonKey];
    lessonChapter=checkpoint;
}

static void acceptSeat(NSDictionary *result) {
    resumeMatch=0;
    NSDictionary *active=result[@"active"];
    if ([active isKindOfClass:NSDictionary.class] &&
        [active[@"match"] isKindOfClass:NSNumber.class] &&
        [active[@"layout"] isKindOfClass:NSNumber.class] &&
        [active[@"role"] isKindOfClass:NSNumber.class]) {
        resumeLayout=[active[@"layout"] unsignedIntValue];
        resumeRole=[active[@"role"] unsignedIntValue];
        resumeMatch=[active[@"match"] unsignedLongLongValue];
    }
}

static void clearLogin() {
    lessonKey=nil;
    lessonChapter=0;
    resumeMatch=0;
    playerSession=nil;
    deviceToken=nil;
    renewing=false;
    page=Login;
}

// Keep a failed local removal retryable even after a successful server
// revocation. A delayed HTTP completion must not reset another login.
static NSString *pendingRemoval;
static NSURL *pendingRemovalFile;
static NSString *unrevokedBearer;
static unsigned logoutAttempt;
static void rejectLogin() {
    pendingRemoval=deviceToken && !forgetDevice(deviceToken) ? deviceToken : nil;
    pendingRemovalFile=nil;
    unrevokedBearer=nil;
    clearLogin();
    status=pendingRemoval ? ClearFailed : Ready;
}

extern "C" void account_restore() {
    if(status==Restoring || status==Sending || playerSession || pendingRemoval || pendingRemovalFile)return;
    bool migrationUnavailable=false;
    NSURL *file=loginFile(&migrationUnavailable);
    bool unavailable=false;
    NSString *stamp=nil;
    deviceToken=loadDevice(file,unavailable,&stamp);
    if(!deviceToken) {
        status=(unavailable || migrationUnavailable) ? RetryRestore : Ready;
        return;
    }
    status=Restoring;
    accountPost(@"login",@{},deviceToken,^(NSInteger http,NSDictionary *result){
        if(http==200 && validToken(result[@"session"])) {
            playerSession=result[@"session"];
            openLesson(nil,stamp,false);
            acceptSeat(result);
            status=Ready;
        } else if(http==401) {
            rejectLogin();
        } else {
            // Service updates and temporary radio loss must not erase a login.
            status=RetryRestore;
        }
    });
}

extern "C" void account_window(void *window) {
#if TARGET_OS_IPHONE
    surface=[(__bridge UIWindow *)window rootViewController].view;
#else
    surface=[(__bridge NSWindow *)window contentView];
#endif
#ifdef SHARDS_TEST
    NSString *folder=NSProcessInfo.processInfo.environment[@"SHARDS_TEST_LOGIN_PATH"];
    if(!folder.isAbsolutePath || ![endpoint().host isEqual:@"127.0.0.1"])return;
    testLoginRoot=[NSURL fileURLWithPath:folder isDirectory:YES];
#endif
    account_restore();
}

// Invert the very same viewport used for clicks, including letterboxing,
// iPhone aspect ratios and the difference between Retina pixels and points.
extern "C" void account_bounds(float x0,float y0,float x1,float y1) {
    const CGSize size=surface.bounds.size;
    if(!(x1>x0 && y1>y0 && size.width>0 && size.height>0))return;
    scaleX=size.width/(x1-x0);
    scaleY=size.height/(y1-y0);
    left=-x0*scaleX;
    top=-y0*scaleY;
}
extern "C" int account_keyboard_covers(float y) {
#if TARGET_OS_IPHONE
    // An external keyboard may leave only the shortcuts bar above the
    // safe area. Collapse the form only if a row is actually obstructed.
    const CGRect keyboard=surface.keyboardLayoutGuide.layoutFrame;
    return keyboard.size.height>surface.safeAreaInsets.bottom && CGRectGetMinY(keyboard)<top+y*scaleY;
#else
    return 0;
#endif
}
static CGRect editorRect(float x,float y,float w,float h) {
    CGRect box=CGRectMake(left+(x-w/2)*scaleX,top+(y-h/2)*scaleY,w*scaleX,h*scaleY);
#if !TARGET_OS_IPHONE
    if(!surface.isFlipped)box.origin.y=surface.bounds.size.height-CGRectGetMaxY(box);
#endif
    return CGRectIntegral(box);
}

static NSString *value(Editor *e) {
#if TARGET_OS_IPHONE
    return e.text ?: @"";
#else
    return e.stringValue ?: @"";
#endif
}
static void setValue(Editor *e,NSString *v) {
#if TARGET_OS_IPHONE
    e.text=v;
#else
    e.stringValue=v;
#endif
}
extern "C" int account_focus() {
    for(int i=0;i<3;i++) {
#if TARGET_OS_IPHONE
        if(editors[i].isFirstResponder)return i;
#else
        if(editors[i].currentEditor)return i;
#endif
    }
    return -1;
}
extern "C" void account_select(int i) {
    if(i < -1 || i > (page==Recover ? 2 : 1))return;
    if(i>=0 && (!editors[i] || issuedCode || status==Sending || status==Restoring))return;
#if TARGET_OS_IPHONE
    if(i<0)[surface endEditing:YES];
    else {
        Editor *target=editors[i], *previous=nil;
        if(target.hidden) {
            // UIKit may already have resigned the previous responder on
            // Return. Transfer its compact frame before revealing the next.
            for(Editor *field : editors)if(field && !field.hidden) {
                previous=field;
                target.frame=field.frame;
                break;
            }
            if(!previous)return;
            target.hidden=NO;
        }
        if([target becomeFirstResponder])previous.hidden=YES;
        else if(previous)target.hidden=YES;
    }
#else
    [surface.window makeFirstResponder:i<0 ? surface : (NSResponder *)editors[i]];
#endif
}
static void removeEditors() {
    account_select(-1);
    for(Editor *__strong &e : editors) {
        setValue(e,@"");
        [e removeFromSuperview];
        e=nil;
    }
}
extern "C" void account_page(int mode) {
    if(mode<Login || mode>Recover)return;
    if(status==Sending || status==Restoring || issuedCode || pendingRemoval || pendingRemovalFile)return;
    account_select(-1);
    setValue(editors[1],@"");
    setValue(editors[2],@"");
    page=Page(mode);
    status=Ready;
}
static Status rememberLogin() {
    if(!deviceToken)return SessionOnly; // Older servers only issue play sessions.
    NSString *stamp=nil;
    if(!saveDevice(deviceToken,&stamp))return SaveFailed;
    NSString *prefix=lessonPrefix();
    if(stamp && lessonKey && prefix)[lessonPreferences() setObject:@{stamp:lessonKey} forKey:prefix];
    return Ready;
}
static void submitCredentials(NSString *name,NSString *password,NSString *code) {
    if(page<Login || page>Recover)return;
    if(status==Sending || status==Restoring || playerSession || pendingRemoval || pendingRemovalFile)return;
    if(!endpoint()){status=Offline;return;}
    name=[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"];
    if(name.length<3 || name.length>32 || [name rangeOfCharacterFromSet:allowed.invertedSet].location!=NSNotFound){
        status=InvalidName; return;
    }
    // Match the server's Unicode scalar count, including non-BMP characters.
    NSUInteger count=[password lengthOfBytesUsingEncoding:NSUTF32LittleEndianStringEncoding]/4;
    if(count<15 || count>128 || ![password stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length){
        status=InvalidPassword; return;
    }
    NSMutableDictionary *body=[@{@"name":name,@"password":password} mutableCopy];
    if(page==Recover){
        code=[code stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(code.length!=32){status=InvalidCode;return;}
        body[@"recovery"]=code;
    }
    status=Sending;
    NSString *op=@[@"login",@"register",@"recover"][page];
    accountPost(op,body,nil,^(NSInteger http,NSDictionary *result) {
        NSString *token=result[@"session"], *code=result[@"recovery"];
        if(http!=200 || !validToken(token) ||
           (page!=Login && (![code isKindOfClass:NSString.class] || code.length!=32))){
            status=http==429 ? SlowDown : (http==400 || http==401 ? Denied : Offline);
            return;
        }
        removeEditors();
        playerSession=token;
        openLesson(name,nil,page==Register);
        acceptSeat(result);
        if(page!=Login)issuedCode=code;
        deviceToken=validToken(result[@"device"]) ? result[@"device"] : nil;
        status=issuedCode ? SaveCode : rememberLogin();
        page=Login;
    });
}
extern "C" void account_submit() {
    account_select(-1);
    submitCredentials(value(editors[0]),value(editors[1]),value(editors[2]));
}
extern "C" void account_acknowledge() {
    if(status==Sending || status==Restoring || pendingRemoval || pendingRemovalFile)return;
    removeEditors();
    status=issuedCode ? rememberLogin() : Ready;
    issuedCode=nil;
}
extern "C" void account_logout() {
    if(status==Sending || status==Restoring)return;
    if(pendingRemoval || pendingRemovalFile) {
        bool cleared=pendingRemoval ? forgetDevice(pendingRemoval)
                                    : (unlink(pendingRemovalFile.fileSystemRepresentation)==0 || errno==ENOENT);
        if(!cleared)return;
        pendingRemoval=nil;
        pendingRemovalFile=nil;
        if(unrevokedBearer) {
            NSString *bearer=unrevokedBearer;
            unrevokedBearer=nil;
            const unsigned attempt=++logoutAttempt;
            status=LogoutUnconfirmed;
            accountPost(@"logout",@{},bearer,^(NSInteger http,NSDictionary *) {
                if(attempt==logoutAttempt && status==LogoutUnconfirmed && (http==204 || http==401))status=Ready;
            });
            return;
        }
        status=Ready;
        return;
    }
    if(status==RetryRestore && !deviceToken) {
        // A previously unreadable file may have become accessible.
        bool unavailable=false;
        NSURL *file=loginFile();
        deviceToken=loadDevice(file,unavailable);
        if(!deviceToken) {
            if(file && unlink(file.fileSystemRepresentation)!=0 && errno!=ENOENT) {
                clearLogin();
                pendingRemovalFile=file;
                status=ClearFailed;
                return;
            }
            rejectLogin();
            status=Ready;
            return;
        }
    }
    NSString *bearer=deviceToken ?: playerSession;
    rejectLogin();
    if(!bearer)return;
    const unsigned attempt=++logoutAttempt;
    if(pendingRemoval) {
        unrevokedBearer=bearer;
        accountPost(@"logout",@{},bearer,^(NSInteger http,NSDictionary *) {
            if(attempt==logoutAttempt && (http==204 || http==401))unrevokedBearer=nil;
        });
        return;
    }
    status=LogoutUnconfirmed;
    accountPost(@"logout",@{},bearer,^(NSInteger http,NSDictionary *) {
        if(attempt==logoutAttempt && status==LogoutUnconfirmed && (http==204 || http==401))status=Ready;
    });
}

@interface SSFieldActions : NSObject
#if !TARGET_OS_IPHONE
    <NSTextFieldDelegate>
#endif
@end
@implementation SSFieldActions
- (void)advance:(Editor *)sender {
    int last=page==Recover ? 2 : 1;
    if(sender==editors[last])account_submit();
    else if(sender==editors[0])account_select(1);
    else if(sender==editors[1] && last==2)account_select(2);
}
#if !TARGET_OS_IPHONE
- (void)controlTextDidBeginEditing:(NSNotification *)event {
    NSText *editor=[event.object currentEditor];
    if([editor isKindOfClass:NSTextView.class])
        ((NSTextView *)editor).insertionPointColor=NSColor.orangeColor;
}
#endif
@end

static Editor *makeEditor(int i) {
    static SSFieldActions *actions=[SSFieldActions new];
#if TARGET_OS_IPHONE
    Editor *field=[UITextField new];
    field.secureTextEntry=i>0 && !issuedCode;
    field.autocapitalizationType=UITextAutocapitalizationTypeNone;
    field.autocorrectionType=UITextAutocorrectionTypeNo;
    field.spellCheckingType=UITextSpellCheckingTypeNo;
    field.smartDashesType=UITextSmartDashesTypeNo;
    field.smartQuotesType=UITextSmartQuotesTypeNo;
    field.keyboardAppearance=UIKeyboardAppearanceDark;
    if(i!=1)field.keyboardType=UIKeyboardTypeASCIICapable;
    field.textColor=[UIColor colorWithRed:1 green:0.94 blue:0.81 alpha:1];
    field.tintColor=UIColor.orangeColor;
    field.textAlignment=issuedCode ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    [field addTarget:actions action:@selector(advance:) forControlEvents:UIControlEventEditingDidEndOnExit];
#else
    Editor *field=(i && !issuedCode) ? [NSSecureTextField new] : [NSTextField new];
    field.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    field.alignment=issuedCode ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    field.delegate=actions;
    field.bezeled=NO;
    field.drawsBackground=NO;
    field.focusRingType=NSFocusRingTypeNone;
    [field.cell setScrollable:YES];
    field.textColor=[NSColor colorWithSRGBRed:1 green:0.94 blue:0.81 alpha:1];
    field.target=actions;
    field.action=@selector(advance:);
#endif
    // Receipt and login never share editors. Only create this substring
    // once, and let removeEditors clear it when the receipt is dismissed.
    if(issuedCode)setValue(field,[issuedCode substringWithRange:NSMakeRange(i*16,16)]);
    [surface addSubview:field];
    return field;
}

// Called once per visible form row. The two lines of the recovery code
// remain in native views, outside the Vulkan capture buffer.
extern "C" void account_field(int i,float x,float y,float w,float h,int visible,int chinese) {
    if(i<0 || i>=3)return;
    Editor *field=editors[i];
    if(!visible) {
        if(field && !field.hidden)field.hidden=YES;
        return;
    }
    const bool receipt=issuedCode!=nil;
    if(receipt ? (i>=2 || issuedCode.length!=32) : (i==2 && page!=Recover))return;
    if(!(scaleX>0 && scaleY>0))return;
    struct Style {
        CGFloat size=0, height=0;
        int chinese=-1;
        Page page=Login;
        bool enabled=false;
    };
    static Style styles[3];
    Style &style=styles[i];
    if(!field) {
        field=editors[i]=makeEditor(i);
        style={};
    }
    if(field.hidden)field.hidden=NO;
    const bool first=style.chinese<0;
    const bool enabled=!receipt && status!=Sending && status!=Restoring;
    if(first || style.enabled!=enabled) {
#if TARGET_OS_IPHONE
        field.enabled=enabled;
#else
        field.editable=enabled;
        field.selectable=enabled;
#endif
        style.enabled=enabled;
    }
    if(first || style.page!=page || style.chinese!=chinese) {
        NSString *label=i==0 ? (chinese?@"游戏账号":@"Username") :
            i==2 ? (chinese?@"恢复码":@"Recovery code") :
            page==Recover ? (chinese?@"新密码":@"New password") : (chinese?@"密码":@"Password");
        field.accessibilityLabel=receipt ? @"" : label;
#if TARGET_OS_IPHONE
        const auto key=i==(page==Recover ? 2 : 1) ? UIReturnKeyGo : UIReturnKeyNext;
        if(field.returnKeyType!=key)field.returnKeyType=key;
#endif
        style.chinese=chinese;
        style.page=page;
    }
    const CGFloat size=(receipt ? 31 : 26)*scaleY;
    if(style.size!=size) {
#if TARGET_OS_IPHONE
        field.font=receipt?[UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium]:[UIFont systemFontOfSize:size];
#else
        field.font=receipt?[NSFont monospacedSystemFontOfSize:size weight:NSFontWeightMedium]:[NSFont systemFontOfSize:size];
        style.height=field.intrinsicContentSize.height;
#endif
        style.size=size;
    }
    CGRect frame=editorRect(x,y,w,h);
#if !TARGET_OS_IPHONE
    frame.origin.y+=round((frame.size.height-style.height)/2);
    frame.size.height=style.height;
    if(!receipt){
        Editor *next=editors[i==(page==Recover ? 2 : 1) ? 0 : i+1];
        if(field.nextKeyView!=next)field.nextKeyView=next;
    }
#endif
    if(!CGRectEqualToRect(field.frame,frame))field.frame=frame;
}

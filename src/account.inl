// Included by relay.mm. The play session stays in memory. Use native secure
// text fields so the game never receives passwords through its input stream.
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#else
#import <AppKit/AppKit.h>
#endif

#include "device_login.inl"

static NSString *deviceToken;
static bool renewing;

// All account requests share the game endpoint's origin and rejection of
// redirects. Never store credentials in defaults, cookies or URL parameters.
static void accountPost(NSString *op, NSDictionary *body, NSString *bearer,
                        void (^finish)(NSInteger,NSDictionary *)) {
    NSURLComponents *parts=[NSURLComponents componentsWithURL:endpoint() resolvingAgainstBaseURL:NO];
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

// Keep in sync with the two enums in login.zig.
enum Page { Login, Register, Recover };
enum Status { Ready, Sending, InvalidName, InvalidPassword, InvalidCode, Denied, SlowDown, Offline, SaveCode, LogoutUnconfirmed, Restoring, RetryRestore, SessionOnly, ClearFailed, SaveFailed };

static __weak Surface *surface;
static Editor *editors[3];
static Page page;
static Status status;
static NSString *issuedCode;
static CGFloat left,top,scaleX,scaleY;

extern "C" int account_signed_in() { return playerSession!=nil && status==Ready; }
extern "C" int account_status() { return status; }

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
    resumeMatch=0;
    playerSession=nil;
    deviceToken=nil;
    renewing=false;
    page=Login;
}

extern "C" void account_restore() {
    if(status==Restoring || playerSession)return;
    NSURL *file=loginFile();
    bool unavailable;
    deviceToken=loadDevice(file,unavailable);
    if(!deviceToken) {
        status=(unavailable || (!file && endpoint())) ? RetryRestore : Ready;
        return;
    }
    status=Restoring;
    accountPost(@"login",@{},deviceToken,^(NSInteger http,NSDictionary *result){
        if(http==200 && validToken(result[@"session"])) {
            playerSession=result[@"session"];
            acceptSeat(result);
            status=Ready;
        } else if(http==401) {
            forgetDevice(deviceToken);
            clearLogin();
            status=Ready;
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
    scaleX=size.width/(x1-x0);
    scaleY=size.height/(y1-y0);
    left=-x0*scaleX;
    top=-y0*scaleY;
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
#if TARGET_OS_IPHONE
    if(i<0)[surface endEditing:YES];
    else {
        editors[i].hidden=NO;
        [editors[i] becomeFirstResponder];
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
    if(status==Sending || status==Restoring || issuedCode)return;
    account_select(-1);
    setValue(editors[1],@"");
    setValue(editors[2],@"");
    page=Page(mode);
    status=Ready;
}
static Status rememberLogin() {
    if(!deviceToken)return SessionOnly; // Older servers only issue play sessions.
    return saveDevice(deviceToken) ? Ready : SaveFailed;
}
static void submitCredentials(NSString *name,NSString *password,NSString *code) {
    if(status==Sending || status==Restoring || playerSession)return;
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
    removeEditors();
    status=issuedCode ? rememberLogin() : Ready;
    issuedCode=nil;
}
extern "C" void account_logout() {
    if(status==Sending || status==Restoring)return;
    NSString *bearer=deviceToken ?: playerSession;
    bool removed=!deviceToken || forgetDevice(deviceToken);
    clearLogin();
    if(!bearer){status=Ready;return;}
    status=Sending;
    accountPost(@"logout",@{},bearer,^(NSInteger http,NSDictionary *) {
        status=http==204 ? Ready : (removed ? LogoutUnconfirmed : ClearFailed);
    });
}

@interface SSFieldActions : NSObject
@end
@implementation SSFieldActions
- (void)advance:(Editor *)sender {
    int last=page==Recover ? 2 : 1;
    if(sender==editors[last])account_submit();
    else account_select(sender==editors[0] ? 1 : 2);
}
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
    [field addTarget:actions action:@selector(advance:) forControlEvents:UIControlEventEditingDidEndOnExit];
#else
    Editor *field=(i && !issuedCode) ? [NSSecureTextField new] : [NSTextField new];
    field.bezeled=NO;
    field.drawsBackground=NO;
    field.focusRingType=NSFocusRingTypeNone;
    [field.cell setScrollable:YES];
    field.textColor=[NSColor colorWithSRGBRed:1 green:0.94 blue:0.81 alpha:1];
    field.target=actions;
    field.action=@selector(advance:);
#endif
    [surface addSubview:field];
    return field;
}

// Called once per visible form row. The two lines of the recovery code
// remain in native views, outside the Vulkan capture buffer.
extern "C" void account_field(int i,float x,float y,float w,float h,int visible,int chinese) {
    if(!visible){editors[i].hidden=YES;return;}
    if(!editors[i])editors[i]=makeEditor(i);
    Editor *field=editors[i];
    field.hidden=NO;
    bool receipt=issuedCode!=nil;
    const CGFloat size=(receipt ? 31 : 26)*scaleY;
    CGRect frame=editorRect(x,y,w,h);
    NSString *label=i==0 ? (chinese?@"游戏账号":@"Username") :
        i==1 ? (chinese?@"密码":@"Password") : (chinese?@"恢复码":@"Recovery code");
    if(receipt) {
        NSString *line=[issuedCode substringWithRange:NSMakeRange(i*16,16)];
        if(![value(field) isEqual:line])setValue(field,line);
        label=@"";
    }
#if TARGET_OS_IPHONE
    field.textAlignment=receipt?NSTextAlignmentCenter:NSTextAlignmentLeft;
    field.enabled=!receipt && status!=Sending;
    const auto key=i==(page==Recover ? 2 : 1) ? UIReturnKeyGo : UIReturnKeyNext;
    if(field.returnKeyType!=key)field.returnKeyType=key;
    field.accessibilityLabel=label;
    field.font=receipt?[UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium]:[UIFont systemFontOfSize:size];
#else
    field.alignment=receipt?NSTextAlignmentCenter:NSTextAlignmentLeft;
    field.editable=!receipt && status!=Sending;
    field.selectable=!receipt;
    field.accessibilityLabel=label;
    field.font=receipt?[NSFont monospacedSystemFontOfSize:size weight:NSFontWeightMedium]:[NSFont systemFontOfSize:size];
    CGFloat height=field.intrinsicContentSize.height;
    frame.origin.y+=round((frame.size.height-height)/2);
    frame.size.height=height;
    if(!receipt){
        Editor *next=editors[i==(page==Recover ? 2 : 1) ? 0 : i+1];
        if(field.nextKeyView!=next)field.nextKeyView=next;
    }
#endif
    if(!CGRectEqualToRect(field.frame,frame))field.frame=frame;
}

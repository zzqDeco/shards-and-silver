// Included by relay.mm. The session lives only in memory. Use native secure
// text fields so the game never receives passwords through its input stream.
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#else
#import <AppKit/AppKit.h>
#endif

static bool accountBusy, profileChanged;

typedef void (^Reply)(NSInteger choice, NSArray<NSString *> *fields);
static void ask(NSString *title, NSString *note, NSArray<NSString *> *actions,
                NSArray<NSString *> *labels, Reply reply) {
#if TARGET_OS_IPHONE
    UIViewController *owner=nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class] &&
            scene.activationState==UISceneActivationStateForegroundActive) {
            owner=((UIWindowScene *)scene).keyWindow.rootViewController;
            if (owner) break;
        }
    }
    if (!owner) { reply(-1,@[]); return; }
    UIAlertController *box=[UIAlertController alertControllerWithTitle:title message:note
        preferredStyle:UIAlertControllerStyleAlert];
    for (NSUInteger i=0;i<labels.count;i++) {
        [box addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder=labels[i];
            field.autocapitalizationType=UITextAutocapitalizationTypeNone;
            field.autocorrectionType=UITextAutocorrectionTypeNo;
            field.secureTextEntry=i>0;
        }];
    }
    __weak UIAlertController *weakBox=box;
    for (NSUInteger i=0;i<actions.count;i++) {
        UIAlertActionStyle style=i+1==actions.count && i>0 ? UIAlertActionStyleCancel : UIAlertActionStyleDefault;
        [box addAction:[UIAlertAction actionWithTitle:actions[i] style:style handler:^(UIAlertAction *action){
            NSMutableArray *values=[NSMutableArray array];
            for (UITextField *field in weakBox.textFields) {
                [values addObject:field.text ?: @""];
                field.text=@"";
            }
            [owner dismissViewControllerAnimated:YES completion:^{ reply(i,values); }];
        }]];
    }
    [owner presentViewController:box animated:YES completion:nil];
#else
    NSAlert *box=[NSAlert new];
    box.messageText=title;
    box.informativeText=note;
    for (NSString *label in actions) [box addButtonWithTitle:label];
    NSMutableArray<NSTextField *> *fields=[NSMutableArray array];
    if (labels.count) {
        NSView *panel=[[NSView alloc] initWithFrame:NSMakeRect(0,0,340,36*labels.count)];
        for (NSUInteger i=0;i<labels.count;i++){
            NSTextField *field=i ? [NSSecureTextField new] : [NSTextField new];
            field.frame=NSMakeRect(0,36*(labels.count-i-1),340,28);
            field.placeholderString=labels[i];
            [panel addSubview:field];
            [fields addObject:field];
        }
        box.accessoryView=panel;
        box.window.initialFirstResponder=fields.firstObject;
    }
    NSInteger idx=[box runModal]-NSAlertFirstButtonReturn;
    NSMutableArray *values=[NSMutableArray array];
    for (NSTextField *field in fields){
        [values addObject:field.stringValue];
        field.stringValue=@"";
    }
    reply(idx,values);
#endif
}

static void accountDone(){
    accountBusy=false;
    profileChanged=true;
}
static void accountNotice(bool zh,NSString *title,NSString *note){
    ask(title,note,@[zh?@"知道了":@"Done"],@[],^(NSInteger, NSArray *){accountDone();});
}

// All account requests share the game endpoint's origin and rejection of
// redirects. Never store credentials in defaults, cookies or URL parameters.
static void accountPost(NSString *op, NSDictionary *body,
                        void (^finish)(NSInteger,NSDictionary *)) {
    NSURLComponents *parts=[NSURLComponents componentsWithURL:endpoint() resolvingAgainstBaseURL:NO];
    parts.scheme=[parts.scheme isEqual:@"wss"] ? @"https" : @"http";
    parts.path=[@"/shards/v1/account/" stringByAppendingString:op];
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:parts.URL];
    req.HTTPMethod=@"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    if ([op isEqual:@"logout"] && playerSession)
        [req setValue:[@"Bearer " stringByAppendingString:playerSession] forHTTPHeaderField:@"Authorization"];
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

static void accountForm(bool zh,NSInteger chosen,NSString *action) {
    NSString *cancel=zh?@"取消":@"Cancel";
    NSMutableArray *labels=[NSMutableArray arrayWithObjects:zh?@"游戏账号":@"Username",
        zh?@"密码（至少 15 个字符）":@"Password (15 characters or more)",nil];
    if(chosen==2) {
        labels[1]=zh?@"新密码（至少 15 个字符）":@"New password (15 characters or more)";
        [labels addObject:zh?@"恢复码":@"Recovery code"];
    }
    ask(action,zh?@"账号使用 3 到 32 位英文字母、数字、短横线或下划线。请使用独立的游戏密码。":
        @"Use 3–32 letters (A–Z), numbers, hyphens or underscores. Use a password unique to this game.",
        @[action,cancel],labels,^(NSInteger choice,NSArray<NSString *> *v){
        if(choice!=0){accountDone();return;}
        NSString *op=@[@"login",@"register",@"recover"][chosen];
        NSMutableDictionary *body=[@{@"name":v[0],@"password":v[1]} mutableCopy];
        if(chosen==2)body[@"recovery"]=v[2];
        accountPost(op,body,^(NSInteger status,NSDictionary *value){
            NSString *token=value[@"session"];
            if(status!=200 || ![token isKindOfClass:NSString.class] || token.length!=43){
                accountNotice(zh,action,status==429 ?
                    (zh?@"请稍后再试。":@"Please try again in a minute.") :
                    (zh?@"未能完成。请检查账号信息和网络。":@"Check your account details and network connection."));
                return;
            }
            playerSession=token;
            NSString *code=value[@"recovery"];
            if([code isKindOfClass:NSString.class] && code.length) {
                accountNotice(zh,zh?@"请保存一次性恢复码":@"Save your single-use recovery code",
                    [NSString stringWithFormat:@"%@\n\n%@",code,zh?@"仅显示一次。恢复账号后旧码失效。":
                    @"Shown only once. Recovery invalidates any older code."]);
            } else accountDone();
        });
    });
}

extern "C" int account_signed_in(){return playerSession!=nil;}
extern "C" int account_poll(){
    if(accountBusy)return 1;
    if(profileChanged){profileChanged=false;return 2;}
    return 0;
}
extern "C" void account_show(int chinese) {
    if(accountBusy || !endpoint())return;
    accountBusy=true;
    const bool zh=chinese!=0;
    NSString *cancel=zh?@"取消":@"Cancel";
    if(playerSession){
        ask(zh?@"退出账号":@"Sign out",zh?@"再次排位需要重新登录。":@"Sign in again before your next ranked match.",
            @[zh?@"退出":@"Sign out",cancel],@[],^(NSInteger choice,NSArray *){
                if(choice!=0){accountDone();return;}
                accountPost(@"logout",@{},^(NSInteger status,NSDictionary *){
                    playerSession=nil;
                    if(status==204)accountDone();
                    else accountNotice(zh,zh?@"已退出本机账号":@"Signed out locally",
                        zh?@"服务端未确认退出。":@"The server did not confirm sign-out.");
                });
            });
        return;
    }
    NSArray *choices=zh?@[@"登录",@"注册",@"恢复账号",cancel]:@[@"Sign in",@"Register",@"Recover account",cancel];
    ask(zh?@"游戏账号":@"Shards & Silver",zh?@"登录后可领取每日福利、参加排位。":@"Sign in for daily gifts and ranked matches.",
        choices,@[],^(NSInteger idx,NSArray *){
            if(idx<0||idx>2){accountDone();return;}
            accountForm(zh,idx,choices[idx]);
        });
}

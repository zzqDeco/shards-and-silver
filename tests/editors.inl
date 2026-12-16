// Exercise the real AppKit controls in a detached view. No window, account
// request, text entry or system store is needed.
#include <cassert>

@interface SSCountedField : NSTextField
@property NSUInteger writes;
@end
@implementation SSCountedField
- (void)setFont:(NSFont *)font { self.writes++; [super setFont:font]; }
- (void)setEditable:(BOOL)flag { self.writes++; [super setEditable:flag]; }
- (void)setSelectable:(BOOL)flag { self.writes++; [super setSelectable:flag]; }
- (void)setAccessibilityLabel:(NSString *)label { self.writes++; [super setAccessibilityLabel:label]; }
@end

static void testEditors() {
    NSView *host=[[NSView alloc] initWithFrame:NSMakeRect(0,0,1280,720)];
    surface=host;
    account_bounds(0,0,1280,720);
    for(int i : {-2,3}) {
        account_page(i);
        account_select(i);
        account_field(i,900,330,270,60,1,0);
        account_field(i,0,0,0,0,0,0);
    }
    assert(page==Login && !host.subviews.count);

    SSCountedField *counted=[SSCountedField new];
    editors[0]=counted;
    [host addSubview:counted];
    const std::function<void()> unchanged=[] {account_field(0,900,330,270,60,1,0);};
    platform_frame(unchanged);
    counted.writes=0;
    for(int frame=0;frame<120;frame++)platform_frame(unchanged);
    assert(counted.writes==0);
    account_field(0,900,330,270,60,1,1);
    assert(counted.writes>0);
    removeEditors();

    const auto form=[] {
        account_field(0,900,330,270,60,1,0);
        account_field(1,900,436,270,60,1,0);
    };
    form();
    form();
    assert(host.subviews.count==2 && [editors[1] isKindOfClass:NSSecureTextField.class]);
    assert([editors[0].appearance.name isEqual:NSAppearanceNameDarkAqua]);
    assert([editors[1].appearance.name isEqual:NSAppearanceNameDarkAqua]);
    assert(editors[0].nextKeyView==editors[1] && editors[1].nextKeyView==editors[0]);
    status=Sending;
    form();
    assert(!editors[0].editable && !editors[1].editable);
    status=Ready;
    account_page(Recover);
    account_field(2,900,500,270,60,1,0);
    form();
    assert(editors[0].editable && editors[1].editable && editors[1].nextKeyView==editors[2]);
    assert([editors[1].accessibilityLabel isEqual:@"New password"]);
    assert([editors[2] isKindOfClass:NSSecureTextField.class]);
    removeEditors();
    assert(!host.subviews.count);
    account_page(Login);
    surface=nil;
    puts("PASS native editor bounds, stable properties, appearance, focus chain and send state");
}

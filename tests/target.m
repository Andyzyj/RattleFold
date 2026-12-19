#import "Items.h"
#import <ApplicationServices/ApplicationServices.h>

@interface TestOwner : NSObject
@end
@implementation TestOwner
- (pid_t)processIdentifier { return getpid(); }
- (BOOL)isTerminated { return NO; }
@end

static NSDictionary *root;
static int presses;
static AXError answer;
static AXError fakeRead(AXUIElementRef element, CFStringRef key, CFTypeRef *result) {
    id value = ((__bridge NSDictionary *)element)[(__bridge NSString *)key];
    if (!value) return kAXErrorAttributeUnsupported;
    *result = CFBridgingRetain(value);
    return kAXErrorSuccess;
}

static AXError fakePress(AXUIElementRef element, CFStringRef action) {
    assert([((__bridge NSDictionary *)element)[@"name"] isEqual:@"B"]);
    assert(CFEqual(action, kAXPressAction));
    ++presses;
    return answer;
}

static AXError fakePid(AXUIElementRef element, pid_t *pid) {
    *pid = [((__bridge NSDictionary *)element)[@"pid"] intValue];
    return kAXErrorSuccess;
}

#define AXUIElementCreateApplication(pid) CFBridgingRetain(root)
#define AXUIElementCopyAttributeValue fakeRead
#define AXIsProcessTrusted() 1
#define AXUIElementGetPid fakePid
#define AXUIElementPerformAction fakePress
#define AXUIElementSetMessagingTimeout(element, wait) ((void)0)
#import "../src/Slots.m"

NSString *const ToggleName = @"toggle";
NSString *const DividerName = @"divider";
int tray_overflow(void) { return 0; }
int tray_own_at(int center, NSScreen *screen) { (void)center; (void)screen; return 0; }

static BOOL differentDisplays(id pinnedTarget) {
    SlotInfo *pin = [SlotInfo new], *unknown = [SlotInfo new], *edge = [SlotInfo new];
    pin->kind = unknown->kind = Application;
    pin->bundle = unknown->bundle = @"example.multiple";
    pin->center = unknown->center = 400;
    pin->target = pinnedTarget;
    pin->number = @1;
    unknown->number = @2;
    edge->kind = Divider;
    edge->center = 380;
    selected = @[pin];
    allScreens = [@[selected, @[edge, unknown]] mutableCopy];
    assert(tray_expect(470) == 1 && tray_entries().count == 1);
    return tray_entries().firstObject == unknown && !unknown->target;
}

int main(void) {
    @autoreleasepool {
        NSDictionary *other = @{@"name":@"B", @"AXSubrole":@"AXMenuExtra", @"pid":@(getpid())};
        if (!differentDisplays(other)) {
            fputs("A hidden item borrowed a pinned target from another display.\n", stderr);
            return 1;
        }
        SlotInfo *alreadyHidden = [SlotInfo new], *visible = [SlotInfo new], *divider = [SlotInfo new];
        alreadyHidden->bundle = visible->bundle = @"example.multi";
        alreadyHidden->number = @10;
        visible->number = @11;
        alreadyHidden->displayID = visible->displayID = @2;
        alreadyHidden->center = 520;
        visible->center = 320;
        divider->kind = Divider;
        divider->center = 410;
        allScreens = [@[@[visible, divider, alreadyHidden]] mutableCopy];
        NSDictionary *copies = visibleCopies(@"example.multi");
        assert(copies.count == 1 && [copies[@11] isEqual:@2]);
        divider->kind = Toggle;
        divider->left = 415;
        assert([visibleCopies(@"example.multi") isEqual:copies]);
        divider->kind = Unresolved;
        assert(!visibleCopies(@"example.multi").count);
        root = @{@"AXExtrasMenuBar":@{@"AXChildren":@[other]}};
        SlotInfo *selectedItem = [SlotInfo new];
        selectedItem->owner = (id)[TestOwner new];
        selectedItem->slotName = @"A";
        if ([selectedItem press] || presses) {
            fputs("The unidentifiable item A activated the remaining item B.\n", stderr);
            return 1;
        }
        selectedItem->target = @{@"AXSubrole":@"AXMenuExtra", @"pid":@(getpid() + 1)};
        assert(![selectedItem press] && presses == 0);
        selectedItem->target = other;
        answer = kAXErrorCannotComplete;
        assert([selectedItem press] && presses == 1);
        answer = kAXErrorActionUnsupported;
        assert(![selectedItem press] && presses == 2);
        puts("Exact targets, modal menu timeouts and refused actions passed.");
    }
}

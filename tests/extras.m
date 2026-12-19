#import "Items.h"
#import <ApplicationServices/ApplicationServices.h>

static NSDictionary *tree;
static NSArray *apps, *saved;
static BOOL trusted = YES;

@interface ExtraApp : NSObject
@property NSString *bundleIdentifier;
@property pid_t processIdentifier;
@property(getter=isTerminated) BOOL terminated;
@end
@implementation ExtraApp
@end

@interface TestWorkspace : NSObject
+ (instancetype)sharedWorkspace;
- (NSArray *)runningApplications;
@end
@implementation TestWorkspace
+ (instancetype)sharedWorkspace { return [self new]; }
- (NSArray *)runningApplications { return apps; }
@end

@interface TestEdge : NSObject
@end
@implementation TestEdge
- (id)button { return self; }
- (CGRect)accessibilityFrame {
    return CGRectMake(-3880, NSMaxY(NSScreen.screens.firstObject.frame) - 29, 5000, 24);
}
@end

static AXError readNode(AXUIElementRef element, CFStringRef key, CFTypeRef *result) {
    NSDictionary *node = (__bridge NSDictionary *)element;
    id value = node[(__bridge NSString *)key];
    if (!value) return kAXErrorAttributeUnsupported;
    *result = CFBridgingRetain(value);
    return kAXErrorSuccess;
}

// Reproduce a display with no window titles or visible frames for hidden extras.
#define AXUIElementCreateApplication(pid) CFBridgingRetain((pid) == 700002 ? @{} : tree)
#define AXUIElementSetMessagingTimeout(element, timeout) ((void)0)
#define AXUIElementCopyAttributeValue readNode
#define AXIsProcessTrusted() trusted
#define NSWorkspace TestWorkspace
#define tray_entries() saved
#import "../src/Extras.m"

static NSDictionary *item(NSString *subrole, CGFloat x, CGFloat y) {
    CGPoint position = CGPointMake(x, y);
    CGSize size = CGSizeMake(24, 24);
    return @{@"AXSubrole":subrole,
             @"AXPosition":CFBridgingRelease(AXValueCreate(kAXValueCGPointType, &position)),
             @"AXSize":CFBridgingRelease(AXValueCreate(kAXValueCGSizeType, &size))};
}

void checkExtras(void) {
    NSDictionary *first = item(@"AXMenuExtra", -3910, 5);
    NSDictionary *second = item(@"AXMenuExtra", -3944, 5);
    tree = @{@"AXExtrasMenuBar":@{@"AXChildren":@[
        first, second, item(@"AXMenuExtra", 1280, 5), item(@"AXMenuExtra", -4010, 1205),
        item(@"AXMenuItem", -4050, 5), @{@"AXSubrole":@"AXMenuExtra"}
    ]}};
    CGRect edge = CGRectMake(-3880, 5, 5000, 24);
    NSArray<SlotInfo *> *hidden = extrasFor(NSRunningApplication.currentApplication, edge);
    assert(hidden.count == 2);
    assert(hidden[0]->target == first && hidden[0]->center == 18);
    assert(hidden[1]->target == second && hidden[1]->center == 52);

    ExtraApp *live = [ExtraApp new], *slow = [ExtraApp new], *system = [ExtraApp new];
    live.processIdentifier = 700001;
    slow.processIdentifier = 700002;
    system.processIdentifier = 700003;
    live.bundleIdentifier = @"local.live";
    slow.bundleIdentifier = @"local.slow";
    system.bundleIdentifier = @"com.apple.controlcenter";
    apps = @[live, slow, system];
    NSStatusItem *divider = (id)[TestEdge new];
    SlotInfo *duplicate = [SlotInfo new], *fallback = [SlotInfo new];
    duplicate->owner = (id)live;
    duplicate->target = first;
    fallback->owner = (id)slow;
    fallback->center = 32;
    saved = @[duplicate, fallback];
    hidden = tray_hidden_items(divider);
    assert(hidden.count == 3 && hidden[1] == fallback);
    assert(hidden[0]->target == first && hidden[2]->target == second);
    slow.terminated = YES;
    assert(tray_hidden_items(divider).count == 2);
    SlotInfo *unknown = [SlotInfo new], *missing = [SlotInfo new];
    unknown->owner = missing->owner = (id)live;
    saved = @[unknown, duplicate];
    assert(tray_hidden_items(divider).count == 2);
    saved = @[unknown, duplicate, missing];
    hidden = tray_hidden_items(divider);
    assert(hidden.count == 3 && [hidden containsObject:missing] && !missing->target);
    live.bundleIdentifier = @"org.example.monitor";
    assert(!tray_hidden_items(divider).count);
    trusted = NO;
    assert(tray_hidden_items(divider) == saved);
    tree = @{};
    assert(!extrasFor(NSRunningApplication.currentApplication, edge).count);
    puts("Offscreen menu extras, pinned items and other displays passed.");
}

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
@property CGRect frame;
@end
@implementation TestEdge
- (id)button { return self; }
- (CGRect)accessibilityFrame {
    return self.frame;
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
#define CGWindowListCopyWindowInfo(...) CFBridgingRetain(@[])
#import "../src/Extras.m"

static NSArray *tray_hidden_items(NSStatusItem *divider) {
    if (!trusted) return saved;
    __block NSArray *result;
    collect(apps, edgeFrame(divider), CGRectNull, NO, saved, ^(__unused NSArray *visible, NSArray *hidden) { result = hidden; });
    return result;
}

static NSDictionary *item(NSString *subrole, CGFloat x, CGFloat y) {
    CGPoint position = CGPointMake(x, y);
    CGSize size = CGSizeMake(24, 24);
    return @{@"AXSubrole":subrole,
             @"AXPosition":CFBridgingRelease(AXValueCreate(kAXValueCGPointType, &position)),
             @"AXSize":CFBridgingRelease(AXValueCreate(kAXValueCGSizeType, &size))};
}

static NSStatusItem *statusItem(CGFloat x, CGFloat width) {
    TestEdge *edge = [TestEdge new];
    edge.frame = CGRectMake(x, NSMaxY(NSScreen.screens.firstObject.frame) - 29, width, 24);
    return (id)edge;
}

static void checkMenuAnchors(void) {
    NSStatusItem *handle = statusItem(470, 20);
    SlotInfo *chosen = [SlotInfo new], *neighbor = [SlotInfo new];
    chosen->owner = neighbor->owner = NSRunningApplication.currentApplication;
    neighbor->target = item(@"AXMenuExtra", 420, 5);
    chosen->target = item(@"AXMenuExtra", -3944, 5);
    assert(tray_has_menu_anchor(neighbor, handle));
    assert(!tray_has_menu_anchor(chosen, handle));
    chosen->target = item(@"AXMenuExtra", -10, 5);
    assert(!tray_has_menu_anchor(chosen, handle));
    chosen->target = item(@"AXMenuExtra", 382, 1205);
    assert(!tray_has_menu_anchor(chosen, handle));
    chosen->target = item(@"AXMenuExtra", 382, 5);
    assert(tray_has_menu_anchor(chosen, handle));
    chosen->target = nil;
    assert(!tray_has_menu_anchor(chosen, handle));
}

void checkExtras(void) {
    checkMenuAnchors();
    NSDictionary *first = item(@"AXMenuExtra", -3910, 5);
    NSDictionary *second = item(@"AXMenuExtra", -3944, 5);
    tree = @{@"AXExtrasMenuBar":@{@"AXChildren":@[
        first, second, item(@"AXMenuExtra", 1280, 5), item(@"AXMenuExtra", -4010, 1205),
        item(@"AXMenuItem", -4050, 5), @{@"AXSubrole":@"AXMenuExtra"}
    ]}};
    CGRect edge = CGRectMake(-3880, 5, 5000, 24);
    CGRect toggle = CGRectMake(1055, 5, 20, 24);
    assert(!tray_frames_ready(CGRectMake(1033, 5, 5002, 24), toggle, YES));
    assert(tray_frames_ready(CGRectMake(-3961, 5, 5002, 24), toggle, YES));
    assert(!tray_frames_ready(CGRectMake(-3961, 5, 5002, 24), toggle, NO));
    assert(tray_frames_ready(CGRectMake(1033, 5, 8, 24), toggle, NO));
    CGRect screen = CGRectMake(0, 0, 1440, 900);
    assert(onBar(CGRectMake(-3920, 5, 20, 24), edge, screen));
    assert(!onBar(CGRectMake(-100, 5, 20, 24), edge, screen));
    assert(!onBar(CGRectMake(-100, 5, 20, 24), CGRectMake(1040, 5, 8, 24), screen));
    assert(onBar(CGRectMake(1100, 5, 20, 24), edge, screen));
    NSArray<SlotInfo *> *hidden = extrasFor(NSRunningApplication.currentApplication, edge, CGRectNull, nil);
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
    apps = @[live, slow];
    NSStatusItem *divider = statusItem(-3880, 5000);
    SlotInfo *duplicate = [SlotInfo new], *fallback = [SlotInfo new];
    duplicate->owner = (id)live;
    duplicate->target = first;
    fallback->owner = (id)slow;
    fallback->center = 32;
    saved = @[duplicate, fallback];
    hidden = tray_hidden_items(divider);
    assert(hidden.count == 3 && hidden[1] == fallback);
    assert(hidden[0]->target == first && hidden[2]->target == second);
    // The organizer can see a new item before the scheduled grid refresh.
    collect(apps, edgeFrame(divider), CGRectNull, YES, saved, ^(NSArray *visible, NSArray *items) {
        assert(visible.count == 1 && items.count == 3);
        assert(tray_match(items, hidden.lastObject) && [items containsObject:fallback]);
    });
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
    NSArray<SlotInfo *> *readouts = extrasFor((id)live, edge, CGRectNull, nil);
    assert(readouts.count == 2 && readouts[0].canMove && readouts[1].canMove);
    readouts[0].allowedInTray = YES;
    assert(readouts[0].allowedInTray && !readouts[1].allowedInTray);
    tree = @{@"AXExtrasMenuBar":@{@"AXChildren":@[second, first]}};
    NSArray<SlotInfo *> *reordered = extrasFor((id)live, edge, CGRectNull, nil);
    assert(!reordered[0].allowedInTray && reordered[1].allowedInTray);
    assert(!tray_hidden_items(divider).count);
    readouts[0].allowedInTray = NO;
    assert(!reordered[1].allowedInTray);
    SlotInfo *module = [SlotInfo new];
    module->bundle = system.bundleIdentifier;
    module->owner = (id)system;
    module->target = first;
    module->kind = System;
    for (NSString *key in @[@"controlcenter", @"clock", @"audiovideo", @"screenrecording", @"privacy"]) {
        module->identifier = [@"com.apple.menuextra." stringByAppendingString:key];
        module.allowedInTray = YES;
        assert(!module.canMove && !module.allowedInTray);
    }
    for (NSString *key in @[@"battery", @"wifi", @"now-playing", @"bluetooth", @"sound"]) {
        module->identifier = [@"com.apple.menuextra." stringByAppendingString:key];
        assert(module.canMove && !module.allowedInTray);
        module.allowedInTray = YES;
        assert(module.allowedInTray);
        module.allowedInTray = NO;
    }
    assert(tray_classify(@"org.test", nil, @"org.test.cpu") == Pinned);
    assert(tray_classify(@"org.test", nil, @"org.test.app") == Application);
    live.bundleIdentifier = @"local.live";
    saved = @[duplicate];
    tree = @{@"AXExtrasMenuBar":@{@"AXChildren":@[second]}};
    hidden = tray_hidden_items(divider);
    assert(hidden.count == 1 && hidden.firstObject->target == second);
    saved = @[];
    trusted = NO;
    assert(tray_hidden_items(divider) == saved);
    tree = @{};
    assert(!extrasFor(NSRunningApplication.currentApplication, edge, CGRectNull, nil).count);
    puts("Offscreen menu extras, pinned items and other displays passed.");
}

#import "Relocate.h"
#import <ApplicationServices/ApplicationServices.h>

@interface Fixture : NSObject
@property CGRect frame;
@property(getter=isVisible) BOOL visible;
@property(getter=isTerminated) BOOL terminated;
@property pid_t processIdentifier;
@end

static Fixture *screen, *handle, *secondary;
static SlotInfo *selected;
static NSMutableDictionary *target;
static NSDictionary *hit;
static NSArray *fixtureWindows;
static CGRect fixtureDisplay;
static CGPoint start, written;
static BOOL trusted, fixtureWritable, rejectWrite, cancelOnHit;
static int writes, delayedFrames;
static RFBoundaryMove *boundary;

@implementation Fixture
+ (NSArray *)screens { return secondary ? @[screen, secondary] : @[screen]; }
- (NSDictionary *)deviceDescription { return @{@"NSScreenNumber": self == screen ? @2 : @3}; }
- (id)button { assert(NSThread.isMainThread); return self; }
- (CGRect)accessibilityFrame { return self.frame; }
@end

@implementation SlotInfo
- (BOOL)canMove { return kind == Application && owner && target && !owner.terminated; }
- (BOOL)press { abort(); }
- (NSString *)preferenceKey { abort(); }
- (BOOL)allowedInTray { abort(); }
- (void)setAllowedInTray:(BOOL)allowed { (void)allowed; abort(); }
@end

static AXError attributes(AXUIElementRef element, CFArrayRef keys, AXCopyMultipleAttributeOptions options,
                          CFArrayRef *result) {
    assert(!NSThread.isMainThread && (__bridge id)element == target);
    assert(options == 0);
    NSMutableArray *values = [NSMutableArray array];
    BOOL folded = delayedFrames > 0;
    if (folded) delayedFrames--;
    for (NSString *key in (__bridge NSArray *)keys) {
        if (folded && [key isEqual:@"AXPosition"]) {
            CGPoint offscreen = CGPointMake(-5000, -95);
            [values addObject:CFBridgingRelease(AXValueCreate(kAXValueCGPointType, &offscreen))];
        } else [values addObject:target[key] ?: NSNull.null];
    }
    *result = CFBridgingRetain(values);
    return kAXErrorSuccess;
}

static AXError hitAt(float x, float y, AXUIElementRef *element) {
    if (!hit || x != start.x || y != start.y) return kAXErrorNoValue;
    *element = CFBridgingRetain(hit);
    if (cancelOnHit) tray_cancel_move();
    return kAXErrorSuccess;
}

static AXError writePosition(AXUIElementRef element, CFStringRef key, CFTypeRef value) {
    assert(!NSThread.isMainThread && (__bridge id)element == target && CFEqual(key, kAXPositionAttribute));
    assert(AXValueGetValue(value, kAXValueCGPointType, &written));
    writes++;
    return rejectWrite ? kAXErrorCannotComplete : kAXErrorSuccess;
}

// Only AX and status window metadata are needed, even for a read-only item.
#define NSScreen Fixture
#define CGDisplayBounds(id) ((id) == 2 ? fixtureDisplay : CGRectOffset(fixtureDisplay, 1440, 0))
#define CGWindowListCopyWindowInfo(...) CFBridgingRetain(fixtureWindows)
#define AXIsProcessTrusted() trusted
#define AXUIElementGetTypeID() CFDictionaryGetTypeID()
#define AXUIElementGetPid(element, out) (*(out) = [((__bridge NSDictionary *)(element))[@"pid"] intValue], kAXErrorSuccess)
#define AXUIElementSetMessagingTimeout(...) ((void)0)
#define AXUIElementCopyMultipleAttributeValues attributes
#define AXUIElementCreateSystemWide() CFBridgingRetain(@{})
#define AXUIElementCopyElementAtPosition(system, x, y, out) hitAt(x, y, out)
#define AXUIElementIsAttributeSettable(element, key, out) (*(out) = fixtureWritable, kAXErrorSuccess)
#define AXUIElementSetAttributeValue writePosition
#define usleep(...) ((void)0)
#import "../src/Relocate.m"

static NSDictionary *slotWindow(CGFloat x, CGFloat width, int number) {
    CGRect slot = CGRectMake(x, fixtureDisplay.origin.y, width, 34);
    return @{(__bridge id)kCGWindowNumber: @(number),
             (__bridge id)kCGWindowLayer: @(CGWindowLevelForKey(kCGStatusWindowLevelKey)),
             (__bridge id)kCGWindowAlpha: @1,
             (__bridge id)kCGWindowBounds: CFBridgingRelease(CGRectCreateDictionaryRepresentation(slot))};
}

static void prepare(BOOL intoTray) {
    trusted = YES;
    fixtureWritable = rejectWrite = cancelOnHit = NO;
    writes = delayedFrames = 0;
    boundary = nil;
    fixtureDisplay = CGRectMake(-1440, -100, 1440, 900);
    secondary = nil;
    screen = [Fixture new];
    screen.frame = CGRectMake(-1440, 100, 1440, 900);
    handle = [Fixture new];
    handle.visible = YES;
    handle.frame = CGRectMake(-571, 971, 20, 24);
    CGFloat x = intoTray ? -544 : -612;
    fixtureWindows = @[slotWindow(-578, 34, 1), slotWindow(x, 34, 2), slotWindow(-496, 34, 3)];
    CGPoint pos = CGPointMake(x + 7, -95);
    CGSize size = CGSizeMake(20, 24);
    start = CGPointMake(x + 17, -83);
    target = [@{@"pid": @700001, @"AXRole": @"AXMenuBarItem", @"AXSubrole": @"AXMenuExtra",
                @"AXPosition": CFBridgingRelease(AXValueCreate(kAXValueCGPointType, &pos)),
                @"AXSize": CFBridgingRelease(AXValueCreate(kAXValueCGSizeType, &size))} mutableCopy];
    hit = target;
    Fixture *app = [Fixture new];
    app.processIdentifier = 700001;
    selected = [SlotInfo new];
    selected->kind = Application;
    selected->siblings = 1;
    selected->bundle = @"local.fixture";
    selected->owner = (id)app;
    selected->target = target;
}

static BOOL request(BOOL intoTray) {
    __block BOOL completed = NO, success = NO;
    tray_relocate(selected, (id)handle, intoTray, ^(NSString *error, RFBoundaryMove *plan) {
        boundary = plan;
        assert(NSThread.isMainThread && !completed && (!error || error.length));
        completed = YES;
        success = !error;
        CFRunLoopStop(CFRunLoopGetMain());
    });
    assert(!completed);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 2, false);
    assert(completed && (!boundary || (success && !writes)));
    return success;
}

static void refused(void) {
    assert(!request(YES) && writes == 0 && !boundary);
    prepare(YES);
}

static void readOnly(BOOL intoTray) {
    prepare(intoTray);
    assert(request(intoTray) && writes == 0 && boundary.shift == (intoTray ? -34 : 34));
    assert(![boundary matches:(id)handle] && [boundary matchesOriginal:(id)handle]);
    CGFloat newX = intoTray ? -544 : -612;
    handle.frame = CGRectMake(newX + 7, 971, 20, 24);
    fixtureWindows = @[slotWindow(-578, 34, 2), slotWindow(newX, 34, 10), slotWindow(-496, 34, 3)];
    assert([boundary matches:(id)handle] && ![boundary matchesOriginal:(id)handle]);
    fixtureWindows = @[slotWindow(-578, 34, 2), slotWindow(newX, 34, 10), slotWindow(-496, 34, 4)];
    assert(![boundary matches:(id)handle]);
    fixtureWindows = @[slotWindow(-578, 34, 3), slotWindow(newX, 34, 10), slotWindow(-496, 34, 2)];
    assert(![boundary matches:(id)handle]);
}

static void secondaryDisplay(void) {
    prepare(YES);
    secondary = [Fixture new];
    secondary.frame = CGRectOffset(screen.frame, 1440, 0);
    assert(!request(YES) && !writes);
    NSArray *source = fixtureWindows;
    NSMutableDictionary *neighbor = [slotWindow(896, 34, 22) mutableCopy];
    fixtureWindows = [source arrayByAddingObjectsFromArray:@[slotWindow(862, 34, 21), neighbor]];
    assert(!request(YES) && !writes);
    neighbor[(__bridge id)kCGWindowName] = @"local.unrelated";
    assert(!request(YES) && !writes);
    neighbor[(__bridge id)kCGWindowName] = selected->bundle;
    selected->siblings = 2;
    assert(!request(YES) && !writes);
    selected->siblings = 1;
    assert(request(YES) && boundary && !writes);
    assert([boundary matchesOriginal:(id)handle]);
    handle.frame = CGRectMake(-537, 971, 20, 24);
    NSArray *swapped = @[slotWindow(-578, 34, 2), slotWindow(-544, 34, 10), slotWindow(-496, 34, 3)];
    fixtureWindows = [swapped arrayByAddingObjectsFromArray:@[slotWindow(862, 34, 21), neighbor]];
    assert(![boundary matches:(id)handle] && ![boundary matchesOriginal:(id)handle]);
    fixtureWindows = [swapped arrayByAddingObjectsFromArray:@[slotWindow(862, 34, 22), slotWindow(896, 34, 23)]];
    assert([boundary matches:(id)handle]);
    handle.frame = CGRectMake(-571, 971, 20, 24);
    fixtureWindows = [source arrayByAddingObjectsFromArray:@[slotWindow(862, 34, 24), neighbor]];
    assert([boundary matchesOriginal:(id)handle] && ![boundary matches:(id)handle]);
}

int main(void) {
    @autoreleasepool {
        prepare(YES);
        assert(tray_move_aligned((id)handle));
        fixtureWindows = @[slotWindow(-584, 34, 1)];
        assert(!tray_move_aligned((id)handle));
        fixtureWindows = @[slotWindow(-580, 34, 1)];
        assert(!tray_move_aligned((id)handle));
        readOnly(YES);
        readOnly(NO);
        secondaryDisplay();
        prepare(NO);
        delayedFrames = 20;
        assert(request(NO) && delayedFrames == 0 && boundary && !writes);
        prepare(NO);
        delayedFrames = 100;
        assert(!request(NO) && !boundary && !writes);
        delayedFrames = 0;
        prepare(YES);
        trusted = NO; refused();
        cancelOnHit = YES; refused();
        handle.frame = CGRectMake(-615, 971, 20, 24);
        fixtureWindows = @[slotWindow(-622, 34, 1), slotWindow(-588, 44, 3), slotWindow(-544, 34, 2)];
        refused();
        selected->kind = LiveIndicator; refused();
        selected->kind = Unresolved; refused();
        selected->target = nil; refused();
        selected->identifier = @"saved-item";
        target[@"AXIdentifier"] = @"other-item"; refused();
        target[@"pid"] = @700002; refused();
        target[@"AXRole"] = @"AXButton"; refused();
        target[@"AXSubrole"] = @"AXMenuItem"; refused();
        target[@"AXSize"] = NSNull.null; refused();
        [target removeObjectForKey:@"AXPosition"]; refused();
        NSMutableDictionary *sibling = target.mutableCopy;
        sibling[@"id"] = @"same process, different item";
        hit = sibling; refused();
        hit = nil; refused();
        fixtureWindows = @[slotWindow(-578, 34, 1)]; refused();
        handle.frame = CGRectMake(12, 870, 20, 24); refused();
        handle.visible = NO; refused();
        prepare(NO);
        refused();

        selected->identifier = target[@"AXIdentifier"] = @"saved-item";
        fixtureWritable = YES;
        assert(request(YES) && writes == 1 && !boundary && CGPointEqualToPoint(written, CGPointMake(-605, -95)));
        prepare(NO);
        fixtureWritable = rejectWrite = YES;
        assert(!request(NO) && writes == 1 && !boundary);
        puts("Verified cursor-free moves, precise AX identity, boundary order, cancellation and refusals.");
    }
}

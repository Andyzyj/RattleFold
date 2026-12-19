#import "Relocate.h"
#import <stdatomic.h>
#import <ApplicationServices/ApplicationServices.h>

static atomic_bool cancelled;
static dispatch_group_t inFlight;

void tray_cancel_move(void) {
    atomic_store(&cancelled, true);
}

void tray_finish_move(void) {
    tray_cancel_move();
    if (inFlight) dispatch_group_wait(inFlight, DISPATCH_TIME_FOREVER);
}

static NSString *const unavailable = @"原图标被遮挡或无法定位，可在较宽的显示器上重试。";
static NSString *const interrupted = @"菜单栏布局已变化，请重试。";

static CGRect extraFrame(AXUIElementRef target, NSString *identifier) {
    NSArray *keys = @[(__bridge id)kAXRoleAttribute, (__bridge id)kAXSubroleAttribute,
                      (__bridge id)kAXPositionAttribute, (__bridge id)kAXSizeAttribute,
                      (__bridge id)kAXIdentifierAttribute];
    CFArrayRef result = NULL;
    AXError status = AXUIElementCopyMultipleAttributeValues(target, (__bridge CFArrayRef)keys, 0, &result);
    NSArray *values = CFBridgingRelease(result);
    CGRect frame;
    if (status || values.count != keys.count || ![values[0] isEqual:(__bridge id)kAXMenuBarItemRole] ||
        ![values[1] isEqual:@"AXMenuExtra"] || (identifier.length && ![identifier isEqual:values[4]]) ||
        CFGetTypeID((__bridge CFTypeRef)values[2]) != AXValueGetTypeID() ||
        CFGetTypeID((__bridge CFTypeRef)values[3]) != AXValueGetTypeID() ||
        !AXValueGetValue((__bridge AXValueRef)values[2], kAXValueCGPointType, &frame.origin) ||
        !AXValueGetValue((__bridge AXValueRef)values[3], kAXValueCGSizeType, &frame.size)) return CGRectNull;
    return frame;
}

static BOOL exactHit(AXUIElementRef target, pid_t owner, CGPoint point) {
    AXUIElementRef system = AXUIElementCreateSystemWide(), hit = NULL;
    pid_t pid = 0;
    BOOL match = system && AXUIElementCopyElementAtPosition(system, point.x, point.y, &hit) == kAXErrorSuccess &&
                 hit && CFEqual(hit, target) && AXUIElementGetPid(hit, &pid) == kAXErrorSuccess && pid == owner;
    if (hit) CFRelease(hit);
    if (system) CFRelease(system);
    return match;
}

static CGPoint middle(CGRect frame) {
    return CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
}

// The physical status window includes padding outside the button's AX frame.
static CGRect slotAt(NSArray *windows, CGRect display, CGRect button) {
    if (CGRectIsEmpty(button) || !CGRectContainsRect(display, button)) return CGRectNull;
    for (NSDictionary *window in windows) {
        if ([window[(__bridge id)kCGWindowLayer] intValue] != CGWindowLevelForKey(kCGStatusWindowLevelKey) ||
            [window[(__bridge id)kCGWindowAlpha] doubleValue] <= 0) continue;
        CFDictionaryRef bounds = (__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds];
        CGRect slot;
        if (bounds && CGRectMakeWithDictionaryRepresentation(bounds, &slot) &&
            fabs(CGRectGetMinY(slot) - CGRectGetMinY(display)) <= 2 && slot.size.height <= 64 &&
            CGRectContainsRect(CGRectInset(display, -2, -2), slot) &&
            CGRectContainsRect(CGRectInset(slot, -2, -2), button) && CGRectContainsPoint(slot, middle(button)))
            return slot;
    }
    return CGRectNull;
}

static CGRect displayFor(CGRect *toggle);

@interface RFBoundaryMove ()
@property NSInteger shift;
@property NSDictionary *expected, *original;
@end

static NSArray *displays(void) {
    NSMutableArray *frames = [NSMutableArray array];
    for (NSScreen *screen in NSScreen.screens) {
        CGRect display = CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
        [frames addObject:[NSValue valueWithRect:display]];
    }
    return frames;
}

static BOOL sameNeighbor(NSDictionary *window, CGRect frame, SlotInfo *item) {
    pid_t pid = item->owner.processIdentifier;
    if (item->kind == Application && item->siblings == 1) {
        NSString *name = window[(__bridge id)kCGWindowName];
        if ([name isEqual:item->bundle] || [window[(__bridge id)kCGWindowOwnerPID] intValue] == pid) return YES;
    }
    return exactHit((__bridge AXUIElementRef)item->target, pid, middle(frame));
}

// Positions are hints in AppKit. Verify the window IDs on each side instead of
// inferring a successful change from where the triangle ended up.
static NSDictionary *order(NSArray *windows, NSArray<NSValue *> *screens, CGRect active, CGRect toggle,
                           RFBoundaryMove *plan, SlotInfo *item) {
    CGFloat center = CGRectGetMaxX(active) - CGRectGetMidX(toggle), width = toggle.size.width;
    NSInteger shift = plan.shift;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSMutableDictionary *original = plan ? [NSMutableDictionary dictionary] : nil;
    for (NSValue *screen in screens) {
        CGRect display = screen.rectValue;
        NSMutableDictionary<NSNumber *, NSNumber *> *slots = [NSMutableDictionary dictionary];
        NSNumber *anchor = nil, *neighbor = nil;
        CGFloat adjacent = center + (shift < 0 ? -1 : 1) * (width + labs(shift)) / 2;
        for (NSDictionary *window in windows) {
            if ([window[(__bridge id)kCGWindowLayer] intValue] != CGWindowLevelForKey(kCGStatusWindowLevelKey) ||
                [window[(__bridge id)kCGWindowAlpha] doubleValue] <= 0) continue;
            CFDictionaryRef bounds = (__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds];
            CGRect slot;
            if (!bounds || !CGRectMakeWithDictionaryRepresentation(bounds, &slot) || CGRectIsEmpty(slot) ||
                fabs(CGRectGetMinY(slot) - CGRectGetMinY(display)) > 2 || slot.size.height > 64 ||
                !CGRectContainsRect(CGRectInset(display, -2, -2), slot)) continue;
            NSNumber *distance = @(CGRectGetMaxX(display) - CGRectGetMidX(slot));
            NSNumber *number = window[(__bridge id)kCGWindowNumber];
            if (slots[distance] || !number.unsignedIntValue) return nil;
            if (fabs(distance.doubleValue - center) <= 2 && fabs(slot.size.width - width) <= 1) {
                if (anchor) return nil;
                anchor = distance;
            }
            if (shift && fabs(distance.doubleValue - adjacent) <= 2 && fabs(slot.size.width - labs(shift)) <= 1) {
                if (neighbor || (!CGRectEqualToRect(display, active) && !sameNeighbor(window, slot, item))) return nil;
                neighbor = distance;
            }
            slots[distance] = number;
        }
        if (!anchor || (shift && !neighbor)) return nil;
        NSArray *positions = [slots.allKeys sortedArrayUsingSelector:@selector(compare:)];
        slots[anchor] = @0;
        NSMutableArray *sequence = [[slots objectsForKeys:positions notFoundMarker:@0] mutableCopy];
        if (shift) {
            original[screen] = sequence.copy;
            NSInteger a = [positions indexOfObject:anchor], b = [positions indexOfObject:neighbor];
            if (labs(b - a) != 1) return nil;
            [sequence exchangeObjectAtIndex:a withObjectAtIndex:b];
        }
        result[screen] = sequence;
    }
    if (!result.count || result.count != screens.count || !result[[NSValue valueWithRect:active]]) return nil;
    plan.original = original;
    return result;
}

@implementation RFBoundaryMove
- (NSDictionary *)currentOrder:(NSStatusItem *)handle {
    CGRect button = handle.button.accessibilityFrame;
    CGRect display = displayFor(&button);
    if (CGRectIsNull(display) || !handle.visible) return nil;
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly |
        kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    CGRect slot = slotAt(windows, display, button);
    if (CGRectIsNull(slot) || fabs(CGRectGetMidX(slot) - CGRectGetMidX(button)) > 1) return nil;
    return order(windows, displays(), display, slot, nil, nil);
}
- (BOOL)matches:(NSStatusItem *)handle { return [self.expected isEqual:[self currentOrder:handle]]; }
- (BOOL)matchesOriginal:(NSStatusItem *)handle { return [self.original isEqual:[self currentOrder:handle]]; }
@end

static NSString *moveItem(SlotInfo *item, CGRect display, CGRect handle, BOOL intoTray,
                          NSArray *screens, RFBoundaryMove **boundary) {
    if (!AXIsProcessTrusted()) return @"请先允许 RattleFold 使用辅助功能";
    if (![item canMove]) return @"此图标不支持移动";
    AXUIElementRef target = (__bridge AXUIElementRef)item->target;
    pid_t pid = 0;
    if (!target || CFGetTypeID(target) != AXUIElementGetTypeID() ||
        AXUIElementGetPid(target, &pid) != kAXErrorSuccess || pid <= 0 || pid == getpid() ||
        pid != item->owner.processIdentifier) return unavailable;
    AXUIElementSetMessagingTimeout(target, 0.08);
    Boolean writable = false;
    AXError status = AXUIElementIsAttributeSettable(target, kAXPositionAttribute, &writable);
    if (status && status != kAXErrorAttributeUnsupported && status != kAXErrorNotImplemented) return unavailable;
    // The toggle can already be stationary while the previously folded source is still offscreen.
    CGRect frame, source, toggle;
    NSArray *windows;
    for (int attempt = 0; ; attempt++) {
        if (atomic_load(&cancelled)) return interrupted;
        frame = extraFrame(target, item->identifier);
        if (CGRectIsEmpty(frame)) return unavailable;
        windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly |
            kCGWindowListExcludeDesktopElements, kCGNullWindowID));
        source = slotAt(windows, display, frame);
        toggle = slotAt(windows, display, handle);
        if (intoTray || (!CGRectIsNull(source) && !CGRectIsNull(toggle) &&
            fabs(CGRectGetMidX(source) - CGRectGetMidX(frame)) <= 1)) break;
        // On macOS 26 the status windows can take over half a second to reappear.
        if (attempt >= 36) return unavailable;
        usleep(25000);
    }
    if (CGRectIsNull(source) || CGRectIsNull(toggle) || CGRectEqualToRect(source, toggle) ||
        (intoTray ? CGRectGetMinX(source) < CGRectGetMaxX(toggle) : CGRectGetMaxX(source) > CGRectGetMinX(toggle)))
        return unavailable;
    CGPoint start = middle(frame);
    if (!exactHit(target, pid, start) || ![item canMove] || item->owner.processIdentifier != pid ||
        target != (__bridge AXUIElementRef)item->target) return unavailable;
    if (!AXIsProcessTrusted()) return @"辅助功能权限已更改";
    if (atomic_load(&cancelled)) return interrupted;
    if (!writable) {
        CGFloat gap = intoTray ? CGRectGetMinX(source) - CGRectGetMaxX(toggle)
                               : CGRectGetMinX(toggle) - CGRectGetMaxX(source);
        if (fabs(gap) > 2) return @"请按住 ⌘，将原图标拖到菜单栏三角旁再换边。";
        RFBoundaryMove *plan = [RFBoundaryMove new];
        plan.shift = (intoTray ? -1 : 1) * lround(source.size.width);
        plan.expected = order(windows, screens, display, toggle, plan, item);
        if (!plan.expected) return @"无法核对所有屏幕的位置，请按住 ⌘ 在菜单栏手动整理。";
        *boundary = plan;
        return nil;
    }
    CGPoint origin = frame.origin;
    origin.x = (intoTray ? CGRectGetMinX(toggle) - source.size.width : CGRectGetMaxX(toggle)) +
               frame.origin.x - source.origin.x;
    if (!CGRectContainsRect(display, (CGRect){origin, frame.size})) return unavailable;
    id value = CFBridgingRelease(AXValueCreate(kAXValueCGPointType, &origin));
    if (!value || AXUIElementSetAttributeValue(target, kAXPositionAttribute, (__bridge CFTypeRef)value))
        return @"应用未接受位置更改，请按住 ⌘ 在菜单栏中拖动";
    return nil;
}

static CGRect displayFor(CGRect *toggle) {
    for (NSScreen *screen in NSScreen.screens) {
        if (!CGRectContainsRect(screen.frame, *toggle)) continue;
        CGRect display = CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
        toggle->origin.y = CGRectGetMinY(display) + CGRectGetMaxY(screen.frame) - CGRectGetMaxY(*toggle);
        return display;
    }
    return CGRectNull;
}

// AX reports the final positions while the status windows may still be animating.
BOOL tray_move_aligned(NSStatusItem *handle) {
    CGRect toggle = handle.button.accessibilityFrame;
    CGRect display = displayFor(&toggle);
    if (CGRectIsNull(display) || !handle.visible) return NO;
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly |
        kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    CGRect slot = slotAt(windows, display, toggle);
    return !CGRectIsNull(slot) && fabs(CGRectGetMidX(slot) - CGRectGetMidX(toggle)) <= 1;
}

void tray_relocate(SlotInfo *item, NSStatusItem *handle,
                   BOOL intoTray, RFMoveResult completion) {
    static BOOL moving;
    CGRect toggle = handle.button.accessibilityFrame;
    CGRect display = displayFor(&toggle);
    if (moving || !handle.visible || CGRectIsNull(display)) {
        NSString *reason = moving ? @"正在移动图标，请稍后重试" : @"请确认三角在当前屏幕的菜单栏上";
        dispatch_async(dispatch_get_main_queue(), ^{ completion(reason, nil); });
        return;
    }
    NSArray *screens = displays();
    moving = YES;
    atomic_store(&cancelled, false);
    if (!inFlight) inFlight = dispatch_group_create();
    dispatch_group_async(inFlight, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        RFBoundaryMove *boundary = nil;
        NSString *error = moveItem(item, display, toggle, intoTray, screens, &boundary);
        dispatch_async(dispatch_get_main_queue(), ^{
            moving = NO;
            completion(error, boundary);
        });
    });
}

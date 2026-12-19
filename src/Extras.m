#import "Items.h"
#import <ApplicationServices/ApplicationServices.h>

static id readExtra(id element, CFStringRef key) {
    if (!element) return nil;
    AXUIElementRef ref = (__bridge AXUIElementRef)element;
    AXUIElementSetMessagingTimeout(ref, 0.15);
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(ref, key, &value) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static CGRect extraFrame(id element) {
    id pos = readExtra(element, kAXPositionAttribute);
    id size = readExtra(element, kAXSizeAttribute);
    CGRect result = CGRectZero;
    if (!pos || !size ||
        CFGetTypeID((__bridge CFTypeRef)pos) != AXValueGetTypeID() ||
        CFGetTypeID((__bridge CFTypeRef)size) != AXValueGetTypeID() ||
        !AXValueGetValue((__bridge AXValueRef)pos, kAXValueCGPointType, &result.origin) ||
        !AXValueGetValue((__bridge AXValueRef)size, kAXValueCGSizeType, &result.size)) return CGRectNull;
    return result;
}

static NSArray *extrasFor(NSRunningApplication *app, CGRect divider) {
    id root = CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier));
    id bar = readExtra(root, kAXExtrasMenuBarAttribute);
    NSArray *children = readExtra(bar, kAXChildrenAttribute);
    if (![children isKindOfClass:NSArray.class]) return nil;
    NSMutableArray *found = [NSMutableArray array];
    for (id child in children) {
        if (![readExtra(child, kAXSubroleAttribute) isEqual:@"AXMenuExtra"]) continue;
        CGRect frame = extraFrame(child);
        if (CGRectIsEmpty(frame) || fabs(CGRectGetMidY(frame) - CGRectGetMidY(divider)) > 12 ||
            CGRectGetMidX(frame) >= CGRectGetMinX(divider)) continue;
        SlotInfo *item = [SlotInfo new];
        item->kind = Application;
        item->owner = app;
        item->bundle = app.bundleIdentifier;
        item->target = child;
        item->center = (int)lround(CGRectGetMinX(divider) - CGRectGetMidX(frame));
        [found addObject:item];
    }
    return found;
}

static CGRect edgeFrame(NSStatusItem *edge) {
    CGRect divider = edge.button.accessibilityFrame;
    divider.origin.y = NSMaxY(NSScreen.screens.firstObject.frame) - CGRectGetMaxY(divider);
    return divider;
}

BOOL tray_pin_hidden(NSStatusItem *edge) {
    if (!AXIsProcessTrusted()) return NO;
    CGRect divider = edgeFrame(edge);
    if (CGRectIsEmpty(divider) || divider.size.width < 100) return NO;
    for (NSString *bundle in [NSUserDefaults.standardUserDefaults stringArrayForKey:@"AlwaysVisibleBundles"]) {
        for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:bundle])
            if (extrasFor(app, divider).count) return YES;
    }
    return NO;
}

NSArray<SlotInfo *> *tray_hidden_items(NSStatusItem *edge) {
    NSArray<SlotInfo *> *known = tray_entries();
    if (!AXIsProcessTrusted()) return known;
    CGRect divider = edgeFrame(edge);
    if (CGRectIsEmpty(divider) || divider.size.width < 100) return known;
    NSArray *apps = NSWorkspace.sharedWorkspace.runningApplications;
    NSMutableArray *result = [NSMutableArray array];
    dispatch_apply(apps.count, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t i) {
        @autoreleasepool {
            NSRunningApplication *app = apps[i];
            if (app.processIdentifier == getpid() || !app.bundleIdentifier || app.terminated ||
                [app.bundleIdentifier hasPrefix:@"com.apple."]) return;
            NSArray *found = extrasFor(app, divider);
            if (found.count) {
                @synchronized (result) { [result addObjectsFromArray:found]; }
            }
        }
    });
    for (SlotInfo *item in result) if (tray_pinned(item->bundle)) return nil;
    if (!result.count) return known;
    NSCountedSet *unmatched = [NSCountedSet set];
    for (SlotInfo *item in result) [unmatched addObject:@(item->owner.processIdentifier)];
    for (SlotInfo *saved in known) {
        if (!saved->target || !saved->owner || saved->owner.terminated) continue;
        BOOL matched = NO;
        for (SlotInfo *current in result) {
            if (current->owner.processIdentifier != saved->owner.processIdentifier) continue;
            if ([saved->target isEqual:current->target]) { matched = YES; break; }
        }
        if (matched) [unmatched removeObject:@(saved->owner.processIdentifier)];
        else [result addObject:saved];
    }
    // Hidden windows may have no AX identity. Count them without assigning them another icon's action.
    for (SlotInfo *saved in known) {
        if (saved->target || !saved->owner || saved->owner.terminated) continue;
        NSNumber *pid = @(saved->owner.processIdentifier);
        if ([unmatched countForObject:pid]) [unmatched removeObject:pid];
        else [result addObject:saved];
    }
    return [result sortedArrayUsingComparator:^NSComparisonResult(SlotInfo *a, SlotInfo *b) {
        return [@(a->center) compare:@(b->center)];
    }];
}

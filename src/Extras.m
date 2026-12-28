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

static NSString *windowName(NSArray *windows, CGRect frame) {
    CGPoint mid = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    for (NSDictionary *window in windows) {
        if ([window[(__bridge id)kCGWindowLayer] intValue] != CGWindowLevelForKey(kCGStatusWindowLevelKey)) continue;
        CGRect slot;
        CFDictionaryRef bounds = (__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds];
        if (bounds && CGRectMakeWithDictionaryRepresentation(bounds, &slot) && CGRectContainsPoint(slot, mid))
            return window[(__bridge id)kCGWindowName];
    }
    return nil;
}

static BOOL sameRow(CGRect frame, CGRect divider) {
    return !CGRectIsEmpty(frame) && fabs(CGRectGetMidY(frame) - CGRectGetMidY(divider)) <= 12;
}

static BOOL onBar(CGRect frame, CGRect divider, CGRect display) {
    if (!sameRow(frame, divider)) return NO;
    if (CGRectIsNull(display)) return YES;
    if (divider.size.width >= 100 && CGRectGetMidX(frame) < CGRectGetMinX(divider)) return YES;
    return CGRectContainsPoint(display, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)));
}

static NSArray *extrasFor(NSRunningApplication *app, CGRect divider, CGRect display, NSArray *windows) {
    id root = CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier));
    id bar = readExtra(root, kAXExtrasMenuBarAttribute);
    NSArray *children = readExtra(bar, kAXChildrenAttribute);
    if (![children isKindOfClass:NSArray.class]) return nil;
    NSMutableArray *found = [NSMutableArray array];
    for (NSUInteger i = 0; i < children.count; i++) {
        id child = children[i];
        if (![readExtra(child, kAXSubroleAttribute) isEqual:@"AXMenuExtra"]) continue;
        CGRect frame = extraFrame(child);
        if (!onBar(frame, divider, display)) continue;
        CGFloat delta = CGRectGetMinX(divider) - CGRectGetMidX(frame);
        if (!windows && delta <= 0) continue;
        SlotInfo *item = [SlotInfo new];
        item->owner = app;
        item->bundle = app.bundleIdentifier;
        item->target = child;
        item->identifier = readExtra(child, kAXIdentifierAttribute);
        item->ordinal = i + 1;
        item->siblings = children.count;
        item->slotName = windowName(windows, frame);
        item->kind = tray_classify(item->bundle, item->identifier, item->slotName);
        item->center = (int)lround(delta);
        [found addObject:item];
    }
    return found;
}

static CGRect edgeFrame(NSStatusItem *edge) {
    CGRect divider = edge.button.accessibilityFrame;
    divider.origin.y = NSMaxY(NSScreen.screens.firstObject.frame) - CGRectGetMaxY(divider);
    return divider;
}

BOOL tray_frames_ready(CGRect edge, CGRect handle, BOOL folded) {
    // AppKit updates the length and the origin in separate layout passes.
    return !CGRectIsEmpty(edge) && !CGRectIsEmpty(handle) && (edge.size.width >= 100) == folded &&
           fabs(CGRectGetMidY(edge) - CGRectGetMidY(handle)) <= 12 &&
           CGRectGetMaxX(edge) <= CGRectGetMinX(handle) + 2;
}

static CGRect currentScreen(CGRect divider) {
    CGPoint anchor = CGPointMake(CGRectGetMaxX(divider) - 1, CGRectGetMidY(divider));
    for (NSScreen *screen in NSScreen.screens) {
        CGRect display = CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
        if (CGRectContainsPoint(display, anchor)) return display;
    }
    return CGRectNull;
}

BOOL tray_has_menu_anchor(SlotInfo *item, NSStatusItem *handle) {
    if (!item || !item->target || !item->owner || item->owner.terminated) return NO;
    CGRect button = edgeFrame(handle);
    CGRect display = currentScreen(button);
    CGRect frame = extraFrame(item->target);
    return !CGRectIsEmpty(button) && sameRow(frame, button) && CGRectContainsRect(display, frame);
}

SlotInfo *tray_match(NSArray<SlotInfo *> *rows, SlotInfo *item) {
    if (!item || !item->target || !item->owner || item->owner.terminated) return nil;
    for (SlotInfo *other in rows) {
        if (other->owner.processIdentifier == item->owner.processIdentifier &&
            [item->target isEqual:other->target]) return other;
    }
    return nil;
}

static NSArray *sorted(NSArray *items) {
    return [items sortedArrayUsingComparator:^NSComparisonResult(SlotInfo *a, SlotInfo *b) {
        return [@(a->center) compare:@(b->center)];
    }];
}

static NSArray *mergeItems(NSMutableArray *result, NSArray *known, NSSet *responded) {
    for (SlotInfo *item in result) {
        if (item->kind == LiveIndicator) return nil;
        if ((item->kind == Pinned || item->kind == System) && !item.allowedInTray) return nil;
    }
    NSCountedSet *unmatched = [NSCountedSet set];
    for (SlotInfo *item in result) [unmatched addObject:@(item->owner.processIdentifier)];
    for (SlotInfo *saved in known) {
        if (!saved->target || !saved->owner || saved->owner.terminated) continue;
        SlotInfo *current = tray_match(result, saved);
        if (current) {
            current->slotName = saved->slotName ?: current->slotName;
            [unmatched removeObject:@(saved->owner.processIdentifier)];
        } else if (![responded containsObject:@(saved->owner.processIdentifier)]) [result addObject:saved];
    }
    // Hidden windows may have no AX identity. Never assign another item's action.
    for (SlotInfo *saved in known) {
        if (saved->target || !saved->owner || saved->owner.terminated) continue;
        NSNumber *pid = @(saved->owner.processIdentifier);
        if ([unmatched countForObject:pid]) [unmatched removeObject:pid];
        else [result addObject:saved];
    }
    return sorted(result);
}

static void collect(NSArray *apps, CGRect divider, CGRect display, BOOL organizing, NSArray *known, TraySnapshot finish) {
    // Include visible siblings when proving shortcut identity, even without window names.
    // Only the periodic pin guard passes nil to request a hidden-only scan.
    NSArray *windows = organizing ? CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID)) ?: @[] : @[];
    NSMutableArray *visible = [NSMutableArray array], *hidden = [NSMutableArray array];
    NSMutableSet *responded = [NSMutableSet set];
    dispatch_apply(apps.count, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t i) {
        @autoreleasepool {
            NSRunningApplication *app = apps[i];
            NSString *bundle = app.bundleIdentifier;
            if (app.processIdentifier == getpid() || !bundle || app.terminated) return;
            NSArray *items = extrasFor(app, divider, display, windows);
            if (!items) return;
            @synchronized (hidden) {
                [responded addObject:@(app.processIdentifier)];
                for (SlotInfo *item in items) {
                    if (item->kind == LiveIndicator && organizing) {
                        [visible addObject:item];
                        continue;
                    }
                    [(item->center > 0 ? hidden : visible) addObject:item];
                }
            }
        }
    });
    NSArray *items = !organizing || divider.size.width >= 100 ? mergeItems(hidden, known, responded) : nil;
    // Even a layout that is unsafe to fold must remain editable.
    finish(sorted(visible).reverseObjectEnumerator.allObjects, !items && organizing ? sorted(hidden) : items);
}

void tray_check_pins(NSStatusItem *edge, void (^completion)(BOOL blocked)) {
    CGRect divider = edgeFrame(edge);
    CGRect display = currentScreen(divider);
    if (!AXIsProcessTrusted() || CGRectIsNull(display) || divider.size.width < 100) { completion(NO); return; }
    NSMutableArray *apps = [NSMutableArray array];
    for (NSString *bundle in tray_status_sources()) {
        if (tray_pinned(bundle) || [bundle hasPrefix:@"com.apple."])
            [apps addObjectsFromArray:[NSRunningApplication runningApplicationsWithBundleIdentifier:bundle]];
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        BOOL blocked = NO;
        for (NSRunningApplication *app in apps) {
            for (SlotInfo *item in extrasFor(app, divider, display, nil)) {
                if (!item.allowedInTray) { blocked = YES; break; }
            }
            if (blocked) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(blocked); });
    });
}

void tray_snapshot(NSStatusItem *edge, BOOL organizing, TraySnapshot completion) {
    CGRect divider = edgeFrame(edge);
    CGRect display = currentScreen(divider);
    if (!AXIsProcessTrusted() || CGRectIsNull(display) || CGRectIsEmpty(divider) || (!organizing && divider.size.width < 100)) {
        completion(nil, nil);
        return;
    }
    NSSet *sources = tray_status_sources();
    NSMutableArray *apps = [NSMutableArray array];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        if (![app.bundleIdentifier hasPrefix:@"com.apple."] || [sources containsObject:app.bundleIdentifier])
            [apps addObject:app];
    }
    NSArray *known = divider.size.width >= 100 ? tray_entries() : nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        collect(apps, divider, display, organizing, known, ^(NSArray *visible, NSArray *hidden) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(visible, hidden); });
        });
    });
}

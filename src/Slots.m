#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import "Items.h"

static NSArray<SlotInfo *> *entries;
static NSEnumerator<SlotInfo *> *enumerator;
static SlotInfo *slot;
static NSArray<SlotInfo *> *selected;
static NSMutableArray<NSArray<SlotInfo *> *> *allScreens;
static NSMutableSet<NSNumber *> *protectedWindows;
static NSMutableSet<NSNumber *> *foldingWindows;

static id attribute(AXUIElementRef element, CFStringRef key) {
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(element, key, &value) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static NSString *const choices = @"RattleFold.ExplicitlyFolded";

BOOL tray_fixed(NSString *bundle, NSString *identifier) {
    if (![bundle hasPrefix:@"com.apple."]) return NO;
    if ([bundle isEqual:@"com.apple.controlcenter"] && !identifier.length) return YES;
    NSString *module = identifier.lowercaseString ?: @"";
    if ([module isEqual:@"com.apple.menuextra.clock"] || [module isEqual:@"com.apple.menuextra.controlcenter"])
        return YES;
    for (NSString *protected in @[@"audiovideo", @"recording", @"screenshar", @"privacy", @"capture", @"indicator"]) {
        if ([module containsString:protected] || [bundle.lowercaseString containsString:protected]) return YES;
    }
    return NO;
}

static NSMutableArray<SlotInfo *> *sessionChoices;

@implementation SlotInfo
- (NSString *)preferenceKey {
    if (![bundle isEqual:@"com.apple.controlcenter"] || ![identifier hasPrefix:@"com.apple.menuextra."]) return nil;
    return [NSString stringWithFormat:@"%@/%@", bundle, identifier];
}
- (BOOL)allowedInTray {
    if (!target || !owner || owner.terminated || tray_fixed(bundle, identifier)) return NO;
    @synchronized (SlotInfo.class) {
        for (SlotInfo *item in sessionChoices) {
            if (!item->owner.terminated && owner.processIdentifier == item->owner.processIdentifier &&
                [item->target isEqual:target] && [(item->identifier ?: @"") isEqual:(identifier ?: @"")]) return YES;
        }
    }
    NSString *key = self.preferenceKey;
    return key && [[NSUserDefaults.standardUserDefaults stringArrayForKey:choices] containsObject:key];
}
- (void)setAllowedInTray:(BOOL)allowed {
    if (!target || !owner || (kind != Pinned && kind != System) || tray_fixed(bundle, identifier)) return;
    // Many monitoring apps publish several unnamed items. Only the exact AX object
    // is stable for the lifetime of the process. An index can silently change owners.
    @synchronized (SlotInfo.class) {
        if (!sessionChoices) sessionChoices = [NSMutableArray array];
        for (SlotInfo *item in sessionChoices.copy) {
            if (item->owner.terminated || [item->target isEqual:target]) [sessionChoices removeObject:item];
        }
        if (allowed) [sessionChoices addObject:self];
    }
    NSString *key = self.preferenceKey;
    if (!key) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableOrderedSet *list = [NSMutableOrderedSet orderedSetWithArray:[defaults stringArrayForKey:choices] ?: @[]];
    if (allowed) [list addObject:key];
    else [list removeObject:key];
    if (list.count) [defaults setObject:list.array forKey:choices];
    else [defaults removeObjectForKey:choices];
}

- (BOOL)press {
    // A process's sole remaining menu item may be a different, pinned icon.
    if (!target || !AXIsProcessTrusted() || !owner || owner.terminated) return NO;
    AXUIElementRef hit = (__bridge AXUIElementRef)target;
    pid_t pid = 0;
    if (AXUIElementGetPid(hit, &pid) != kAXErrorSuccess || pid != owner.processIdentifier ||
        ![attribute(hit, kAXSubroleAttribute) isEqual:@"AXMenuExtra"]) return NO;
    if (identifier.length && ![attribute(hit, kAXIdentifierAttribute) isEqual:identifier]) return NO;
    AXUIElementSetMessagingTimeout(hit, 0.25);
    // AppKit may not reply until its modal menu closes. Never issue a second press.
    AXError result = AXUIElementPerformAction(hit, kAXPressAction);
    return result == kAXErrorSuccess || result == kAXErrorCannotComplete;
}
@end

NSArray<SlotInfo *> *tray_entries(void) { return entries; }

// On Tahoe the window owner can be Control Center even for a third-party item.
// An inactive display often returns the enclosing AXMenuBar rather than a hit.
static pid_t hitOwner(AXUIElementRef system, CGPoint point, NSString **identifier, SlotInfo *item) {
    AXUIElementRef hit = NULL;
    if (!system || AXUIElementCopyElementAtPosition(system, point.x, point.y, &hit) != kAXErrorSuccess || !hit) return 0;
    pid_t pid = 0;
    if ([attribute(hit, kAXRoleAttribute) isEqual:(__bridge NSString *)kAXMenuBarItemRole] &&
        [attribute(hit, kAXSubroleAttribute) isEqual:@"AXMenuExtra"]) {
        AXUIElementGetPid(hit, &pid);
        item->target = (__bridge id)hit;
        *identifier = attribute(hit, kAXIdentifierAttribute);
    }
    CFRelease(hit);
    return pid;
}

static NSArray *windows(void) {
    return CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly |
                                                      kCGWindowListExcludeDesktopElements, kCGNullWindowID));
}

static BOOL statusFrame(NSDictionary *window, CGRect display, CGRect *frame) {
    if ([window[(__bridge id)kCGWindowLayer] intValue] != CGWindowLevelForKey(kCGStatusWindowLevelKey) ||
        [window[(__bridge id)kCGWindowAlpha] doubleValue] <= 0) return NO;
    CFDictionaryRef bounds = (__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds];
    if (!bounds || !CGRectMakeWithDictionaryRepresentation(bounds, frame) || CGRectIsEmpty(*frame)) return NO;
    return fabs(CGRectGetMinY(*frame) - CGRectGetMinY(display)) <= 2 &&
           CGRectGetHeight(*frame) <= 64 && CGRectContainsRect(CGRectInset(display, -2, -2), *frame);
}

static CGRect displayBounds(NSScreen *screen) {
    return CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
}

BOOL tray_pinned(NSString *bundle) {
    return bundle.length && [[NSUserDefaults.standardUserDefaults stringArrayForKey:@"AlwaysVisibleBundles"] containsObject:bundle];
}

enum Slot tray_classify(NSString *bundle, NSString *identifier, NSString *name) {
    if ([identifier isEqual:@"com.apple.menuextra.audiovideo"] || [name isEqual:@"AudioVideoModule"])
        return LiveIndicator;
    if ([bundle hasPrefix:@"com.apple."] || [identifier hasPrefix:@"com.apple.menuextra."]) return System;
    if (tray_pinned(bundle)) return Pinned;
    if (bundle.length && [name hasPrefix:[bundle stringByAppendingString:@"."]] &&
        [@[@"cpu", @"gpu", @"temperature", @"network"] containsObject:name.pathExtension.lowercaseString])
        return Pinned;
    if (bundle.length) return Application;
    if ([@[@"Clock", @"WiFi", @"Battery", @"NowPlaying", @"BentoBox-0", @"Spotlight",
           @"Bluetooth", @"Sound", @"AirDrop", @"FocusModes", @"TimeMachine"] containsObject:name ?: @""])
        return System;
    return Unresolved;
}

static NSMutableDictionary<NSNumber *, SlotInfo *> *confirmedCopies;
static NSDictionary<NSNumber *, NSNumber *> *priorVisible;
static SlotInfo *movedItem;

static int rowBoundary(NSArray<SlotInfo *> *rows) {
    int boundary = 0;
    for (SlotInfo *row in rows) {
        if (row->kind == Divider) return row->center;
        if (row->kind == Toggle) boundary = row->left;
    }
    return boundary;
}

static NSDictionary *visibleCopies(NSString *bundle) {
    NSMutableDictionary *numbers = [NSMutableDictionary dictionary];
    for (NSArray *rows in allScreens) {
        int boundary = rowBoundary(rows);
        for (SlotInfo *row in rows) {
            if (row->center < boundary && [row->bundle isEqual:bundle] && row->number && row->displayID)
                numbers[row->number] = row->displayID;
        }
    }
    return numbers;
}

void tray_will_move(SlotInfo *item, BOOL intoTray) {
    priorVisible = nil;
    movedItem = nil;
    if (!intoTray || (item->kind != System && item->kind != Pinned)) return;
    tray_scan();
    priorVisible = visibleCopies(item->bundle);
}

void tray_did_move(SlotInfo *item, BOOL intoTray) {
    item.allowedInTray = intoTray;
    if (!confirmedCopies) confirmedCopies = [NSMutableDictionary dictionary];
    for (NSNumber *number in confirmedCopies.allKeys) {
        SlotInfo *value = confirmedCopies[number];
        if (value->owner.terminated || [value->target isEqual:item->target]) [confirmedCopies removeObjectForKey:number];
    }
    if (intoTray && priorVisible && item.allowedInTray) movedItem = item;
}

// Inactive displays may have only a window ID. Accept a copy solely if the
// same window crossed the boundary during this particular verified move.
static void confirmCopies(void) {
    for (NSArray *rows in allScreens) {
        int boundary = rowBoundary(rows);
        if (!boundary) continue;
        NSMutableArray *crossed = [NSMutableArray array];
        for (SlotInfo *row in rows) {
            if (row->target || (row->kind != System && row->kind != Pinned) ||
                row->center <= boundary || !row->bundle.length) continue;
            SlotInfo *known = confirmedCopies[row->number];
            if (known && [known->bundle isEqual:row->bundle] && known.allowedInTray) row->kind = Application;
            else if (movedItem && [row->bundle isEqual:movedItem->bundle] && [priorVisible[row->number] isEqual:row->displayID])
                [crossed addObject:row];
        }
        if (crossed.count == 1) {
            SlotInfo *copy = crossed.firstObject;
            confirmedCopies[copy->number] = movedItem;
            copy->kind = Application;
        }
    }
    movedItem = nil;
    priorVisible = nil;
}

void tray_scan(void) {
    @autoreleasepool {
        NSArray *list = windows();
        AXUIElementRef system = AXIsProcessTrusted() ? AXUIElementCreateSystemWide() : NULL;
        if (system) AXUIElementSetMessagingTimeout(system, 0.15);
        allScreens = [NSMutableArray array];
        NSArray *best = @[];
        int bestHits = -1;
        for (NSScreen *screen in NSScreen.screens) {
            CGRect display = displayBounds(screen);
            NSMutableArray *rows = [NSMutableArray array];
            int hits = 0;
            for (NSDictionary *window in list) {
                CGRect frame;
                if (!statusFrame(window, display, &frame)) continue;
                SlotInfo *item = [SlotInfo new];
                item->displayID = screen.deviceDescription[@"NSScreenNumber"];
                item->number = window[(__bridge id)kCGWindowNumber];
                item->center = (int)lround(CGRectGetMaxX(display) - CGRectGetMidX(frame));
                item->left = (int)lround(CGRectGetMaxX(display) - CGRectGetMinX(frame));
                item->right = (int)lround(CGRectGetMaxX(display) - CGRectGetMaxX(frame));
                NSString *name = window[(__bridge id)kCGWindowName];
                if ([name hasPrefix:@"RattleFold.Activity."]) continue;
                NSString *identifier = nil;
                CGPoint point = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
                pid_t pid = hitOwner(system, point, &identifier, item);
                BOOL hit = pid > 0;
                if (hit) hits++;
                if (!pid) pid = [window[(__bridge id)kCGWindowOwnerPID] intValue];
                NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
                NSString *bundle = app.bundleIdentifier;
                if ([name isEqual:ToggleName] || [name isEqual:DividerName]) {
                    item->kind = [name isEqual:ToggleName] ? Toggle : Divider;
                } else if (pid == getpid() || [name isEqual:NSBundle.mainBundle.bundleIdentifier] ||
                           (!hit && tray_own_at(item->center, screen))) {
                    item->kind = frame.size.width >= 30 ? Toggle : Divider;
                } else {
                    if (!hit && [bundle isEqual:@"com.apple.controlcenter"]) {
                        app = [name containsString:@"."] ? [NSRunningApplication runningApplicationsWithBundleIdentifier:name].firstObject : nil;
                        bundle = app.bundleIdentifier;
                    }
                    item->bundle = bundle;
                    item->slotName = name;
                    item->owner = app;
                    item->identifier = identifier;
                    item->kind = tray_classify(bundle, identifier, name);
                    if ((item->kind == Pinned || item->kind == System) && item.allowedInTray) item->kind = Application;
                }
                [rows addObject:item];
            }
            [allScreens addObject:rows];
            if (hits > bestHits || (hits == bestHits && rows.count > best.count)) {
                bestHits = hits;
                best = rows;
            }
        }
        if (system) CFRelease(system);
        selected = best;
        confirmCopies();
        enumerator = selected.objectEnumerator;
    }
}

NSSet<NSString *> *tray_status_sources(void) {
    NSMutableSet *sources = [NSMutableSet setWithArray:@[@"com.apple.controlcenter", @"com.apple.TextInputMenuAgent",
                                                         @"com.apple.systemuiserver", @"com.apple.Spotlight"]];
    [sources addObjectsFromArray:[NSUserDefaults.standardUserDefaults stringArrayForKey:@"AlwaysVisibleBundles"] ?: @[]];
    for (SlotInfo *item in selected) if (item->bundle) [sources addObject:item->bundle];
    for (NSString *choice in [NSUserDefaults.standardUserDefaults stringArrayForKey:choices])
        [sources addObject:[choice componentsSeparatedByString:@"/"].firstObject];
    return sources;
}

int tray_next(void) {
    slot = enumerator.nextObject;
    return slot ? slot->kind : End;
}

int tray_center(void) { return slot->center; }
int tray_left(void) { return slot->left; }
int tray_right(void) { return slot->right; }

int tray_expect(int divider) {
    @autoreleasepool {
        protectedWindows = [NSMutableSet set];
        foldingWindows = [NSMutableSet set];
        NSMutableArray<SlotInfo *> *largest = [NSMutableArray array];
        for (NSArray<SlotInfo *> *rows in allScreens) {
            NSMutableArray<SlotInfo *> *candidates = [NSMutableArray array];
            int boundary = rows == selected ? divider : rowBoundary(rows);
            for (SlotInfo *row in rows) {
                if (row->kind == Divider) continue;
                if (boundary && row->kind == Pinned && row->center > boundary) return -1;
                if (boundary && row->kind == System && row->center > boundary) return 0;
                if (row->kind == System || row->kind == Pinned || row->kind == LiveIndicator || row->kind == Toggle || row->center < boundary)
                    [protectedWindows addObject:row->number];
                else if (boundary && row->center > boundary && (rows == selected || row->kind == Application)) {
                    [foldingWindows addObject:row->number];
                    [candidates addObject:row];
                }
            }
            if (candidates.count > largest.count || (rows == selected && candidates.count == largest.count))
                largest = candidates;
        }
        // The same offset on two displays can belong to different items from one app.
        entries = [largest sortedArrayUsingComparator:^NSComparisonResult(SlotInfo *a, SlotInfo *b) {
            return [@(a->center) compare:@(b->center)];
        }];
        return 1;
    }
}

static BOOL containsFoldedWindow(NSScreen *screen, NSArray *list, NSMutableSet *missing) {
    CGRect display = displayBounds(screen);
    for (NSDictionary *window in list) {
        NSNumber *number = window[(__bridge id)kCGWindowNumber];
        if (![foldingWindows containsObject:number] && ![missing containsObject:number]) continue;
        CGRect frame;
        if (!statusFrame(window, display, &frame)) continue;
        if ([foldingWindows containsObject:number]) return YES;
        [missing removeObject:number];
    }
    return NO;
}

BOOL tray_revealed(NSScreen *screen) {
    return screen && containsFoldedWindow(screen, windows(), nil);
}

int tray_intact(void) {
    @autoreleasepool {
        NSMutableSet *missing = protectedWindows.mutableCopy;
        NSArray *list = windows();
        for (NSScreen *screen in NSScreen.screens)
            if (containsFoldedWindow(screen, list, missing)) return 0;
        return missing.count == 0 && protectedWindows.count > 0 && (foldingWindows.count > 0 || tray_overflow());
    }
}

void tray_report(int anchor, int system, int app, int unknown, int toggle, int divider) {
    printf("AX=%d PinnedLeft=%d System=%d App=%d Unknown=%d Toggle=%d Divider=%d\n",
           AXIsProcessTrusted(), anchor, system, app, unknown, toggle, divider);
    fflush(stdout);
}

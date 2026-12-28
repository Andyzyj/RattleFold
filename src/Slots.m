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

static BOOL performAction(AXUIElementRef target, CFStringRef action) {
    AXUIElementSetMessagingTimeout(target, 0.25);
    AXError result = AXUIElementPerformAction(target, action);
    return result == kAXErrorSuccess || result == kAXErrorCannotComplete;
}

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

- (BOOL)hasCurrentTarget {
    if (!target || !AXIsProcessTrusted() || !owner || owner.terminated) return NO;
    AXUIElementRef hit = (__bridge AXUIElementRef)target;
    pid_t pid = 0;
    return AXUIElementGetPid(hit, &pid) == kAXErrorSuccess && pid == owner.processIdentifier &&
           [attribute(hit, kAXSubroleAttribute) isEqual:@"AXMenuExtra"] &&
           (!identifier.length || [attribute(hit, kAXIdentifierAttribute) isEqual:identifier]);
}

- (BOOL)press {
    return [self hasCurrentTarget] && performAction((__bridge AXUIElementRef)target, kAXPressAction);
}
@end

static NSString *elementRole(id element, pid_t owner) {
    AXUIElementRef ref = (__bridge AXUIElementRef)element;
    pid_t pid = 0;
    if (AXUIElementGetPid(ref, &pid) != kAXErrorSuccess || pid != owner) return nil;
    AXUIElementSetMessagingTimeout(ref, 0.15);
    return attribute(ref, kAXRoleAttribute);
}

static BOOL menuElement(id element, pid_t owner, CFStringRef role) {
    return [elementRole(element, owner) isEqual:(__bridge id)role];
}

static NSArray *menuChildren(id element) {
    CFTypeRef value = NULL;
    AXError error = AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, kAXChildrenAttribute, &value);
    if (error == kAXErrorNoValue || error == kAXErrorAttributeUnsupported) return @[];
    if (error) return nil;
    id children = CFBridgingRelease(value);
    return [children isKindOfClass:NSArray.class] ? children : nil;
}

static void applyMenuShortcut(NSMenuItem *entry, AXUIElementRef ref) {
    NSString *key = attribute(ref, kAXMenuItemCmdCharAttribute);
    if (![key isKindOfClass:NSString.class] || key.length != 1) return;
    NSNumber *value = attribute(ref, kAXMenuItemCmdModifiersAttribute);
    if (![value isKindOfClass:NSNumber.class]) return;
    NSUInteger modifiers = value.unsignedIntegerValue;
    NSUInteger supported = kAXMenuItemModifierShift | kAXMenuItemModifierOption |
                           kAXMenuItemModifierControl | kAXMenuItemModifierNoCommand;
    if ((modifiers & ~supported) || ![value isEqualToNumber:@(modifiers)]) return;
    NSEventModifierFlags flags = modifiers & kAXMenuItemModifierNoCommand ? 0 : NSEventModifierFlagCommand;
    if (modifiers & kAXMenuItemModifierShift) flags |= NSEventModifierFlagShift;
    if (modifiers & kAXMenuItemModifierOption) flags |= NSEventModifierFlagOption;
    if (modifiers & kAXMenuItemModifierControl) flags |= NSEventModifierFlagControl;
    entry.keyEquivalent = key.lowercaseString;
    entry.keyEquivalentModifierMask = flags;
}

static NSImage *menuArtwork(id data) {
    if (![data isKindOfClass:NSData.class] || ![data length]) return nil;
    NSImage *image = [[NSImage alloc] initWithData:data];
    if (!image.valid) return nil;
    image.size = NSMakeSize(16, 16);
    return image;
}

@interface RFItemMenu : NSMenu <NSMenuDelegate>
@property SlotInfo *source;
@property id element;
@end

@implementation RFItemMenu
+ (instancetype)menuFor:(id)parent source:(SlotInfo *)source {
    for (id child in menuChildren(parent)) {
        if (!menuElement(child, source->owner.processIdentifier, kAXMenuRole)) continue;
        RFItemMenu *menu = [self new];
        menu.source = source;
        menu.element = child;
        menu.autoenablesItems = NO;
        menu.delegate = menu;
        return menu;
    }
    return nil;
}

- (void)loadItems {
    self.delegate = nil;
    if (![self.source hasCurrentTarget]) return;
    NSDictionary *library = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"MenuItemArtwork"];
    NSDictionary *icons = library[self.source->bundle ?: @""];
    if (![icons isKindOfClass:NSDictionary.class]) icons = nil;
    BOOL separator = NO;
    for (id child in menuChildren(self.element)) {
        if (!menuElement(child, self.source->owner.processIdentifier, kAXMenuItemRole)) continue;
        AXUIElementRef ref = (__bridge AXUIElementRef)child;
        if ([attribute(ref, kAXHiddenAttribute) boolValue]) continue;
        NSString *title = attribute(ref, kAXTitleAttribute);
        if (![title isKindOfClass:NSString.class] || !title.length) {
            separator = self.numberOfItems > 0;
            continue;
        }
        if (separator) [self addItem:NSMenuItem.separatorItem];
        separator = NO;
        NSMenuItem *entry = [self addItemWithTitle:title action:NULL keyEquivalent:@""];
        entry.image = menuArtwork(icons[title]);
        applyMenuShortcut(entry, ref);
        entry.representedObject = child;
        entry.enabled = [attribute(ref, kAXEnabledAttribute) boolValue];
        NSString *mark = attribute(ref, kAXMenuItemMarkCharAttribute);
        if ([mark isKindOfClass:NSString.class] && mark.length) entry.state = NSControlStateValueOn;
        entry.submenu = [RFItemMenu menuFor:child source:self.source];
        if (!entry.submenu) {
            entry.target = self;
            entry.action = @selector(chooseCommand:);
        }
    }
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [self loadItems];
}

- (BOOL)commandIsCurrent:(NSMenuItem *)command {
    if (![self.source hasCurrentTarget]) return NO;
    for (NSMenuItem *entry = command; entry; entry = entry.parentItem) {
        RFItemMenu *menu = (RFItemMenu *)entry.menu;
        AXUIElementRef ref = (__bridge AXUIElementRef)entry.representedObject;
        if (!menuElement(entry.representedObject, self.source->owner.processIdentifier, kAXMenuItemRole) ||
            ![attribute(ref, kAXParentAttribute) isEqual:menu.element] ||
            ![attribute(ref, kAXTitleAttribute) isEqual:entry.title] ||
            ![attribute(ref, kAXEnabledAttribute) boolValue] || [attribute(ref, kAXHiddenAttribute) boolValue]) return NO;
        id parent = entry.parentItem.representedObject ?: self.source->target;
        if (![menuChildren(parent) containsObject:menu.element]) return NO;
    }
    return YES;
}

- (void)chooseCommand:(NSMenuItem *)sender {
    if (![self commandIsCurrent:sender] ||
        !performAction((__bridge AXUIElementRef)sender.representedObject, kAXPressAction)) NSBeep();
}
@end

NSMenu *tray_item_menu(SlotInfo *item) {
    if (![item hasCurrentTarget]) return nil;
    RFItemMenu *menu = [RFItemMenu menuFor:item->target source:item];
    [menu loadItems];
    return menu.numberOfItems ? menu : nil;
}

NSPoint tray_menu_top_left(TrayMenuAnchor anchor, NSSize size) {
    NSRect area = anchor.visibleFrame;
    CGFloat right = NSMaxX(anchor.cell) + 5;
    CGFloat left = NSMinX(anchor.cell) - 5 - size.width;
    BOOL useLeft = left >= NSMinX(area) && (anchor.preferLeft || right + size.width > NSMaxX(area));
    CGFloat x = useLeft ? left : right;
    CGFloat top = NSMidY(anchor.cell) + MIN(18, size.height / 2);
    return NSMakePoint(MAX(NSMinX(area), MIN(x, NSMaxX(area) - size.width)),
                       MIN(NSMaxY(area), MAX(top, NSMinY(area) + size.height)));
}

static NSTimer *popupPlacement;

void tray_cancel_popup_placement(void) {
    [popupPlacement invalidate];
    popupPlacement = nil;
}

static NSArray *windows(void);

static NSSet *popupOwners(NSRunningApplication *owner) {
    NSNumber *pid = @(owner.processIdentifier);
    NSString *path = owner.bundleURL.path;
    if (path.length && [path containsString:@".app/Contents/"]) {
        for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
            NSString *outer = app.bundleURL.path;
            if (outer.length && !app.terminated && [path hasPrefix:[outer stringByAppendingString:@"/Contents/"]])
                return [NSSet setWithObjects:pid, @(app.processIdentifier), nil];
        }
    }
    return [NSSet setWithObject:pid];
}

static BOOL readGeometry(AXUIElementRef ref, CFStringRef key, AXValueType type, void *result) {
    id value = attribute(ref, key);
    return value && CFGetTypeID((__bridge CFTypeRef)value) == AXValueGetTypeID() &&
           AXValueGetValue((__bridge AXValueRef)value, type, result);
}

static BOOL movePopup(id child, CGRect expected, TrayMenuAnchor anchor) {
    AXUIElementRef popup = (__bridge AXUIElementRef)child;
    Boolean writable = false;
    if (AXUIElementIsAttributeSettable(popup, kAXPositionAttribute, &writable) || !writable) return NO;
    CGRect frame = CGRectZero;
    if (!readGeometry(popup, kAXSizeAttribute, kAXValueCGSizeType, &frame.size) ||
        !isfinite(frame.size.width) || !isfinite(frame.size.height) || CGRectIsEmpty(frame)) return NO;
    if (!CGRectIsNull(expected) &&
        (!readGeometry(popup, kAXPositionAttribute, kAXValueCGPointType, &frame.origin) ||
         !CGRectEqualToRect(frame, expected))) return NO;
    CGPoint position = tray_menu_top_left(anchor, frame.size);
    position.y = CGRectGetHeight(CGDisplayBounds(CGMainDisplayID())) - position.y;
    id value = CFBridgingRelease(AXValueCreate(kAXValueCGPointType, &position));
    return value && AXUIElementSetAttributeValue(popup, kAXPositionAttribute, (__bridge CFTypeRef)value) == kAXErrorSuccess;
}

static NSDictionary *windowFrames(NSSet *owners) {
    NSArray *current = windows();
    if (!current) return nil;
    NSMutableDictionary *frames = [NSMutableDictionary dictionary];
    for (NSDictionary *window in current) {
        if (![owners containsObject:window[(__bridge id)kCGWindowOwnerPID]]) continue;
        NSNumber *number = window[(__bridge id)kCGWindowNumber];
        CFDictionaryRef bounds = (__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds];
        CGRect frame;
        if (number && bounds && CGRectMakeWithDictionaryRepresentation(bounds, &frame))
            frames[number] = [NSValue valueWithRect:frame];
    }
    return frames;
}

static BOOL placeDetachedPopup(NSSet *owners, NSDictionary *previousWindows, TrayMenuAnchor anchor) {
    if (!previousWindows) return NO;
    pid_t pid = 0;
    CGRect expected = CGRectNull;
    CGFloat top = CGRectGetHeight(CGDisplayBounds(CGMainDisplayID())) - NSMaxY(anchor.visibleFrame);
    NSArray *current = windows();
    for (NSDictionary *window in current) {
        NSNumber *owner = window[(__bridge id)kCGWindowOwnerPID];
        NSNumber *number = window[(__bridge id)kCGWindowNumber];
        if (![owners containsObject:owner] || !number || previousWindows[number]) continue;
        int layer = [window[(__bridge id)kCGWindowLayer] intValue];
        if (layer != CGWindowLevelForKey(kCGPopUpMenuWindowLevelKey) &&
            layer != CGWindowLevelForKey(kCGStatusWindowLevelKey) &&
            layer != CGWindowLevelForKey(kCGFloatingWindowLevelKey)) continue;
        CGRect rect;
        CFDictionaryRef bounds = (__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds];
        if (!bounds || !CGRectMakeWithDictionaryRepresentation(bounds, &rect) ||
            [window[(__bridge id)kCGWindowAlpha] doubleValue] <= 0 ||
            rect.size.width < 48 || rect.size.height < 24 || rect.size.width > NSWidth(anchor.visibleFrame) / 2 ||
            rect.size.height > NSHeight(anchor.visibleFrame)) continue;
        BOOL corner = fabs(rect.origin.x - NSMinX(anchor.visibleFrame)) <= 24 && fabs(rect.origin.y - top) <= 64;
        if (!corner && !(fabs(rect.origin.x) <= 24 && fabs(rect.origin.y) <= 64)) continue;
        if (pid || [previousWindows.allValues containsObject:[NSValue valueWithRect:rect]]) return NO;
        pid = owner.intValue;
        expected = rect;
    }
    if (!pid) return NO;
    for (NSDictionary *window in current) {
        if ([window[(__bridge id)kCGWindowOwnerPID] intValue] != pid ||
            !previousWindows[window[(__bridge id)kCGWindowNumber]]) continue;
        CFDictionaryRef bounds = (__bridge CFDictionaryRef)window[(__bridge id)kCGWindowBounds];
        CGRect old;
        if (bounds && CGRectMakeWithDictionaryRepresentation(bounds, &old) &&
            CGRectEqualToRect(old, expected)) return NO;
    }
    id application = CFBridgingRelease(AXUIElementCreateApplication(pid));
    AXUIElementRef root = (__bridge AXUIElementRef)application;
    if (!root) return NO;
    AXUIElementSetMessagingTimeout(root, 0.1);
    NSArray *panels = attribute(root, kAXWindowsAttribute);
    if (![panels isKindOfClass:NSArray.class]) return NO;
    id match = nil;
    for (id panel in panels) {
        NSString *role = elementRole(panel, pid);
        if (!role) continue;
        AXUIElementRef ref = (__bridge AXUIElementRef)panel;
        CGRect frame;
        if (!readGeometry(ref, kAXPositionAttribute, kAXValueCGPointType, &frame.origin) ||
            !readGeometry(ref, kAXSizeAttribute, kAXValueCGSizeType, &frame.size) ||
            !CGRectEqualToRect(frame, expected)) continue;
        if (match) return NO;
        if ([role isEqual:@"AXWindow"]) {
            NSString *subrole = attribute(ref, kAXSubroleAttribute);
            if (subrole.length && ![subrole isEqual:@"AXFloatingWindow"] && ![subrole isEqual:@"AXUnknown"]) return NO;
            if ([attribute(ref, kAXMainAttribute) boolValue] || [attribute(ref, kAXModalAttribute) boolValue] ||
                attribute(ref, kAXCloseButtonAttribute) || attribute(ref, kAXMinimizeButtonAttribute) ||
                attribute(ref, kAXZoomButtonAttribute)) return NO;
        } else if (![role isEqual:@"AXPopover"] && ![role isEqual:@"AXMenu"]) return NO;
        match = panel;
    }
    return match && movePopup(match, expected, anchor);
}

BOOL tray_press_from_grid(SlotInfo *item, TrayMenuAnchor anchor, BOOL contextClick) {
    tray_cancel_popup_placement();
    if (![item hasCurrentTarget]) return NO;
    id target = item->target;
    NSArray *previous = menuChildren(target);
    NSSet *owners = popupOwners(item->owner);
    NSDictionary *previousWindows = windowFrames(owners);
    if (!performAction((__bridge AXUIElementRef)target, contextClick ? kAXShowMenuAction : kAXPressAction)) return NO;
    BOOL (^placePopup)(void) = ^BOOL{
        for (id child in previous ? menuChildren(target) : nil) {
            if ([previous containsObject:child]) continue;
            NSString *role = elementRole(child, item->owner.processIdentifier);
            if (([role isEqual:@"AXPopover"] || [role isEqual:@"AXMenu"]) &&
                movePopup(child, CGRectNull, anchor)) return YES;
        }
        return placeDetachedPopup(owners, previousWindows, anchor);
    };
    if (placePopup()) return YES;
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 0.6;
    popupPlacement = [NSTimer scheduledTimerWithTimeInterval:0.04 repeats:YES block:^(__unused NSTimer *timer) {
        if (NSProcessInfo.processInfo.systemUptime >= deadline || item->target != target ||
            ![item hasCurrentTarget] || placePopup()) tray_cancel_popup_placement();
    }];
    return YES;
}

NSArray<SlotInfo *> *tray_entries(void) { return entries; }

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

#import "Items.h"
#import <ApplicationServices/ApplicationServices.h>

@interface TestOwner : NSObject
@property NSURL *bundleURL;
@property pid_t pid;
@end
@implementation TestOwner
- (pid_t)processIdentifier { return self.pid ?: getpid(); }
- (BOOL)isTerminated { return NO; }
@end

static NSDictionary *root;
static id expectedTarget;
static NSMapTable *parents;
static int presses, refusals, contextRequests;
static AXError contextAnswer;
static AXError answer;
static NSArray *openedChildren;
static NSArray *visibleWindows, *openedWindows;
static NSArray *runningApps;
@interface TestWorkspace : NSObject
+ (instancetype)sharedWorkspace;
- (NSArray *)runningApplications;
@end
@implementation TestWorkspace
+ (instancetype)sharedWorkspace { return [self new]; }
- (NSArray *)runningApplications { return runningApps; }
@end
static id placed;
static CGPoint position;
static AXError childrenError, writeError;
static AXError fakeRead(AXUIElementRef element, CFStringRef key, CFTypeRef *result) {
    id value = ((__bridge NSDictionary *)element)[(__bridge NSString *)key];
    if (CFEqual(key, kAXParentAttribute)) value = [parents objectForKey:(__bridge id)element];
    if (CFEqual(key, kAXChildrenAttribute) && !value && childrenError) return childrenError;
    if (!value) return kAXErrorAttributeUnsupported;
    *result = CFBridgingRetain(value);
    return kAXErrorSuccess;
}

static AXError fakePress(AXUIElementRef element, CFStringRef action) {
    assert((__bridge id)element == expectedTarget);
    if (CFEqual(action, kAXShowMenuAction)) {
        contextRequests++;
        return contextAnswer;
    }
    assert(CFEqual(action, kAXPressAction));
    ++presses;
    if (openedChildren && answer == kAXErrorSuccess) expectedTarget[@"AXChildren"] = openedChildren;
    if (openedWindows && answer == kAXErrorSuccess) visibleWindows = openedWindows;
    return answer;
}

static AXError canPosition(AXUIElementRef element, CFStringRef key, Boolean *writable) {
    assert(CFEqual(key, kAXPositionAttribute));
    *writable = [((__bridge NSDictionary *)element)[@"writable"] boolValue];
    return kAXErrorSuccess;
}

static AXError recordPosition(AXUIElementRef element, CFStringRef key, CFTypeRef value) {
    assert(!placed && CFEqual(key, kAXPositionAttribute));
    if (writeError) return writeError;
    placed = (__bridge id)element;
    assert(AXValueGetValue(value, kAXValueCGPointType, &position));
    return kAXErrorSuccess;
}

static AXError fakePid(AXUIElementRef element, pid_t *pid) {
    *pid = [((__bridge NSDictionary *)element)[@"pid"] intValue];
    return kAXErrorSuccess;
}

#define AXUIElementCreateApplication(pid) CFBridgingRetain(root)
#define NSWorkspace TestWorkspace
#define CGWindowListCopyWindowInfo(...) CFBridgingRetain(visibleWindows ?: @[])
#define AXUIElementCopyAttributeValue fakeRead
#define AXIsProcessTrusted() 1
#define AXUIElementGetPid fakePid
#define AXUIElementPerformAction fakePress
#define AXUIElementIsAttributeSettable canPosition
#define AXUIElementSetAttributeValue recordPosition
#define AXUIElementSetMessagingTimeout(element, wait) ((void)0)
#define NSBeep() (++refusals)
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

static NSDictionary *menuWith(NSArray *entries) {
    NSDictionary *menu = @{@"AXRole":@"AXMenu", @"pid":@(getpid()), @"AXChildren":entries};
    for (id child in entries) [parents setObject:menu forKey:child];
    return menu;
}

static NSMutableDictionary *command(NSString *title) {
    return [@{@"AXRole":@"AXMenuItem", @"pid":@(getpid()), @"AXTitle":title, @"AXEnabled":@YES} mutableCopy];
}

static void checkItemMenu(void) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    parents = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:0];
    NSMutableDictionary *first = command(@"Action"), *second = command(@"Action");
    NSMutableDictionary *disabled = command(@"Unavailable"), *hidden = command(@"Hidden");
    NSMutableDictionary *foreign = command(@"Wrong owner"), *submenu = command(@"More");
    first[@"AXMenuItemMarkChar"] = @"✓";
    first[@"AXMenuItemCmdChar"] = @" ";
    first[@"AXMenuItemCmdModifiers"] = @10;
    second[@"AXMenuItemCmdChar"] = @",";
    second[@"AXMenuItemCmdModifiers"] = @0;
    disabled[@"AXMenuItemCmdChar"] = @"bad";
    disabled[@"AXMenuItemCmdModifiers"] = @0;
    disabled[@"AXEnabled"] = @NO;
    hidden[@"AXHidden"] = @YES;
    foreign[@"pid"] = @(getpid() + 1);
    submenu[@"AXChildren"] = @[menuWith(@[second])];
    NSDictionary *menu = menuWith(@[first, command(@""), disabled, hidden, foreign, submenu]);
    SlotInfo *slot = [SlotInfo new];
    slot->bundle = @"org.example.artwork";
    NSBitmapImageRep *icon = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:32 pixelsHigh:32
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSData *png = [icon representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"MenuItemArtwork":@{slot->bundle:@{@"Action":png}}}];
    slot->owner = (id)[TestOwner new];
    slot->identifier = @"selected";
    NSMutableDictionary *extra = [@{@"AXSubrole":@"AXMenuExtra", @"pid":@(getpid()), @"AXIdentifier":@"selected"} mutableCopy];
    slot->target = extra;
    extra[@"AXChildren"] = @[menuWith(@[command(@""), hidden])];
    assert(!tray_item_menu(slot));
    extra[@"AXChildren"] = @[menu];
    int before = presses;
    NSMenu *shown = tray_item_menu(slot);
    assert(shown.numberOfItems == 4 && [shown itemAtIndex:0].state == NSControlStateValueOn);
    NSMenuItem *entry = [shown itemAtIndex:0];
    assert([entry.keyEquivalent isEqual:@" "] && entry.keyEquivalentModifierMask == NSEventModifierFlagOption);
    assert(entry.image && NSEqualSizes(entry.image.size, NSMakeSize(16,16)));
    assert(![shown itemAtIndex:2].keyEquivalent.length && ![shown itemAtIndex:2].image);
    assert([shown itemAtIndex:1].separatorItem && ![shown itemAtIndex:2].enabled);
    NSMenu *more = [shown itemAtIndex:3].submenu;
    [more.delegate menuNeedsUpdate:more];
    assert(more.numberOfItems == 1 && presses == before);
    assert([[more itemAtIndex:0].keyEquivalent isEqual:@","] &&
           [more itemAtIndex:0].keyEquivalentModifierMask == NSEventModifierFlagCommand);
    answer = kAXErrorSuccess;
    expectedTarget = second;
    [more performActionForItemAtIndex:0];
    assert(presses == before + 1);
    answer = kAXErrorCannotComplete;
    [more performActionForItemAtIndex:0];
    assert(presses == before + 2 && refusals == 0);
    answer = kAXErrorActionUnsupported;
    [more performActionForItemAtIndex:0];
    assert(presses == before + 3 && refusals == 1);
    answer = kAXErrorSuccess;
    extra[@"AXChildren"] = @[menuWith(@[command(@"Action")])];
    [more performActionForItemAtIndex:0];
    extra[@"AXChildren"] = @[menu];
    [parents setObject:menu forKey:second];
    [more performActionForItemAtIndex:0];
    [parents setObject:[submenu[@"AXChildren"] firstObject] forKey:second];
    second[@"AXEnabled"] = @NO;
    [more performActionForItemAtIndex:0];
    second[@"AXEnabled"] = @YES;
    second[@"AXTitle"] = @"Replaced";
    [more performActionForItemAtIndex:0];
    slot->identifier = @"different";
    [shown performActionForItemAtIndex:0];
    assert(!tray_item_menu(slot) && presses == before + 3);
}

static NSDictionary *popup(NSString *role, pid_t pid, BOOL writable) {
    CGSize size = CGSizeMake(240, 100);
    return @{@"identity":[NSObject new], @"AXRole":role, @"pid":@(pid), @"writable":@(writable),
             @"AXSize":CFBridgingRelease(AXValueCreate(kAXValueCGSizeType, &size))};
}

static void checkCustomPopup(void) {
    SlotInfo *item = [SlotInfo new];
    item->owner = (id)[TestOwner new];
    NSDictionary *earlier = popup(@"AXPopover", getpid(), YES);
    NSDictionary *fresh = popup(@"AXPopover", getpid(), YES);
    NSMutableDictionary *target = [@{@"AXSubrole":@"AXMenuExtra", @"pid":@(getpid()), @"AXChildren":@[earlier]} mutableCopy];
    item->target = expectedTarget = target;
    TrayMenuAnchor anchor = {NSMakeRect(380, 412, 48, 48), NSMakeRect(0, 0, 1200, 900), NO};
    openedChildren = @[earlier, popup(@"AXWindow", getpid(), YES), popup(@"AXPopover", getpid() + 1, YES),
                       popup(@"AXPopover", getpid(), NO), fresh];
    int before = presses;
    answer = kAXErrorSuccess;
    assert(!tray_item_menu(item) && presses == before);
    assert(tray_press_from_grid(item, anchor, NO) && presses == before + 1 && placed == fresh);
    assert(position.x >= NSMaxX(anchor.cell) && position.x <= NSMaxX(anchor.cell) + 12);
    CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame) - position.y;
    assert(top >= NSMidY(anchor.cell) && top <= NSMaxY(anchor.cell));
    placed = nil;
    answer = kAXErrorActionUnsupported;
    assert(!tray_press_from_grid(item, anchor, NO) && presses == before + 2 && !placed);
    item->target = nil;
    assert(!tray_press_from_grid(item, anchor, NO) && presses == before + 2);
    item->target = target;
    [target removeObjectForKey:@"AXChildren"];
    childrenError = kAXErrorNoValue;
    answer = kAXErrorSuccess;
    openedChildren = nil;
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    target[@"AXChildren"] = @[fresh];
    writeError = kAXErrorCannotComplete;
    [popupPlacement fire];
    assert(!placed);
    writeError = kAXErrorSuccess;
    [popupPlacement fire];
    assert(placed == fresh && presses == before + 3 && !popupPlacement);
    placed = nil;
    [target removeObjectForKey:@"AXChildren"];
    assert(tray_press_from_grid(item, anchor, NO));
    item->target = [target mutableCopy];
    item->target[@"AXChildren"] = @[fresh];
    [popupPlacement fire];
    assert(!placed && presses == before + 4 && !popupPlacement);
    item->target = target;
    childrenError = kAXErrorCannotComplete;
    openedChildren = @[earlier];
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    [popupPlacement fire];
    assert(!placed);
    childrenError = kAXErrorSuccess;
    NSDictionary *menu = popup(@"AXMenu", getpid(), YES);
    openedChildren = @[menu];
    assert(tray_press_from_grid(item, anchor, NO) && placed == menu && presses == before + 6);
    openedChildren = nil;
    contextAnswer = kAXErrorCannotComplete;
    assert(tray_press_from_grid(item, anchor, YES) && contextRequests == 1 && presses == before + 6);
    contextAnswer = kAXErrorActionUnsupported;
    assert(!tray_press_from_grid(item, anchor, YES) && contextRequests == 2 && presses == before + 6);
    tray_cancel_popup_placement();
}

static NSDictionary *windowInfo(int number, int pid, int layer, CGRect frame) {
    return @{(__bridge id)kCGWindowNumber:@(number), (__bridge id)kCGWindowOwnerPID:@(pid),
             (__bridge id)kCGWindowLayer:@(layer), (__bridge id)kCGWindowAlpha:@1,
             (__bridge id)kCGWindowBounds:CFBridgingRelease(CGRectCreateDictionaryRepresentation(frame))};
}

static void checkDetachedPopup(void) {
    TestOwner *helper = [TestOwner new];
    helper.bundleURL = [NSURL fileURLWithPath:@"/Applications/Example.app/Contents/Frameworks/Helper.app"];
    TestOwner *parent = [TestOwner new];
    parent.bundleURL = [NSURL fileURLWithPath:@"/Applications/Example.app"];
    parent.pid = getpid() + 12;
    runningApps = @[parent];
    SlotInfo *item = [SlotInfo new];
    item->owner = (id)helper;
    item->target = expectedTarget = [@{@"AXSubrole":@"AXMenuExtra", @"pid":@(getpid())} mutableCopy];
    TrayMenuAnchor anchor = {NSMakeRect(710, 690, 48, 48), NSMakeRect(0, 0, 1200, 900), YES};
    CGRect edge = CGRectMake(0, 34, 240, 100);
    int level = CGWindowLevelForKey(kCGPopUpMenuWindowLevelKey);
    NSDictionary *panel = windowInfo(9, parent.pid, level, edge);
    NSMutableDictionary *popupWindow = [popup(@"AXWindow", parent.pid, YES) mutableCopy];
    popupWindow[@"AXPosition"] = CFBridgingRelease(AXValueCreate(kAXValueCGPointType, &edge.origin));
    popupWindow[@"AXSubrole"] = @"AXFloatingWindow";
    root = @{@"AXWindows":@[popupWindow]};
    placed = nil;
    int before = presses;
    childrenError = kAXErrorNoValue;
    answer = kAXErrorSuccess;
    assert(tray_press_from_grid(item, anchor, NO));
    visibleWindows = @[panel];
    [popupPlacement fire];
    assert(placed == popupWindow && presses == before + 1 && !popupPlacement);
    assert(position.x + 240 < NSMinX(anchor.cell) && position.x + 240 > NSMinX(anchor.cell)-12);
    placed = nil;
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    [popupPlacement fire];
    assert(!placed);
    visibleWindows = nil;
    for (NSDictionary *wrong in @[windowInfo(10, parent.pid + 1, level, edge),
                                  windowInfo(11, parent.pid, 0, edge),
                                  windowInfo(12, parent.pid, level, CGRectOffset(edge, 320, 80))]) {
        openedWindows = @[wrong];
        assert(tray_press_from_grid(item, anchor, NO) && !placed);
        [popupPlacement fire];
        assert(!placed);
        visibleWindows = nil;
    }
    openedWindows = @[panel];
    popupWindow[@"AXMain"] = @YES;
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    visibleWindows = nil;
    popupWindow[@"AXMain"] = @NO;
    openedWindows = @[panel,windowInfo(14, parent.pid, level, edge)];
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    visibleWindows = nil;
    openedWindows = @[panel];
    popupWindow[@"AXSubrole"] = @"AXStandardWindow";
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    popupWindow[@"AXSubrole"] = @"AXFloatingWindow";
    visibleWindows = nil;
    NSMutableDictionary *oldPopup = [popupWindow mutableCopy];
    oldPopup[@"identity"] = [NSObject new];
    root = @{@"AXWindows":@[oldPopup, popupWindow]};
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    root = @{@"AXWindows":@[popupWindow]};
    visibleWindows = @[windowInfo(15, parent.pid, level, edge)];
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    visibleWindows = @[windowInfo(15, parent.pid, level, CGRectOffset(edge, 300, 100))];
    openedWindows = @[panel, windowInfo(15, parent.pid, level, edge)];
    assert(tray_press_from_grid(item, anchor, NO) && !placed);
    visibleWindows = nil;
    openedWindows = @[panel];
    childrenError = kAXErrorCannotComplete;
    assert(tray_press_from_grid(item, anchor, NO) && placed == popupWindow);
    tray_cancel_popup_placement();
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
        expectedTarget = other;
        assert(!tray_item_menu(selectedItem));
        answer = kAXErrorCannotComplete;
        assert([selectedItem press] && presses == 1);
        answer = kAXErrorActionUnsupported;
        assert(![selectedItem press] && presses == 2);
        checkItemMenu();
        checkCustomPopup();
        checkDetachedPopup();
        puts("Exact targets, menu artwork, shortcuts, context actions, popovers and detached panels passed.");
        return 0;
    }
}

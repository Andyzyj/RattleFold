#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import "Items.h"
#import "Activity.h"
#import "AlertSettings.h"
#import "Indicators.h"
#import "Shortcuts.h"
#import "Login.h"
#import "Organizer.h"
#import "Relocate.h"

NSString *const ToggleName = @"RattleFold.Toggle";
NSString *const DividerName = @"RattleFold.Spacer";
static const CGFloat handleWidth = 18;

@interface TrayHost : NSObject <NSApplicationDelegate, NSPopoverDelegate>
@property NSArray *screens;
@property NSStatusItem *handle;
@property NSStatusItem *edge;
@property NSPopover *panel, *editor;
@property NSMenu *itemMenu;
@property id outsideClick;
@property NSViewController *grid;
@property RFActivity *activity;
@property RFIndicators *indicators;
@property NSArray<SlotInfo *> *active;
@property RFShortcuts *shortcuts;
@property NSArray<SlotInfo *> *gridItems;
@property SlotInfo *moving;
@property RFBoundaryMove *boundary;
@property NSNumber *previousPosition;
@property BOOL reopenEditor, restoring;
@property BOOL intoTray, checkingPins, reloadOnClose, overflow, lookingForExtras;
@property NSArray *verifiedVisible, *verifiedHidden;
@property NSString *notice;
@property NSUInteger generation, revision;
@property int columns, layoutRetries;
@property NSTimer *refresh;
@property NSTimeInterval preparedAt;
@property SlotInfo *chosen;
@property NSArray<SlotInfo *> *items;
@property NSTimer *watch;
@property NSTimer *settle;
@property NSTimer *startup;
@property int low, high, hint, attempts;
@property int pending;
@property int view;
- (void)menu;
@end

static TrayHost *host;
static void updateButton(int view);
static void updateGrid(void);
static void syncShortcuts(void);
static void prepareGrid(NSTimeInterval delay);
static void checkEmpty(void);
static void performMove(int attempt);
static void showEditor(NSArray *visible, NSArray *hidden, NSString *notice);

static NSString *message(int view) {
    if (!AXIsProcessTrusted()) return @"请在辅助功能设置中允许 RattleFold 识别图标";
    switch (view) {
        case Invoking: return @"正在使用原菜单";
        case Ready: return @"点按三角收起图标";
        case Moving: return @"正在移动图标";
        case Folded: return @"应用已收起";
        case Panel: return @"应用托盘";
        case UnableToOpen: return @"无法打开原菜单，已恢复原图标";
        case PlaceManually: return @"请通过“整理图标”选择要收起的图标";
        case Reversed: return @"分隔位置无效，请重新定位";
        case SystemOnLeft: return @"为保留系统图标，菜单栏已展开";
        case Uncertain: return @"有无法识别的图标，请先检查";
        case Empty: return @"托盘为空，点按三角整理图标";
        case Restored: return @"收起结果与分区不符，已恢复展开";
        case CheckAlignment: return @"未能自动对齐，请重新定位";
        case PinnedOnLeft: return @"为保留常显图标，菜单栏已展开";
    }
    return @"RattleFold";
}

static NSArray *menuBarScreens(void) {
    NSMutableArray *layout = [NSMutableArray array];
    for (NSScreen *screen in NSScreen.screens) {
        [layout addObject:@[screen.deviceDescription[@"NSScreenNumber"] ?: @0, [NSValue valueWithRect:screen.frame],
                            @(screen.backingScaleFactor), @(screen.safeAreaInsets.top), @(NSMaxY(screen.visibleFrame))]];
    }
    return layout;
}

@implementation TrayHost

- (void)send:(int)event {
    if (self.pending == Quit || self.pending == Conflict) return;
    if (self.view == Moving && event != Quit && event != Conflict && event != LayoutChanged && event != Moved) return;
    if (self.pending == LayoutChanged && event != Quit && event != Conflict) return;
    if (event == Quit || event == Conflict || event == LayoutChanged) tray_cancel_move();
    self.pending = event;
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
                                   modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0]
             atStart:NO];
}

- (void)choose:(NSMenuItem *)sender {
    if (sender.tag == Reposition) [NSUserDefaults.standardUserDefaults removeObjectForKey:@"RattleFold.PlacedBundles"];
    [self send:(int)sender.tag];
}

- (void)pick:(TrayButton *)button {
    NSArray *items = self.gridItems;
    if (self.view != Panel || self.pending || self.itemMenu || !self.panel.shown ||
        (NSUInteger)button.tag >= items.count || button.window != self.grid.view.window) return;
    TrayMenuAnchor anchor = tray_button_anchor(button);
    if (NSIsEmptyRect(anchor.cell) || NSIsEmptyRect(anchor.visibleFrame)) return;
    SlotInfo *item = items[button.tag];
    NSMenu *menu = tray_item_menu(item);
    if (!menu) {
        if (tray_press_from_grid(item, anchor, button.contextClick)) {
            [self.panel close];
            return;
        }
        menu = [NSMenu new];
        NSString *notice = button.contextClick ? @"此图标未提供右键菜单" : @"无法打开此图标的菜单";
        [menu addItemWithTitle:notice action:NULL keyEquivalent:@""];
    }
    self.itemMenu = menu;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.itemMenu != menu) return;
        [button highlight:YES];
        NSSize size = menu.size;
        NSPoint point = tray_menu_top_left(anchor, size);
        if (NSApp.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft) point.x += size.width;
        BOOL selected = [menu popUpMenuPositioningItem:nil atLocation:point inView:nil];
        [button highlight:NO];
        if (self.itemMenu != menu) return;
        self.itemMenu = nil;
        if (selected) [self.panel close];
    });
}

- (BOOL)popoverShouldClose:(NSPopover *)popover {
    return popover != self.panel || !self.itemMenu;
}

- (void)popoverWillClose:(NSNotification *)note {
    if (note.object == self.editor) {
        self.editor = nil;
        self.revision++;
    } else if (note.object == self.panel) {
        [self.itemMenu cancelTracking];
        self.itemMenu = nil;
        if (self.outsideClick) [NSEvent removeMonitor:self.outsideClick];
        self.outsideClick = nil;
        if (self.view == Panel) {
            updateButton(Folded);
            if (!self.pending) [self send:Closed];
        }
    }
}

- (void)privacy:(id)sender {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}

- (void)presentMenu:(NSMenu *)menu {
    NSStatusBarButton *button = self.handle.button;
    [button highlight:YES];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(button.bounds) + 3) inView:button];
    [button highlight:NO];
}

- (void)menu {
    NSMenu *menu = [NSMenu new];
    void (^add)(NSString *, int) = ^(NSString *title, int action) {
        NSMenuItem *item = [menu addItemWithTitle:title action:action ? @selector(choose:) : NULL keyEquivalent:@""];
        item.tag = action;
        item.target = self;
    };
    add(message(self.view), 0);
    if (self.view == Uncertain && AXIsProcessTrusted()) {
        add(@"确认后收起未识别的图标", Confirm);
    } else if (self.view != Empty && self.view != Moving && self.view != Invoking) {
        add(self.view == Folded ? @"打开托盘" : self.view == Panel ? @"收起托盘" : @"收起图标", Click);
    }
    if (self.view != Moving && self.view != Invoking) add(@"整理图标…", Organize);
    if (self.view == Reversed || self.view == CheckAlignment || self.view == PlaceManually ||
        self.view == SystemOnLeft || self.view == PinnedOnLeft)
        add(@"重新定位", Reposition);
    [menu addItem:NSMenuItem.separatorItem];
    tray_add_alert_settings(menu, ^{ [host.activity settingsChanged]; });
    [menu addItem:NSMenuItem.separatorItem];
    tray_add_login_item(menu);
    if (!AXIsProcessTrusted()) {
        NSMenuItem *access = [menu addItemWithTitle:@"辅助功能设置…（自动识别）" action:@selector(privacy:) keyEquivalent:@""];
        access.target = self;
    }
    [menu addItem:NSMenuItem.separatorItem];
    add(@"退出 RattleFold", Quit);
    [self presentMenu:menu];
}

- (void)pressed:(id)sender {
    NSEvent *event = NSApp.currentEvent;
    if (self.view == Moving || self.view == Invoking) return;
    if (self.editor) { [self.editor close]; return; }
    if (event.type == NSEventTypeRightMouseUp || (event.modifierFlags & NSEventModifierFlagControl)) {
        [self menu];
    } else if (!(event.modifierFlags & NSEventModifierFlagCommand)) {
        [self send:Click];
    }
}

- (void)anotherAppLaunched:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    if (tray_foreign() > 0) { [self send:Conflict]; return; }
    BOOL pinned = tray_pinned(app.bundleIdentifier);
    if (!pinned && self.view != PlaceManually) {
        if (self.view == Folded || self.view == Panel) prepareGrid(0.6);
        return;
    }
    if (pinned && (self.view == Folded || self.view == Panel)) [self send:LayoutChanged];
    // The launch notification can arrive before the application's status items.
    [self.startup invalidate];
    self.startup = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:NO block:^(__unused NSTimer *timer) {
        if (!host.pending && host.view != Invoking && host.view != Moving) [host send:Reposition];
    }];
}

- (void)anotherAppTerminated:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    for (SlotInfo *item in self.items) {
        if (app.processIdentifier == item->owner.processIdentifier) { prepareGrid(0.1); break; }
    }
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    // The Dock can post this notification when an app launches or quits.
    NSArray *layout = menuBarScreens();
    BOOL same = [layout isEqual:self.screens];
    self.screens = layout;
    if (same && (self.view == Folded || self.view == Panel || self.view == Invoking || self.view == Moving)) return;
    [self send:LayoutChanged];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application hasVisibleWindows:(BOOL)visible {
    if (self.handle && !self.pending && self.view != Moving) [self menu];
    return NO;
}
@end

int tray_command(void) {
    @autoreleasepool {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if ([args containsObject:@"--inspect"]) return 1;
        if ([args containsObject:@"--check"]) return 2;
        int login = tray_login_command(args);
        if (login >= 0) exit(login);
        return 0;
    }
}

void tray_busy(int pid) {
    fprintf(stderr, "RattleFold: %s (pid=%d)\n",
            pid > 0 ? "已检测到其他菜单栏原型，请先退出它" : "无法检查其他进程，为避免冲突已停止", pid);
    if (tray_command() != 0 || isatty(STDERR_FILENO)) return;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"RattleFold 未启动";
        alert.informativeText = pid > 0 ? @"请先退出已在运行的菜单栏原型，再打开 RattleFold。"
                                        : @"无法确认其他菜单栏原型是否正在运行。";
        [alert runModal];
    }
}

int tray_begin(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"RattleFold.ShowActivity": @YES}];
        host = [TrayHost new];
        host.shortcuts = [[RFShortcuts alloc] initWithDefaults:NSUserDefaults.standardUserDefaults];
        host.indicators = [[RFIndicators alloc] initWithAction:^(SlotInfo *item, BOOL dismiss) {
            if (!host || host.pending || host.editor || (host.view != Folded && host.view != Panel)) return;
            if (dismiss) { [host.activity dismiss:item]; return; }
            host.chosen = item;
            [host send:Activate];
        }];
        host.activity = [[RFActivity alloc] initWithChange:^(NSArray<SlotInfo *> *active) {
            if (!host) return;
            host.active = active;
            syncShortcuts();
        }];
        NSApp.delegate = host;
        [NSApp finishLaunching];
        host.screens = menuBarScreens();
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:host selector:@selector(anotherAppLaunched:)
                                                             name:NSWorkspaceDidLaunchApplicationNotification object:nil];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:host selector:@selector(anotherAppTerminated:)
                                                             name:NSWorkspaceDidTerminateApplicationNotification object:nil];
        host.watch = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(__unused NSTimer *timer) {
            int other = tray_foreign();
            if (other > 0) [host send:Conflict];
            if (other < 0 && (host.view == Folded || host.view == Panel)) [host send:LayoutChanged];
            if ((host.view == Folded || host.view == Panel) && !host.checkingPins &&
                tray_frames_ready(host.edge.button.accessibilityFrame, host.handle.button.accessibilityFrame, YES)) {
                host.checkingPins = YES;
                NSUInteger version = host.generation;
                tray_check_pins(host.edge, ^(BOOL blocked) {
                    host.checkingPins = NO;
                    if (blocked && host && !host.pending && version == host.generation) [host send:LayoutChanged];
                });
            }
            if (host.view == Folded && !host.editor && !host.refresh &&
                NSProcessInfo.processInfo.systemUptime - host.preparedAt > 12) prepareGrid(0);
            if (!host.pending && host.view == Empty && !host.editor && !host.startup.valid) checkEmpty();
        }];
        return 1;
    }
}

static NSString *key(NSString *name) {
    return [@"NSStatusItem Preferred Position " stringByAppendingString:name];
}

int tray_saved(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSArray *configured = [defaults stringArrayForKey:@"AlwaysVisibleBundles"] ?: @[];
        return [[defaults stringArrayForKey:@"RattleFold.PlacedBundles"] isEqual:configured] &&
               [defaults doubleForKey:key(ToggleName)] > 0;
    }
}

static NSStatusItem *makeItem(NSString *name, CGFloat width) {
    NSStatusItem *item = [NSStatusBar.systemStatusBar statusItemWithLength:width];
    item.autosaveName = name;
    item.button.target = host;
    item.button.action = @selector(pressed:);
    [item.button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseUp];
    return item;
}

static void removeItems(BOOL includeHandle) {
    [host.settle invalidate];
    if (host.edge) {
        [NSStatusBar.systemStatusBar removeStatusItem:host.edge];
        host.edge = nil;
        [NSUserDefaults.standardUserDefaults removeObjectForKey:key(DividerName)];
    }
    if (includeHandle && host.handle) {
        // AppKit deletes the position when the final reference to an item is released.
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSNumber *position = [defaults objectForKey:key(ToggleName)];
        [NSStatusBar.systemStatusBar removeStatusItem:host.handle];
        host.handle = nil;
        if (position) [defaults setObject:position forKey:key(ToggleName)];
    }
}

static void changeBoundary(NSNumber *position) {
    if (host.editor) {
        host.reopenEditor = YES;
        [host.editor close];
    }
    removeItems(YES);
    [NSUserDefaults.standardUserDefaults setObject:position forKey:key(ToggleName)];
    host.handle = makeItem(ToggleName, handleWidth);
    updateButton(host.view);
}

static void clearBoundary(void) {
    host.restoring = NO;
    host.previousPosition = nil;
    host.boundary = nil;
}

static void afterLayout(int event) {
    [host.settle invalidate];
    host.settle = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:NO block:^(__unused NSTimer *timer) {
        if (!host.pending) [host send:event];
    }];
}

static void afterReveal(int view) {
    [host.settle invalidate];
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 0.9;
    host.settle = [NSTimer scheduledTimerWithTimeInterval:0.04 repeats:YES block:^(NSTimer *timer) {
        if (host.view != view || host.pending) { [timer invalidate]; return; }
        if (NSProcessInfo.processInfo.systemUptime < deadline) {
            BOOL ready = view == Invoking ? tray_has_menu_anchor(host.chosen, host.handle)
                                          : tray_revealed(host.handle.button.window.screen);
            if (!ready) return;
        }
        [timer invalidate];
        if (view == Invoking) [host send:Invoke];
        else performMove(0);
    }];
}

static void installItems(int offset) {
    @autoreleasepool {
        if (tray_foreign() != 0) {
            host.pending = Conflict;
            return;
        }
        removeItems(YES);
        if (offset > 0) {
            // AppKit has no insertion API. Seed only the toggle's own position.
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            [defaults setInteger:offset forKey:key(ToggleName)];
            [defaults setObject:[defaults stringArrayForKey:@"AlwaysVisibleBundles"] ?: @[]
                         forKey:@"RattleFold.PlacedBundles"];
        }
        host.handle = makeItem(ToggleName, handleWidth);
        afterLayout(Settled);
    }
}

void tray_place(int offset) {
    host.attempts = 0;
    host.low = 0;
    host.high = 0;
    host.hint = offset > 0 ? MAX(1, offset - (int)handleWidth) : 0;
    installItems(host.hint);
}

// The preferred position is an ordering hint. Measure the actual slot after AppKit lays it out.
int tray_adjust(int current, int target) {
    if (!host.hint) {
        if (current >= target) return 0;
        host.hint = MAX(1, target - (int)handleWidth);
        installItems(host.hint);
        return 1;
    }
    if (host.attempts >= 4) return -1;
    if (current > target) host.high = host.hint;
    else host.low = host.hint;
    int step = MIN(64, MAX(12, abs(current - target) / 2));
    int next = host.high && host.low ? (host.high + host.low) / 2
                                     : MAX(1, host.hint + (current > target ? -step : step));
    if (next == host.hint) return -1;
    host.hint = next;
    host.attempts++;
    installItems(next);
    return 1;
}

int tray_own_at(int center, NSScreen *screen) {
    NSWindow *window = host.handle.button.window;
    return window && window.screen == screen && fabs(NSMaxX(screen.frame) - NSMidX(window.frame) - center) < 3;
}

static void updateButton(int view) {
    BOOL folding = view == Folded || view == Panel;
    NSString *label = view == Panel ? @"收起托盘" : folding ? @"打开托盘" :
                      view == Empty ? @"整理图标" : view == Moving ? @"正在移动图标" : @"收起图标";
    NSStatusBarButton *button = host.handle.button;
    NSString *symbol = view == Panel ? @"arrowtriangle.up.fill" : @"arrowtriangle.down.fill";
    NSImage *triangle = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
    button.image = [triangle imageWithSymbolConfiguration:
        [NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightMedium]];
    button.toolTip = folding ? [label stringByAppendingString:@" · 右键整理图标"]
                             : [message(view) stringByAppendingString:@" · 右键设置"];
    [button setAccessibilityLabel:label];
    [button displayIfNeeded];
}

static void discardGrid(void) {
    host.generation++;
    [host.refresh invalidate];
    host.refresh = nil;
    [host.panel close];
    host.panel.delegate = nil;
    if (host.outsideClick) [NSEvent removeMonitor:host.outsideClick];
    host.outsideClick = nil;
    host.panel = nil;
    host.items = nil;
    host.gridItems = nil;
    [host.activity watch:nil];
    [host.indicators clear];
    host.active = nil;
    host.grid = nil;
    host.reloadOnClose = NO;
    host.layoutRetries = 0;
}

int tray_overflow(void) { return host.overflow; }

static BOOL hasOverflow(NSArray *items) {
    BOOL found = NO;
    for (SlotInfo *item in items) {
        if (!item->target || item->owner.terminated) continue;
        if (item->kind != Application && !item.allowedInTray) return NO;
        found = YES;
    }
    return found;
}

// On a notched display there may be no on-screen status window beyond the
// divider, even though AX still exposes every menu extra in that region.
static void checkEmpty(void) {
    if (host.lookingForExtras || !AXIsProcessTrusted()) return;
    host.lookingForExtras = YES;
    tray_snapshot(host.edge ?: host.handle, YES, ^(__unused NSArray *visible, NSArray *hidden) {
        host.lookingForExtras = NO;
        if (host.view != Empty || host.pending || host.editor) return;
        host.overflow = hasOverflow(hidden);
        if (host.overflow) [host send:Settled];
    });
}

void tray_show(int view, int explain) {
    @autoreleasepool {
        int previous = host.view;
        BOOL folding = view == Folded || view == Panel;
        if (view != Folded) tray_cancel_popup_placement();
        host.view = view;
        if (previous == Moving && host.boundary) {
            if (!host.restoring) changeBoundary(host.previousPosition);
            clearBoundary();
        }
        if (!folding) host.overflow = view == Invoking && hasOverflow(host.items);
        updateButton(view);
        if (view != Panel && host.panel.shown) [host.panel close];
        if (folding != (previous == Folded || previous == Panel)) {
            [host.settle invalidate];
            discardGrid();
            // A zero-length status item still reserves AppKit's horizontal padding.
            if (folding) {
                CGFloat width = 0;
                for (NSScreen *screen in NSScreen.screens) width = MAX(width, NSWidth(screen.frame));
                // A separate saved divider can fall on the wrong side of a newly inserted item.
                NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
                NSInteger position = [defaults integerForKey:key(ToggleName)];
                if (position > 0) [defaults setInteger:position + 1 forKey:key(DividerName)];
                host.edge = makeItem(DividerName, width * 2);
                [host.edge.button setAccessibilityLabel:@"收起区分隔线"];
                afterLayout(Verify);
            } else {
                removeItems(NO);
            }
        }
        if (view != Invoking) host.chosen = nil;
        if (view == Invoking || (view == Moving && (previous == Folded || previous == Panel))) afterReveal(view);
        else if (view == Moving) performMove(0);
        else if (previous == Moving) {
            host.moving = nil;
            if (host.editor || host.reopenEditor) {
                host.reopenEditor = NO;
                host.editor.behavior = NSPopoverBehaviorTransient;
                if (host.verifiedVisible)
                    showEditor(host.verifiedVisible, host.verifiedHidden, host.notice);
                else [host.editor close];
            }
            host.verifiedVisible = nil;
            host.verifiedHidden = nil;
            host.notice = nil;
        }
        if (view == Empty && previous != Empty && !host.editor) checkEmpty();
        if (explain && view != Empty) [host menu];
    }
}

static NSPopover *popup(NSViewController *controller) {
    NSPopover *panel = [NSPopover new];
    panel.animates = NO;
    panel.behavior = NSPopoverBehaviorTransient;
    panel.delegate = host;
    panel.contentViewController = controller;
    return panel;
}

static void present(NSPopover *panel) {
    if (panel.shown) return;
    NSStatusBarButton *button = host.handle.button;
    [panel showRelativeToRect:button.bounds ofView:button preferredEdge:NSMinYEdge];
}

static NSViewController *placeholder(CGFloat width, NSString *text) {
    NSViewController *controller = [NSViewController new];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, 64)];
    NSTextField *label = [NSTextField labelWithString:text];
    label.textColor = NSColor.secondaryLabelColor;
    label.alignment = NSTextAlignmentCenter;
    label.frame = NSMakeRect(8, 22, width - 16, 20);
    [view addSubview:label];
    controller.view = view;
    return controller;
}

static void updateGrid(void) {
    if (!host.items.count) return;
    if (host.panel.shown && host.grid) { host.reloadOnClose = YES; return; }
    NSArray *items = [host.indicators remaining:host.items];
    if ([host.gridItems isEqualToArray:items] && host.grid) return;
    host.gridItems = items;
    host.grid = items.count ? tray_grid(items, host.columns, host, @selector(pick:))
                            : placeholder(190, @"图标已显示在菜单栏");
    if (!host.panel) host.panel = popup(host.grid);
    else {
        host.panel.contentViewController = host.grid;
        host.panel.contentSize = host.grid.view.frame.size;
    }
}

static void syncShortcuts(void) {
    NSMutableArray *pinned = [NSMutableArray array];
    for (SlotInfo *item in host.items) if ([host.shortcuts contains:item]) [pinned addObject:item];
    [host.indicators show:pinned active:host.active beside:host.handle];
    updateGrid();
}

static void adoptItems(NSArray<SlotInfo *> *items) {
    BOOL same = host.items.count == items.count;
    for (NSUInteger i = 0; same && i < items.count; i++) {
        SlotInfo *old = host.items[i], *item = items[i];
        same = tray_match(@[item], old) && old->kind == item->kind && old->siblings == item->siblings &&
               old->ordinal == item->ordinal && [(old->identifier ?: @"") isEqual:(item->identifier ?: @"")];
    }
    if (same) return;
    host.items = items;
    [host.activity watch:items];
}

static void prepareGrid(NSTimeInterval delay) {
    if (host.view != Folded && host.view != Panel) return;
    [host.refresh invalidate];
    NSUInteger generation = ++host.generation;
    host.refresh = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(__unused NSTimer *timer) {
        if (!tray_frames_ready(host.edge.button.accessibilityFrame, host.handle.button.accessibilityFrame, YES)) {
            if (++host.layoutRetries < 18) prepareGrid(0.03);
            else [host send:LayoutChanged];
            return;
        }
        host.layoutRetries = 0;
        tray_snapshot(host.edge, NO, ^(NSArray *visible, NSArray *hidden) {
            if (!host || generation != host.generation) return;
            host.refresh = nil;
            host.preparedAt = NSProcessInfo.processInfo.systemUptime;
            if (!hidden.count) {
                if (!host.pending) [host send:LayoutChanged];
                return;
            }
            // A refresh must never put a different target under a stationary pointer.
            if (host.view == Panel && host.grid) { host.reloadOnClose = YES; return; }
            [host.shortcuts observeItems:[visible arrayByAddingObjectsFromArray:hidden]];
            adoptItems(hidden);
            syncShortcuts();
        });
    }];
}

void tray_present(int columns) {
    @autoreleasepool {
        host.columns = columns;
        if (host.view == Folded && host.reloadOnClose) {
            host.reloadOnClose = NO;
            updateGrid();
            prepareGrid(0);
        } else if (!host.grid && !host.refresh) prepareGrid(0.13);
        if (host.view != Panel) return;
        for (SlotInfo *item in host.items) {
            if (item->owner && (item->owner.terminated || (kill(item->owner.processIdentifier, 0) && errno == ESRCH))) {
                discardGrid();
                prepareGrid(0);
                break;
            }
        }
        updateGrid();
        if (!host.panel) host.panel = popup(placeholder(160, @"正在读取图标…"));
        present(host.panel);
        if (host.panel.shown && !host.outsideClick) {
            host.outsideClick = [NSEvent addGlobalMonitorForEventsMatchingMask:
                NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown
                handler:^(__unused NSEvent *event) {
                    if (host.view == Panel && !host.pending && !host.itemMenu) [host.panel close];
                }];
        }
    }
}

static void showEditor(NSArray *visible, NSArray *hidden, NSString *notice) {
    [host.shortcuts observeItems:[visible arrayByAddingObjectsFromArray:hidden]];
    if (host.edge && host.items) syncShortcuts();
    NSMutableArray *left = [NSMutableArray array], *right = [NSMutableArray array];
    for (SlotInfo *item in hidden)
        [((host.edge && [host.shortcuts contains:item]) ? left : right) addObject:item];
    [left addObjectsFromArray:visible];
    void (^move)(SlotInfo *, BOOL) = ^(SlotInfo *item, BOOL intoTray) {
        if (host.moving || host.pending || !item.canMove) return;
        if (!AXIsProcessTrusted()) { tray_edit(); return; }
        // A shortcut and its tray icon share one native target. Switching columns
        // never requires unveiling the bar or moving that target.
        if (host.edge && item->kind == Application && [hidden containsObject:item]) {
            SlotInfo *current = tray_match(host.items, item);
            if (!current || ![(current->identifier ?: @"") isEqual:(item->identifier ?: @"")] ||
                ![host.shortcuts setVisible:!intoTray forItem:current]) {
                host.notice = @"图标已变化，请在刷新后重试。";
                prepareGrid(0);
                tray_edit();
                return;
            }
            if (intoTray) [host.activity dismiss:current];
            NSString *hint = !intoTray && ![host.shortcuts isPersistent:current]
                ? @"此图标没有唯一标识，仅在本次运行期间常显。" : nil;
            showEditor(visible, hidden, hint);
            return;
        }
        host.moving = item;
        host.intoTray = intoTray;
        host.editor.behavior = NSPopoverBehaviorApplicationDefined;
        tray_organizer_busy(host.editor.contentViewController);
        tray_will_move(item, intoTray);
        [host send:Arrange];
    };
    void (^done)(void) = ^{ [host.editor close]; };
    NSViewController *controller = tray_organizer(left, right, notice, move, done);
    if (!host.editor) host.editor = popup(controller);
    else {
        tray_restore_scroll(controller, host.editor.contentViewController);
        host.editor.contentViewController = controller;
        host.editor.contentSize = controller.view.frame.size;
    }
    present(host.editor);
}

void tray_edit(void) {
    @autoreleasepool {
        NSUInteger revision = ++host.revision;
        if (!host.editor) {
            host.editor = popup(placeholder(500, @"正在读取图标…"));
            present(host.editor);
        }
        host.editor.behavior = NSPopoverBehaviorTransient;
        NSStatusItem *edge = host.edge;
        NSUInteger generation = host.generation;
        tray_snapshot(edge ?: host.handle, YES, ^(NSArray *visible, NSArray *hidden) {
            if (revision != host.revision || !host.editor) return;
            // The two columns and the grid must agree before the first click,
            // even while a newly launched app's delayed refresh is pending.
            if (edge && edge == host.edge && host.view == Folded && hasOverflow(hidden) &&
                tray_frames_ready(edge.button.accessibilityFrame, host.handle.button.accessibilityFrame, YES)) {
                if (generation == host.generation && host.refresh && !host.refresh.valid) {
                    host.generation++;
                    host.refresh = nil;
                }
                adoptItems(hidden);
            }
            NSString *notice = host.notice;
            host.notice = nil;
            if (!visible && !hidden) notice = @"请在辅助功能设置中允许 RattleFold 读取菜单栏。";
            showEditor(visible ?: @[], hidden ?: @[], notice);
        });
    }
}

static void afterMove(SlotInfo *item, BOOL intoTray, CGFloat previousX, NSString *error, int attempt);

static void verifyMove(SlotInfo *item, BOOL intoTray, NSString *error) {
    if (host.view != Moving || item != host.moving) return;
    tray_snapshot(host.edge ?: host.handle, YES, ^(NSArray *visible, NSArray *hidden) {
        if (host.view != Moving || item != host.moving || host.pending) return;
        SlotInfo *moved = tray_match(intoTray ? hidden : visible, item);
        BOOL verified = !error && moved && moved.canMove &&
            [(moved->identifier ?: @"") isEqual:(item->identifier ?: @"")];
        BOOL safe = YES;
        if (host.restoring) {
            safe = [host.boundary matchesOriginal:host.handle];
        } else if (host.boundary && (!verified || ![host.boundary matches:host.handle])) {
            host.restoring = YES;
            changeBoundary(host.previousPosition);
            afterMove(item, intoTray, 0, @"未能单独移动此图标，已还原分界。请按住 ⌘ 在菜单栏手动整理。", 0);
            return;
        }
        clearBoundary();
        if (!safe) {
            host.notice = @"无法确认分界位置，已展开菜单栏。请检查各屏幕的图标。";
        } else if (verified) {
            if (intoTray && moved->kind == Application) {
                [host.shortcuts observeItems:[visible arrayByAddingObjectsFromArray:hidden]];
                [host.shortcuts setVisible:NO forItem:moved];
                [host.activity dismiss:moved];
            }
            tray_did_move(moved, intoTray);
        } else {
            host.notice = error ?: @"未能确认位置变更，已按菜单栏的实际位置显示。";
        }
        host.overflow = hasOverflow(hidden);
        host.verifiedVisible = visible;
        host.verifiedHidden = hidden;
        [host send:safe ? Moved : LayoutChanged];
    });
}

static void afterMove(SlotInfo *item, BOOL intoTray, CGFloat previousX, NSString *error, int attempt) {
    if (host.view != Moving || host.moving != item || host.pending == LayoutChanged) return;
    CGFloat delta = CGRectGetMidX(host.handle.button.accessibilityFrame) - previousX;
    BOOL crossed = intoTray ? delta > 1 : delta < -1;
    BOOL ready = host.restoring ? [host.boundary matchesOriginal:host.handle] :
                 host.boundary ? [host.boundary matches:host.handle] :
                 (error || crossed) && tray_move_aligned(host.handle);
    if (attempt >= 28 || ready) {
        verifyMove(item, intoTray, error);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        afterMove(item, intoTray, previousX, error, attempt + 1);
    });
}

static void performMove(int attempt) {
    SlotInfo *item = host.moving;
    BOOL intoTray = host.intoTray;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (attempt ? 30 : 90) * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (host.view != Moving || item != host.moving || host.pending == LayoutChanged) return;
        CGRect frame = host.handle.button.accessibilityFrame;
        if (host.edge || !tray_move_aligned(host.handle)) {
            if (attempt < 15) performMove(attempt + 1);
            else verifyMove(item, intoTray, @"菜单栏仍在重新排列，请稍后重试。");
            return;
        }
        tray_relocate(item, host.handle, intoTray, ^(NSString *error, RFBoundaryMove *plan) {
            if (host.view != Moving || item != host.moving || host.pending) return;
            if (plan) {
                NSNumber *old = [NSUserDefaults.standardUserDefaults objectForKey:key(ToggleName)];
                NSInteger next = old.integerValue + plan.shift;
                if (old.integerValue <= 0 || next <= 0) {
                    verifyMove(item, intoTray, @"无法定位分界，请按住 ⌘ 在菜单栏手动整理。");
                    return;
                }
                if (![plan matchesOriginal:host.handle]) {
                    verifyMove(item, intoTray, @"菜单栏布局已变化，请重试。");
                    return;
                }
                host.previousPosition = old;
                host.boundary = plan;
                changeBoundary(@(next));
            }
            afterMove(item, intoTray, CGRectGetMidX(frame), error, 0);
        });
    });
}

int tray_activate(void) {
    @autoreleasepool {
        SlotInfo *chosen = host.chosen;
        host.chosen = nil;
        if (!tray_has_menu_anchor(chosen, host.handle)) {
            NSMenu *menu = tray_item_menu(chosen);
            if (menu) {
                [host presentMenu:menu];
                if (!host.pending) [host send:Finished];
                return 1;
            }
        }
        if (![chosen press]) return 0;
        pid_t pid = chosen->owner.processIdentifier;
        [host.settle invalidate];
        host.settle = [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer) {
            if (host.view != Invoking) { [timer invalidate]; return; }
            NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, 0));
            for (NSDictionary *window in windows) {
                if ([window[(__bridge id)kCGWindowOwnerPID] intValue] == pid &&
                    [window[(__bridge id)kCGWindowLayer] intValue] == CGWindowLevelForKey(kCGPopUpMenuWindowLevelKey))
                    return;
            }
            [timer invalidate];
            if (!host.pending) [host send:Finished];
        }];
        return 1;
    }
}

int tray_wait(void) {
    @autoreleasepool {
        while (!host.pending) [NSApp run];
        int event = host.pending;
        host.pending = 0;
        return event;
    }
}

void tray_end(void) {
    @autoreleasepool {
        tray_finish_move();
        discardGrid();
        [host.activity stop];
        [host.indicators clear];
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:host];
        [host.watch invalidate];
        [host.startup invalidate];
        [host.refresh invalidate];
        [host.editor close];
        removeItems(YES);
        NSApp.delegate = nil;
        host = nil;
    }
}

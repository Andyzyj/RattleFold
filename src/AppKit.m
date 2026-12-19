#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import "Items.h"
#import "Login.h"

NSString *const ToggleName = @"RattleFold.Toggle";
NSString *const DividerName = @"RattleFold.Divider";
static const CGFloat handleWidth = 18;
static const CGFloat dividerWidth = 6;

@interface TrayHost : NSObject <NSApplicationDelegate, NSPopoverDelegate>
@property NSStatusItem *handle;
@property NSStatusItem *edge;
@property NSPopover *panel;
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

static NSString *message(int view) {
    if (!AXIsProcessTrusted()) return @"请在辅助功能设置中允许 RattleFold 识别图标";
    switch (view) {
        case Invoking: return @"正在使用原菜单";
        case Ready: return @"竖线左侧的应用会收起";
        case Folded: return @"应用已收起";
        case Panel: return @"应用托盘";
        case UnableToOpen: return @"无法打开原菜单，已恢复原图标";
        case PlaceManually: return @"请按住 ⌘ 把竖线放在常显图标左侧";
        case Reversed: return @"请把竖线拖到箭头左边";
        case SystemOnLeft: return @"系统图标在竖线左侧，已保留展开";
        case Uncertain: return @"左侧有无法识别的图标，请先检查";
        case Empty: return @"竖线左边没有可收起的应用";
        case Restored: return @"收起结果与分区不符，已恢复展开";
        case CheckAlignment: return @"未能自动对齐，请按住 ⌘ 拖动竖线";
        case PinnedOnLeft: return @"常显图标在竖线左侧，已保留展开";
    }
    return @"RattleFold";
}

@implementation TrayHost

- (void)send:(int)event {
    if (self.pending == Quit || self.pending == Conflict) return;
    self.pending = event;
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
                                   modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0]
             atStart:NO];
}

- (void)choose:(NSMenuItem *)sender { [self send:(int)sender.tag]; }

- (void)pick:(NSButton *)button {
    NSArray *items = self.items;
    if ((NSUInteger)button.tag >= items.count) return;
    self.chosen = items[button.tag];
    [self send:Activate];
}

- (void)popoverDidClose:(NSNotification *)note {
    if (note.object == self.panel && !self.pending && self.view == Panel) [self send:Closed];
}

- (void)privacy:(id)sender {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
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
        add(@"已确认左侧只有应用，收起", Confirm);
    } else {
        add(self.view == Folded ? @"打开托盘" : self.view == Panel ? @"收起托盘" : @"完成整理并收起", Click);
    }
    if (self.view == Folded || self.view == Panel) add(@"在菜单栏中整理图标…", Arrange);
    [menu addItem:NSMenuItem.separatorItem];
    tray_add_login_item(menu);
    add(@"整理时按住 ⌘ 沿菜单栏拖动", 0);
    add(@"竖线左边收起，三角右边常显", 0);
    if (!AXIsProcessTrusted()) {
        NSMenuItem *access = [menu addItemWithTitle:@"辅助功能设置…（自动识别）" action:@selector(privacy:) keyEquivalent:@""];
        access.target = self;
    }
    [menu addItem:NSMenuItem.separatorItem];
    add(@"退出 RattleFold", Quit);
    NSStatusBarButton *button = self.handle.button;
    [button highlight:YES];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(button.bounds) + 3) inView:button];
    [button highlight:NO];
}

- (void)pressed:(id)sender {
    NSEvent *event = NSApp.currentEvent;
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
    if (!pinned && self.view != PlaceManually) return;
    if (pinned && (self.view == Folded || self.view == Panel)) [self send:LayoutChanged];
    // The launch notification can arrive before the application's status items.
    [self.startup invalidate];
    self.startup = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:NO block:^(__unused NSTimer *timer) {
        if (!host.pending && host.view != Invoking) [host send:Reposition];
    }];
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification { [self send:LayoutChanged]; }

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application hasVisibleWindows:(BOOL)visible {
    if (self.handle && !self.pending) [self menu];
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
        host = [TrayHost new];
        NSApp.delegate = host;
        [NSApp finishLaunching];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:host selector:@selector(anotherAppLaunched:)
                                                             name:NSWorkspaceDidLaunchApplicationNotification object:nil];
        host.watch = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(__unused NSTimer *timer) {
            int other = tray_foreign();
            if (other > 0) [host send:Conflict];
            if (other < 0 && (host.view == Folded || host.view == Panel)) [host send:LayoutChanged];
            if (!host.pending && (host.view == Folded || host.view == Panel) && tray_pin_hidden(host.edge))
                [host send:LayoutChanged];
            if (!host.pending && host.view == Empty && !host.startup.valid) [host send:Settled];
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
               [defaults doubleForKey:key(ToggleName)] > 0 && [defaults doubleForKey:key(DividerName)] > 0;
    }
}

static NSStatusItem *makeItem(NSString *name, CGFloat width) {
    NSStatusItem *item = [NSStatusBar.systemStatusBar statusItemWithLength:width];
    item.autosaveName = name;
    item.button.target = host;
    item.button.action = @selector(pressed:);
    [item.button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
    return item;
}

static void removeItems(void) {
    [host.settle invalidate];
    if (host.edge) [NSStatusBar.systemStatusBar removeStatusItem:host.edge];
    if (host.handle) [NSStatusBar.systemStatusBar removeStatusItem:host.handle];
    host.edge = nil;
    host.handle = nil;
}

static void afterLayout(int event) {
    [host.settle invalidate];
    host.settle = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:NO block:^(__unused NSTimer *timer) {
        if (!host.pending) [host send:event];
    }];
}

static void installItems(int offset) {
    @autoreleasepool {
        if (tray_foreign() != 0) {
            host.pending = Conflict;
            return;
        }
        removeItems();
        if (offset > 0) {
            // AppKit has no insertion API. Seed only this app's two autosave positions.
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            [defaults setInteger:offset forKey:key(ToggleName)];
            [defaults setInteger:offset + 1 forKey:key(DividerName)];
            [defaults setObject:[defaults stringArrayForKey:@"AlwaysVisibleBundles"] ?: @[]
                         forKey:@"RattleFold.PlacedBundles"];
        }
        host.handle = makeItem(ToggleName, handleWidth);
        host.edge = makeItem(DividerName, dividerWidth);
        host.edge.button.toolTip = @"按住 ⌘ 拖动竖线，左边收起，右边常显";
        [host.edge.button setAccessibilityLabel:@"收起区分隔线"];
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
    if (!host.handle || !host.edge) return 0;
    for (NSStatusItem *item in @[host.handle, host.edge]) {
        NSWindow *window = item.button.window;
        if (window.screen == screen && fabs(NSMaxX(screen.frame) - NSMidX(window.frame) - center) < 3) return 1;
    }
    return 0;
}

void tray_show(int view, int explain) {
    @autoreleasepool {
        BOOL folding = view == Folded || view == Panel;
        if (view != Panel && host.panel) {
            host.panel.delegate = nil;
            [host.panel close];
            host.panel = nil;
            host.items = nil;
        }
        if (folding != (host.view == Folded || host.view == Panel)) {
            [host.settle invalidate];
            CGFloat width = 0;
            for (NSScreen *screen in NSScreen.screens) width = MAX(width, NSWidth(screen.frame));
            host.edge.length = folding ? width * 2 : dividerWidth;
            if (folding) afterLayout(Verify);
        }
        if (view == Invoking) afterLayout(Invoke);
        else host.chosen = nil;
        host.view = view;
        NSImage *line = [NSImage imageWithSize:NSMakeSize(4, 16) flipped:NO drawingHandler:^BOOL(__unused NSRect rect) {
            [NSColor.blackColor setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1, 1, 2, 14) xRadius:1 yRadius:1] fill];
            return YES;
        }];
        line.template = YES;
        host.edge.button.image = folding ? nil : line;
        NSString *label = view == Panel ? @"收起托盘" : folding ? @"打开托盘" : @"完成整理并收起";
        NSString *symbol = view == Panel ? @"arrowtriangle.up.fill" : @"arrowtriangle.down.fill";
        NSImage *triangle = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
        host.handle.button.image = [triangle imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightMedium]];
        host.handle.button.toolTip = folding ? [label stringByAppendingString:@" · 右键整理图标"]
                                           : [message(view) stringByAppendingString:@" · 右键设置"];
        [host.handle.button setAccessibilityLabel:label];
        if (explain) [host menu];
    }
}

void tray_present(int columns) {
    @autoreleasepool {
        if (host.panel.shown) return;
        NSStatusBarButton *button = host.handle.button;
        NSPopover *panel = [NSPopover new];
        panel.behavior = NSPopoverBehaviorTransient;
        panel.delegate = host;
        host.items = tray_hidden_items(host.edge);
        if (!host.items.count) {
            [host send:LayoutChanged];
            return;
        }
        panel.contentViewController = tray_grid(host.items, columns, host, @selector(pick:));
        host.panel = panel;
        [panel showRelativeToRect:button.bounds ofView:button preferredEdge:NSMinYEdge];
    }
}

int tray_activate(void) {
    @autoreleasepool {
        SlotInfo *chosen = host.chosen;
        host.chosen = nil;
        if (![chosen press]) return 0;
        pid_t pid = chosen->owner.processIdentifier;
        [host.settle invalidate];
        host.settle = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:YES block:^(NSTimer *timer) {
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
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:host];
        [host.watch invalidate];
        [host.startup invalidate];
        removeItems();
        NSApp.delegate = nil;
        host = nil;
    }
}

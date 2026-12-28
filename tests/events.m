#import "Items.h"

void checkExtras(void);

@interface ClickReceiver : NSObject
@property NSInteger primary, secondary;
@end

@implementation ClickReceiver
- (void)selected:(TrayButton *)button {
    if (button.contextClick) self.secondary++;
    else self.primary++;
}
@end

static void checkCellActions(void) {
    ClickReceiver *receiver = [ClickReceiver new];
    NSViewController *tray = tray_grid(@[[SlotInfo new]], 3, receiver, @selector(selected:));
    TrayButton *button = (TrayButton *)tray.view.subviews.firstObject;
    [button rightMouseDown:[NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:NSZeroPoint modifierFlags:0
        timestamp:0 windowNumber:0 context:nil eventNumber:1 clickCount:1 pressure:1]];
    [button mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSZeroPoint modifierFlags:NSEventModifierFlagControl
        timestamp:0 windowNumber:0 context:nil eventNumber:2 clickCount:1 pressure:1]];
    assert([button accessibilityPerformShowMenu]);
    assert(receiver.secondary == 3 && !receiver.primary && !button.contextClick);
    [button performClick:nil];
    assert(receiver.primary == 1 && receiver.secondary == 3);
    button.enabled = NO;
    assert(![button accessibilityPerformShowMenu] && receiver.secondary == 3);
}

static void checkCellMenus(NSView *grid) {
    NSRect screen = NSScreen.screens.firstObject.visibleFrame;
    NSRect placement = NSMakeRect(NSMidX(screen) - 80, NSMidY(screen) - 80, NSWidth(grid.frame), NSHeight(grid.frame));
    NSWindow *window = [[NSWindow alloc] initWithContentRect:placement styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered defer:NO];
    window.contentView = grid;
    for (NSButton *button in grid.subviews) {
        TrayMenuAnchor anchor = tray_button_anchor(button);
        NSRect cell = [window convertRectToScreen:[grid convertRect:button.frame toView:nil]];
        assert(NSEqualRects(anchor.cell, cell));
        NSPoint menu = tray_menu_top_left(anchor, NSMakeSize(180, 120));
        if (button.tag % 3 == 0) assert(menu.x + 180 <= NSMinX(cell) && menu.x + 180 >= NSMinX(cell) - 12);
        else assert(menu.x >= NSMaxX(cell) && menu.x <= NSMaxX(cell) + 12);
        assert(menu.y > NSMidY(cell) && menu.y <= NSMaxY(cell));
    }
    TrayMenuAnchor edge = {NSMakeRect(-74, 48, 48, 48), NSMakeRect(-1280, 40, 1280, 800), NO};
    NSPoint menu = tray_menu_top_left(edge, NSMakeSize(200, 320));
    assert(menu.x + 200 <= NSMinX(edge.cell) && menu.y - 320 >= NSMinY(edge.visibleFrame));
    edge.cell.origin.x = -1270;
    edge.preferLeft = YES;
    menu = tray_menu_top_left(edge, NSMakeSize(200, 320));
    assert(menu.x >= NSMaxX(edge.cell));
}

static void checkGrid(NSUInteger count) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; ++i) [items addObject:[SlotInfo new]];
    NSViewController *controller = tray_grid(items, 3, nil, NULL);
    NSView *grid = controller.view;
    if ([grid isKindOfClass:NSScrollView.class]) grid = [(NSScrollView *)grid documentView];
    assert(grid.isFlipped && grid.subviews.count == count);
    for (NSUInteger i = 0; i < count; i++) {
        NSButton *button = (NSButton *)grid.subviews[i];
        assert(button.image && button.tag == (NSInteger)i && NSContainsRect(grid.bounds, button.frame));
        assert(NSMidX(button.frame) == NSMidX(grid.subviews[i % 3].frame));
        assert(NSMidY(button.frame) == NSMidY(grid.subviews[i - i % 3].frame));
        if (i >= 3) assert(NSMinY(button.frame) >= NSMaxY(grid.subviews[i - 3].frame));
        if (i % 3) assert(NSMinX(button.frame) >= NSMaxX(grid.subviews[i - 1].frame));
    }
    if (count == 9) checkCellMenus(grid);
}

int main(void) {
    @autoreleasepool {
        if (!tray_begin()) return 1;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults registerDefaults:@{@"AlwaysVisibleBundles":@[@"org.example.monitor"],
                                     @"RattleFold.PlacedBundles":@[],
                                     @"NSStatusItem Preferred Position RattleFold.Toggle":@414}];
        assert(!tray_saved());
        [defaults registerDefaults:@{@"RattleFold.PlacedBundles":@[@"org.example.monitor"]}];
        assert(tray_saved());
        assert(tray_pinned(@"org.example.monitor"));
        assert(!tray_pinned(@"org.example.monitor2"));
        assert(!tray_pinned(nil));
        checkExtras();
        checkCellActions();
        for (NSUInteger i = 1; i <= 10; ++i) checkGrid(i);
        checkGrid(180);
        for (int i = 0; i < 3; ++i) {
            [NSTimer scheduledTimerWithTimeInterval:0.03 repeats:NO block:^(__unused NSTimer *timer) {
                [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidChangeScreenParametersNotification object:NSApp];
            }];
            if (tray_wait() != LayoutChanged) return 1;
        }
        tray_end();
        puts("AppKit event loop and three-column grids passed without creating status items.");
    }
}

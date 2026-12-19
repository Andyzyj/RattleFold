#import "Items.h"

void checkExtras(void);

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
}

int main(void) {
    @autoreleasepool {
        if (!tray_begin()) return 1;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults registerDefaults:@{@"AlwaysVisibleBundles":@[@"org.example.monitor"],
                                     @"RattleFold.PlacedBundles":@[],
                                     @"NSStatusItem Preferred Position RattleFold.Toggle":@414,
                                     @"NSStatusItem Preferred Position RattleFold.Divider":@448}];
        assert(!tray_saved());
        [defaults registerDefaults:@{@"RattleFold.PlacedBundles":@[@"org.example.monitor"]}];
        assert(tray_saved());
        assert(tray_pinned(@"org.example.monitor"));
        assert(!tray_pinned(@"org.example.monitor2"));
        assert(!tray_pinned(nil));
        checkExtras();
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

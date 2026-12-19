#import "Organizer.h"
#import <assert.h>

@interface ExampleItem : NSObject
@property NSString *displayName;
@property BOOL canMove;
@end
@implementation ExampleItem
- (NSImage *)displayImage { return nil; }
@end

static SlotInfo *example(NSString *name, BOOL movable) {
    ExampleItem *item = [ExampleItem new];
    item.displayName = name;
    item.canMove = movable;
    return (SlotInfo *)item;
}

static NSView *column(NSView *panel, BOOL right) {
    for (NSView *view in panel.subviews) {
        if ([view isKindOfClass:NSScrollView.class] && (NSMidX(view.frame) > NSMidX(panel.bounds)) == right)
            return [(NSScrollView *)view documentView];
    }
    abort();
}

static NSPoint center(NSView *view) {
    return [view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMidY(view.bounds)) toView:nil];
}

static NSEvent *mouse(NSEventType type, NSPoint position) {
    return [NSEvent mouseEventWithType:type location:position modifierFlags:0 timestamp:0
                         windowNumber:0 context:nil eventNumber:1 clickCount:1 pressure:1];
}

static void drag(NSButton *row, NSPoint drop) {
    [row mouseDown:mouse(NSEventTypeLeftMouseDown, center(row))];
    [row mouseDragged:mouse(NSEventTypeLeftMouseDragged, drop)];
    [row mouseUp:mouse(NSEventTypeLeftMouseUp, drop)];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SlotInfo *left = example(@"A", YES), *right = example(@"B", YES), *locked = example(@"C", NO);
        __block int moves = 0, finished = 0;
        __block SlotInfo *last = nil;
        __block BOOL intoTray = NO;
        void (^move)(SlotInfo *, BOOL) = ^(SlotInfo *item, BOOL into) {
            moves++;
            last = item;
            intoTray = into;
        };
        NSViewController *controller = tray_organizer(@[left, locked], @[right], nil, move, ^{ finished++; });
        NSView *panel = controller.view;
        assert(!panel.window);
        NSButton *a = (NSButton *)column(panel, NO).subviews.firstObject;
        NSButton *b = (NSButton *)column(panel, YES).subviews.firstObject;
        NSButton *c = (NSButton *)column(panel, NO).subviews.lastObject;
        assert([a.title isEqual:@"A"] && [b.title isEqual:@"B"] && [c.title isEqual:@"C"]);
        assert(a.enabled && b.enabled && !c.enabled && a.image && b.image && c.image);
        assert([a.accessibilityLabel containsString:@"托盘"] && [b.accessibilityLabel containsString:@"常显"]);
        NSPoint start = center(a), target = center(b);
        assert(target.x > start.x);
        NSUInteger count = panel.subviews.count;
        [a mouseDown:mouse(NSEventTypeLeftMouseDown, start)];
        [a mouseDragged:mouse(NSEventTypeLeftMouseDragged, target)];
        assert(panel.subviews.count == count + 1 && !moves);
        NSPoint preview = center(panel.subviews.lastObject);
        assert(NSEqualPoints(preview, target));
        target.y += 12;
        [a mouseDragged:mouse(NSEventTypeLeftMouseDragged, target)];
        assert(NSEqualPoints(center(panel.subviews.lastObject), target) && !moves);
        [a mouseUp:mouse(NSEventTypeLeftMouseUp, target)];
        [a mouseUp:mouse(NSEventTypeLeftMouseUp, target)];
        assert(moves == 1 && last == left && intoTray && panel.subviews.count == count);
        drag(b, start);
        assert(moves == 2 && last == right && !intoTray);
        drag(a, center(c));
        drag(a, NSMakePoint(-100, -100));
        drag(c, target);
        [a mouseDown:mouse(NSEventTypeLeftMouseDown, start)];
        [a mouseDragged:mouse(NSEventTypeLeftMouseDragged, target)];
        [a cancelOperation:nil];
        [a mouseUp:mouse(NSEventTypeLeftMouseUp, target)];
        assert(moves == 2 && panel.subviews.count == count);
        [a mouseDown:mouse(NSEventTypeLeftMouseDown, start)];
        [a mouseUp:mouse(NSEventTypeLeftMouseUp, start)];
        assert(moves == 3 && last == left && intoTray);
        [b keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
                       timestamp:0 windowNumber:0 context:nil characters:@" " charactersIgnoringModifiers:@" "
                       isARepeat:NO keyCode:49]];
        assert(moves == 4 && last == right && !intoTray);
        assert(!finished);
        for (NSView *view in panel.subviews)
            if ([view isKindOfClass:NSButton.class]) [(NSButton *)view performClick:nil];
        assert(finished == 1 && moves == 4);
        NSViewController *busy = tray_organizer(@[left], @[], @"移动中", nil, nil);
        assert(![(NSButton *)column(busy.view, NO).subviews.firstObject isEnabled]);
        NSViewController *empty = tray_organizer(@[left], @[], nil, move, nil);
        NSView *targetColumn = column(empty.view, YES);
        assert(targetColumn.subviews.count);
        drag((NSButton *)column(empty.view, NO).subviews.firstObject, center(targetColumn));
        assert(moves == 5 && last == left && intoTray);
        NSMutableArray *many = [NSMutableArray array];
        for (int i = 0; i < 50; i++) [many addObject:left];
        NSViewController *longList = tray_organizer(@[], many, nil, move, nil);
        NSView *list = column(longList.view, YES);
        assert(list.subviews.count == many.count && NSHeight(list.bounds) > NSHeight(list.visibleRect));
        NSButton *end = (NSButton *)list.subviews.lastObject;
        [end scrollRectToVisible:end.bounds];
        assert(NSIntersectsRect(end.frame, list.visibleRect));
        [end performClick:nil];
        assert(moves == 6 && last == left && !intoTray);
        assert([a accessibilityPerformPress]);
        assert(moves == 7 && last == left && intoTray);
        [c accessibilityPerformPress];
        assert(moves == 7);
        tray_organizer_busy(longList);
        assert(!end.enabled);
        NSViewController *next = tray_organizer(@[], many, nil, move, nil);
        tray_restore_scroll(next, longList);
        NSView *newList = column(next.view, YES);
        assert(NSIntersectsRect(newList.subviews.lastObject.frame, newList.visibleRect));
        puts("Organizer drag, click, keyboard, disabled rows, empty target and scrolling passed.");
    }
    return 0;
}

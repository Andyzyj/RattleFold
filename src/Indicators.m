#import "Indicators.h"

@interface RFUnreadDot : NSView
@end
@implementation RFUnreadDot
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)drawRect:(NSRect)dirtyRect {
    [NSColor.systemRedColor setFill];
    [[NSBezierPath bezierPathWithOvalInRect:self.bounds] fill];
}
@end

@interface RFIndicator : NSObject
@property NSStatusItem *status;
@property SlotInfo *item;
@property RFUnreadDot *dot;
@end
@implementation RFIndicator
@end

@implementation RFIndicators {
    NSMutableArray<RFIndicator *> *_icons;
    void (^_action)(SlotInfo *, BOOL);
    NSUInteger _next;
}

- (instancetype)initWithAction:(void (^)(SlotInfo *, BOOL))action {
    if ((self = [super init])) {
        _action = [action copy];
        _icons = [NSMutableArray array];
    }
    return self;
}

- (void)press:(NSButton *)sender {
    NSEvent *event = NSApp.currentEvent;
    if (event.modifierFlags & NSEventModifierFlagCommand) return;
    for (RFIndicator *icon in _icons.copy) {
        if (icon.status.button != sender || icon.item->owner.terminated) continue;
        _action(icon.item, event.type == NSEventTypeRightMouseUp || (event.modifierFlags & NSEventModifierFlagControl));
        return;
    }
}

- (void)remove:(RFIndicator *)icon {
    NSStatusItem *status = icon.status;
    NSString *position = [@"NSStatusItem Preferred Position " stringByAppendingString:status.autosaveName];
    status.button.target = nil;
    [NSStatusBar.systemStatusBar removeStatusItem:status];
    icon.status = nil;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:position];
    [_icons removeObject:icon];
}

- (void)clear {
    for (RFIndicator *icon in _icons.copy) [self remove:icon];
    _next = 0;
}

- (void)show:(NSArray<SlotInfo *> *)shortcuts active:(NSArray<SlotInfo *> *)active beside:(NSStatusItem *)handle {
    // A pinned item may also be unread. Keep the same button when either flag changes.
    NSMutableArray *items = [shortcuts mutableCopy];
    for (SlotInfo *item in active) if (!tray_match(items, item)) [items addObject:item];
    if (!items.count || !handle) { [self clear]; return; }
    NSMutableArray *added = [items mutableCopy];
    for (RFIndicator *icon in _icons.copy) {
        SlotInfo *match = tray_match(items, icon.item);
        if (!match) [self remove:icon];
        else { icon.item = match; [added removeObject:match]; }
    }
    // Both kinds of buttons sit next to the handle without reordering the original items.
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSInteger position = [defaults integerForKey:@"NSStatusItem Preferred Position RattleFold.Toggle"];
    for (SlotInfo *item in added) {
        if (!item->target || item->owner.terminated) continue;
        NSString *name = [NSString stringWithFormat:@"RattleFold.Activity.%lu", (unsigned long)_next++];
        NSString *key = [@"NSStatusItem Preferred Position " stringByAppendingString:name];
        if (position > 1) [defaults setInteger:position - 1 forKey:key];
        RFIndicator *icon = [RFIndicator new];
        icon.item = item;
        icon.status = [NSStatusBar.systemStatusBar statusItemWithLength:handle.length];
        icon.status.autosaveName = name;
        NSStatusBarButton *button = icon.status.button;
        NSImage *image = [item.displayImage copy] ?: [NSImage imageWithSystemSymbolName:@"app" accessibilityDescription:nil];
        CGFloat size = MAX(image.size.width, image.size.height);
        if (size > 0) {
            CGFloat scale = MIN(18 / size, image.template ? 1.0 : 2.0);
            image.size = NSMakeSize(round(image.size.width * scale), round(image.size.height * scale));
        }
        button.image = image;
        button.target = self;
        button.action = @selector(press:);
        [_icons addObject:icon];
        [button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseUp];
        RFUnreadDot *dot = [[RFUnreadDot alloc] initWithFrame:NSMakeRect(13, 0, 6, 6)];
        dot.frameOrigin = NSMakePoint(13, NSMidY(button.bounds) + (button.flipped ? -10 : 4));
        dot.autoresizingMask = NSViewMinYMargin | NSViewMaxYMargin;
        [dot setAccessibilityElement:NO];
        [button addSubview:dot];
        icon.dot = dot;
    }
    for (RFIndicator *icon in _icons) {
        BOOL pinned = tray_match(shortcuts, icon.item) != nil;
        BOOL unread = tray_match(active, icon.item) != nil;
        icon.dot.hidden = !unread;
        NSString *suffix = pinned ? (unread ? @" · 常显 · 新消息" : @" · 常显") : @" · 新消息";
        NSString *title = [icon.item.displayName stringByAppendingString:suffix];
        NSStatusBarButton *button = icon.status.button;
        [button setAccessibilityLabel:title];
        button.toolTip = [title stringByAppendingString:unread ? @"\n点按打开原菜单，右键收起提醒" : @"\n点按打开原菜单"];
    }
}

- (NSArray *)remaining:(NSArray *)items {
    NSMutableArray *result = [items mutableCopy];
    for (RFIndicator *icon in _icons) {
        NSWindow *window = icon.status.button.window;
        if (icon.status.visible && window.screen && NSContainsRect(window.screen.frame, window.frame))
            [result removeObject:icon.item];
    }
    return result;
}
@end

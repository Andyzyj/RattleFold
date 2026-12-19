#import "Items.h"

@interface TrayButton : NSButton
@property NSTrackingArea *hover;
@property BOOL inside;
@end

@implementation TrayButton
- (void)viewWillMoveToWindow:(NSWindow *)window {
    self.inside = NO;
    self.needsDisplay = YES;
    [super viewWillMoveToWindow:window];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hover) [self removeTrackingArea:self.hover];
    self.hover = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:self.hover];
}
- (void)mouseEntered:(NSEvent *)event { self.inside = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { self.inside = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirtyRect {
    if (self.inside) {
        [[NSColor.labelColor colorWithAlphaComponent:0.10] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 2, 2) xRadius:10 yRadius:10] fill];
    }
    [super drawRect:dirtyRect];
}
@end

@interface TrayDocument : NSView
@end
@implementation TrayDocument
- (BOOL)isFlipped { return YES; }
@end

static NSImage *artwork(SlotInfo *item, NSString **title, NSString **source) {
    NSRunningApplication *app = item->owner;
    *title = item.displayName;
    if ([item->bundle hasPrefix:@"com.apple."]) {
        *source = @"系统图标";
        return item.displayImage;
    }
    return tray_artwork(app, item->slotName, source);
}

NSViewController *tray_grid(NSArray<SlotInfo *> *items, int columns, id receiver, SEL action) {
    CGFloat side = 48, inset = 8;
    NSInteger rows = MAX(1, ((NSInteger)items.count + columns - 1) / columns);
    CGFloat width = columns * side + 2 * inset;
    CGFloat height = rows * side + 2 * inset;
    NSView *document = [[TrayDocument alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
    [items enumerateObjectsUsingBlock:^(SlotInfo *item, NSUInteger i, __unused BOOL *stop) {
        NSString *title, *source;
        NSImage *image = [artwork(item, &title, &source) copy];
        if (!image) image = [NSImage imageWithSystemSymbolName:@"questionmark.app" accessibilityDescription:title];
        if (image.size.width > 0 && image.size.height > 0) {
            CGFloat scale = MIN(32 / image.size.width, 23 / image.size.height);
            if (image.template) scale = MIN(scale, 1.12);
            image.size = NSMakeSize(round(image.size.width * scale), round(image.size.height * scale));
        }
        NSRect frame = NSMakeRect(inset + (i % columns) * side, inset + (i / columns) * side, side, side);
        TrayButton *button = [[TrayButton alloc] initWithFrame:frame];
        button.bordered = NO;
        button.imagePosition = NSImageOnly;
        button.image = image;
        if (image.template) button.contentTintColor = NSColor.labelColor;
        button.toolTip = [NSString stringWithFormat:@"%@\n%@", title,
                          item->target ? source : @"无法确认原图标，点按后请在菜单栏中选择"];
        [button setAccessibilityLabel:title];
        button.target = receiver;
        button.action = action;
        button.tag = i;
        [document addSubview:button];
    }];
    NSViewController *controller = [NSViewController new];
    CGFloat maxHeight = MAX(2 * side, NSScreen.mainScreen.visibleFrame.size.height - 72);
    if (height > maxHeight) {
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, width, maxHeight)];
        scroll.drawsBackground = NO;
        scroll.hasVerticalScroller = YES;
        scroll.scrollerStyle = NSScrollerStyleOverlay;
        scroll.documentView = document;
        controller.view = scroll;
    } else {
        controller.view = document;
    }
    return controller;
}

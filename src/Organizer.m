#import "Organizer.h"

static const CGFloat width = 500, gutter = 12, top = 66, rowHeight = 36;

@interface OrganizerCanvas : NSView
@property NSRect destination;
@end

@implementation OrganizerCanvas
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    if (NSIsEmptyRect(self.destination)) return;
    NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect:self.destination xRadius:10 yRadius:10];
    [[NSColor.controlAccentColor colorWithAlphaComponent:0.10] setFill];
    [outline fill];
    [NSColor.controlAccentColor setStroke];
    [outline stroke];
}
@end

static NSTextField *label(NSView *parent, NSRect frame, NSString *text, NSFont *font, NSColor *color) {
    NSTextField *field = [NSTextField labelWithString:text];
    field.frame = frame;
    field.font = font;
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    field.toolTip = text;
    [parent addSubview:field];
    return field;
}

static void icon(NSView *parent, NSRect frame, NSImage *image, NSColor *color) {
    NSImageView *view = [[NSImageView alloc] initWithFrame:frame];
    view.image = image;
    view.imageScaling = NSImageScaleProportionallyDown;
    view.contentTintColor = color;
    [view setAccessibilityElement:NO];
    [parent addSubview:view];
}

static NSImage *symbol(NSString *name) {
    return [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
}

@class OrganizerRow;
@interface OrganizerController : NSViewController
@property (copy) void (^move)(SlotInfo *, BOOL);
@property (copy) void (^done)(void);
@property NSTextField *status;
- (void)transfer:(OrganizerRow *)row;
@end

@interface OrganizerRow : NSButton
@property SlotInfo *item;
@property BOOL intoTray;
@property NSRect dropRect;
@property NSPoint start;
@property NSBox *preview;
@property (weak) OrganizerCanvas *canvas;
@property BOOL pressed, hovered;
@property NSTrackingArea *hover;
@end

@implementation OrganizerRow
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point] ? self : nil; }
- (BOOL)acceptsFirstResponder { return self.enabled; }
- (BOOL)accessibilityPerformPress {
    return self.enabled && !self.pressed && [self sendAction:self.action to:self.target];
}
- (BOOL)becomeFirstResponder {
    [self scrollRectToVisible:self.bounds];
    return [super becomeFirstResponder];
}
- (void)drawFocusRingMask {
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 2, 2) xRadius:7 yRadius:7] fill];
}
- (NSRect)focusRingMaskBounds { return self.bounds; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hover) [self removeTrackingArea:self.hover];
    if (!self.enabled) return;
    self.hover = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:self.hover];
}
- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirtyRect {
    if (!self.hovered && !self.pressed && !self.highlighted) return;
    BOOL highlight = self.pressed || self.highlighted;
    NSColor *color = highlight ? NSColor.controlAccentColor : NSColor.labelColor;
    [[color colorWithAlphaComponent:highlight ? 0.16 : 0.07] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0, 1) xRadius:7 yRadius:7] fill];
}
- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled) return;
    [self.window makeFirstResponder:self];
    self.start = event.locationInWindow;
    self.pressed = YES;
    self.needsDisplay = YES;
}
- (void)mouseDragged:(NSEvent *)event {
    if (!self.pressed) return;
    NSPoint p = event.locationInWindow;
    if (!self.preview) {
        if (hypot(p.x - self.start.x, p.y - self.start.y) < 3) return;
        NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, 46, 36)];
        box.boxType = NSBoxCustom;
        box.titlePosition = NSNoTitle;
        box.contentViewMargins = NSZeroSize;
        box.cornerRadius = 9;
        box.borderColor = NSColor.controlAccentColor;
        box.fillColor = NSColor.controlBackgroundColor;
        icon(box.contentView, NSMakeRect(5, 5, 34, 24), self.image, NSColor.labelColor);
        self.preview = box;
        self.alphaValue = 0.45;
        [self.canvas addSubview:box];
    }
    OrganizerCanvas *canvas = self.canvas;
    p = [canvas convertPoint:p fromView:nil];
    [self.preview setFrameOrigin:NSMakePoint(p.x - 23, p.y - 18)];
    BOOL inside = NSPointInRect(p, self.dropRect);
    if (inside != !NSIsEmptyRect(canvas.destination)) {
        canvas.destination = inside ? NSInsetRect(self.dropRect, 5, 0) : NSZeroRect;
        canvas.needsDisplay = YES;
    }
}
- (void)resetDrag {
    OrganizerCanvas *canvas = self.canvas;
    canvas.destination = NSZeroRect;
    canvas.needsDisplay = YES;
    [self.preview removeFromSuperview];
    self.preview = nil;
    self.pressed = NO;
    self.alphaValue = 1;
    self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)event {
    if (!self.pressed) return;
    NSPoint p = event.locationInWindow;
    BOOL commit = self.preview
        ? NSPointInRect([self.canvas convertPoint:p fromView:nil], self.dropRect)
        : NSPointInRect([self convertPoint:p fromView:nil], self.visibleRect);
    [self resetDrag];
    if (commit && self.enabled) [self sendAction:self.action to:self.target];
}
- (void)cancelOperation:(id)sender {
    if (self.pressed) [self resetDrag];
    else [super cancelOperation:sender];
}
- (void)keyDown:(NSEvent *)event {
    unichar arrow = self.intoTray ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey;
    NSString *characters = event.charactersIgnoringModifiers;
    unichar key = characters.length == 1 ? [characters characterAtIndex:0] : 0;
    if (key == ' ' || key == NSCarriageReturnCharacter || key == NSEnterCharacter || key == arrow) {
        if (self.enabled && !self.pressed && !event.isARepeat) [self sendAction:self.action to:self.target];
    } else [super keyDown:event];
}
@end

@implementation OrganizerController
- (void)transfer:(OrganizerRow *)row {
    if (row.enabled && self.move && row.item.canMove) self.move(row.item, row.intoTray);
}
- (void)finish:(id)sender { if (self.done) self.done(); }

- (void)addColumn:(NSArray<SlotInfo *> *)items inTray:(BOOL)inTray height:(CGFloat)height {
    CGFloat w = width / 2 - 2 * gutter;
    CGFloat x = gutter + (inTray ? width / 2 : 0);
    NSString *title = inTray ? @"收进托盘" : @"常显";
    icon(self.view, NSMakeRect(x + 8, top + 6, 19, 18),
         symbol(inTray ? @"tray" : @"menubar.rectangle"), NSColor.controlAccentColor);
    label(self.view, NSMakeRect(x + 33, top + 6, w - 80, 19), title,
          [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold], NSColor.labelColor);
    label(self.view, NSMakeRect(x + w - 48, top + 7, 36, 18), @(items.count).stringValue,
          [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],
          NSColor.secondaryLabelColor).alignment = NSTextAlignmentRight;

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(x, top + 32, w, height)];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    [scroll setAccessibilityLabel:title];
    [self.view addSubview:scroll];
    CGFloat contentWidth = scroll.contentSize.width;
    NSView *document = [[OrganizerCanvas alloc] initWithFrame:
        NSMakeRect(0, 0, contentWidth, MAX(height, rowHeight * items.count))];
    scroll.documentView = document;
    if (!items.count) {
        icon(document, NSMakeRect(0, height / 2 - 35, contentWidth, 24),
             symbol(inTray ? @"tray" : @"menubar.rectangle"), NSColor.tertiaryLabelColor);
        label(document, NSMakeRect(0, height / 2, contentWidth, 20), @"将图标拖到这里",
              [NSFont systemFontOfSize:12], NSColor.secondaryLabelColor).alignment = NSTextAlignmentCenter;
    }
    for (NSUInteger i = 0; i < items.count; i++) {
        SlotInfo *item = items[i];
        OrganizerRow *row = [[OrganizerRow alloc] initWithFrame:
            NSMakeRect(0, i * rowHeight, contentWidth, rowHeight)];
        row.item = item;
        row.canvas = (OrganizerCanvas *)self.view;
        row.intoTray = !inTray;
        row.dropRect = NSMakeRect(inTray ? 0 : width / 2 + 1, top, width / 2 - 1, height + 32);
        row.target = self;
        row.action = @selector(transfer:);
        row.bordered = NO;
        row.focusRingType = NSFocusRingTypeExterior;
        BOOL movable = item.canMove;
        row.enabled = movable && self.move != nil;
        row.title = item.displayName ?: @"菜单栏图标";
        row.image = item.displayImage ?: symbol(@"questionmark.app");
        NSString *action = !movable ? @"不可移动" : !self.move ? @"暂不可移动" :
            inTray ? @"移到左侧常显" : @"收进右侧托盘";
        row.toolTip = [NSString stringWithFormat:@"%@ · %@", row.title, action];
        [row setAccessibilityLabel:row.toolTip];
        [row setAccessibilityChildren:@[]];
        icon(row, NSMakeRect(5, 6, 34, 24), row.image, NSColor.labelColor);
        label(row, NSMakeRect(45, 9, contentWidth - 80, 18), row.title, [NSFont systemFontOfSize:13],
              row.enabled ? NSColor.labelColor : NSColor.secondaryLabelColor).accessibilityElement = NO;
        icon(row, NSMakeRect(contentWidth - 27, 10, 16, 16),
             symbol(!movable ? @"lock.fill" : inTray ? @"arrow.left" : @"arrow.right"),
             row.enabled ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor);
        [document addSubview:row];
    }
    [scroll setAccessibilityChildren:document.subviews];
}
@end

NSViewController *tray_organizer(NSArray<SlotInfo *> *visible, NSArray<SlotInfo *> *hidden,
                                 NSString *notice, void (^move)(SlotInfo *, BOOL), void (^done)(void)) {
    CGFloat height = rowHeight * MIN(7, MAX(3, MAX(visible.count, hidden.count)));
    CGFloat footer = top + 32 + height + 12;
    OrganizerController *controller = [OrganizerController new];
    controller.move = move;
    controller.done = done;
    NSView *view = [[OrganizerCanvas alloc] initWithFrame:NSMakeRect(0, 0, width, footer + 54)];
    controller.view = view;
    label(view, NSMakeRect(20, 13, width - 40, 24), @"整理菜单栏",
          [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold], NSColor.labelColor);
    label(view, NSMakeRect(20, 40, width - 40, 19), @"拖过竖线或点按图标换边。常显在左，托盘在右。",
          [NSFont systemFontOfSize:12], NSColor.secondaryLabelColor);
    NSBox *divider = [[NSBox alloc] initWithFrame:NSMakeRect(width / 2 - 1, top, 2, height + 32)];
    divider.boxType = NSBoxSeparator;
    [view addSubview:divider];
    [controller addColumn:visible inTray:NO height:height];
    [controller addColumn:hidden inTray:YES height:height];
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(18, footer, width - 36, 2)];
    line.boxType = NSBoxSeparator;
    [view addSubview:line];
    NSTextField *status = label(view, NSMakeRect(20, footer + 10, width - 130, 36),
        notice.length ? notice : @"带锁的图标无法移动。", [NSFont systemFontOfSize:12],
        notice.length ? NSColor.labelColor : NSColor.secondaryLabelColor);
    controller.status = status;
    status.usesSingleLineMode = NO;
    status.maximumNumberOfLines = 2;
    CGFloat statusHeight = MIN(36, ceil([status.cell cellSizeForBounds:status.bounds].height));
    status.frame = NSMakeRect(20, footer + 27 - floor(statusHeight / 2), width - 130, statusHeight);
    NSButton *finish = [NSButton buttonWithTitle:@"完成" target:controller action:@selector(finish:)];
    finish.frame = NSMakeRect(width - 96, footer + 10, 82, 33);
    finish.enabled = done != nil;
    [view addSubview:finish];
    return controller;
}

void tray_organizer_busy(NSViewController *controller) {
    if (![controller isKindOfClass:OrganizerController.class]) return;
    OrganizerController *editor = (id)controller;
    editor.status.stringValue = @"正在移动，请稍候…";
    editor.status.textColor = NSColor.secondaryLabelColor;
    for (NSView *view in editor.view.subviews) {
        if ([view isKindOfClass:NSButton.class]) [(NSButton *)view setEnabled:NO];
        if (![view isKindOfClass:NSScrollView.class]) continue;
        NSView *document = [(NSScrollView *)view documentView];
        for (NSView *row in document.subviews)
            if ([row isKindOfClass:OrganizerRow.class]) [(OrganizerRow *)row setEnabled:NO];
    }
}

void tray_restore_scroll(NSViewController *controller, NSViewController *previous) {
    if (![previous isKindOfClass:OrganizerController.class]) return;
    for (NSView *child in controller.view.subviews) {
        if (![child isKindOfClass:NSScrollView.class]) continue;
        NSScrollView *scroll = (id)child;
        for (NSView *old in previous.view.subviews) {
            if (![old isKindOfClass:NSScrollView.class] || NSMinX(child.frame) != NSMinX(old.frame)) continue;
            NSPoint p = [(NSScrollView *)old documentVisibleRect].origin;
            [scroll.documentView scrollPoint:p];
        }
    }
}

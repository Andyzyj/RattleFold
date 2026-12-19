#pragma once
#import <AppKit/AppKit.h>
#import "Tray.h"

@interface SlotInfo : NSObject {
@public
    enum Slot kind;
    int center, left, right;
    NSNumber *number;
    NSString *bundle, *slotName;
    NSRunningApplication *owner;
    id target;
}
- (BOOL)press;
@end

BOOL tray_pinned(NSString *bundle);
BOOL tray_pin_hidden(NSStatusItem *edge);
NSArray<SlotInfo *> *tray_entries(void);
NSArray<SlotInfo *> *tray_hidden_items(NSStatusItem *edge);
NSImage *tray_artwork(NSRunningApplication *app, NSString *slotName, NSString **source);
NSViewController *tray_grid(NSArray<SlotInfo *> *items, int columns, id receiver, SEL action);

#pragma once
#import <AppKit/AppKit.h>
#import "Tray.h"

@interface SlotInfo : NSObject {
@public
    enum Slot kind;
    int center, left, right;
    NSNumber *number, *displayID;
    NSString *bundle, *slotName, *identifier;
    NSUInteger ordinal, siblings;
    NSRunningApplication *owner;
    id target;
}
- (BOOL)press;
- (NSString *)preferenceKey;
- (BOOL)allowedInTray;
- (void)setAllowedInTray:(BOOL)allowed;
@end

@interface SlotInfo (Presentation)
- (NSString *)displayName;
- (NSImage *)displayImage;
- (BOOL)canMove;
@end

void tray_will_move(SlotInfo *item, BOOL intoTray);
void tray_did_move(SlotInfo *item, BOOL intoTray);
BOOL tray_revealed(NSScreen *screen);
BOOL tray_has_menu_anchor(SlotInfo *item, NSStatusItem *handle);
typedef struct {
    NSRect cell, visibleFrame;
    BOOL preferLeft;
} TrayMenuAnchor;
@interface TrayButton : NSButton
@property (readonly) BOOL contextClick;
@end
TrayMenuAnchor tray_button_anchor(NSButton *button);
NSPoint tray_menu_top_left(TrayMenuAnchor anchor, NSSize size);
NSMenu *tray_item_menu(SlotInfo *item);
BOOL tray_press_from_grid(SlotInfo *item, TrayMenuAnchor anchor, BOOL contextClick);
void tray_cancel_popup_placement(void);
BOOL tray_pinned(NSString *bundle);
enum Slot tray_classify(NSString *bundle, NSString *identifier, NSString *name);
BOOL tray_fixed(NSString *bundle, NSString *identifier);
NSArray<SlotInfo *> *tray_entries(void);
typedef void (^TraySnapshot)(NSArray<SlotInfo *> *visible, NSArray<SlotInfo *> *hidden);
NSSet<NSString *> *tray_status_sources(void);
BOOL tray_frames_ready(CGRect edge, CGRect handle, BOOL folded);
void tray_check_pins(NSStatusItem *edge, void (^completion)(BOOL blocked));
void tray_snapshot(NSStatusItem *edge, BOOL organizing, TraySnapshot completion);
SlotInfo *tray_match(NSArray<SlotInfo *> *rows, SlotInfo *item);
NSImage *tray_artwork(NSRunningApplication *app, NSString *slotName, NSString **source);
NSViewController *tray_grid(NSArray<SlotInfo *> *items, int columns, id receiver, SEL action);

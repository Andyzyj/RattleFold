#pragma once
#import "Items.h"

NSViewController *tray_organizer(NSArray<SlotInfo *> *visible, NSArray<SlotInfo *> *hidden,
                                 NSString *notice, void (^move)(SlotInfo *item, BOOL intoTray),
                                 void (^done)(void));

void tray_organizer_busy(NSViewController *controller);
void tray_restore_scroll(NSViewController *controller, NSViewController *previous);

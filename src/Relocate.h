#pragma once
#import "Items.h"

// A read-only neighbor can change sides if our own button changes places with
// it. Refuse the change unless every display keeps the same native item order.
@interface RFBoundaryMove : NSObject
@property (readonly) NSInteger shift;
- (BOOL)matches:(NSStatusItem *)handle;
- (BOOL)matchesOriginal:(NSStatusItem *)handle;
@end

typedef void (^RFMoveResult)(NSString *error, RFBoundaryMove *boundary);
void tray_relocate(SlotInfo *item, NSStatusItem *handle, BOOL intoTray, RFMoveResult completion);
BOOL tray_move_aligned(NSStatusItem *handle);
void tray_cancel_move(void);
void tray_finish_move(void);

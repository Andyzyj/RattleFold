#pragma once
#import "Items.h"

@interface RFIndicators : NSObject
- (instancetype)initWithAction:(void (^)(SlotInfo *item, BOOL dismiss))action;
- (void)show:(NSArray<SlotInfo *> *)items active:(NSArray<SlotInfo *> *)active beside:(NSStatusItem *)handle;
- (NSArray<SlotInfo *> *)remaining:(NSArray<SlotInfo *> *)items;
- (void)clear;
@end

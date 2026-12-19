#pragma once
#import "Items.h"

@interface RFShortcuts : NSObject
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (void)observeItems:(NSArray<SlotInfo *> *)items;
- (BOOL)isPersistent:(SlotInfo *)item;
- (BOOL)contains:(SlotInfo *)item;
- (BOOL)setVisible:(BOOL)visible forItem:(SlotInfo *)item;
@end

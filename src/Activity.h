#pragma once
#import "Items.h"

// One record per application, independent of the number of menu extras it owns.
@interface RFUnread : NSObject
- (void)sample:(NSString *)badge menu:(NSString *)menu banner:(BOOL)banner at:(NSTimeInterval)now;
- (BOOL)activeAt:(NSTimeInterval)now seconds:(NSInteger)seconds;
- (NSTimeInterval)expiryForSeconds:(NSInteger)seconds;
- (void)dismiss;
@end

NSString *tray_activity_bundle(SlotInfo *item);
@interface RFActivity : NSObject
- (instancetype)initWithChange:(void (^)(NSArray<SlotInfo *> *active))change;
- (void)watch:(NSArray<SlotInfo *> *)items;
- (void)settingsChanged;
- (void)dismiss:(SlotInfo *)item;
- (void)stop;
@end

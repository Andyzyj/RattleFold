#import "Activity.h"

static BOOL increased(NSString *old, NSString *badge) {
    // An unavailable sample is not a zero and the first sample is a baseline.
    return badge.length && old &&
        (!old.length || badge.longLongValue > old.longLongValue ||
         (badge.longLongValue == old.longLongValue && [badge hasSuffix:@"+"] && ![old hasSuffix:@"+"]));
}

@implementation RFUnread {
    NSString *_dock, *_menu;
    NSTimeInterval _arrival;
    BOOL _showing;
}

- (void)sample:(NSString *)badge menu:(NSString *)menu banner:(BOOL)banner at:(NSTimeInterval)now {
    BOOL hadBadge = _dock.length || _menu.length;
    BOOL arrived = banner || increased(_dock, badge) || increased(_menu, menu);
    if (badge) _dock = [badge copy];
    if (menu) _menu = [menu copy];
    if (arrived) {
        _arrival = now;
        _showing = YES;
    } else if (hadBadge && !_dock.length && !_menu.length) {
        _showing = NO;
    }
}

- (BOOL)activeAt:(NSTimeInterval)now seconds:(NSInteger)seconds {
    if (seconds > 0 && now >= _arrival + seconds) _showing = NO;
    return _showing;
}

- (NSTimeInterval)expiryForSeconds:(NSInteger)seconds {
    return _showing && seconds > 0 ? _arrival + seconds : 0;
}

- (void)dismiss { _showing = NO; }
@end

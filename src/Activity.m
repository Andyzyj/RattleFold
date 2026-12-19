#import "Activity.h"
#import "ActivitySignals.h"
#import "AlertSettings.h"
#import "DockBadges.h"
#import <ApplicationServices/ApplicationServices.h>

NSString *tray_activity_bundle(SlotInfo *item) {
    NSURL *url = item->owner.bundleURL;
    NSString *bundle = item->bundle;
    // An embedded helper can own the menu extra while its containing app owns the badge.
    for (NSURL *parent = url.URLByDeletingLastPathComponent; parent.path.length > 1;
         parent = parent.URLByDeletingLastPathComponent) {
        if (![parent.pathExtension.lowercaseString isEqual:@"app"]) continue;
        NSString *outer = [NSBundle bundleWithURL:parent].bundleIdentifier;
        if (outer.length) bundle = outer;
    }
    return bundle;
}

@implementation RFActivity {
    void (^_change)(NSArray *);
    NSMutableDictionary<NSString *, RFUnread *> *_states;
    NSDictionary<NSString *, SlotInfo *> *_targets;
    NSDictionary<NSString *, NSString *> *_names;
    NSDictionary *_banners;
    NSArray *_order, *_last;
    NSTimer *_timer, *_expiry;
    BOOL _sampling;
    NSUInteger _generation;
}

- (instancetype)initWithChange:(void (^)(NSArray<SlotInfo *> *))change {
    if ((self = [super init])) {
        _change = [change copy];
        _states = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)publish {
    NSMutableArray *active = [NSMutableArray array];
    NSInteger duration = tray_alert_seconds();
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
    NSTimeInterval next = 0;
    for (NSString *key in _order) {
        SlotInfo *target = _targets[key];
        if (target->owner.terminated || ![_states[key] activeAt:now seconds:duration]) continue;
        [active addObject:target];
        NSTimeInterval expiry = [_states[key] expiryForSeconds:duration];
        if (expiry && (!next || expiry < next)) next = expiry;
    }
    if (next != _expiry.fireDate.timeIntervalSinceReferenceDate) {
        [_expiry invalidate];
        _expiry = nil;
        if (next > now && next - now < 86400) {
            __weak RFActivity *weakSelf = self;
            _expiry = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceReferenceDate:next]
                interval:0 repeats:NO block:^(__unused NSTimer *timer) { [weakSelf publish]; }];
            [NSRunLoop.mainRunLoop addTimer:_expiry forMode:NSRunLoopCommonModes];
        }
    }
    if ([_last isEqualToArray:active]) return;
    _last = [active copy];
    _change(_last);
}

- (void)poll {
    if (!_targets.count || !tray_alerts_enabled() || !AXIsProcessTrusted()) {
        [self stop];
        return;
    }
    [self publish];
    if (_sampling) return;
    _sampling = YES;
    NSUInteger version = _generation;
    NSDictionary *targets = _targets, *names = _names;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            NSDictionary *badges = tray_dock_badges([NSSet setWithArray:targets.allKeys]);
            NSMutableDictionary *extras = [NSMutableDictionary dictionary];
            for (NSString *key in targets) {
                SlotInfo *item = targets[key];
                if (!item->owner.terminated) extras[key] = item->target;
            }
            NSDictionary *menu = tray_menu_badges(extras);
            NSDictionary *banners = tray_banner_sources(names);
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_sampling = NO;
                if (self->_generation != version || !tray_alerts_enabled()) return;
                NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
                NSMutableSet *arrived = [NSMutableSet set];
                if (self->_banners) {
                    for (id window in banners) {
                        if (![banners[window] isEqual:self->_banners[window]]) [arrived addObject:banners[window]];
                    }
                }
                if (banners) self->_banners = banners;
                for (NSString *key in targets) {
                    [self->_states[key] sample:badges[key] menu:menu[key] banner:[arrived containsObject:key] at:now];
                }
                [self publish];
            });
        }
    });
}

- (void)watch:(NSArray<SlotInfo *> *)items {
    [_timer invalidate];
    _timer = nil;
    _generation++;
    NSMutableDictionary *targets = [NSMutableDictionary dictionary], *names = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    NSMutableSet *ambiguous = [NSMutableSet set];
    for (SlotInfo *item in items) {
        if (!item->target || !item->owner || item->owner.terminated) continue;
        if (item->kind != Application && !(item->kind == Pinned && item.allowedInTray)) continue;
        NSString *key = tray_activity_bundle(item);
        if (!key.length || targets[key]) continue;
        if (!_states[key]) _states[key] = [RFUnread new];
        [order addObject:key];
        targets[key] = item;
        names[key] = key;
        NSRunningApplication *app = [NSRunningApplication runningApplicationsWithBundleIdentifier:key].firstObject;
        NSString *name = (app ?: item->owner).localizedName;
        if (name.length && names[name] && ![names[name] isEqual:key]) [ambiguous addObject:name];
        else if (name.length) names[name] = key;
    }
    [names removeObjectsForKeys:ambiguous.allObjects];
    if (items) {
        for (NSString *key in _states.allKeys) if (!targets[key]) [_states removeObjectForKey:key];
    }
    _order = [order copy];
    _targets = [targets copy];
    _names = [names copy];
    [self settingsChanged];
}

- (void)settingsChanged {
    if (!tray_alerts_enabled() || !AXIsProcessTrusted()) { [self stop]; return; }
    if (!_targets.count) { [self publish]; return; }
    if (!_timer) {
        __weak RFActivity *weakSelf = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.65 repeats:YES block:^(__unused NSTimer *timer) {
            [weakSelf poll];
        }];
        _timer.tolerance = 0.04;
    }
    for (NSString *key in _order) if (!_states[key]) _states[key] = [RFUnread new];
    [self poll];
}

- (void)dismiss:(SlotInfo *)item {
    [_states[tray_activity_bundle(item)] dismiss];
    [self publish];
}

- (void)stop {
    [_timer invalidate];
    _timer = nil;
    _generation++;
    _banners = nil;
    [_states removeAllObjects];
    [self publish];
}
@end

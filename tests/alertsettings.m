#import "AlertSettings.h"
#import <assert.h>
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *const show = @"RattleFold.ShowActivity";
static NSString *const duration = @"RattleFold.ActivitySeconds";

// Keep writes in the process's registration domain, even when exercising menu actions.
@interface MemoryDefaults : NSUserDefaults
@end

@implementation MemoryDefaults
- (void)setObject:(id)value forKey:(NSString *)key { [self registerDefaults:@{ key: value }]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
- (void)setInteger:(NSInteger)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
@end

static void selectItem(NSMenuItem *item) {
    assert(item.enabled && item.target && [item.target respondsToSelector:item.action]);
    ((void (*)(id, SEL, NSMenuItem *))objc_msgSend)(item.target, item.action, item);
}

static NSMenu *settings(BOOL enabled, NSString *checked, void (^changed)(void)) {
    NSMenu *menu = [NSMenu new];
    @autoreleasepool {
        tray_add_alert_settings(menu, changed);
    }
    NSMenuItem *toggle = [menu itemWithTitle:@"新消息时临时常显"];
    assert(toggle && toggle.state == (enabled ? NSControlStateValueOn : NSControlStateValueOff));
    NSMenu *choices = [menu itemWithTitle:@"常显时长"].submenu;
    assert([choices itemWithTitle:checked]);
    for (NSMenuItem *item in choices.itemArray)
        assert((item.state == NSControlStateValueOn) == [item.title isEqual:checked]);
    return menu;
}

int main(void) {
    @autoreleasepool {
        MemoryDefaults *defaults = [[MemoryDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
        assert(defaults.class == MemoryDefaults.class);
        method_setImplementation(class_getClassMethod(NSUserDefaults.class, @selector(standardUserDefaults)),
                                 imp_implementationWithBlock(^id(__unused id cls) { return defaults; }));
        assert(NSUserDefaults.standardUserDefaults == defaults && !NSApp);
        assert(!tray_alerts_enabled() && tray_alert_seconds() == 0);
        [defaults registerDefaults:@{show: @YES, duration: @10}];
        assert(tray_alerts_enabled() && tray_alert_seconds() == 10);
        for (id bad in @[@"yes", @1, @2, @-1, @[], @{}]) {
            [defaults setObject:bad forKey:show];
            assert(!tray_alerts_enabled());
        }
        for (id bad in @[@"30", @YES, @9, @-30, @30.0, @30.5, @[], @{}]) {
            [defaults setObject:bad forKey:duration];
            assert(tray_alert_seconds() == 0);
        }
        [defaults registerDefaults:@{show: @NO, duration: @0}];
        __block int changes = 0;
        NSMenu *menu = settings(NO, @"直到未读清除", ^{ changes++; });
        NSMenu *choices = [menu itemWithTitle:@"常显时长"].submenu;
        selectItem([choices itemWithTitle:@"30 秒"]);
        assert(changes == 1 && !tray_alerts_enabled() && tray_alert_seconds() == 30);
        selectItem([choices itemWithTitle:@"30 秒"]);
        assert(changes == 1);
        selectItem([menu itemWithTitle:@"新消息时临时常显"]);
        assert(changes == 2 && tray_alerts_enabled() && tray_alert_seconds() == 30);
        menu = settings(YES, @"30 秒", ^{ changes++; });
        choices = [menu itemWithTitle:@"常显时长"].submenu;
        selectItem([choices itemWithTitle:@"1 分钟"]);
        assert(changes == 3 && tray_alert_seconds() == 60);
        settings(YES, @"1 分钟", nil);
        selectItem([choices itemWithTitle:@"直到未读清除"]);
        assert(changes == 4 && tray_alert_seconds() == 0);

        NSMenuItem *custom = [choices itemWithTitle:@"自定义…"];
        Method prompt = class_getClassMethod(custom.target, NSSelectorFromString(@"promptForSeconds:retry:"));
        assert(prompt);
        NSArray *invalid = @[
            @[@"", @"", @""], @[@"0", @"0", @"0"], @[@"", @"", @"9"],
            @[@"-11", @"", @"30"], @[@"", @"12.5", @""], @[@"", @"1", @"30秒"],
            @[@"", @"", @"9223372036854775808"], @[@"2562047788015215", @"30", @"8"],
            @[@"2562047788015216", @"", @""], @[@"", @"9223372036854775807", @""]
        ];
        __block NSArray *initial = @[@"0", @"0", @"30"];
        NSMutableArray *replies = invalid.mutableCopy;
        __block NSUInteger retries = 0;
        NSArray *(^answer)(id, NSArray *, BOOL) = ^NSArray *(__unused id cls, NSArray *parts, BOOL retry) {
            if (retry) {
                assert([parts isEqual:invalid[retries]]);
                retries++;
            } else {
                assert([parts isEqual:initial]);
            }
            NSArray *next = replies.firstObject;
            if (next) [replies removeObjectAtIndex:0];
            return next;
        };
        method_setImplementation(prompt, imp_implementationWithBlock(answer));
        selectItem(custom);
        assert(retries == invalid.count && changes == 4 && tray_alert_seconds() == 0);
        [replies addObject:@[@"", @" ", @" 10 "]];
        selectItem(custom);
        assert(changes == 5 && tray_alert_seconds() == 10);
        settings(YES, @"自定义（10 秒）…", nil);
        initial = @[@"0", @"0", @"10"];
        [replies addObject:@[@"25", @"2", @"3"]];
        selectItem(custom);
        assert(changes == 6 && tray_alert_seconds() == 90123);
        settings(YES, @"自定义（25 小时 2 分钟 3 秒）…", nil);
        initial = @[@"25", @"2", @"3"];
        [replies addObject:@[@"", @"61", @"90"]];
        selectItem(custom);
        assert(changes == 7 && tray_alert_seconds() == 3750);
        settings(YES, @"自定义（1 小时 2 分钟 30 秒）…", nil);
        initial = @[@"1", @"2", @"30"];
        [replies addObject:@[@"", @"60", @""]];
        selectItem(custom);
        assert(changes == 8 && tray_alert_seconds() == 3600);
        settings(YES, @"自定义（1 小时）…", nil);
        initial = @[@"1", @"0", @"0"];
        [replies addObject:@[@"2562047788015215", @"30", @"7"]];
        selectItem(custom);
        assert(changes == 9 && tray_alert_seconds() == NSIntegerMax);
        initial = @[@"2562047788015215", @"30", @"7"];
        selectItem(custom);
        assert(changes == 9 && tray_alert_seconds() == NSIntegerMax);
        selectItem([menu itemWithTitle:@"新消息时临时常显"]);
        assert(changes == 10 && !tray_alerts_enabled() && tray_alert_seconds() == NSIntegerMax);
        assert(!NSApp);
        puts("Alert settings, menu actions, custom durations and cancellation passed in memory.");
    }
}

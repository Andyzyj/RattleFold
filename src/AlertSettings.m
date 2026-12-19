#import "AlertSettings.h"

static NSString *const enabledKey = @"RattleFold.ShowActivity";
static NSString *const secondsKey = @"RattleFold.ActivitySeconds";
static const NSInteger customDuration = -1;
static const NSInteger minimumSeconds = 10;
static NSString *const units[] = {@"小时", @"分钟", @"秒"};

BOOL tray_alerts_enabled(void) {
    return [NSUserDefaults.standardUserDefaults objectForKey:enabledKey] == (__bridge id)kCFBooleanTrue;
}

NSInteger tray_alert_seconds(void) {
    NSNumber *number = [NSUserDefaults.standardUserDefaults objectForKey:secondsKey];
    if (![number isKindOfClass:NSNumber.class] || number.integerValue < minimumSeconds) return 0;
    return CFNumberIsFloatType((__bridge CFNumberRef)number) ? 0 : number.integerValue;
}

static NSArray<NSString *> *durationParts(NSInteger seconds) {
    return @[@(seconds / 3600).stringValue, @(seconds / 60 % 60).stringValue, @(seconds % 60).stringValue];
}

static NSString *durationLabel(NSInteger seconds) {
    NSArray<NSString *> *parts = durationParts(seconds);
    NSMutableArray *labels = [NSMutableArray new];
    for (NSUInteger i = 0; i < parts.count; i++) {
        if (![parts[i] isEqual:@"0"])
            [labels addObject:[NSString stringWithFormat:@"%@ %@", parts[i], units[i]]];
    }
    return [labels componentsJoinedByString:@" "];
}

static NSInteger parseSeconds(NSArray<NSString *> *parts) {
    NSInteger total = 0;
    for (NSString *input in parts) {
        NSString *text = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSInteger value = 0;
        for (NSUInteger i = 0; i < text.length; i++) {
            NSInteger digit = [text characterAtIndex:i] - '0';
            if (digit < 0 || digit > 9 || value > (NSIntegerMax - digit) / 10) return 0;
            value = value * 10 + digit;
        }
        if (total > (NSIntegerMax - value) / 60) return 0;
        total = total * 60 + value;
    }
    return total >= minimumSeconds ? total : 0;
}

static void notifyChange(NSMenuItem *item) {
    void (^changed)(void) = item.representedObject;
    if (changed) changed();
}

@interface TrayAlertSettings : NSObject
@end

@implementation TrayAlertSettings
+ (void)toggle:(NSMenuItem *)item {
    [NSUserDefaults.standardUserDefaults setBool:!tray_alerts_enabled() forKey:enabledKey];
    notifyChange(item);
}

+ (NSArray<NSString *> *)promptForSeconds:(NSArray<NSString *> *)parts retry:(BOOL)retry {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"自定义常显时长";
    alert.informativeText = retry ? @"请填写非负整数，总时长至少 10 秒。" : @"总时长至少 10 秒，留空按 0 计算。";
    NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 256, 24)];
    NSArray *suffixes = @[@"时", @"分", @"秒"];
    NSTextField *fields[3];
    for (NSUInteger i = 0; i < 3; i++) {
        NSTextField *field = [NSTextField textFieldWithString:parts[i]];
        field.frame = NSMakeRect(i * 88, 0, 58, 24);
        field.alignment = NSTextAlignmentRight;
        [field setAccessibilityLabel:units[i]];
        [row addSubview:field];
        fields[i] = field;
        NSTextField *label = [NSTextField labelWithString:suffixes[i]];
        label.frame = NSMakeRect(i * 88 + 62, 3, 18, 18);
        [row addSubview:label];
    }
    alert.accessoryView = row;
    [alert addButtonWithTitle:@"确定"];
    [alert addButtonWithTitle:@"取消"].keyEquivalent = @"\033";
    alert.window.initialFirstResponder = fields[0];
    fields[0].nextKeyView = fields[1];
    fields[1].nextKeyView = fields[2];
    if ([alert runModal] != NSAlertFirstButtonReturn) return nil;
    [alert.window makeFirstResponder:nil];
    return @[fields[0].stringValue, fields[1].stringValue, fields[2].stringValue];
}

+ (void)chooseDuration:(NSMenuItem *)item {
    NSInteger current = tray_alert_seconds(), seconds = item.tag;
    if (seconds == customDuration) {
        BOOL active = NSApp.active, retry = NO;
        [NSApp activate];
        NSArray<NSString *> *parts = durationParts(current ?: 30);
        do {
            parts = [self promptForSeconds:parts retry:retry];
            seconds = parseSeconds(parts);
            retry = YES;
        } while (parts && !seconds);
        if (!active && NSApp.active) [NSApp deactivate];
        if (!parts) return;
    }
    if (seconds == current) return;
    [NSUserDefaults.standardUserDefaults setInteger:seconds forKey:secondsKey];
    notifyChange(item);
}
@end

void tray_add_alert_settings(NSMenu *menu, void (^changed)(void)) {
    NSMenuItem *toggle = [menu addItemWithTitle:@"新消息时临时常显" action:@selector(toggle:) keyEquivalent:@""];
    toggle.target = TrayAlertSettings.class;
    toggle.representedObject = [changed copy];
    toggle.state = tray_alerts_enabled() ? NSControlStateValueOn : NSControlStateValueOff;

    NSMenu *choices = [NSMenu new];
    [menu addItemWithTitle:@"常显时长" action:NULL keyEquivalent:@""].submenu = choices;
    void (^add)(NSString *, NSInteger) = ^(NSString *title, NSInteger seconds) {
        NSMenuItem *item = [choices addItemWithTitle:title action:@selector(chooseDuration:) keyEquivalent:@""];
        item.target = TrayAlertSettings.class;
        item.representedObject = toggle.representedObject;
        item.tag = seconds;
    };
    add(@"直到未读清除", 0);
    add(@"30 秒", 30);
    add(@"1 分钟", 60);
    add(@"自定义…", customDuration);
    NSInteger seconds = tray_alert_seconds();
    NSMenuItem *selected = [choices itemWithTag:seconds];
    if (!selected) {
        selected = [choices itemWithTag:customDuration];
        selected.title = [NSString stringWithFormat:@"自定义（%@）…", durationLabel(seconds)];
    }
    selected.state = NSControlStateValueOn;
}

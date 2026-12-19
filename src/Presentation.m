#import "Items.h"

static NSArray *systemInfo(SlotInfo *item) {
    if ([item->bundle isEqual:@"com.apple.TextInputMenuAgent"]) return @[@"输入法", @"keyboard"];
    static NSDictionary *modules;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        modules = @{
            @"wifi": @[@"Wi-Fi", @"wifi"], @"battery": @[@"电池", @"battery.100"],
            @"clock": @[@"时钟", @"clock"], @"controlcenter": @[@"控制中心", @"switch.2"],
            @"now-playing": @[@"播放中", @"play.circle"], @"audiovideo": @[@"音视频使用指示器", @"mic"],
            @"sound": @[@"声音", @"speaker.wave.2"], @"airdrop": @[@"隔空投送", @"airplayaudio"],
            @"bluetooth": @[@"蓝牙", @"antenna.radiowaves.left.and.right"],
            @"focusmode": @[@"专注模式", @"moon"], @"spotlight": @[@"聚焦", @"magnifyingglass"],
            @"display": @[@"显示器", @"display"], @"timemachine": @[@"时间机器", @"clock.arrow.circlepath"]
        };
    });
    return modules[item->identifier.pathExtension.lowercaseString ?: @""];
}

@implementation SlotInfo (Presentation)
- (BOOL)canMove {
    return target && owner && !owner.terminated && (kind == Application || kind == System || kind == Pinned) &&
           !tray_fixed(bundle, identifier) && bundle.length;
}
- (NSString *)displayName {
    NSString *name = owner.localizedName ?: bundle ?: @"在菜单栏中查看";
    if ([bundle hasPrefix:@"com.apple."]) {
        NSString *title = systemInfo(self).firstObject;
        if (title) return title;
        if (identifier.length) return identifier.pathExtension.length ? identifier.pathExtension : identifier;
    }
    NSString *suffix = bundle.length && [slotName hasPrefix:[bundle stringByAppendingString:@"."]]
        ? [slotName substringFromIndex:bundle.length + 1] : nil;
    if (suffix.length) {
        NSDictionary *titles = @{@"network": @"网络", @"temperature": @"温度", @"cpu": @"CPU", @"gpu": @"GPU"};
        return [NSString stringWithFormat:@"%@ · %@", name, titles[suffix.lowercaseString] ?: suffix];
    }
    if (siblings > 1 && ordinal) return [NSString stringWithFormat:@"%@ · %lu", name, (unsigned long)ordinal];
    return name;
}
- (NSImage *)displayImage {
    NSString *symbol = systemInfo(self).lastObject;
    if (symbol) return [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:self.displayName];
    return tray_artwork(owner, slotName, NULL);
}
@end

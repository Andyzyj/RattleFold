#import "ActivitySignals.h"
#import "DockBadges.h"
#import <ApplicationServices/ApplicationServices.h>

static id readSignal(id element, CFStringRef key, BOOL *stalled) {
    AXUIElementRef e = (__bridge AXUIElementRef)element;
    if (*stalled || !e || AXUIElementSetMessagingTimeout(e, 0.055)) return nil;
    CFTypeRef value = NULL;
    AXError error = AXUIElementCopyAttributeValue(e, key, &value);
    if (error == kAXErrorCannotComplete || error == kAXErrorAPIDisabled) *stalled = YES;
    if (CFEqual(key, CFSTR("AXStatusLabel")) && error == kAXErrorNoValue) return @"";
    return error ? nil : CFBridgingRelease(value);
}

NSDictionary *tray_menu_badges(NSDictionary<NSString *, id> *targets) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *bundle in targets) {
        BOOL stalled = NO;
        NSString *badge = tray_badge_text(readSignal(targets[bundle], CFSTR("AXStatusLabel"), &stalled));
        if (badge) result[bundle] = badge;
    }
    return result;
}

// Only named source fields inside a recognised banner are eligible. A title
// on an arbitrary image may belong to an attachment or a contact photo.
static void findSource(id element, NSDictionary *names, NSMutableSet *matches,
                       BOOL *stalled, int depth, int *budget) {
    if (depth > 5 || (*budget)-- <= 0 || *stalled) return;
    id role = readSignal(element, kAXRoleAttribute, stalled);
    if ([role isEqual:(__bridge id)kAXImageRole]) {
        id identifier = readSignal(element, kAXIdentifierAttribute, stalled);
        if (![@[@"AppIcon", @"ApplicationIcon", @"SourceAppIcon", @"AXApplicationIcon"] containsObject:identifier]) return;
        id app = readSignal(element, kAXTitleAttribute, stalled);
        if ([app isKindOfClass:NSString.class] && names[app]) [matches addObject:names[app]];
        return;
    }
    if (![role isEqual:(__bridge id)kAXWindowRole] && ![role isEqual:(__bridge id)kAXGroupRole]) return;
    id children = readSignal(element, kAXChildrenAttribute, stalled);
    if (![children isKindOfClass:NSArray.class]) return;
    for (id child in children) {
        if (*stalled || *budget <= 0) break;
        findSource(child, names, matches, stalled, depth+1, budget);
    }
}

static NSString *bannerSource(id window, NSDictionary *names, BOOL *stalled) {
    NSArray *known = @[@"AXNotificationCenterBanner", @"AXNotificationBanner", @"NotificationBanner",
                       @"notification-banner", @"com.apple.notificationcenterui.banner"];
    if (![known containsObject:readSignal(window, kAXSubroleAttribute, stalled)] &&
        ![known containsObject:readSignal(window, kAXIdentifierAttribute, stalled)]) return nil;
    int budget = 48;
    NSMutableSet *matches = [NSMutableSet set];
    findSource(window, names, matches, stalled, 0, &budget);
    return budget > 0 && !*stalled && matches.count == 1 ? matches.anyObject : nil;
}

NSDictionary *tray_banner_sources(NSDictionary<NSString *, NSString *> *names) {
    NSRunningApplication *app = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.notificationcenterui"].firstObject;
    if (!names.count || !app || app.terminated) return @{};
    id root = CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier));
    BOOL stalled = NO;
    id windows = readSignal(root, kAXWindowsAttribute, &stalled);
    if (![windows isKindOfClass:NSArray.class]) return nil;
    NSMutableDictionary *sources = [NSMutableDictionary dictionary];
    for (id window in windows) {
        NSString *source = bannerSource(window, names, &stalled);
        if (stalled) return nil;
        if (source) sources[@(CFHash((__bridge CFTypeRef)window))] = source;
    }
    return sources;
}

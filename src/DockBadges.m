#import "DockBadges.h"
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

static id dockAttribute(id node, CFStringRef key, BOOL *stalled) {
    if (*stalled) return nil;
    AXUIElementRef element = (__bridge AXUIElementRef)node;
    if (!element || CFGetTypeID(element) != AXUIElementGetTypeID() ||
        AXUIElementSetMessagingTimeout(element, 0.08f)) return nil;
    CFTypeRef value = NULL;
    AXError error = AXUIElementCopyAttributeValue(element, key, &value);
    if (!error) return CFBridgingRelease(value);
    if (error == kAXErrorCannotComplete || error == kAXErrorAPIDisabled) *stalled = YES;
    if ((error == kAXErrorNoValue || error == kAXErrorAttributeUnsupported) &&
        CFEqual(key, CFSTR("AXStatusLabel"))) return @"";
    return nil;
}

NSString *tray_badge_text(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return @"";
    if ([@[@"•", @"●", @"∙", @"🔴"] containsObject:text]) return @"•";
    text = [text stringByFoldingWithOptions:NSWidthInsensitiveSearch locale:nil];
    NSString *pattern = @"^(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)\\+?$";
    if ([text rangeOfString:pattern options:NSRegularExpressionSearch].location == NSNotFound) return nil;
    text = [text stringByReplacingOccurrencesOfString:@"," withString:@""];
    NSUInteger start = 0;
    while (start < text.length && [text characterAtIndex:start] == '0') start++;
    text = [text substringFromIndex:start];
    return [text isEqual:@"+"] ? nil : text;
}

static NSString *appPath(id url) {
    if ([url isKindOfClass:NSString.class]) url = [NSURL URLWithString:url];
    if (![url isKindOfClass:NSURL.class] || ![url isFileURL]) return nil;
    return [url path];
}

NSDictionary<NSString *, NSString *> *tray_dock_badges(NSSet<NSString *> *bundleIDs) {
    if (!bundleIDs.count || !AXIsProcessTrusted()) return @{};
    pid_t pid = 0;
    NSMutableDictionary *paths = [NSMutableDictionary dictionary];
    NSMutableSet *unmatched = [bundleIDs mutableCopy];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        NSString *bundle = app.bundleIdentifier;
        if (!bundle || app.terminated) continue;
        if ([bundle isEqual:@"com.apple.dock"]) pid = app.processIdentifier;
        if (![bundleIDs containsObject:bundle]) continue;
        NSString *path = appPath(app.bundleURL);
        if (!path.length) continue;
        paths[path] = bundle;
        [unmatched removeObject:bundle];
    }
    if (pid <= 0) return @{};
    // A helper may own the menu extra while its host application is closed.
    for (NSString *bundle in unmatched) {
        for (NSURL *url in [NSWorkspace.sharedWorkspace URLsForApplicationsWithBundleIdentifier:bundle]) {
            NSString *path = appPath(url);
            if (path.length && !paths[path]) paths[path] = bundle;
        }
    }
    if (!paths.count) return @{};

    id dock = CFBridgingRelease(AXUIElementCreateApplication(pid));
    BOOL stalled = NO;
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 0.4;
    NSArray *groups = dockAttribute(dock, kAXChildrenAttribute, &stalled);
    if (![groups isKindOfClass:NSArray.class]) return @{};
    NSMutableDictionary<NSString *, NSString *> *badges = [NSMutableDictionary dictionary];
    NSMutableSet *unknown = [NSMutableSet set];
    for (id group in groups) {
        if (stalled || NSProcessInfo.processInfo.systemUptime > deadline) return @{};
        if (![dockAttribute(group, kAXRoleAttribute, &stalled) isEqual:(__bridge id)kAXListRole]) continue;
        NSArray *items = dockAttribute(group, kAXChildrenAttribute, &stalled);
        if (![items isKindOfClass:NSArray.class]) continue;
        for (id item in items) {
            if (stalled || NSProcessInfo.processInfo.systemUptime > deadline) return @{};
            id role = dockAttribute(item, kAXSubroleAttribute, &stalled);
            if (![role isEqual:(__bridge id)kAXApplicationDockItemSubrole]) continue;
            NSString *path = appPath(dockAttribute(item, kAXURLAttribute, &stalled));
            NSString *bundle = path ? paths[path] : nil;
            if (!bundle) continue;
            NSString *label = tray_badge_text(dockAttribute(item, CFSTR("AXStatusLabel"), &stalled));
            if (!label) {
                [unknown addObject:bundle];
                continue;
            }
            NSString *prior = badges[bundle];
            if (!prior.length || (label.length && ([prior isEqual:@"•"] ||
                (![label isEqual:@"•"] && [prior compare:label options:NSNumericSearch] == NSOrderedAscending))))
                badges[bundle] = label;
        }
    }
    if (stalled) return @{};
    // A second copy may still have unread items even when another reports none.
    for (NSString *bundle in unknown) {
        if (!badges[bundle].length) [badges removeObjectForKey:bundle];
    }
    return [badges copy];
}

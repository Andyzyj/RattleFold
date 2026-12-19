#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <unistd.h>

static id attribute(id element, CFStringRef key) {
    CFTypeRef result = NULL;
    if (!element || AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, key, &result)) return nil;
    return CFBridgingRelease(result);
}

static CGRect bounds(id element) {
    id p = attribute(element, kAXPositionAttribute);
    id s = attribute(element, kAXSizeAttribute);
    CGRect rect = CGRectZero;
    if (p && s) {
        AXValueGetValue((__bridge AXValueRef)p, kAXValueCGPointType, &rect.origin);
        AXValueGetValue((__bridge AXValueRef)s, kAXValueCGSizeType, &rect.size);
    }
    return rect;
}

static id popover(id app) {
    // AppKit can expose a status item's popover as a sibling of the status item.
    id menu = attribute(app, kAXExtrasMenuBarAttribute);
    for (id child in attribute(menu, kAXChildrenAttribute))
        if ([attribute(child, kAXRoleAttribute) isEqual:@"AXPopover"]) return child;
    for (id window in attribute(app, kAXWindowsAttribute))
        if ([attribute(window, kAXRoleAttribute) isEqual:@"AXPopover"]) return window;
    return nil;
}

static int exercise(id app, id triangle) {
    if (AXUIElementPerformAction((__bridge AXUIElementRef)triangle, kAXPressAction)) return 1;
    id panel = nil;
    for (int i = 0; i < 30 && !panel; ++i) {
        usleep(100000);
        panel = popover(app);
    }
    if (!panel) return 2;
    usleep(350000);
    NSArray *cells = attribute(panel, kAXChildrenAttribute);
    BOOL pass = cells.count > 0 && CGRectGetMinY(bounds(panel)) > CGRectGetMidY(bounds(triangle));
    for (NSUInteger i = 0; i < cells.count; ++i) {
        CGRect cell = bounds(cells[i]);
        pass &= [attribute(cells[i], kAXRoleAttribute) isEqual:@"AXButton"] &&
                !CGRectIsEmpty(cell) && CGRectContainsRect(bounds(panel), cell) &&
                fabs(CGRectGetMidX(cell) - CGRectGetMidX(bounds(cells[i % 3]))) < 2 &&
                fabs(CGRectGetMidY(cell) - CGRectGetMidY(bounds(cells[i - i % 3]))) < 2;
        if (i % 3) pass &= CGRectGetMidX(cell) > CGRectGetMidX(bounds(cells[i - 1]));
        if (i >= 3) pass &= CGRectGetMidY(cell) > CGRectGetMidY(bounds(cells[i - 3]));
    }
    if (popover(app) && [attribute(triangle, kAXDescriptionAttribute) isEqual:@"收起托盘"])
        AXUIElementPerformAction((__bridge AXUIElementRef)triangle, kAXPressAction);
    usleep(400000);
    if (!pass || popover(app) || ![attribute(triangle, kAXDescriptionAttribute) isEqual:@"打开托盘"]) return 3;
    printf("PASS: %lu tray buttons, 3 columns, opens down and closes.\n", (unsigned long)cells.count);
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2 || !AXIsProcessTrusted()) {
            fprintf(stderr, "The live UI test needs an already authorized test environment.\n");
            return 4;
        }
        NSString *path = [NSString stringWithUTF8String:argv[1]].stringByResolvingSymlinksInPath;
        for (NSRunningApplication *process in [NSRunningApplication runningApplicationsWithBundleIdentifier:@"org.rattlefold.RattleFold"]) {
            if (![process.bundleURL.path.stringByResolvingSymlinksInPath isEqual:path]) continue;
            id app = CFBridgingRelease(AXUIElementCreateApplication(process.processIdentifier));
            id menu = attribute(app, kAXExtrasMenuBarAttribute);
            for (id item in attribute(menu, kAXChildrenAttribute)) {
                if ([attribute(item, kAXDescriptionAttribute) isEqual:@"打开托盘"]) return exercise(app, item);
            }
        }
        fprintf(stderr, "Run RattleFold and close the popover before the live UI test.\n");
        return 5;
    }
}

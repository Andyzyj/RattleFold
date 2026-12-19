#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <unistd.h>
#import <time.h>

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

static double milliseconds(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e6;
}

static int measure(id app, id triangle) {
    puts("AX timings in ms (buttons, arrow up, grid present, arrow down, panel gone)");
    for (int n = 0; n < 5; ++n) @autoreleasepool {
        if (popover(app) || ![attribute(triangle, kAXDescriptionAttribute) isEqual:@"打开托盘"]) return 6;
        double start = milliseconds(), up = -1, grid = -1;
        if (AXUIElementPerformAction((__bridge AXUIElementRef)triangle, kAXPressAction)) return 7;
        NSArray *buttons = nil;
        while (milliseconds() - start < 2000) {
            if (up < 0 && [attribute(triangle, kAXDescriptionAttribute) isEqual:@"收起托盘"])
                up = milliseconds() - start;
            id panel = popover(app);
            buttons = attribute(panel, kAXChildrenAttribute);
            if (grid < 0 && [attribute(buttons.firstObject, kAXRoleAttribute) isEqual:@"AXButton"])
                grid = milliseconds() - start;
            if (up >= 0 && grid >= 0) break;
            usleep(3000);
        }
        usleep(280000);
        if (!popover(app) || ![attribute(triangle, kAXDescriptionAttribute) isEqual:@"收起托盘"]) return 8;
        start = milliseconds();
        if (AXUIElementPerformAction((__bridge AXUIElementRef)triangle, kAXPressAction)) return 9;
        double down = -1, gone = -1;
        while (milliseconds() - start < 2000) {
            if (down < 0 && [attribute(triangle, kAXDescriptionAttribute) isEqual:@"打开托盘"])
                down = milliseconds() - start;
            if (gone < 0 && !popover(app)) gone = milliseconds() - start;
            if (down >= 0 && gone >= 0) break;
            usleep(3000);
        }
        printf("%lu %.2f %.2f %.2f %.2f\n", (unsigned long)buttons.count, up, grid, down, gone);
        if (up < 0 || grid < 0 || down < 0 || gone < 0) return 10;
        usleep(310000);
    }
    return 0;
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
        BOOL bench = argc == 3 && !strcmp(argv[2], "--bench");
        if ((!bench && argc != 2) || !AXIsProcessTrusted()) {
            fprintf(stderr, "The live UI test needs an already authorized test environment.\n");
            return 4;
        }
        NSString *path = [NSString stringWithUTF8String:argv[1]].stringByResolvingSymlinksInPath;
        for (NSRunningApplication *process in [NSRunningApplication runningApplicationsWithBundleIdentifier:@"org.rattlefold.RattleFold"]) {
            if (![process.bundleURL.path.stringByResolvingSymlinksInPath isEqual:path]) continue;
            id app = CFBridgingRelease(AXUIElementCreateApplication(process.processIdentifier));
            id menu = attribute(app, kAXExtrasMenuBarAttribute);
            for (id item in attribute(menu, kAXChildrenAttribute)) {
                if ([attribute(item, kAXDescriptionAttribute) isEqual:@"打开托盘"]) {
                    int result = exercise(app, item);
                    return !result && bench ? measure(app, item) : result;
                }
            }
        }
        fprintf(stderr, "Run RattleFold and close the popover before the live UI test.\n");
        return 5;
    }
}

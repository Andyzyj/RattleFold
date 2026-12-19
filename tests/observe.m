#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

static CGRect WindowBounds(NSDictionary *window) {
    CGRect bounds;
    CFDictionaryRef info = (__bridge CFDictionaryRef)window[(__bridge NSString *)kCGWindowBounds];
    return info && CGRectMakeWithDictionaryRepresentation(info, &bounds) ? bounds : CGRectNull;
}

static NSDictionary *Coordinates(CGRect bounds) {
    return @{@"x": @(bounds.origin.x), @"y": @(bounds.origin.y),
             @"width": @(bounds.size.width), @"height": @(bounds.size.height)};
}

static CGRect MenuBarBounds(NSArray *windows, CGRect display, int layer) {
    for (NSDictionary *window in windows) {
        if ([window[(__bridge NSString *)kCGWindowLayer] intValue] != layer) {
            continue;
        }
        CGRect bounds = WindowBounds(window);
        if (!CGRectIsEmpty(bounds) && CGRectGetMinY(bounds) == CGRectGetMinY(display) &&
            CGRectGetMinX(bounds) == CGRectGetMinX(display) &&
            CGRectGetWidth(bounds) == CGRectGetWidth(display) &&
            CGRectGetHeight(bounds) <= 64) {
            return bounds;
        }
    }
    return CGRectNull;
}

static id AXAttribute(AXUIElementRef element, CFStringRef attribute) {
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(element, attribute, &value) != kAXErrorSuccess) {
        return nil;
    }
    return CFBridgingRelease(value);
}

static BOOL AXBoundsContainPoint(AXUIElementRef element, CGPoint point) {
    id position = AXAttribute(element, kAXPositionAttribute);
    id size = AXAttribute(element, kAXSizeAttribute);
    CGPoint origin;
    CGSize dimensions;
    return position && size &&
           CFGetTypeID((__bridge CFTypeRef)position) == AXValueGetTypeID() &&
           CFGetTypeID((__bridge CFTypeRef)size) == AXValueGetTypeID() &&
           AXValueGetValue((__bridge AXValueRef)position, kAXValueCGPointType, &origin) &&
           AXValueGetValue((__bridge AXValueRef)size, kAXValueCGSizeType, &dimensions) &&
           CGRectContainsPoint((CGRect){origin, dimensions}, point);
}

static NSDictionary *MenuExtraAt(AXUIElementRef system, CGPoint point) {
    AXUIElementRef element = NULL;
    if (!system || AXUIElementCopyElementAtPosition(system, point.x, point.y, &element) != kAXErrorSuccess || !element) {
        return nil;
    }

    NSDictionary *result = nil;
    pid_t pid;
    if ([AXAttribute(element, kAXRoleAttribute) isEqual:(__bridge NSString *)kAXMenuBarItemRole] &&
        [AXAttribute(element, kAXSubroleAttribute) isEqual:@"AXMenuExtra"] &&
        AXBoundsContainPoint(element, point) &&
        AXUIElementGetPid(element, &pid) == kAXErrorSuccess && pid > 0) {
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        result = @{@"pid": @(pid), @"bundle": app.bundleIdentifier ?: NSNull.null,
                   @"name": app.localizedName ?: NSNull.null,
                   @"identifier": AXAttribute(element, kAXIdentifierAttribute) ?: NSNull.null};
    }
    CFRelease(element);
    return result;
}

static NSArray *VisibleItems(NSArray *windows, CGRect bar, int layer, AXUIElementRef system) {
    NSMutableArray *items = [NSMutableArray array];
    if (CGRectIsNull(bar)) {
        return items;
    }
    // The clock slot can extend two points past the edge of the bar.
    CGRect itemBand = CGRectInset(bar, -2, 0);
    for (NSDictionary *window in windows) {
        if ([window[(__bridge NSString *)kCGWindowLayer] intValue] != layer ||
            [window[(__bridge NSString *)kCGWindowAlpha] doubleValue] <= 0) {
            continue;
        }
        CGRect bounds = WindowBounds(window);
        if (CGRectIsEmpty(bounds) || !CGRectContainsRect(itemBand, bounds)) {
            continue;
        }

        NSNumber *windowNumber = window[(__bridge NSString *)kCGWindowNumber];
        if (!windowNumber) {
            continue;
        }
        NSNumber *pid = window[(__bridge NSString *)kCGWindowOwnerPID];
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue];
        CGPoint center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
        NSDictionary *cgOwner = @{@"pid": pid ?: NSNull.null, @"bundle": app.bundleIdentifier ?: NSNull.null,
                                 @"name": window[(__bridge NSString *)kCGWindowOwnerName] ?: NSNull.null};
        [items addObject:@{@"window": windowNumber, @"bounds": Coordinates(bounds),
                           @"windowName": window[(__bridge NSString *)kCGWindowName] ?: NSNull.null,
                           @"cgOwner": cgOwner, @"axOwner": MenuExtraAt(system, center) ?: NSNull.null}];
    }
    return [items sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"bounds.x" ascending:NO],
                                                [NSSortDescriptor sortDescriptorWithKey:@"window" ascending:YES]]];
}

int main(void) {
    @autoreleasepool {
        uint32_t count = 0;
        if (CGGetActiveDisplayList(0, NULL, &count) != kCGErrorSuccess || count == 0) {
            fputs("No active displays available.\n", stderr);
            return 1;
        }
        NSMutableData *displayStorage = [NSMutableData dataWithLength:count * sizeof(CGDirectDisplayID)];
        CGDirectDisplayID *displayIDs = displayStorage.mutableBytes;
        if (CGGetActiveDisplayList(count, displayIDs, &count) != kCGErrorSuccess || count == 0) {
            fputs("Could not enumerate active displays.\n", stderr);
            return 1;
        }

        NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly |
                                                                      kCGWindowListExcludeDesktopElements,
                                                                      kCGNullWindowID));
        if (!windows) {
            fputs("No window list available in this login session.\n", stderr);
            return 1;
        }

        BOOL accessibilityAuthorized = AXIsProcessTrusted();
        AXUIElementRef system = accessibilityAuthorized ? AXUIElementCreateSystemWide() : NULL;
        int menuLayer = CGWindowLevelForKey(kCGMainMenuWindowLevelKey);
        int statusLayer = CGWindowLevelForKey(kCGStatusWindowLevelKey);
        NSMutableArray *displays = [NSMutableArray arrayWithCapacity:count];
        for (uint32_t index = 0; index < count; index++) {
            CGDirectDisplayID displayID = displayIDs[index];
            CGRect bar = MenuBarBounds(windows, CGDisplayBounds(displayID), menuLayer);
            [displays addObject:@{@"id": @(displayID), @"menuBar": CGRectIsNull(bar) ? NSNull.null : Coordinates(bar),
                                  @"items": VisibleItems(windows, bar, statusLayer, system)}];
        }
        if (system) {
            CFRelease(system);
        }

        NSError *error = nil;
        NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"accessibilityAuthorized": @(accessibilityAuthorized),
                                                                  @"displays": displays}
                                                      options:NSJSONWritingSortedKeys error:&error];
        if (!json) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            return 1;
        }
        if (fwrite(json.bytes, 1, json.length, stdout) != json.length || putchar('\n') == EOF || fflush(stdout) == EOF) {
            return 1;
        }
        return 0;
    }
}

#import "ActivitySignals.h"
#import <ApplicationServices/ApplicationServices.h>

static int readNames;
static AXError mockRead(AXUIElementRef element, CFStringRef attribute, CFTypeRef *result) {
    NSDictionary *node = (__bridge id)element;
    NSString *key = (__bridge id)attribute;
    if ([key isEqual:@"AXTitle"]) {
        assert([node[@"safe"] boolValue]);
        readNames++;
    }
    assert(![key isEqual:@"AXDescription"] && ![key isEqual:@"AXValue"]);
    if ([node[@"history"] boolValue]) assert(![key isEqual:@"AXChildren"]);
    if (!node[key]) return kAXErrorAttributeUnsupported;
    *result = CFBridgingRetain(node[key]);
    return kAXErrorSuccess;
}

#define AXUIElementCopyAttributeValue mockRead
#define AXUIElementSetMessagingTimeout(...) ((AXError)0)
#import "../src/ActivitySignals.m"

int main(void) {
    @autoreleasepool {
        NSDictionary *safe = @{@"AXRole":@"AXImage", @"AXIdentifier":@"AppIcon", @"AXTitle":@"Example", @"safe":@YES};
        NSDictionary *other = @{@"AXRole":@"AXImage", @"AXIdentifier":@"Attachment", @"AXTitle":@"Example"};
        NSDictionary *text = @{@"AXRole":@"AXStaticText", @"AXTitle":@"Example"};
        NSDictionary *history = @{@"AXRole":@"AXWindow", @"AXSubrole":@"AXStandardWindow",
                                   @"history":@YES, @"AXChildren":@[safe]};
        NSDictionary *label = @{@"AXRole":@"AXWindow", @"AXSubrole":@"AXNotificationCenterBanner",
                                  @"AXChildren":@[other, text, safe]};
        BOOL stalled = NO;
        NSDictionary *names = @{@"Example": @"org.example.app"};
        assert(!bannerSource(history, names, &stalled));
        assert(!readNames);
        assert([bannerSource(label, names, &stalled) isEqual:@"org.example.app"] && readNames == 1);
        assert(!bannerSource(label, @{}, &stalled));
        NSDictionary *menu = tray_menu_badges(@{@"org.example.app":@{@"AXStatusLabel":@"3"}, @"other":text});
        assert(menu.count == 1 && [menu[@"org.example.app"] isEqual:@"3"]);
        puts("Banner source matching ignores history, text and unrelated images.");
    }
}

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import "DockBadges.h"

static BOOL trusted;
static NSDictionary *tree;
static NSUInteger requests, labels;
static NSArray *running;
static NSString *const chat = @"org.test.chat", *const mail = @"org.test.mail";
static NSString *const chatURL = @"file:///Applications/Chat%20App.app/";
static NSString *const copyURL = @"file:///Applications/Other/Chat%20App.app/";
static NSString *const mailURL = @"file:///Applications/Mail.app/";

@interface FixtureApp : NSObject
@property NSString *bundleIdentifier;
@property NSURL *bundleURL;
@property pid_t processIdentifier;
@property(getter=isTerminated) BOOL terminated;
@end
@implementation FixtureApp
@end

static FixtureApp *app(NSString *bundle, NSString *url) {
    FixtureApp *instance = [FixtureApp new];
    instance.bundleIdentifier = bundle;
    instance.bundleURL = [NSURL URLWithString:url];
    instance.processIdentifier = 90001;
    return instance;
}

@interface FixtureWorkspace : NSObject
@end
@implementation FixtureWorkspace
+ (instancetype)sharedWorkspace { return [self new]; }
- (NSArray *)runningApplications { return running; }
- (NSArray *)URLsForApplicationsWithBundleIdentifier:(NSString *)bundle {
    return [bundle isEqual:mail] ? @[[NSURL URLWithString:mailURL]] : @[];
}
@end

static AXError readAttribute(AXUIElementRef element, CFStringRef name, CFTypeRef *result) {
    NSDictionary *node = (__bridge id)element;
    NSString *key = (__bridge id)name;
    assert(trusted);
    requests++;
    if ([key isEqual:@"AXStatusLabel"]) {
        assert([node[@"AXSubrole"] isEqual:@"AXApplicationDockItem"]);
        labels++;
    } else if ([key isEqual:@"AXURL"]) {
        assert([node[@"AXSubrole"] isEqual:@"AXApplicationDockItem"]);
    } else if ([key isEqual:@"AXChildren"]) {
        assert(node == tree || [node[@"AXRole"] isEqual:@"AXList"]);
    } else assert([key isEqual:@"AXSubrole"] || [key isEqual:@"AXRole"]);
    id value = node[key];
    if (!value) return kAXErrorAttributeUnsupported;
    if ([value isKindOfClass:NSNumber.class]) return [value intValue];
    *result = CFBridgingRetain(value);
    return kAXErrorSuccess;
}

static AXError setTimeout(AXUIElementRef element, float timeout) {
    assert(element && timeout > 0 && timeout <= 0.15f);
    return kAXErrorSuccess;
}

// Compile an isolated copy of the reader with every external data source replaced.
#define NSWorkspace FixtureWorkspace
#define AXIsProcessTrusted() trusted
#define AXUIElementCreateApplication(pid) CFBridgingRetain((pid) == 90001 ? tree : nil)
#define AXUIElementGetTypeID() CFDictionaryGetTypeID()
#define AXUIElementSetMessagingTimeout setTimeout
#define AXUIElementCopyAttributeValue readAttribute
#define tray_dock_badges simulatedBadges
#define tray_badge_text simulatedBadgeText
#import "../src/DockBadges.m"
#undef tray_badge_text

static NSDictionary *item(NSString *url, id label) {
    return @{@"AXSubrole": @"AXApplicationDockItem", @"AXURL": [NSURL URLWithString:url], @"AXStatusLabel": label};
}

static NSDictionary *readItems(NSArray *items) {
    tree = @{@"AXChildren": @[@{@"AXRole": @"AXWindow"}, @{@"AXRole": @"AXList", @"AXChildren": items}]};
    labels = requests = 0;
    return simulatedBadges([NSSet setWithObjects:chat, mail, nil]);
}

int main(void) {
    @autoreleasepool {
        assert([tray_badge_text(@" ０９９＋ ") isEqual:@"99+"]);
        assert([tray_badge_text(@"●") isEqual:@"•"]);
        assert([tray_badge_text(@"0") isEqual:@""]);
        assert(!tray_badge_text(nil) && !tray_badge_text(NSNull.null) && !tray_badge_text(@"42%"));

        FixtureApp *dock = app(@"com.apple.dock", @"file:///System/Library/CoreServices/Dock.app/");
        FixtureApp *first = app(chat, chatURL), *second = app(chat, copyURL);
        running = @[dock, first];
        assert(!readItems(@[item(chatURL, @"1")]).count && !requests);
        trusted = YES;
        assert(!simulatedBadges([NSSet set]).count && !requests);
        dock.terminated = YES;
        assert(!readItems(@[item(chatURL, @"1")]).count && !requests);
        dock.terminated = NO;

        NSArray *mixed = @[@{@"AXSubrole": @"AXMinimizedWindowDockItem"},
                           item(@"file:///Other/Chat%20App.app/", @"14"), item(copyURL, @"88"),
                           item(chatURL, @" ００１，２３４＋ "), item(mailURL, @"●")];
        NSDictionary *expected = @{chat: @"1234+", mail: @"•"};
        assert([readItems(mixed) isEqual:expected] && labels == 2);
        labels = 0;
        assert([simulatedBadges([NSSet setWithObject:chat]) isEqual:@{chat: @"1234+"}] && labels == 1);
        assert(!readItems(@[]).count);

        for (NSString *dot in @[@"•", @"●", @"🔴"])
            assert([readItems(@[item(chatURL, dot)])[chat] isEqual:@"•"]);
        for (id clear in @[@"", @"0", @"000", @(kAXErrorNoValue), @(kAXErrorAttributeUnsupported)])
            assert([readItems(@[item(chatURL, clear)])[chat] isEqual:@""]);
        for (id unknown in @[@"busy", @"3 messages", @"50%", @"2/8", @"1.2", @"12,34", @"0+", @"-2",
                             NSNull.null, @(kAXErrorCannotComplete), @(kAXErrorInvalidUIElement),
                             @(kAXErrorAPIDisabled), @(kAXErrorFailure)])
            assert(!readItems(@[item(chatURL, unknown)]).count);

        running = @[dock, first, second];
        assert([readItems(@[item(chatURL, @"9"), item(copyURL, @"11")])[chat] isEqual:@"11"]);
        assert([readItems(@[item(copyURL, @""), item(chatURL, @"2")])[chat] isEqual:@"2"]);
        assert([readItems(@[item(chatURL, @"2"), item(copyURL, @"•")])[chat] isEqual:@"2"]);
        assert(!readItems(@[item(chatURL, @""), item(copyURL, @(kAXErrorFailure))]).count);
        assert(!readItems(@[item(chatURL, @"?"), item(copyURL, @"0")]).count);
        assert([readItems(@[item(chatURL, @"0"), item(copyURL, @"")])[chat] isEqual:@""]);
        assert(!readItems(@[item(chatURL, @(kAXErrorCannotComplete)), item(copyURL, @"")]).count && labels == 1);
        puts("Dock badge identity, scope, normalization, duplicates and unreadable states passed.");
    }
    return 0;
}

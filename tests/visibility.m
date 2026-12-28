#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

enum Case { LeftStillVisible = 1, MissingPinned, MissingSecondaryBattery, Normal, ExternalStillVisible, ExternalPinned, OffsetMenus, SecondaryPinned, Adjacent, AdjacentPinned, AdjacentVisible };
static int scenario, step, currentView, explained, anchor;
static BOOL folded;

@interface TestScreen : NSObject
@property NSDictionary *deviceDescription;
+ (NSArray *)screens;
@end

@implementation TestScreen
+ (NSArray *)screens {
    TestScreen *main = [TestScreen new];
    main.deviceDescription = @{@"NSScreenNumber": @1};
    TestScreen *external = [TestScreen new];
    external.deviceDescription = @{@"NSScreenNumber": @2};
    return scenario == MissingSecondaryBattery || scenario >= ExternalStillVisible ? @[main, external] : @[main];
}
@end

@interface TestApplication : NSObject
@property NSString *bundleIdentifier;
@property NSURL *bundleURL;
@property BOOL terminated;
@property pid_t processIdentifier;
+ (NSArray *)runningApplicationsWithBundleIdentifier:(NSString *)name;
+ (instancetype)runningApplicationWithProcessIdentifier:(pid_t)pid;
@end

@implementation TestApplication
+ (NSArray *)runningApplicationsWithBundleIdentifier:(NSString *)name { return @[]; }
+ (instancetype)runningApplicationWithProcessIdentifier:(pid_t)pid {
    TestApplication *app = [TestApplication new];
    if (pid == 700001) app.bundleIdentifier = @"com.apple.controlcenter";
    else if (pid == 700002) app.bundleIdentifier = @"org.example.monitor";
    else app.bundleIdentifier = @"com.example.application";
    return app;
}
@end

NSString *const ToggleName = @"RattleFold.Toggle";
NSString *const DividerName = @"RattleFold.Divider";

static CGRect testBounds(CGDirectDisplayID screen) {
    return CGRectMake(1440 * (screen - 1), 0, 1440, 900);
}

static void add(NSMutableArray *items, int screen, int index, int center, NSString *name, int pid) {
    CGRect frame = CGRectMake(1440 * screen - center - 10, 0, 20, 26);
    [items addObject:@{
        (__bridge id)kCGWindowLayer: @(CGWindowLevelForKey(kCGStatusWindowLevelKey)),
        (__bridge id)kCGWindowAlpha: @1,
        (__bridge id)kCGWindowBounds: CFBridgingRelease(CGRectCreateDictionaryRepresentation(frame)),
        (__bridge id)kCGWindowNumber: @(100 * screen + index),
        (__bridge id)kCGWindowOwnerPID: @(pid),
        (__bridge id)kCGWindowName: name
    }];
}

static CFArrayRef testWindows(void) {
    NSMutableArray *items = [NSMutableArray array];
    int screens = scenario == MissingSecondaryBattery || scenario >= ExternalStillVisible ? 2 : 1;
    for (int d = 1; d <= screens; d++) {
        int shift = d == 1 ? 0 : scenario == ExternalPinned ? 170 : scenario == OffsetMenus ? -80 : 0;
        add(items, d, 1, 70, @"Clock", 700001);
        add(items, d, 2, (scenario == SecondaryPinned || scenario == AdjacentPinned) && d == 2 ? 550 : 404 + shift, @"org.example.monitor", 700002);
        add(items, d, 3, 440 + shift, ToggleName, 700003);
        if (scenario < Adjacent) add(items, d, 4, 470 + shift, DividerName, 700003);
        BOOL battery = d == 2 && scenario == MissingSecondaryBattery;
        if (!folded || scenario == LeftStillVisible || ((scenario == ExternalStillVisible || scenario == AdjacentVisible) && d == 2))
            add(items, d, 5, (scenario >= Adjacent ? 460 : 505) + shift, battery ? @"Battery" : @"app", battery ? 700001 : 700003);
        if (!folded || (scenario != MissingPinned && !(scenario == ExternalPinned && d == 2)))
            add(items, d, 6, 330 + shift, @"pinned", 700003);
    }
    return CFBridgingRetain(items);
}

// Substitute only the OS data sources so the production scan and verification run together.
#define NSScreen TestScreen
#define NSRunningApplication TestApplication
#define AXIsProcessTrusted() 0
#define CGWindowListCopyWindowInfo(...) testWindows()
#define CGDisplayBounds testBounds
#import "Slots.m"

static void check(int pass, const char *reason) {
    if (!pass) {
        fprintf(stderr, "Visibility case %d, step %d, view %d: %s\n", scenario, step, currentView, reason);
        exit(1);
    }
}

int tray_overflow(void) { return 0; }
int tray_own_at(int center, NSScreen *screen) { (void)center; (void)screen; return 0; }
int tray_command(void) { return 0; }
int tray_conflict(void) { return 0; }
void tray_busy(int pid) { (void)pid; check(0, "unexpected conflict"); }
int tray_begin(void) {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"AlwaysVisibleBundles":@[@"org.example.monitor"]}];
    const char *value = getenv("SCENARIO");
    scenario = value ? atoi(value) : 0;
    check(scenario >= LeftStillVisible && scenario <= AdjacentVisible, "invalid scenario");
    return 1;
}
int tray_saved(void) { return 0; }
int tray_adjust(int current, int target) { (void)current; (void)target; return 0; }
void tray_edit(void) { check(0, "unexpected editor"); }
void tray_present(int columns) { check(columns == 3 && folded, "unexpected tray"); }
int tray_activate(void) { check(0, "unexpected activation"); return 0; }
void tray_place(int offset) { anchor = offset; }
void tray_show(int state, int explain) {
    currentView = state;
    folded = state == Folded;
    explained = explain;
}

int tray_wait(void) {
    switch (++step) {
        case 1:
            check(currentView == Ready && anchor == 414, "wrong monitor placement");
            return Click;
        case 2:
            if (scenario == SecondaryPinned || scenario == AdjacentPinned) {
                check(currentView == PinnedOnLeft && explained, "secondary monitor would be hidden");
                return Quit;
            }
            if (scenario == MissingSecondaryBattery && currentView == SystemOnLeft && explained) return Quit;
            check(folded, "fold was refused");
            return Verify;
        case 3:
            if (scenario == Normal || scenario == OffsetMenus || scenario == Adjacent) {
                check(folded, "successful fold must persist");
                check(!tray_revealed(NSScreen.screens.firstObject), "folded icons must not be actionable yet");
                return Arrange;
            }
            check(currentView == Restored && explained, "mismatched visibility must restore and explain");
            return Quit;
        default:
            check(step == 4 && currentView == Moving, "could not expand");
            check(tray_revealed(NSScreen.screens.firstObject), "missed a restored native item");
            return Quit;
    }
}
void tray_end(void) {
    check(step >= 2 && currentView == Ready, "exit did not restore");
    printf("PASS %d\n", scenario);
    fflush(stdout);
}

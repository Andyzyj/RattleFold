#import "Shortcuts.h"
#import <assert.h>

static NSString *const key = @"RattleFold.VisibleShortcuts";

@interface MemoryDefaults : NSObject
@property id value;
@property NSUInteger writes;
@end

@implementation MemoryDefaults
- (id)objectForKey:(NSString *)name { assert([name isEqual:key]); return self.value; }
- (void)setObject:(id)value forKey:(NSString *)name {
    assert([name isEqual:key]);
    assert([NSPropertyListSerialization propertyList:value isValidForFormat:NSPropertyListBinaryFormat_v1_0]);
    self.value = [value copy];
    self.writes++;
}
- (void)removeObjectForKey:(NSString *)name {
    assert([name isEqual:key]);
    self.value = nil;
    self.writes++;
}
@end

@interface Owner : NSObject
@property pid_t processIdentifier;
@property(getter=isTerminated) BOOL terminated;
@end
@implementation Owner
@end

@interface SlotInfo ()
@property BOOL locked;
@end
@implementation SlotInfo
- (BOOL)canMove { return !self.locked; }
- (BOOL)press { abort(); }
- (NSString *)preferenceKey { abort(); }
- (BOOL)allowedInTray { abort(); }
- (void)setAllowedInTray:(BOOL)allowed { (void)allowed; abort(); }
@end

static RFShortcuts *load(MemoryDefaults *defaults) {
    return [[RFShortcuts alloc] initWithDefaults:(id)defaults];
}

static SlotInfo *item(NSString *identifier, NSUInteger count) {
    Owner *owner = [Owner new];
    owner.processIdentifier = 700001;
    SlotInfo *row = [SlotInfo new];
    row->kind = Application;
    row->owner = (id)owner;
    row->bundle = @"org.example.chat";
    row->identifier = identifier;
    row->siblings = count;
    row->target = [NSObject new];
    row->slotName = @"Private title";
    return row;
}

static void singleton(void) {
    MemoryDefaults *defaults = [MemoryDefaults new];
    RFShortcuts *prefs = load(defaults);
    SlotInfo *a = item(nil, 1);
    assert([prefs isPersistent:a] && ![prefs contains:a]);
    assert([prefs setVisible:YES forItem:a] && [prefs contains:a]);
    assert([prefs setVisible:YES forItem:a] && defaults.writes == 1);
    assert(![[defaults.value description] containsString:a->slotName]);
    SlotInfo *restart = item(@"", 1);
    ((Owner *)restart->owner).processIdentifier++;
    restart->slotName = @"Changed title";
    prefs = load(defaults);
    assert([prefs contains:restart]);
    assert(![prefs contains:item(@"other", 1)]);
    SlotInfo *other = item(nil, 1);
    other->bundle = @"org.example.other";
    assert(![prefs contains:other]);
    assert([prefs setVisible:YES forItem:other]);
    assert([prefs setVisible:NO forItem:restart] && ![prefs contains:restart]);
    assert([prefs setVisible:NO forItem:restart] && defaults.writes == 3);
    assert([load(defaults) contains:other] && ![load(defaults) contains:a]);
    assert([prefs setVisible:NO forItem:other] && ![load(defaults) contains:other]);
}

static void sessionOnly(void) {
    MemoryDefaults *defaults = [MemoryDefaults new];
    RFShortcuts *prefs = load(defaults);
    SlotInfo *a = item(nil, 2), *b = item(@"", 2);
    a->ordinal = 1;
    b->ordinal = 2;
    [prefs observeItems:@[a, b]];
    assert(![prefs isPersistent:a] && ![prefs isPersistent:b]);
    assert([prefs setVisible:YES forItem:a] && ![prefs contains:b]);
    SlotInfo *again = item(nil, 2);
    again->ordinal = 2;
    again->target = a->target;
    [prefs observeItems:@[b, again]];
    assert([prefs contains:again] && ![prefs contains:b]);
    assert([prefs setVisible:YES forItem:b] && [prefs setVisible:NO forItem:again]);
    assert(![prefs contains:a] && [prefs contains:b]);
    again->target = b->target;
    ((Owner *)again->owner).processIdentifier++;
    assert(![prefs contains:again] && ![load(defaults) contains:b]);
    ((Owner *)b->owner).terminated = YES;
    ((Owner *)again->owner).processIdentifier--;
    assert(![prefs contains:again] && !defaults.writes);
    assert(![prefs isPersistent:item(nil, 1)]);
    assert(![prefs isPersistent:item(nil, 0)]);
}

static void newlyAmbiguous(void) {
    MemoryDefaults *defaults = [MemoryDefaults new];
    RFShortcuts *prefs = load(defaults);
    SlotInfo *a = item(nil, 1), *b = item(nil, 2);
    assert([prefs setVisible:YES forItem:a]);
    [prefs observeItems:@[a, a]];
    assert([prefs contains:a] && defaults.writes == 1);
    a->siblings = 2;
    [prefs observeItems:@[a, b]];
    assert(![prefs contains:b] && ![load(defaults) contains:item(nil, 1)]);
    assert([prefs setVisible:YES forItem:b] && ![prefs contains:a]);
}

static void identifiedSiblings(void) {
    MemoryDefaults *defaults = [MemoryDefaults new];
    RFShortcuts *prefs = load(defaults);
    SlotInfo *a = item(@"status/main", 2), *b = item(@"status/other", 2);
    [prefs observeItems:@[a]];
    assert(![prefs isPersistent:a]);
    [prefs observeItems:@[a, b]];
    assert([prefs isPersistent:a] && [prefs isPersistent:b]);
    assert([prefs setVisible:YES forItem:a] && ![prefs contains:b]);
    [prefs observeItems:@[a]];
    assert([prefs contains:a]);
    SlotInfo *partial = item(a->identifier, 0);
    partial->target = a->target;
    [prefs observeItems:@[partial]];
    assert([prefs contains:partial] && ![prefs contains:item(a->identifier, 2)]);
    [prefs observeItems:@[]];
    assert([prefs contains:a]);
    prefs = load(defaults);
    SlotInfo *again = item(a->identifier, 2), *sibling = item(b->identifier, 2);
    [prefs observeItems:@[sibling, again]];
    assert([prefs contains:again] && ![prefs contains:sibling]);
    assert([prefs setVisible:YES forItem:sibling]);
    assert([prefs setVisible:NO forItem:again] && ![prefs contains:again]);
    assert([prefs contains:sibling]);
    prefs = load(defaults);
    [prefs observeItems:@[a, b]];
    assert([prefs contains:b] && ![prefs contains:a]);
    SlotInfo *duplicate = item(b->identifier, 2);
    [prefs observeItems:@[b, duplicate]];
    assert(![prefs isPersistent:b] && ![prefs isPersistent:duplicate]);
    assert(![prefs contains:duplicate]);
    assert([prefs setVisible:YES forItem:duplicate]);
    assert([prefs contains:duplicate] && ![prefs contains:b]);
    assert([prefs setVisible:NO forItem:duplicate] && ![prefs contains:duplicate]);
    assert(![load(defaults) contains:item(b->identifier, 1)]);
}

static void refused(RFShortcuts *prefs, SlotInfo *row) {
    assert(![prefs isPersistent:row] && ![prefs contains:row]);
    assert(![prefs setVisible:YES forItem:row] && ![prefs setVisible:NO forItem:row]);
}

static void eligibility(void) {
    MemoryDefaults *defaults = [MemoryDefaults new];
    RFShortcuts *prefs = load(defaults);
    refused(prefs, nil);
    SlotInfo *a = item(@"main", 1);
    for (enum Slot kind = End; kind <= Pinned; kind++) {
        if (kind == Application) continue;
        a->kind = kind;
        refused(prefs, a);
    }
    a->kind = Application;
    a.locked = YES;
    refused(prefs, a);
    a = item(nil, 1);
    a->target = nil;
    refused(prefs, a);
    a = item(nil, 1);
    ((Owner *)a->owner).terminated = YES;
    refused(prefs, a);
    a->owner = nil;
    refused(prefs, a);
    a = item(nil, 1);
    a->bundle = @"com.apple.controlcenter";
    refused(prefs, a);
    a->bundle = nil;
    refused(prefs, a);
    assert(!defaults.writes);
}

static void corruptDefaults(void) {
    for (id value in @[@YES, @"org.example.chat", @{}, @[@1, @[], @{}, @[@"", @3], @[@"", @""]]]) {
        MemoryDefaults *defaults = [MemoryDefaults new];
        defaults.value = value;
        RFShortcuts *prefs = load(defaults);
        SlotInfo *a = item(@"main", 1);
        assert(![prefs contains:a] && [prefs setVisible:YES forItem:a]);
        assert([load(defaults) contains:a] && ![load(defaults) contains:item(@"other", 1)]);
    }
}

int main(void) {
    @autoreleasepool {
        eligibility();
        singleton();
        sessionOnly();
        newlyAmbiguous();
        identifiedSiblings();
        corruptDefaults();
        assert(!NSApp);
        puts("Visible shortcuts, stable identities, isolated session choices and malformed defaults passed.");
    }
}

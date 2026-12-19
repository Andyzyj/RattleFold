#import "Shortcuts.h"

static NSString *const shortcutsKey = @"RattleFold.VisibleShortcuts";

static BOOL nonempty(id value) {
    return [value isKindOfClass:NSString.class] &&
           [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length;
}

static BOOL eligible(SlotInfo *item) {
    if (!item || item->kind != Application || !item->target || !item->owner || item->owner.terminated ||
        !nonempty(item->bundle) || [item->bundle hasPrefix:@"com.apple."] ||
        (item->identifier && ![item->identifier isKindOfClass:NSString.class]) ||
        [item->identifier hasPrefix:@"com.apple.menuextra."]) return NO;
    pid_t pid = item->owner.processIdentifier;
    return pid > 0 && pid != getpid() && item.canMove;
}

static NSArray *exactTarget(SlotInfo *item) {
    return @[@(item->owner.processIdentifier), item->target];
}

static NSArray<NSString *> *identity(SlotInfo *item) {
    return item->identifier.length ? @[item->bundle, item->identifier] : @[item->bundle];
}

@implementation RFShortcuts {
    NSUserDefaults *_defaults;
    NSMutableOrderedSet<NSArray<NSString *> *> *_saved;
    NSMutableDictionary<NSArray *, NSRunningApplication *> *_session;
    NSMutableDictionary<NSArray *, NSArray *> *_unique;
    NSMutableSet<NSArray *> *_ambiguous;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    if ((self = [super init])) {
        _defaults = defaults;
        _saved = [NSMutableOrderedSet orderedSet];
        _session = [NSMutableDictionary dictionary];
        _unique = [NSMutableDictionary dictionary];
        _ambiguous = [NSMutableSet set];
        id stored = [defaults objectForKey:shortcutsKey];
        if ([stored isKindOfClass:NSArray.class]) {
            for (NSArray *entry in stored) {
                if (![entry isKindOfClass:NSArray.class] || entry.count < 1 || entry.count > 2 ||
                    !nonempty(entry.firstObject) || !nonempty(entry.lastObject)) continue;
                [_saved addObject:entry];
            }
        }
    }
    return self;
}

- (void)save {
    if (_saved.count) [_defaults setObject:_saved.array forKey:shortcutsKey];
    else [_defaults removeObjectForKey:shortcutsKey];
}

- (void)observeItems:(NSArray<SlotInfo *> *)items {
    for (NSArray *target in _session.allKeys)
        if (_session[target].terminated) [_session removeObjectForKey:target];
    for (NSArray *key in _unique.allKeys)
        if ([_unique[key].lastObject isTerminated]) [_unique removeObjectForKey:key];
    NSMutableDictionary<NSString *, NSMutableDictionary<NSArray *, SlotInfo *> *> *groups = [NSMutableDictionary dictionary];
    for (SlotInfo *item in items) {
        if (!eligible(item)) continue;
        if (!groups[item->bundle]) groups[item->bundle] = [NSMutableDictionary dictionary];
        groups[item->bundle][exactTarget(item)] = item;
    }
    NSUInteger previousCount = _saved.count;
    for (NSString *bundle in groups) {
        NSArray<SlotInfo *> *group = groups[bundle].allValues;
        NSCountedSet *names = [NSCountedSet set];
        pid_t pid = group.firstObject->owner.processIdentifier;
        BOOL complete = YES;
        for (SlotInfo *item in group) {
            if (item->siblings > 1 || group.count > 1) [_ambiguous addObject:@[bundle]];
            if (item->siblings != group.count || pid != item->owner.processIdentifier) complete = NO;
            [names addObject:identity(item)];
        }
        // A tray-only snapshot can omit visible siblings. It cannot prove uniqueness
        // for a new target or invalidate a complete scan of the same exact target.
        for (SlotInfo *item in group) {
            NSArray *key = identity(item);
            if ([names countForObject:key] > 1) {
                [_ambiguous addObject:key];
                [_saved removeObject:key];
                [_unique removeObjectForKey:key];
            } else if (complete && ![_ambiguous containsObject:key]) {
                _unique[key] = @[exactTarget(item), @(item->siblings), item->owner];
            }
        }
    }
    if (previousCount != _saved.count) [self save];
}

- (NSArray *)persistentKey:(SlotInfo *)item {
    NSArray *key = identity(item);
    if ([_ambiguous containsObject:key] || !nonempty(key.lastObject)) return nil;
    if (item->siblings == 1) return key;
    NSArray *proof = _unique[key];
    if (![proof.firstObject isEqual:exactTarget(item)] || [proof.lastObject isTerminated]) return nil;
    if (!item->siblings) return [_saved containsObject:key] ? key : nil;
    return [proof[1] unsignedIntegerValue] == item->siblings ? key : nil;
}

- (BOOL)isPersistent:(SlotInfo *)item {
    return eligible(item) && [self persistentKey:item] != nil;
}

- (BOOL)contains:(SlotInfo *)item {
    if (!eligible(item)) return NO;
    NSRunningApplication *owner = _session[exactTarget(item)];
    if (owner && !owner.terminated) return YES;
    NSArray *key = [self persistentKey:item];
    return key && [_saved containsObject:key];
}

- (BOOL)setVisible:(BOOL)visible forItem:(SlotInfo *)item {
    if (!eligible(item)) return NO;
    NSArray *key = [self persistentKey:item];
    if (visible && !key) _session[exactTarget(item)] = item->owner;
    else [_session removeObjectForKey:exactTarget(item)];
    if (!key || [_saved containsObject:key] == visible) return YES;
    if (visible) [_saved addObject:key];
    else [_saved removeObject:key];
    [self save];
    return YES;
}
@end

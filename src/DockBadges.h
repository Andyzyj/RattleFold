#pragma once
#import <Foundation/Foundation.h>

NSString *tray_badge_text(id value);

// An empty string clears a known badge. A missing key leaves the prior state alone.
NSDictionary<NSString *, NSString *> *tray_dock_badges(NSSet<NSString *> *bundleIDs);

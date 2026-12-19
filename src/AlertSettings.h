#pragma once
#import <AppKit/AppKit.h>

void tray_add_alert_settings(NSMenu *menu, void (^changed)(void));
BOOL tray_alerts_enabled(void);
NSInteger tray_alert_seconds(void);

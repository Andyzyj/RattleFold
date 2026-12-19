#pragma once
#import <AppKit/AppKit.h>

void tray_add_login_item(NSMenu *menu);
int tray_login_command(NSArray<NSString *> *args);

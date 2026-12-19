#import <AppKit/AppKit.h>

static NSImage *menu_artwork(NSBundle *bundle, NSString *name) {
    NSImage *image = [bundle imageForResource:name];
    if (!image) {
        return nil;
    }
    NSSize size = image.size;
    if (size.width < 2 || size.height < 2 || size.width > 96 || size.height > 48) {
        return nil;
    }

    NSData *data = image.TIFFRepresentation;
    NSBitmapImageRep *bitmap = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
    if (!bitmap.hasAlpha || bitmap.pixelsWide < 2 || bitmap.pixelsHigh < 2) {
        return nil;
    }

    NSInteger clear = 0;
    NSInteger drawn = 0;
    for (NSInteger row = 0; row < 12; row++) {
        NSInteger y = (2 * row + 1) * bitmap.pixelsHigh / 24;
        for (NSInteger column = 0; column < 12; column++) {
            NSInteger x = (2 * column + 1) * bitmap.pixelsWide / 24;
            CGFloat alpha = [bitmap colorAtX:x y:y].alphaComponent;
            clear += alpha < 0.1;
            drawn += alpha > 0.35;
        }
    }
    return clear >= 9 && drawn > 0 ? image : nil;
}

NSImage *tray_artwork(NSRunningApplication *app, NSString *slotName, NSString **source) {
    (void)slotName;
    NSURL *url = app.bundleURL;
    NSBundle *bundle = url.isFileURL ? [NSBundle bundleWithURL:url] : nil;
    NSString *identifier = bundle.bundleIdentifier;
    NSDictionary *overrides = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"MenuBarArtwork"];
    NSString *preferred = identifier ? overrides[identifier] : nil;
    if (![preferred isKindOfClass:NSString.class] || !preferred.length ||
        ![preferred.lastPathComponent isEqual:preferred] || [preferred hasPrefix:@"."]) preferred = nil;

    NSArray<NSString *> *names = @[
        @"MenuBarIconTemplate", @"MenuBarTemplate", @"MenubarIconTemplate", @"StatusItemIconTemplate",
        @"StatusItemTemplate", @"StatusBarIconTemplate", @"StatusBarTemplate", @"TrayIconTemplate",
        @"TrayTemplate", @"StatusIcon", @"MenuBarIcon", @"menuBarIcon", @"menubarIcon", @"menubar_icon",
        @"MenuBarImage", @"StatusItemIcon", @"statusItemIcon", @"StatusBarIcon", @"statusBarIcon",
        @"status_bar_icon", @"TrayIcon", @"trayIcon", @"tray_icon"
    ];
    if (preferred) {
        names = [@[preferred] arrayByAddingObjectsFromArray:names];
    }
    if (bundle) {
        for (NSString *name in names) {
            NSImage *image = menu_artwork(bundle, name);
            if (!image) {
                continue;
            }
            if ([name isEqual:preferred]) {
                image = [image copy];
                image.template = YES;
            }
            if (source) {
                NSString *kind = image.isTemplate ? @"菜单栏模板资源" : @"菜单栏图标资源";
                *source = [NSString stringWithFormat:@"%@ · %@", kind, name];
            }
            return image;
        }
    }

    NSImage *image = app.icon;
    if (source) {
        *source = image ? @"应用图标" : @"图标不可用";
    }
    return image;
}

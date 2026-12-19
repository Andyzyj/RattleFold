#import "Items.h"

// Use the test process's own status item and defaults, with the manager stopped.
static void settle(void) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:0.8];
    while (limit.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:limit];
}

static int additionalWidth(int *boundary) {
    settle();
    tray_scan();
    int width = 0, toggles = 0;
    for (int kind; (kind = tray_next()) != End;) {
        if (kind == Toggle) { toggles++; *boundary = tray_left(); }
        if (kind == Divider) width += tray_left() - tray_right();
    }
    return toggles == 1 ? width : -1;
}

int main(void) {
    @autoreleasepool {
        if (tray_conflict()) { fputs("Quit the active menu bar manager before the spacing test.\n", stderr); return 73; }
        if (!tray_begin()) return 1;
        tray_scan();
        int anchor = 0;
        for (int kind; (kind = tray_next()) != End;)
            if (kind == System || kind == Pinned || kind == Unresolved) anchor = MAX(anchor, tray_left());
        if (anchor <= 0) { tray_end(); return 2; }
        tray_place(anchor);
        tray_show(Ready, 0);
        int boundary = 0, result = 0;
        for (int i = 0; i <= 2; ++i) {
            int width = additionalWidth(&boundary);
            printf("Extra status width after %d cycle(s): %d pt.\n", i, width);
            if (width || tray_expect(boundary) != 1) { result = 1; break; }
            if (i == 2) break;
            BOOL expected = tray_entries().count != 0;
            tray_show(Folded, 0);
            settle();
            if (expected && !tray_intact()) {
                fputs("A native item crossed the intended boundary.\n", stderr);
                result = 1;
            }
            tray_show(Ready, 0);
            if (result) break;
        }
        tray_end();
        return result;
    }
}

#pragma once

// These values cross the C ABI to the freestanding Rattle controller.
enum Slot { End, Application, System, LiveIndicator, Unresolved, Toggle, Divider, Pinned };
enum Action { Click = 1, Reposition, Confirm, Verify, LayoutChanged, Quit, Conflict, Settled, Arrange, Closed, Activate, Invoke, Finished, Organize, Moved };
enum View { Ready, Folded, PlaceManually, Reversed, SystemOnLeft, Uncertain, Empty, Restored, PinnedOnLeft, CheckAlignment, Panel, UnableToOpen, Invoking, Moving };

int tray_conflict(void);
int tray_foreign(void);
int tray_command(void);
int tray_begin(void);
void tray_end(void);
int tray_wait(void);
void tray_edit(void);
void tray_present(int columns);
int tray_activate(void);
int tray_saved(void);
void tray_place(int offset);
void tray_show(int view, int explain);
void tray_report(int anchor, int system, int app, int unknown, int toggle, int divider);
void tray_busy(int pid);

void tray_scan(void);
int tray_next(void);
int tray_center(void);
int tray_left(void);
int tray_right(void);
int tray_adjust(int current, int target);
int tray_overflow(void);
int tray_expect(int divider);
int tray_intact(void);

#ifdef __OBJC__
@class NSString, NSScreen;
extern NSString *const ToggleName;
extern NSString *const DividerName;
int tray_own_at(int center, NSScreen *screen);
#endif

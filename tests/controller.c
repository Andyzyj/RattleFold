#include "Tray.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { enum Slot kind; int center; const char *bundle; } Row;
static const Row desktop[] = {
    {System, 70, NULL}, {Pinned, 404, "org.example.monitor"},
    {Toggle, 440, NULL}, {Divider, 470, NULL},
    {Application, 505, "example.app"}, {LiveIndicator, 550, NULL}, {End, 0, NULL}
};
static Row items[sizeof(desktop) / sizeof(Row)];
static int sample, cursor, events, protected, intact = 1, saved;
static int view, explained, placed, placements;

static void check(int pass, const char *reason) {
    if (!pass) {
        fprintf(stderr, "Controller case %d, event %d, view %d: %s\n", sample, events, view, reason);
        exit(1);
    }
}

int tray_command(void) { return 0; }
int tray_conflict(void) { return 0; }
void tray_busy(int pid) { (void)pid; check(0, "unexpected conflict"); }
int tray_begin(void) {
    sample = atoi(getenv("SCENARIO"));
    memcpy(items, desktop, sizeof(desktop));
    switch (sample) {
        case 1: break;
        case 2: items[0].center = 520; break;
        case 3: items[1].center = 510; saved = 1; break;
        case 4: items[3].center = 430; break;
        case 5: items[4].center = 422; saved = 1; break;
        case 6: items[4].kind = Unresolved; break;
        case 7: intact = 0; break;
        case 8: items[1].kind = Application; break;
        case 9: saved = 1; break;
        case 10: items[2].kind = Unresolved; break;
        case 12: case 13: case 14: case 15: case 18: case 19: case 20: case 22: break;
        case 11: items[2].center = 486; items[3].center = 516; break;
        case 16: case 21: items[4].kind = End; break;
        case 17: items[1].kind = System; break;
        default: check(0, "unknown case");
    }
    return 1;
}
int tray_saved(void) { return saved; }
void tray_place(int offset) { placed = offset; placements++; }
void tray_scan(void) { cursor = -1; protected = 0; }
int tray_next(void) { return items[++cursor].kind; }
int tray_center(void) { return items[cursor].center; }
int tray_left(void) { return tray_center() + 17; }
int tray_right(void) { return tray_center() - 19; }
int tray_adjust(int current, int target) {
    check(current == 467 && target == 421, "wrong alignment feedback");
    items[2].center = 440;
    items[3].center = 470;
    return 1;
}
int tray_overflow(void) { return sample == 21; }
int tray_expect(int divider) { protected = divider; return 1; }
int tray_intact(void) {
    check(protected == 470, "incorrect verification boundary");
    return intact;
}
void tray_report(int a, int b, int c, int d, int e, int f) {
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f;
    check(0, "unexpected inspection");
}
static int panels, activated, editors;
void tray_edit(void) { ++editors; }
void tray_present(int columns) { check(columns == 3 && (view == Panel || view == Folded), "wrong tray presentation"); if (view == Panel) panels++; }
int tray_activate(void) { ++activated; return sample != 15; }
void tray_show(int state, int explain) { view = state; explained = explain; }
int tray_wait(void) {
    ++events;
    if (sample == 22) {
        if (events == 1) return Settled;
        if (events == 2) { check(view == Folded, "activity needs a folded row"); return Activate; }
        if (events == 3) { check(view == Invoking && !activated, "activate outside the grid"); return Invoke; }
        if (events == 4) { check(view == Invoking && activated == 1, "activate once"); return Finished; }
        check(view == Folded && !panels, "activity must not change persistent placement");
        return Quit;
    }
    if (sample == 21) {
        if (events == 1) return Settled;
        check(view == Folded, "verified offscreen AX items must be reachable");
        return Quit;
    }
    if (sample >= 18) {
        if (events == 1) return Settled;
        if (events == 2) return sample == 19 ? Click : Organize;
        if (sample == 19 && events == 3) return Organize;
        if (!editors) check(0, "editor did not open");
        if (events == (sample == 19 ? 4 : 3)) {
            check(view == Folded && editors == 1, "organizer must keep the tray folded");
            return Arrange;
        }
        if (view == Moving) {
            check(events <= 5, "move loop");
            if (sample == 20) items[4].center = 400;
            return Moved;
        }
        check(view == (sample == 20 ? Empty : Folded) && !explained, "wrong result after local move");
        return Quit;
    }
    if (sample == 16 || sample == 17) {
        if (events == 1) return Settled;
        if (sample == 16 && events == 2) {
            check(view == Empty, "no applications at login");
            items[4] = desktop[4];
            return Settled;
        }
        check(view == Folded && placements == 1, "late app or system-only placement did not fold");
        return Quit;
    }
    if (sample >= 12) {
        if (events == 1) return Settled;
        if (events == 2) { check(view == Folded, "did not fold automatically"); return Click; }
        if (events == 3) {
            check(view == Panel && panels == 1, "expected a three-column tray");
            if (sample == 12) return Closed;
            if (sample == 13) return Click;
            return Activate;
        }
        if (sample >= 14 && events == 4) {
            check(view == Invoking && activated == 0, "menu bar must settle before activation");
            return Invoke;
        }
        if (sample == 14 && events == 5) {
            check(view == Invoking && activated == 1, "wrong activation count");
            return Finished;
        }
        int end = sample == 14 ? 6 : sample == 15 ? 5 : 4;
        if (events == end) {
            check(view == (sample == 15 ? UnableToOpen : Folded), "wrong result after dismissal");
            check(activated == (sample >= 14), "unexpected number of activations");
            return Arrange;
        }
        check(view == Moving && events == end + 1, "arrangement mode missing");
        return Quit;
    }
    if (sample == 11) {
        if (events == 1 || events == 2) return Settled;
        check(view == Folded && items[2].center == 440, "did not align after settling");
        return Quit;
    }
    if (events == 1) {
        check(placements == 1, "missing initial placement");
        check(placed == (saved ? -1 : sample == 8 ? 87 : sample == 2 ? 537 : 421), "wrong anchor or saved position discarded");
        check(view == Ready, "system-only placement must not require a third-party anchor");
        return sample == 9 ? Reposition : Click;
    }
    if (events == 2) {
        const int expected[] = {0, Folded, SystemOnLeft, PinnedOnLeft, Reversed, Empty,
                                Uncertain, Folded, Folded, Ready, Reversed};
        check(view == expected[sample], "wrong outcome");
        if (sample == 9) {
            check(placed == -1 && placements == 2, "late launch discarded a manual position");
            return Quit;
        }
        if (view == Folded) return Verify;
        check(explained, "a refused action must explain how to recover");
        return sample == 6 ? Confirm : Quit;
    }
    if (events == 3) {
        if (sample == 7) {
            check(view == Restored && explained, "failed verification must expand");
            return Quit;
        }
        check(view == Folded, "premature expansion");
        return sample == 8 ? LayoutChanged : Arrange;
    }
    check(view == (sample == 8 ? Ready : Moving) && events == 4, "did not expand");
    return Quit;
}
void tray_end(void) {
    check(events >= 2 && view == Ready, "quit did not restore icons");
    printf("PASS %d\n", sample);
    fflush(stdout);
}

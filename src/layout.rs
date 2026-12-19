unsafe extern "C" {
    fn tray_scan();
    fn tray_next() -> i32;
    fn tray_center() -> i32;
    fn tray_left() -> i32;
    fn tray_right() -> i32;
    fn tray_adjust(current: i32, target: i32) -> i32;
    fn tray_overflow() -> i32;
    fn tray_expect(divider: i32) -> i32;
    fn tray_report(anchor: i32, system: i32, app: i32, unknown: i32, toggle: i32, divider: i32);
}

const PINNED: i32 = 7;
const SYSTEM: i32 = 2;
const INDICATOR: i32 = 3;
const UNKNOWN: i32 = 4;
const TOGGLE: i32 = 5;
const DIVIDER: i32 = 6;

pub const READY: i32 = 0;
pub const FOLDED: i32 = 1;
pub const MANUAL: i32 = 2;
const REVERSED: i32 = 3;
const SYSTEM_LEFT: i32 = 4;
const UNCERTAIN: i32 = 5;
pub const EMPTY: i32 = 6;
pub const RESTORED: i32 = 7;
const PINNED_LEFT: i32 = 8;
const CHECK_ALIGNMENT: i32 = 9;
pub const PANEL: i32 = 10;
pub const UNABLE_TO_OPEN: i32 = 11;
pub const INVOKING: i32 = 12;
pub const MOVING: i32 = 13;
pub const ADJUSTING: i32 = 14;

// Distances grow from the right edge. Zero means no such item was observed.
struct Layout {
    pinned: i32, system: i32, app: i32, unknown: i32, toggle: i32, divider: i32, right: i32,
}

fn farther(a: i32, b: i32) -> i32 {
    if a > b { return a; }
    b
}

fn read() -> Layout {
    let mut bar = Layout { pinned: 0, system: 0, app: 0, unknown: 0, toggle: 0, divider: 0, right: 0 };
    unsafe { tray_scan(); }
    loop {
        let kind = unsafe { tray_next() };
        if kind == 0 { break; }
        let center = unsafe { tray_center() };
        if kind == TOGGLE {
            bar.toggle = center;
            bar.right = unsafe { tray_right() };
            // The exposed row uses the toggle's left edge as the boundary.
            if bar.divider == 0 { bar.divider = unsafe { tray_left() }; }
        } else if kind == DIVIDER {
            bar.divider = center;
        } else if kind == SYSTEM {
            bar.system = farther(bar.system, unsafe { tray_left() });
        } else if kind == INDICATOR {
            // The system moves the live audio/video indicator to the visible edge.
            continue;
        } else if kind == PINNED {
            bar.pinned = farther(bar.pinned, unsafe { tray_left() });
        } else if kind == UNKNOWN {
            bar.unknown = farther(bar.unknown, center);
        } else {
            bar.app = farther(bar.app, center);
        }
    }
    bar
}

pub fn anchor() -> i32 {
    let Layout { pinned, system, app: _, unknown: _, toggle: _, divider: _, right: _ } = read();
    farther(system, pinned)
}

pub fn report() {
    let Layout { pinned, system, app, unknown, toggle, divider, right: _ } = read();
    unsafe { tray_report(pinned, system, app, unknown, toggle, divider); }
}

fn position(toggle: i32, divider: i32, pinned: i32, system: i32) -> i32 {
    if toggle <= 0 || divider <= toggle { return REVERSED; }
    if system >= divider { return SYSTEM_LEFT; }
    if pinned >= divider { return PINNED_LEFT; }
    READY
}

pub fn check_position() -> i32 {
    let Layout { pinned, system, app: _, unknown: _, toggle, divider, right } = read();
    let target = farther(system, pinned);
    if target > 0 && right > 0 && right != target {
        let result = unsafe { tray_adjust(right, target) };
        if result > 0 { return ADJUSTING; }
        if result < 0 { return CHECK_ALIGNMENT; }
    }
    position(toggle, divider, pinned, system)
}

pub fn collapse(confirmed: bool) -> i32 {
    let Layout { pinned, system, app, unknown, toggle, divider, right: _ } = read();
    let reason = position(toggle, divider, pinned, system);
    if reason != READY { return reason; }
    if unknown > divider && !confirmed { return UNCERTAIN; }
    if farther(app, unknown) <= divider {
        if unsafe { tray_overflow() } == 0 { return EMPTY; }
    }
    let safety = unsafe { tray_expect(divider) };
    if safety == 0 { return SYSTEM_LEFT; }
    if safety < 0 { return PINNED_LEFT; }
    FOLDED
}

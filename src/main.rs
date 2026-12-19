mod layout;

unsafe extern "C" {
    fn tray_conflict() -> i32;
    fn tray_busy(pid: i32);
    fn tray_command() -> i32;
    fn tray_begin() -> i32;
    fn tray_end();
    fn tray_wait() -> i32;
    fn tray_edit();
    fn tray_present(columns: i32);
    fn tray_activate() -> i32;
    fn tray_saved() -> i32;
    fn tray_place(offset: i32);
    fn tray_show(view: i32, explain: i32);
    fn tray_intact() -> i32;
    fn exit(status: i32);
}

const CLICK: i32 = 1;
const REPOSITION: i32 = 2;
const CONFIRM: i32 = 3;
const VERIFY: i32 = 4;
const LAYOUT_CHANGED: i32 = 5;
const QUIT: i32 = 6;
const CONFLICT: i32 = 7;
const SETTLED: i32 = 8;
const ARRANGE: i32 = 9;
const CLOSED: i32 = 10;
const ACTIVATE: i32 = 11;
const INVOKE: i32 = 12;
const FINISHED: i32 = 13;
const ORGANIZE: i32 = 14;
const MOVED: i32 = 15;
const COLUMNS: i32 = 3;

fn place() -> i32 {
    if unsafe { tray_saved() } != 0 {
        unsafe { tray_place(-1); }
        return layout::READY;
    }
    let anchor = layout::anchor();
    unsafe { tray_place(anchor); }
    if anchor == 0 { return layout::MANUAL; }
    layout::READY
}

fn main() {
    let command = unsafe { tray_command() };
    if command == 1 {
        layout::report();
        return;
    }
    let conflict = unsafe { tray_conflict() };
    if conflict != 0 {
        unsafe { tray_busy(conflict); exit(73); }
        return;
    }
    if command == 2 { return; }
    if unsafe { tray_begin() } == 0 {
        unsafe { exit(1); }
        return;
    }

    let mut view = place();
    unsafe { tray_show(view, 0); }
    loop {
        let event = unsafe { tray_wait() };
        let mut explain = 0;
        if event == QUIT || event == CONFLICT { break; }
        let tucked = view == layout::FOLDED || view == layout::PANEL;
        if event == ORGANIZE || (view == layout::EMPTY && event == CLICK) {
            if view == layout::PANEL {
                view = layout::FOLDED;
                unsafe { tray_show(view, 0); }
            }
            if view != layout::MOVING && view != layout::INVOKING { unsafe { tray_edit(); } }
            continue;
        }
        if event == LAYOUT_CHANGED {
            view = layout::READY;
        } else if view == layout::MOVING {
            if event != MOVED { continue; }
            view = layout::collapse(false);
        } else if event == ARRANGE {
            view = layout::MOVING;
        } else if event == CLICK || event == CONFIRM {
            if view == layout::FOLDED {
                view = layout::PANEL;
            } else if view == layout::PANEL {
                view = layout::FOLDED;
            } else {
                view = layout::collapse(event == CONFIRM);
                if view != layout::FOLDED { explain = 1; }
            }
        } else if event == CLOSED && view == layout::PANEL {
            view = layout::FOLDED;
        } else if event == ACTIVATE && tucked {
            // Native menus open at their status item's actual position, including offscreen.
            view = layout::INVOKING;
        } else if event == INVOKE && view == layout::INVOKING {
            if unsafe { tray_activate() } != 0 { continue; }
            view = layout::UNABLE_TO_OPEN;
        } else if event == FINISHED && view == layout::INVOKING {
            view = layout::collapse(false);
        } else if event == REPOSITION {
            if tucked { unsafe { tray_show(layout::READY, 0); } }
            view = place();
        } else if event == SETTLED && view == layout::EMPTY {
            view = layout::collapse(false);
        } else if event == SETTLED && view == layout::READY {
            view = layout::check_position();
            if view == layout::ADJUSTING {
                view = layout::READY;
            } else if view == layout::READY {
                view = layout::collapse(false);
            }
        } else if event == VERIFY && tucked {
            if unsafe { tray_intact() } != 0 { continue; }
            view = layout::RESTORED;
            explain = 1;
        } else {
            continue;
        }
        unsafe { tray_show(view, explain); }
        if view == layout::PANEL || view == layout::FOLDED { unsafe { tray_present(COLUMNS); } }
    }
    unsafe { tray_show(layout::READY, 0); tray_end(); }
}

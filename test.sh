#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh --test
export TMPDIR="$PWD/build/check/tmp" CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
cc=(xcrun clang -Wall -Wextra -Werror -Isrc)
out=build/tests
mkdir -p "$out"
"${cc[@]}" -fobjc-arc -framework Foundation tests/conflict.m src/Conflict.m -o "$out/conflict"
"$out/conflict"
"${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices tests/target.m -o "$out/target"
"$out/target"
run_fixture() {
    local name=$1 total=$2 result
    shift 2
    local lib="@executable_path/$name.dylib"
    "${cc[@]}" -dynamiclib -Wl,-reexport-lSystem -install_name "$lib" "$@" -o "$out/$name.dylib"
    cp build/check/tray.raw "$out/$name"
    xcrun install_name_tool -change /usr/lib/libSystem.B.dylib "$lib" "$out/$name"
    codesign --force --sign - "$out/$name"
    for ((scenario=1; scenario<=total; ++scenario)); do
        result=$(SCENARIO=$scenario "$out/$name") && [[ "$result" == "PASS $scenario" ]] || {
            echo "$name scenario $scenario failed" >&2; exit 1
        }
    done
    echo "Rattle $name fixtures passed."
}
run_fixture controller 22 tests/controller.c
run_fixture visibility 11 -fobjc-arc -framework AppKit -framework ApplicationServices tests/visibility.m
"${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices tests/observe.m -o "$out/observe"
"${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices -framework ServiceManagement tests/{events,extras}.m src/{AppKit,Slots,Conflict,Grid,Artwork,Login,Organizer,Presentation,Relocate,Activity,Unread,Indicators,Shortcuts,ActivitySignals,AlertSettings,DockBadges}.m -o "$out/events"
"$out/events"
"${cc[@]}" -fobjc-arc -framework AppKit tests/organizer.m src/Organizer.m -o "$out/organizer"
"$out/organizer"
"${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices tests/relocate.m -o "$out/relocate"
"$out/relocate"
for pair in shortcuts:Shortcuts activity:Unread alertsettings:AlertSettings dockbadges:DockBadges signals:DockBadges; do
    name=${pair%:*}
    "${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices "tests/$name.m" "src/${pair#*:}.m" -o "$out/$name"
    "$out/$name"
done
if [[ ${1:-} == --live || ${1:-} == --bench ]]; then
    build/check/AppStage/Contents/MacOS/RattleFold --inspect
    "${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices tests/live.m -o "$out/live"
    args=("$PWD/build/RattleFold.app")
    if [[ $1 == --bench ]]; then args+=(--bench); fi
    "$out/live" "${args[@]}"
fi

if [[ ${1:-} == --spacing ]]; then
    "${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices -framework ServiceManagement \
        tests/spacing.m src/{AppKit,Slots,Conflict,Grid,Artwork,Extras,Login,Organizer,Presentation,Relocate,Activity,Unread,Indicators,Shortcuts,ActivitySignals,AlertSettings,DockBadges}.m -o "$out/spacing"
    "$out/spacing"
fi

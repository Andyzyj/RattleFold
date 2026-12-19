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
run_fixture controller 17 tests/controller.c
run_fixture visibility 8 -fobjc-arc -framework AppKit -framework ApplicationServices tests/visibility.m
"${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices tests/observe.m -o "$out/observe"
"${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices -framework ServiceManagement tests/{events,extras}.m src/{AppKit,Slots,Conflict,Grid,Artwork,Login}.m -o "$out/events"
"$out/events"
if [[ ${1:-} == --live ]]; then
    build/check/AppStage/Contents/MacOS/RattleFold --inspect
    "${cc[@]}" -fobjc-arc -framework AppKit -framework ApplicationServices tests/live.m -o "$out/live"
    "$out/live" "$PWD/build/RattleFold.app"
fi

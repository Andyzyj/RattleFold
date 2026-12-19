#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z ${RATTLE:-} && -f .rattle-path ]]; then RATTLE=$(<.rattle-path); fi
RATTLE=${RATTLE:-$(command -v rattle || true)}
[[ -f "$RATTLE" && -x "$RATTLE" ]] || { echo "Set RATTLE to the Rattle compiler path or add rattle to PATH." >&2; exit 1; }
out=build
identity=-
if [[ ${1:-} == --test ]]; then
    out=build/check
elif [[ -f .rattlefold-signing ]]; then
    identity=$(<.rattlefold-signing)
    if [[ ! "$identity" =~ ^[0-9a-fA-F]{40}$ ]]; then
        echo "Expected a code signing certificate fingerprint in .rattlefold-signing." >&2
        exit 1
    fi
fi
export TMPDIR="$PWD/$out/tmp" CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
app="$out/AppStage"
release="$out/RattleFold.app"
# Losing a machine-local setting must not replace a signed app with an ad-hoc build.
if [[ "$out" == build && "$identity" == - && -f "$release/Contents/MacOS/RattleFold" ]]; then
    if ! codesign -dv "$release" 2>&1 | grep '^Signature=adhoc$' >/dev/null; then
        echo "Restore .rattlefold-signing before updating the existing signed application." >&2
        exit 1
    fi
fi
inputs() {
    { printf '%s\n' "$identity"; shasum -a 256 build.sh src/* "$RATTLE"; } | shasum -a 256 | cut -c1-64
}
verify_app() {
    codesign --verify --deep "$1" || return 1
    if [[ "$identity" != - ]]; then
        local requirement="certificate leaf = H\"$identity\""
        codesign --verify "-R=identifier \"org.rattlefold.RattleFold\" and $requirement" "$1" || return 1
        codesign --verify "-R=$requirement" "$1/Contents/Frameworks/TrayKit.dylib" || return 1
    fi
}
# Reuse an unchanged, verified bundle without touching its signature.
if [[ "$out" == build && -f "$out/inputs" && -x "$release/Contents/MacOS/RattleFold" ]] &&
   [[ "$(cat "$out/inputs")" == "$(inputs)" ]] && verify_app "$release"; then
    printf '%s\n' "$PWD/$release"
    exit 0
fi
exe="$app/Contents/MacOS/RattleFold"
kit="$app/Contents/Frameworks/TrayKit.dylib"
install_path='@executable_path/../Frameworks/TrayKit.dylib'
mkdir -p "$TMPDIR" "$CLANG_MODULE_CACHE_PATH" "$(dirname "$exe")" "$(dirname "$kit")"
plutil -lint src/Info.plist
cp src/Info.plist "$app/Contents/Info.plist"
"$RATTLE" mir --crate-name tray --output "$out/tray.mir" src/main.rs
"$RATTLE" arm64-link --unproved --crate-name tray --output "$out/tray.raw" "$out/tray.mir"

# Rattle binds every C import to libSystem. Re-export it alongside our AppKit functions.
xcrun clang -arch arm64 -mmacosx-version-min=15.0 -fobjc-arc -Wall -Wextra -Werror -O2 \
    -dynamiclib -install_name "$install_path" -Wl,-reexport-lSystem \
    -framework AppKit -framework ApplicationServices -framework ServiceManagement src/{AppKit,Slots,Conflict,Grid,Artwork,Extras,Login,Organizer,Presentation,Relocate,Activity,Unread,Indicators,Shortcuts,ActivitySignals,AlertSettings,DockBadges}.m -o "$kit"
cp "$out/tray.raw" "$out/tray.linked"
xcrun install_name_tool -change /usr/lib/libSystem.B.dylib "$install_path" "$out/tray.linked"
mv "$out/tray.linked" "$exe"
# A successful organizer operation must never depend on posting input or moving the pointer.
imports=$(xcrun dyld_info -imports "$exe" "$kit")
if grep -E '_(CGEvent(Post|CreateMouseEvent)|CGPost(Mouse|Keyboard|ScrollWheel)Event|CGWarpMouseCursorPosition|CGDisplayMoveCursorToPoint|CGAssociateMouseAndMouseCursorPosition|CGDisplay(Hide|Show)Cursor|CG(Preflight|Request)PostEventAccess|AXUIElementPostKeyboardEvent|IOHIDPostEvent)' <<< "$imports" >&2; then
    echo "RattleFold cannot control the system pointer or synthesize input." >&2
    exit 1
fi
codesign --force --timestamp=none --sign "$identity" "$kit"
codesign --force --timestamp=none --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
verify_app "$app"
if [[ "$out" == build ]]; then
    # File Provider adds FinderInfo to .app directories in Documents. Sign before giving it that extension.
    mkdir -p "$release"
    ditto --noextattr "$app" "$release"
    verify_app "$release"
    inputs > "$out/inputs"
    printf '%s\n' "$PWD/$release"
fi

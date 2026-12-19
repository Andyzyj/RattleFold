#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z ${RATTLE:-} && -f .rattle-path ]]; then RATTLE=$(<.rattle-path); fi
RATTLE=${RATTLE:-$(command -v rattle || true)}
[[ -f "$RATTLE" && -x "$RATTLE" ]] || { echo "Set RATTLE to the Rattle compiler path or add rattle to PATH." >&2; exit 1; }
out=build
if [[ ${1:-} == --test ]]; then out=build/check; fi
export TMPDIR="$PWD/$out/tmp" CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
app="$out/AppStage"
release="$out/RattleFold.app"
inputs() {
    shasum -a 256 build.sh src/* "$RATTLE" | shasum -a 256 | cut -c1-64
}
# An unchanged ad-hoc build should keep the identity the user authorized.
if [[ "$out" == build && -f "$out/inputs" && -x "$release/Contents/MacOS/RattleFold" ]] &&
   [[ "$(cat "$out/inputs")" == "$(inputs)" ]] && codesign --verify --deep "$release"; then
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
    -framework AppKit -framework ApplicationServices -framework ServiceManagement src/{AppKit,Slots,Conflict,Grid,Artwork,Extras,Login}.m -o "$kit"
cp "$out/tray.raw" "$out/tray.linked"
xcrun install_name_tool -change /usr/lib/libSystem.B.dylib "$install_path" "$out/tray.linked"
mv "$out/tray.linked" "$exe"
codesign --force --sign - "$kit"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ "$out" == build ]]; then
    # File Provider adds FinderInfo to .app directories in Documents. Sign before giving it that extension.
    mkdir -p "$release"
    ditto --noextattr "$app" "$release"
    codesign --verify --deep "$release"
    inputs > "$out/inputs"
    printf '%s\n' "$PWD/$release"
fi

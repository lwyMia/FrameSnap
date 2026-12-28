#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d "${TMPDIR:-/tmp}/framesnap-build.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/FrameSnap.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
bash Tools/compiler.sh Sources/Media.swift Sources/ShareGIF.swift Sources/GIFPasteboard.swift Sources/Permission.swift Sources/Annotations.swift Tests/main.swift -o "$work/tests"
"$work/tests"
bash Tools/compiler.sh Tools/Icon.swift -o "$work/icon"
"$work/icon" "$app/Contents/Resources/FrameSnap.icns"
cp Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
if [[ "${FRAMESNAP_UNIVERSAL:-0}" == 1 ]]; then
    for arch in arm64 x86_64; do
        FRAMESNAP_ARCH="$arch" bash Tools/compiler.sh -O Sources/*.swift -o "$work/$arch"
    done
    lipo -create "$work/arm64" "$work/x86_64" -output "$app/Contents/MacOS/FrameSnap"
else
    bash Tools/compiler.sh -O Sources/*.swift -o "$app/Contents/MacOS/FrameSnap"
fi
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
dest="${FRAMESNAP_BUILD_DIR:-dist/$version}"
if [ -e "$dest/FrameSnap.app" ]; then dest="$(mktemp -d "$dest-XXXXXXXX")"; fi
mkdir -p "$dest"
ditto "$app" "$dest/FrameSnap.app"
codesign --verify --strict "$dest/FrameSnap.app"
echo "构建完成 $(cd "$dest" && pwd)/FrameSnap.app"

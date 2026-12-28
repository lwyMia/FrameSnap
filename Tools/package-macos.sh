#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(cat VERSION)"
[[ "$version" == "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)" ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/framesnap-package.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
stage="$work/FrameSnap"
FRAMESNAP_BUILD_DIR="$stage" FRAMESNAP_UNIVERSAL=1 bash build.command
cp LICENSE "$stage/"
cp RELEASE.md "$stage/README.md"
mkdir -p dist
zipfile="dist/FrameSnap-macOS.zip"
ditto -c -k --norsrc --noextattr --keepParent "$stage" "$work/app.zip"
ditto -x -k "$work/app.zip" "$work/test"
app="$work/test/FrameSnap/FrameSnap.app"
codesign --verify --strict --verbose=2 "$app"
lipo "$app/Contents/MacOS/FrameSnap" -verify_arch arm64 x86_64
test -x "$app/Contents/MacOS/FrameSnap"
mv "$work/app.zip" "$zipfile"
shasum -a 256 "$zipfile"

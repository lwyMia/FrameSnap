#!/bin/bash
set -eu
work="$(mktemp -d "${TMPDIR:-/tmp}/framesnap.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
args=(-target "${FRAMESNAP_ARCH:-$(uname -m)}-apple-macosx14.0" -module-cache-path "${TMPDIR:-/tmp}/FrameSnap-Cache")
dir="$(dirname "$(xcrun --find swiftc)")/../include/swift"
if [ -f "$dir/module.modulemap" ] && [ -f "$dir/bridging.modulemap" ] && grep -q 'module SwiftBridging' "$dir/module.modulemap" && grep -q 'module SwiftBridging' "$dir/bridging.modulemap"; then
    dir="$(cd "$dir" && pwd -P)"
    touch "$work/empty"
    echo "{\"version\":0,\"roots\":[{\"type\":\"file\",\"name\":\"$dir/module.modulemap\",\"external-contents\":\"$work/empty\"}]}" > "$work/map.json"
    args+=(-vfsoverlay "$work/map.json" -Xcc -ivfsoverlay -Xcc "$work/map.json")
fi
xcrun swiftc "${args[@]}" "$@"

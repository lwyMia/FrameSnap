#!/bin/bash
# Build locally and install without modifying the user's preferences or captures.
set -euo pipefail
cd "$(dirname "$0")"
die() { echo "$*" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || die '需要 macOS。'
os="$(sw_vers -productVersion)"
[[ "${os%%.*}" -ge 14 ]] || die '需要 macOS 14 或更新版本。'
xcrun --find swiftc >/dev/null 2>&1 || die '请先执行 xcode-select --install 安装 Apple 命令行工具。'
dir="${FRAMESNAP_INSTALL_DIR:-/Applications}"
if [[ -z "${FRAMESNAP_INSTALL_DIR:-}" && ! -e /Applications/FrameSnap.app ]]; then
    if [[ -e "$HOME/Applications/FrameSnap.app" || ! -w /Applications ]]; then
        dir="$HOME/Applications"
    fi
fi
[[ "$dir" == /* ]] || die '安装位置需要绝对路径。'
mkdir -p "$dir"
[[ -w "$dir" ]] || die "没有写入权限，请用访达手动安装到 $dir"
target="$dir/FrameSnap.app"
id='local.framesnap.capture'
field() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }
valid() {
    [[ -d "$1" && ! -L "$1" && -x "$1/Contents/MacOS/FrameSnap" ]] &&
    [[ "$(field "$1" CFBundleIdentifier)" == "$id" ]] &&
    codesign --verify --strict "$1"
}
check_old() {
    if [[ -e "$target" || -L "$target" ]]; then
        valid "$target" || die "同名应用无法验证，保留原件并停止安装：$target"
        if [[ "$dir" == /Applications || "$dir" == "$HOME/Applications" ]]; then
            if pgrep -x FrameSnap >/dev/null; then
                die '请从菜单栏退出帧取，结束录制后再执行安装。'
            elif [[ $? != 1 ]]; then
                die '无法确认帧取是否正在运行。请退出后用访达安装。'
            fi
        fi
        local before after
        before="$(field "$target" CFBundleVersion)"
        after="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Info.plist)"
        [[ "$before" =~ ^[0-9]+$ && "$after" =~ ^[0-9]+$ && "$after" -ge "$before" ]] ||
            die '已有版本较新或版本号无法识别，停止安装。'
    fi
}
check_old
stage="$(mktemp -d "$dir/.FrameSnap-install.XXXXXXXX")"
backup=''
cleanup() {
    if [[ -n "$backup" && -d "$backup" && ! -e "$target" ]]; then
        mv "$backup" "$target" || echo "请从 $backup 恢复原应用。" >&2
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
FRAMESNAP_BUILD_DIR="$stage" bash build.command
valid "$stage/FrameSnap.app" || die '构建产物验证失败。'
check_old
if [[ -e "$target" ]]; then
    if diff -qr "$target/Contents" "$stage/FrameSnap.app/Contents" >/dev/null; then
        echo "应用内容一致，保留当前版本 $target"
        exit 0
    fi
    backup="$(mktemp -d "$dir/.FrameSnap-backup.XXXXXXXX")/FrameSnap.app"
    mv "$target" "$backup"
    echo "旧版备份 $backup"
fi
mv "$stage/FrameSnap.app" "$target"
if ! valid "$target"; then
    mv "$target" "$stage/invalid.app"
    die '安装校验失败，正在回滚。'
fi
echo "安装完成 $(field "$target" CFBundleShortVersionString)  $target"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(git rev-parse --show-toplevel)" != "$(pwd -P)" ||
      "$(git branch --show-current)" != main || -n "$(git status --porcelain)" ]]; then
    echo '需要干净的 FrameSnap 仓库和 main 分支。请先保留本地改动。' >&2
    exit 1
fi
git fetch origin main
git merge --ff-only FETCH_HEAD
[[ "$(git rev-parse HEAD)" == "$(git rev-parse FETCH_HEAD)" ]] || {
    echo '本地含有尚未上传的提交，停止安装。' >&2
    exit 1
}
exec bash install.command

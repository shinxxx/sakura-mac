#!/bin/bash
# mask 的自测：合成图（用户名的路径、识别认错的路径、文件面板、全屏、普通文字）。
# 本机有第 6 次的截图时，也用当时漏遮・漏标的原图验证（不上传这些原图）。
#   macos/tools/full-retest/mask/selftest.sh [截图文件夹]
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HERE/../../../../build/full-retest-mask"
if [ ! -x "$BIN" ] || [ "$HERE/mask.swift" -nt "$BIN" ]; then
    mkdir -p "$(dirname "$BIN")"; xcrun swiftc -O -o "$BIN" "$HERE/mask.swift" || exit 1
fi
SHOTS="${1:-$HOME/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITest/r6/shots}"
if [ -d "$SHOTS" ]; then "$BIN" --selftest "$SHOTS"; else "$BIN" --selftest; fi

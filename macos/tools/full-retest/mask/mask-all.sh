#!/bin/bash
# 上传前的截图检查：对文件夹里全部 PNG 跑 mask，遮好的放 <输出>/masked/，标记放 <输出>/flags.tsv。
#   macos/tools/full-retest/mask/mask-all.sh <截图文件夹> <输出文件夹>
# 标 PANEL（文件面板）或 FULLSCREEN（整个屏幕）的图不复制到 masked/，不能上传。MASKEDn 的图上传前要人工看一遍。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$1"; OUT="$2"
BIN="$HERE/../../../../build/full-retest-mask"
if [ ! -x "$BIN" ] || [ "$HERE/mask.swift" -nt "$BIN" ]; then
    mkdir -p "$(dirname "$BIN")"
    xcrun swiftc -O -o "$BIN" "$HERE/mask.swift" || exit 1
fi
rm -rf "$OUT/masked"; mkdir -p "$OUT/masked"
: > "$OUT/flags.tsv"
for f in "$SRC"/*.png; do
    n="$(basename "$f")"
    r="$("$BIN" "$f" "$OUT/masked/$n")"
    case "$n" in *-SCREEN.png|s57-全部.png|s26-右键.png|s52-*-after.png|s34-并排.png) case "$r" in *FULLSCREEN*) ;; *) r="FULLSCREEN${r:+,$r}" ;; esac ;; esac	# 拍到窗口外面的（screenShotCropped；后面几个是还没有 -SCREEN 时的名字）
    printf '%s\t%s\n' "$n" "$r" >> "$OUT/flags.tsv"
    case "$r" in PANEL*|*PANEL*|FULLSCREEN*) rm -f "$OUT/masked/$n" ;; esac
done

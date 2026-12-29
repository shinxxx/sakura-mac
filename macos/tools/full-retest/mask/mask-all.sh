#!/bin/bash
# 上传前的截图检查：对文件夹里全部 PNG 跑 mask，遮好的放 <输出>/masked/，标记放 <输出>/flags.tsv。
#   macos/tools/full-retest/mask/mask-all.sh <截图文件夹> <输出文件夹>
# 标 PANEL（文件面板）或 FULLSCREEN（整个屏幕）的图不复制到 masked/，不能上传。MASKEDn 的图上传前要人工看一遍。
# 一张约 0.7 秒，1300 张要 15 分钟：同时做 4 张（MASK_JOBS 可以改）
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="${MASK_BIN:-$HERE/../../../../build/full-retest-mask}"
if [ "${1:-}" = --some ]; then	# 自己叫自己：做几张，一行一张写到标准输出
    OUT="$2"; shift 2
    for f in "$@"; do
        n="$(basename "$f")"
        r="$("$BIN" "$f" "$OUT/masked/$n")"
        case "$n" in *-SCREEN.png|s57-全部.png|s26-右键.png|s52-*-after.png|s34-并排.png) case "$r" in *FULLSCREEN*) ;; *) r="FULLSCREEN${r:+,$r}" ;; esac ;; esac	# 拍到窗口外面的（screenShotCropped；后面几个是还没有 -SCREEN 时的名字）
        printf '%s\t%s\n' "$n" "$r"
        case "$r" in PANEL*|*PANEL*|FULLSCREEN*) rm -f "$OUT/masked/$n" ;; esac
    done
    exit 0
fi
SRC="$1"; OUT="$2"
if [ ! -x "$BIN" ] || [ "$HERE/mask.swift" -nt "$BIN" ]; then
    mkdir -p "$(dirname "$BIN")"
    xcrun swiftc -O -o "$BIN" "$HERE/mask.swift" || exit 1
fi
rm -rf "$OUT/masked"; mkdir -p "$OUT/masked"
printf '%s\0' "$SRC"/*.png | xargs -0 -n 8 -P "${MASK_JOBS:-4}" "$HERE/$(basename "$0")" --some "$OUT" | sort > "$OUT/flags.tsv"

#!/bin/bash
# 第 112 步（全面重测）：/Applications に入っている App の系统相关部分（Finder の图标・默认打开方式・文件类型・重复登记・签名）を自動で調べる。
#   macos/tools/system-check/system-check.sh [App の路径]
# 結果は macos/app/build/test-results/<时间>-system/（report.txt・icon-*.png）。設定は何も変えない（読むだけ）
set -u -o pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
APP="${1:-/Applications/Sakura Editor for Mac.app}"
OUT="$ROOT/macos/app/build/test-results/$(date +%Y%m%d-%H%M%S)-system"
mkdir -p "$OUT" "$ROOT/build"
TOOL="$ROOT/build/system_check"
SRC="$ROOT/macos/tools/system-check/system_check.swift"
if [ ! -x "$TOOL" ] || [ "$SRC" -nt "$TOOL" ]; then
    xcrun swiftc -O -o "$TOOL" "$SRC" > "$OUT/build.log" 2>&1 || { echo "编译失败：$OUT/build.log"; tail "$OUT/build.log"; exit 1; }
fi
"$TOOL" "$APP" "$OUT"
RC=$?
# 管道的左边在子 shell 里跑，RC 不能在里面改：结果先写到文件，最后再看
{
    echo ""
    echo "== 签名"
    codesign -dv "$APP" 2>&1 | grep -E 'Identifier|Format|Signature|TeamIdentifier'
    codesign --verify --deep --strict "$APP" > /dev/null 2>&1 && echo "OK  codesign --verify --deep --strict" || echo "NG  codesign --verify"
    echo ""
    echo "== 隔离属性（quarantine。有的话第一次打开会弹警告）"
    xattr -p com.apple.quarantine "$APP" 2>/dev/null && echo "NG  有 quarantine" || echo "OK  没有 quarantine"
    echo ""
    echo "== Spotlight 里的副本"
    mdfind "kMDItemCFBundleIdentifier == '$(defaults read "$APP/Contents/Info" CFBundleIdentifier)'" 2>/dev/null | grep -v '/.Trash/' | sed 's/^/  /'
} | tee "$OUT/report-extra.txt"
cat "$OUT/report-extra.txt" >> "$OUT/report.txt"
grep -q '^NG ' "$OUT/report-extra.txt" && RC=1
rm -f "$OUT/report-extra.txt"
echo "结果：$OUT"
exit $RC

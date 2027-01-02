#!/bin/bash
# 需要 App 自己的文档管理（SakuraDocumentController）和文档种类（Info.plist）的几组单元测试，放进 App 的外壳里跑（画面上什么都不出现，约 1 分钟）。
#
# xctest 的进程里没有 App 的文档种类；NSDocumentController.shared 也是别的组先创建的普通的那一个（一个进程只有一个，后来不能换）。
# 所以全部测试一起跑时，这几组会被跳过 → 这里单独再跑一次。这里不能有跳过的（有的话算失败）。
#
#   macos/tools/alone-tests.sh <derivedDataPath> <记录文件>    先编译好（Debug 版的 build-for-testing 或 test）
#
# run-tests.sh、build-macos.yml、old-macos.yml 都用它。新写的测试里有「先にふつうの NSDocumentController が作られている」就跳过的，要加到这里
set -u
NAMES=(
    FullRetest4Tests
    FullRetest9FileTests
    FullRetest9DialogTests/testReloadForgetsMarksAndOverwriteMode
    HiddenTabsTests
    SaveMacroTests
    SequentialOpenerTests
)

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; DATA="$(cd "$1" && pwd)" || exit 1; LOG="$2"
W="$ROOT/macos/app/build/alone"; RAW="$W/bundle-debug.log"; BUNDLE="$ROOT/macos/tools/full-retest/probes/bundle.sh"
unset SDKROOT
rm -rf "$W"; mkdir -p "$W"; ln -s "$DATA" "$W/bundle-debug"
{ PROBE_WORK="$W" "$BUNDLE" host debug; PROBE_WORK="$W" "$BUNDLE" run debug "${NAMES[@]}"; } > "$W/make.log" 2>&1
cat "$W/make.log" "$RAW" > "$LOG" 2> /dev/null

# 「終わり：実行 48 失敗 0 飛ばした 0 60 秒」。没有这一行＝没启动，或者途中闪退
END="$(grep -a '^終わり：' "$RAW" 2> /dev/null | tail -1)"
read -r RAN BAD SKIPPED <<< "$(sed -nE 's/.*実行 ([0-9]+) 失敗 ([0-9]+) 飛ばした ([0-9]+).*/\1 \2 \3/p' <<< "$END")"
echo "放进 App 外壳里跑的几组单元测试：跑了 ${RAN:-0} 个，失败 ${BAD:-？}，跳过 ${SKIPPED:-？}"
OK=1
[ "${BAD:-1}" = 0 ] && [ "${SKIPPED:-1}" = 0 ] || OK=0
for name in "${NAMES[@]}"; do
    grep -aqE "^Test Case '-\[SakuraMacTests\.${name%%/*} .*\]' passed" "$RAW" 2> /dev/null || { OK=0; echo "没有跑：$name"; }
done
if [ $OK = 0 ]; then
    [ -n "$END" ] || { echo "没有跑到最后："; tail -5 "$LOG"; }
    grep -aE "error: |: Test skipped" "$LOG" | sort -u | head -40
fi
# 测完删掉外壳（留着的话 Spotlight 会收录）和它的设定
rm -rf "$W"; defaults delete com.hanagumo.texteditor.autotest.bundle.debug 2> /dev/null
[ $OK = 1 ]

#!/bin/bash
# 「改之前」和「改之后」的 App 做同样的随机操作，一步一步比较字・位置・画面，找有没有新带来的问题（第 9 次全面测试以后用的）。
# 不占屏幕・鼠标・键盘；HOME・剪贴板・Bundle ID 都是专用的，不碰平时用的设定。
#
#   compare.sh make <改之前的提交>     两份都编译。改之前的代码放在 macos/app/build/compare/repo（第一次约 5 分钟，以后只编译变了的文件，约 30 秒）。WHO=base 或 after：只编译一份
#   compare.sh run <测试> [最初的种子＝1] [秒＝50] [同时几份＝2]
#                                      两份都跑，再比较。测试：events macros tabs settings panels files prints analyses menus
#                                      SHOT=1：每一步存图（多占磁盘，给 pair 用）。WHO="base base"：改之前和改之前比，看测试本身的误差（应该 0 处不同）
#   compare.sh pair <测试> <种子-手> … 把存下的图左右并排，只留不同的地方（左：改之前）
#   compare.sh dialogs                 全部设定页・对话框・窗口的图（日・英・中），逐张比较
#   compare.sh clean                   删掉上面做的东西（macos/app/build/compare）
#
# 结果在 macos/app/build/compare/out。比较的脚本：traces.py（events macros tabs：每个种子只看第一次不同，后面的是连锁的）、
# rows.py（其他：每一行都独立）、pictures.py（图）。
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"; W="$ROOT/macos/app/build/compare"; OUT="$W/out"; mkdir -p "$OUT"
repo() { [ "$1" = after ] && echo "$ROOT" || echo "$W/repo"; }
TESTS=("$HERE/CompareTests.swift" "$HERE/../unit/LayoutShotsTests.swift")

build() {	# after|base
    local R P T log r; R="$(repo "$1")"; P="$R/macos/app/build/probes"; T="$R/macos/app/Tests"; log="$OUT/make-$1.log"; echo "$(date +%T) 编译 $1"
    cp "${TESTS[@]}" "$T/"; [ "$1" = after ] || { cp "$ROOT/macos/app/Tests/FullRetest9Support.swift" "$T/"; rm -f "$T/CompareStubs.swift"
        # 第 9 次以前的代码里没有 ScrollerStub（在 FullRetest9DialogTests.swift 里）：只拿出那一段
        grep -q "^enum ScrollerStub" "$T"/*.swift || { echo "import AppKit"; awk '/^enum ScrollerStub/ { p = 1 } p; /^private extension NSScroller/ { q = 1 } q && /^}/ { exit }' "$ROOT/macos/app/Tests/FullRetest9DialogTests.swift"; } > "$T/CompareStubs.swift"
        [ -s "$T/CompareStubs.swift" ] || rm -f "$T/CompareStubs.swift"; }
    if [ -d "$P/bundle-debug.app" ]; then
        (cd "$R/macos/app" && xcodegen generate > /dev/null && xcodebuild -project SakuraMac.xcodeproj -scheme SakuraMac -configuration Debug -derivedDataPath "$P/bundle-debug" -jobs 6 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
            CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO SAKURA_APP_ID=com.hanagumo.texteditor.autotest SAKURA_CORE_BUILD_DIR="$P/bundle-core-debug" build-for-testing \
            && "$R/macos/tools/full-retest/probes/bundle.sh" host debug) > "$log" 2>&1
    else "$R/macos/tools/full-retest/probes/bundle.sh" make debug > "$log" 2>&1; fi
    r=$?
    [ "$1" != after ] || rm -f "$T/CompareTests.swift" "$T/LayoutShotsTests.swift"	# 平时的测试里不留
    [ $r = 0 ] && echo "$(date +%T) $1 好了" || { grep "error:" "$log" "$P/bundle-debug-build.log" 2> /dev/null | sort -u | head -20 | cut -c1-300; echo "$1 编译失败（${log}）"; }
    return $r
}

start() {	# <after|base> <第几个> <类/测试> <名字> <环境变量…>
    local who=$1 n=$2 test=$3 name=$4; shift 4
    local P id h; P="$(repo "$who")/macos/app/build/probes"; id="com.hanagumo.texteditor.autotest.cmp.$who$n.$$"; h="$P/cmp-home-$who$n-$$"; homes+=("$h"); ids+=("$id")
    mkdir -p "$h/t"; cp -Rc "$P/bundle-debug.app" "$h/relrun.app"; /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $id" "$h/relrun.app/Contents/Info.plist"; codesign -f -s - "$h/relrun.app" 2> /dev/null
    env "$@" TMPDIR="$h/t/" CFFIXED_USER_HOME="$h" HOME="$h" nice -n 5 "$h/relrun.app/Contents/MacOS/relrun" "$P/bundle-debug/Build/Products/Debug/SakuraMacTests.xctest" 0 1 "$test" > "$OUT/$name.log" 2>&1 &
    pids+=($!); logs+=("$OUT/$name.log")
}
finish() {
    for p in "${pids[@]}"; do wait "$p" || echo "rc=$?"; done; grep -h "終わり：\|止まった\|error:" "${logs[@]}" | sort | uniq -c | cut -c1-300 | tail -20
    for h in "${homes[@]}"; do find "$h" -delete; done; for id in "${ids[@]}"; do defaults delete "$id" 2> /dev/null; done
}
pids=(); homes=(); ids=(); logs=()

case "${1:-}" in
    make)
        commit="$(git -C "$ROOT" rev-parse "${2:?改之前的提交}^{commit}")" || exit 1
        [ -d "$W/repo/.git" ] || git clone -q --shared --no-checkout "$ROOT" "$W/repo" || exit 1
        git -C "$W/repo" checkout -q -f "$commit" || exit 1
        [ -e "$W/repo/externals/Onigmo/configure.ac" ] || cp -Rc "$ROOT/externals/." "$W/repo/externals/"	# 子模块
        r=0; for w in ${WHO:-after base}; do build "$w" || r=1; done; exit $r ;;
    run)
        test="${2:?测试}"; first="${3:-1}"; sec="${4:-50}"; n="${5:-2}"; who=(${WHO:-base after}); T="test$(tr '[:lower:]' '[:upper:]' <<< "${test:0:1}")${test:1}"
        for k in 0 1; do for i in $(seq 0 $((n - 1))); do
            seed=$((first + i * 1000000)); name="$test-$seed-$((k + 1))${who[k]}"; : > "$OUT/$name.tsv"; more=(); [ -z "${SHOT:-}" ] || { mkdir -p "$OUT/$test-$k"; more=(CMP_SHOT="$OUT/$test-$k"); }
            start "${who[k]}" "$k$i" "CompareTests/$T" "$name" CMP_OUT="$OUT/$name.tsv" CMP_SEED=$seed CMP_SECONDS="$sec" ${more[@]+"${more[@]}"}
        done; done; finish
        case "$test" in events | macros | tabs) p=traces.py ;; *) p=rows.py ;; esac
        for i in $(seq 0 $((n - 1))); do seed=$((first + i * 1000000)); echo "—— $test $seed"; python3 -I "$HERE/$p" "$OUT/$test-$seed-1${who[0]}.tsv" "$OUT/$test-$seed-2${who[1]}.tsv"; done ;;
    pair) test="${2:?测试}"; shift 2; python3 "$HERE/pictures.py" "$OUT/$test-0" "$OUT/$test-1" "$OUT/pairs" "$@" ;;
    dialogs)
        for k in 0 1; do who=(${WHO:-base after}); mkdir -p "$OUT/dialogs-$k"; start "${who[k]}" "$k" LayoutShotsTests "dialogs-$k" SAKURA_SHOT_DIR="$OUT/dialogs-$k"; done; finish
        python3 "$HERE/pictures.py" "$OUT/dialogs-0" "$OUT/dialogs-1" "$OUT/pairs" ;;
    clean) echo "删掉 $W"; find "$W" -delete ;;
    *) sed -n '2,18p' "$0"; exit 1 ;;
esac

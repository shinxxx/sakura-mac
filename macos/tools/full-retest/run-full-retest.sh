#!/bin/bash
# 全面重测的入口（第 6 次全面重测 run11 的工具整理而成）。平时的 CI 和 run-tests.sh 不用这些测试。
#
#   macos/tools/full-retest/run-full-retest.sh                 全部分组（lists/order.txt 的顺序），约 21 小时
#   macos/tools/full-retest/run-full-retest.sh --groups new,menus   只跑这几组
#   macos/tools/full-retest/run-full-retest.sh --tests testV1_AutoSaveOnly testD01   只跑这几个测试
#   macos/tools/full-retest/run-full-retest.sh --resume        接着上次没跑完的（只跑上次选的测试；progress.log 里 rc=0 的跳过）
#   macos/tools/full-retest/run-full-retest.sh --no-build      用上次编好的（只改了列表时）
#   macos/tools/full-retest/run-full-retest.sh --report-only   不跑测试，只用已有结果出清单和遮截图
#   FULL_RETEST_CONFIG=Release macos/tools/full-retest/run-full-retest.sh …   用和正式版（TestFlight・App Store）一样的编译方式测（默认 Debug。--resume 时用上次的）
#
# 结果：macos/app/build/test-results/full-retest-<时间>/（progress.log、logs/、inventory-*.tsv、masked/、flags.tsv）
# 截图和逐项结果先写在测试程序的容器里（${DATA}），跑完复制到结果文件夹的 data/（容器里的会被平时的界面测试删掉）。
# 做的事：编测试（把 src/*.swift 临时接到 UITests/SakuraMacUITests.swift 后面，结束时还原）→ 做沙盒测试用的副本
# （bundle ID com.hanagumo.texteditor.sandboxtest）→ 按组逐个跑 → 删掉测试用的 App → 出清单 → 遮截图里的用户名。
# 不改系统设置；输入法开始时记下，结束或被打断时切回。整个过程用 caffeinate 防止睡眠。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
APP="$ROOT/macos/app"
DD="$APP/build/full-retest-dd"
CONFIG="${FULL_RETEST_CONFIG:-Debug}"
case "$CONFIG" in Debug|Release) ;; *) echo "FULL_RETEST_CONFIG 只能是 Debug 或 Release：$CONFIG"; exit 2 ;; esac
UIT="$APP/UITests/SakuraMacUITests.swift"
DATA="$HOME/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITest/r6"

DATA_READY=0  # 1＝容器里的数据已经是这次的
# 容器里的数据是哪一次的（结果文件夹的路径）。没有记录时（以前的版本跑的），当作最新那次的。
# 记录和数据放在一起：从别的代码拷贝里跑过时也知道，不会把那次的数据存进这里的结果文件夹（第 9 次就这样盖掉过，后来从 r6.prev-* 找回来）
OWNER_FILE="$(dirname "$DATA")/.full-retest-data-owner"
OLD_OWNER="$APP/build/test-results/.full-retest-data-owner"	# 以前的位置；容器还没有时（第一次跑）也先写在这里
if [ ! -d "$(dirname "$DATA")" ]; then OWNER_FILE="$OLD_OWNER"; elif [ ! -f "$OWNER_FILE" ] && [ -f "$OLD_OWNER" ]; then cp "$OLD_OWNER" "$OWNER_FILE"; fi
owns_data() {
    [ -d "$DATA" ] || return 1
    if [ -f "$OWNER_FILE" ]; then [ "$(cat "$OWNER_FILE")" = "$OUT" ]; else [ -z "${FULL_RETEST_DIR:-}" ]; fi
}
ARGS=("$@")  # 下面的循环会 shift 掉参数，caffeinate 重启时用这份
GROUPS_ARG=""; TESTS=(); RESUME=0; BUILD=1; RUN=1; BUILTIN=0
while [ $# -gt 0 ]; do
    case "$1" in
        --groups) GROUPS_ARG="$2"; shift ;;
        --tests) shift; while [ $# -gt 0 ] && [[ "$1" != --* ]]; do TESTS+=("$1"); shift; done; continue ;;
        --resume) RESUME=1 ;;
        --no-build) BUILD=0 ;;
        --report-only) RUN=0; BUILD=0 ;;
        -h|--help) sed -n 2,17p "$0"; exit 0 ;;
        *) echo "不认识的参数：$1"; exit 2 ;;
    esac
    shift
done

# 防睡眠：自己用 caffeinate 重新启动一次
if [ -z "${FULL_RETEST_CAFFEINATED:-}" ]; then
    export FULL_RETEST_CAFFEINATED=1
    exec caffeinate -dimsu "$0" ${ARGS[@]+"${ARGS[@]}"}  # 空数组在 bash 3.2 + set -u 下要这样写
fi

# 检查参数是否在 caffeinate 重启后还在（自测用）
[ -n "${FULL_RETEST_PRINT_ARGS:-}" ] && { echo "args(caffeinated=${FULL_RETEST_CAFFEINATED}): GROUPS=${GROUPS_ARG} RESUME=${RESUME} BUILD=${BUILD} RUN=${RUN} TESTS=${TESTS[*]:-}"; exit 0; }
if [ "$RESUME" = 1 ] || [ "$RUN" = 0 ]; then
    # FULL_RETEST_DIR=<结果文件夹>：接着指定的那次（中间跑过别的小测试时，最新的文件夹不是要接的）
    OUT="${FULL_RETEST_DIR:-$(ls -d "$APP"/build/test-results/full-retest-* 2>/dev/null | tail -1)}"
    [ -n "$OUT" ] || { echo "没有上次的结果文件夹"; exit 2; }
    [ -d "$OUT" ] || { echo "没有这个结果文件夹：$OUT"; exit 2; }
    OUT="$(cd "$OUT" && pwd)"
    # 只出清单时，容器里的数据是别的那次的话，用这次自己的副本
    if [ "$RUN" = 0 ] && ! owns_data; then
        [ -f "$OUT/data/results.tsv" ] || { echo "没有这次的数据副本：$OUT/data"; exit 2; }
        DATA="$OUT/data"
    fi
else
    # 没有记录时（以前的版本跑的），现在的数据是最新那次的：先记下来
    last="$(ls -d "$APP"/build/test-results/full-retest-* 2>/dev/null | tail -1)"
    if [ ! -f "$OWNER_FILE" ] && [ -d "$DATA" ] && [ -n "$last" ]; then echo "$last" > "$OWNER_FILE"; fi
    OUT="$APP/build/test-results/full-retest-$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$OUT/logs" "$OUT/xc"
# 这次用哪种编译方式：新的一次才写；接着跑、只出清单时用那次记下的
if [ -f "$OUT/config.txt" ]; then CONFIG="$(cat "$OUT/config.txt")"; elif [ "$RUN" = 1 ]; then echo "$CONFIG" > "$OUT/config.txt"; fi
LOG="$OUT/progress.log"
say() { echo "$(date +%H:%M:%S) $*" | tee -a "$LOG"; }

# 要跑的测试。--resume 没指定 --groups／--tests 时，用上次记下的（不然会变成全部重跑）
if [ "$RESUME" = 1 ] && [ ${#TESTS[@]} = 0 ] && [ -z "$GROUPS_ARG" ] && [ -f "$OUT/selection.txt" ]; then
    while read -r t; do
        if [ "$t" = builtin ]; then BUILTIN=1; elif [ -n "$t" ]; then TESTS+=("$t"); fi
    done < "$OUT/selection.txt"
fi
if [ ${#TESTS[@]} = 0 ] && [ "$BUILTIN" = 0 ]; then
    if [ -n "$GROUPS_ARG" ]; then G="${GROUPS_ARG//,/ }"; else G="$(cat "$HERE/lists/order.txt")"; fi
    for g in $G; do
        [ -f "$HERE/lists/$g.txt" ] || { echo "没有这个分组：${g}（lists/ 里的 .txt）"; exit 2; }
        if [ "$g" = builtin ]; then BUILTIN=1; continue; fi
        while read -r t; do [ -n "$t" ] && TESTS+=("$t"); done < "$HERE/lists/$g.txt"
    done
fi

# 这次选的测试记下来（--resume 用）
if [ "$RESUME" = 0 ] && [ "$RUN" = 1 ]; then
    { [ "$BUILTIN" = 1 ] && echo builtin; printf '%s\n' ${TESTS[@]+"${TESTS[@]}"}; } > "$OUT/selection.txt"
fi

# 输入法（和 run-tests.sh 相同）
INPUT_TOOL="$ROOT/build/inputsource"; SAVED_INPUT=""
mkdir -p "$ROOT/build"
if [ ! -x "$INPUT_TOOL" ] || [ "$ROOT/macos/tools/inputsource.swift" -nt "$INPUT_TOOL" ]; then
    xcrun swiftc -O -o "$INPUT_TOOL" "$ROOT/macos/tools/inputsource.swift" > "$OUT/inputsource.log" 2>&1
fi
SAVED_INPUT="$("$INPUT_TOOL" get 2>> "$OUT/inputsource.log")" || SAVED_INPUT=""
[ "$SAVED_INPUT" = "com.apple.keylayout.UnicodeHexInput" ] && SAVED_INPUT="com.apple.keylayout.ABC" && "$INPUT_TOOL" set "$SAVED_INPUT"
say "开始：${OUT}（输入法 ${SAVED_INPUT:-不明}，测试 ${#TESTS[@]} 个，编译方式 ${CONFIG}）"

save_data() { [ -d "$DATA" ] && [ "$DATA" != "$OUT/data" ] && mkdir -p "$OUT/data" && ditto "$DATA" "$OUT/data" && say "测试数据已复制到 $OUT/data"; }

remove_unit() { local f; for f in "$HERE"/unit/*.swift; do rm -f "$APP/Tests/$(basename "$f")"; done; }

cleanup() {
    remove_unit
    if [ -f "$OUT/SakuraMacUITests.swift.orig" ]; then
        cp "$OUT/SakuraMacUITests.swift.orig" "$UIT" && rm -f "$OUT/SakuraMacUITests.swift.orig"
        say "UITests/SakuraMacUITests.swift 已还原"
    fi
    pkill -TERM -f "$DD/Build/Products/$CONFIG/Sakura Note.app/Contents/MacOS" 2>/dev/null
    pkill -TERM -f "$DD/sandbox-test/Sakura Note.app/Contents/MacOS" 2>/dev/null
    # 测试用的 App 删掉，并从系统的登记（LaunchServices）里去掉：留着会和 /Applications 的同一个 bundle ID 并存（图标也可能是旧的）。
    # 正常结束和被打断（Ctrl+C 等）都会走到这里
    local lsr=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    local apps=("$DD/Build/Products/$CONFIG/Sakura Note.app" "$DD/sandbox-test/Sakura Note.app")
    # builtin 组的 run-tests.sh 编的 App 也一样
    [ "$BUILTIN" = 1 ] && apps+=("$APP/build/Build/Products/Debug/Sakura Note.app")
    for a in "${apps[@]}"; do
        [ -e "$a" ] || continue
        rm -rf "$a"
        "$lsr" -u "$a" > /dev/null 2>&1
    done
    rm -rf "$DD/sandbox-test"
    # 被打断时也留下这次的数据（FULL_RETEST_DIR 接着跑时用）
    [ "$DATA_READY" = 1 ] && save_data
    if [ -n "$SAVED_INPUT" ]; then
        now="$("$INPUT_TOOL" get 2>/dev/null)"
        [ "$now" != "$SAVED_INPUT" ] && "$INPUT_TOOL" set "$SAVED_INPUT"
        say "输入法：结束时 ${now}，切回 ${SAVED_INPUT}"
    fi
}
trap cleanup EXIT
# 子进程（xcodebuild・run-tests.sh）放到后台再 wait：被打断时 trap 马上执行，先停子进程再清理
CHILD=""
run_child() { "$@" & CHILD=$!; wait "$CHILD"; local rc=$?; CHILD=""; return $rc; }
# testN2b：测试程序在沙盒里，它写的文件一定带隔离标记。要用没有标记的文件试，就在外面替它去掉（只去掉测试程序自己写的标记）
UNMARK=""
unmark_loop() {
    local d="$HOME/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITestQuarantine6b" f
    while sleep 0.2; do
        for f in "$d"/q6-*; do
            [ -e "$f" ] && xattr -p com.apple.quarantine "$f" 2>/dev/null | grep -q 'SakuraMacUITests-Runner' && xattr -d com.apple.quarantine "$f"
        done
    done
}
# testU64：沙盒外面的「搬运工」。测试里打开着文件时，由它像 Finder 那样给文件改名、换掉、删掉（只动 $dir/outside 里面）
MOVER=""
start_mover() {
    [ -x "$dir/mover" ] || xcrun swiftc -O -o "$dir/mover" "$HERE/tools/mover.swift" > "$OUT/mover.log" 2>&1 || { say "mover 编译失败：$OUT/mover.log"; return; }
    "$dir/mover" "$DATA" "$dir/outside" >> "$OUT/mover.log" 2>&1 & MOVER=$!
}
trap 'say "（被打断）"; [ -n "$UNMARK" ] && kill "$UNMARK" 2>/dev/null; [ -n "$MOVER" ] && kill "$MOVER" 2>/dev/null; [ -n "$CHILD" ] && kill -TERM "$CHILD" 2>/dev/null && wait "$CHILD" 2>/dev/null; exit 130' INT TERM HUP

# 和 run-tests.sh 一样，用和正式版不同的 Bundle ID（设置・容器分开，不碰用户自己用的 App）
TEST_APP_ID="${SAKURA_APP_ID:-com.hanagumo.texteditor.autotest}"
export TEST_RUNNER_SAKURA_APP_ID="$TEST_APP_ID"
X=(xcodebuild -project "$APP/SakuraMac.xcodeproj" -scheme SakuraMac -configuration "$CONFIG" -derivedDataPath "$DD"
   CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= "SAKURA_APP_ID=$TEST_APP_ID")
# 正式版的编译方式：没有证书的签名（-）加上 Hardened Runtime 时，App 读不了自己的 EditorBridge.framework（run-perf.sh 也一样关掉）
[ "$CONFIG" = Release ] && X+=(ENABLE_HARDENED_RUNTIME=NO)

do_build() {
    # 和 run-tests.sh 相同：子模块和 Xcode 工程（xcodegen 生成，不在 git 里）先准备好
    (cd "$ROOT" && git submodule update --init externals/Onigmo externals/bregonig externals/cmigemo > /dev/null) \
        || { say "子模块准备失败"; exit 1; }
    command -v xcodegen > /dev/null || { say "没有 xcodegen，请先运行：brew install xcodegen"; exit 1; }
    # unit/*.swift：App 单元测试里跑的测量（临时放进 app/Tests，编完删掉）
    cp "$HERE"/unit/*.swift "$APP/Tests/"
    (cd "$APP" && xcodegen generate --quiet) || { remove_unit; say "xcodegen generate 失败"; exit 1; }
    cp "$UIT" "$OUT/SakuraMacUITests.swift.orig"
    cat "$HERE"/src/*.swift >> "$UIT"
    run_child "${X[@]}" build-for-testing > "$OUT/build.log" 2>&1; local rc=$?
    cp "$OUT/SakuraMacUITests.swift.orig" "$UIT" && rm -f "$OUT/SakuraMacUITests.swift.orig"
    remove_unit
    say "编译 rc=${rc}（UITests 文件已还原）"
    [ $rc = 0 ] || { say "编译失败：$OUT/build.log"; exit 1; }
}
src="$DD/Build/Products/$CONFIG/Sakura Note.app"; dir="$DD/sandbox-test"; sb="$dir/Sakura Note.app"
# 结束时会删掉测试用的 App，所以 --no-build／--resume 时 App 不在就重新编
if [ "$BUILD" = 1 ] || { [ "$RUN" = 1 ] && [ ! -d "$src" ]; }; then do_build; fi

if [ "$RUN" = 1 ]; then
    # 沙盒测试用的副本：去掉调试用的读取例外，换 bundle ID，重新签名
    rm -rf "$dir"; mkdir -p "$dir"; ditto "$src" "$sb"
    codesign -d --entitlements :- "$sb" > "$dir/ent.plist" 2>/dev/null
    /usr/libexec/PlistBuddy -c "Delete :com.apple.security.temporary-exception.files.absolute-path.read-only" "$dir/ent.plist" > /dev/null 2>&1
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.hanagumo.texteditor.sandboxtest" "$sb/Contents/Info.plist"
    codesign --force --sign - --entitlements "$dir/ent.plist" "$sb" > "$OUT/sandbox-sign.log" 2>&1 || { say "沙盒副本签名失败"; exit 1; }
    export TEST_RUNNER_SAKURA_SANDBOX_APP="$sb"
    # 沙盒测试（testU59・testU60）用的文件，放在所有 App 的容器外面（测试自己写不了那里）
    python3 "$HERE/tools/outside-files.py" "$dir/outside" && export TEST_RUNNER_SAKURA_OUTSIDE_DIR="$dir/outside"
    # 关于窗口的预期值（开发版：刚编的 App 和仓库的提交；安装版：/Applications 里的）
    export TEST_RUNNER_SAKURA_EXPECT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$src/Contents/Info.plist")"
    export TEST_RUNNER_SAKURA_EXPECT_DEV_COMMIT="$(git -C "$ROOT" rev-parse --short=9 HEAD)"
    inst="/Applications/Sakura Note.app/Contents/Info.plist"
    export TEST_RUNNER_SAKURA_EXPECT_INSTALLED_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$inst" 2>/dev/null)"
    export TEST_RUNNER_SAKURA_EXPECT_INSTALLED_COMMIT="$(/usr/libexec/PlistBuddy -c 'Print :SakuraCommit' "$inst" 2>/dev/null)"
    bd="$(/usr/libexec/PlistBuddy -c 'Print :SakuraBuildDate' "$inst" 2>/dev/null)"   # UTC（2026-12-18T22:01:58Z）→ 关于窗口显示的本地时间
    export TEST_RUNNER_SAKURA_EXPECT_INSTALLED_BUILD_DATE="$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$bd" +%s 2>/dev/null | xargs -I{} date -r {} '+%Y-%m-%d %H:%M')"
    say "关于窗口的预期：开发版 ${TEST_RUNNER_SAKURA_EXPECT_VERSION} ${TEST_RUNNER_SAKURA_EXPECT_DEV_COMMIT}，安装版 ${TEST_RUNNER_SAKURA_EXPECT_INSTALLED_VERSION} ${TEST_RUNNER_SAKURA_EXPECT_INSTALLED_COMMIT} ${TEST_RUNNER_SAKURA_EXPECT_INSTALLED_BUILD_DATE}"

    # builtin 组：run-tests.sh 自带的全面重测截图（它自己管输入法，结果在它自己的 test-results 文件夹）
    if [ "$BUILTIN" = 1 ] && ! { [ "$RESUME" = 1 ] && grep -q " END builtin-manual-check rc=0" "$LOG"; }; then
        say "START builtin-full-retest"; run_child "$ROOT/macos/tools/run-tests.sh" --full-retest > "$OUT/logs/builtin-full-retest.log" 2>&1
        say "END builtin-full-retest rc=$?"
        say "START builtin-manual-check"; run_child "$ROOT/macos/tools/run-tests.sh" --manual-check > "$OUT/logs/builtin-manual-check.log" 2>&1
        say "END builtin-manual-check rc=$?"
    fi

    # 新开始，或者容器里的数据是别的那次的：先存回那次的结果文件夹，再移到旁边（不删）。接着跑时把这次的副本放回去
    if [ "$RESUME" = 0 ] || ! owns_data; then
        if [ -d "$DATA" ]; then
            prev="$(cat "$OWNER_FILE" 2>/dev/null)"
            if [ -n "$prev" ] && [ -d "$prev" ]; then { mkdir -p "$prev/data" && ditto "$DATA" "$prev/data"; } || { say "上次的数据存不回 $prev/data"; exit 1; }; fi
            mv "$DATA" "$DATA.prev-$(date +%Y%m%d-%H%M%S)" || { say "上次的数据移不开"; exit 1; }
        fi
        if [ "$RESUME" = 1 ]; then
            if [ -d "$OUT/data" ]; then rm -rf "$DATA.restoring"; ditto "$OUT/data" "$DATA.restoring" && mv "$DATA.restoring" "$DATA" || { say "数据副本放不回去"; exit 1; }
            elif grep ' END test' "$LOG" | grep -q ' rc=0'; then say "注意：以前跑完的测试没有数据副本，清单里会少"; fi
        fi
    fi
    echo "$OUT" > "$OWNER_FILE"; DATA_READY=1

    for t in ${TESTS[@]+"${TESTS[@]}"}; do
        if [ "$RESUME" = 1 ] && grep -q " END $t rc=0" "$LOG"; then continue; fi
        say "START $t"
        # 「クラス/テスト」も指定できる（@2 等で繰り返し）。SakuraMacTests/クラス は unit/ の測定（App 单元测试）
        case "$t" in SakuraMacTests/*) id="${t%@*}" ;; */*) id="SakuraMacUITests/${t%@*}" ;; *) id="SakuraMacUITests/R6UITests/${t%@*}" ;; esac
        case "$t" in testN2b*) unmark_loop & UNMARK=$! ;; testU64*|testU65*|testU74*|testU108*) start_mover ;; esac
        run_child "${X[@]}" test-without-building -only-testing:"$id" \
            -resultBundlePath "$OUT/xc/${t//\//.}-$(date +%H%M%S).xcresult" > "$OUT/logs/${t//\//.}.log" 2>&1
        rc=$?
        [ -n "$UNMARK" ] && kill "$UNMARK" 2>/dev/null; UNMARK=""
        [ -n "$MOVER" ] && kill "$MOVER" 2>/dev/null; MOVER=""
        pkill -TERM -f "$DD/Build/Products/$CONFIG/Sakura Note.app/Contents/MacOS" 2>/dev/null
        pkill -TERM -f "$DD/sandbox-test/Sakura Note.app/Contents/MacOS" 2>/dev/null
        say "END $t rc=$rc $(grep -E 'Executed [0-9]+ test' "$OUT/logs/${t//\//.}.log" | tail -1)"
        [[ "$t" == SakuraMacTests/* ]] && grep -a '^EXPLORE' "$OUT/logs/${t//\//.}.log" | cut -f2- >> "$OUT/unit.tsv"
        sleep 3
    done
    say "测试跑完：失败 $(grep ' END ' "$LOG" | grep -vc 'rc=0') 个"
fi

# 测试数据复制到结果文件夹：容器里的 SakuraMacUITest/ 会被平时的界面测试（run-tests.sh）整个删掉（第 6 次就这样丢了原始截图）
save_data; DATA_READY=0

# 出清单（inventory-*.tsv）和遮截图
if [ -f "$DATA/results.tsv" ]; then
    export RETEST_DATA="$DATA" RETEST_OUT="$OUT"
    python3 "$HERE/tools/behmap.py" > "$OUT/behmap.log" 2>&1
    python3 "$HERE/tools/build_inventory.py" > "$OUT/inventory.log" 2>&1 && say "清单：$(cat "$OUT/inventory.log" | tail -1)"
    python3 "$HERE/tools/build_new.py" >> "$OUT/inventory.log" 2>&1
    "$HERE/mask/mask-all.sh" "$DATA/shots" "$OUT" && say "截图：$(cut -f2 "$OUT/flags.tsv" | grep -c 'PANEL\|FULLSCREEN') 张不上传（PANEL・FULLSCREEN），其余遮好的在 $OUT/masked/"
fi
say "完成"

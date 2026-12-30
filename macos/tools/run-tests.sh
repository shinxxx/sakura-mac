#!/bin/bash
# 在 Mac 上一次跑完 Mac 版的全部自动测试，只打印结果摘要。
#
#   macos/tools/run-tests.sh            全部：核心库测试 + App 单元测试 + 界面测试
#   macos/tools/run-tests.sh --no-ui    不跑界面测试（界面测试会真的打开窗口、操作键盘）
#   macos/tools/run-tests.sh --perf     全部测试之后再跑性能的回归关卡（macos/tools/perf/run-perf.sh --guard，约 10 分钟）：
#                                       比现在的数字加余量还慢时算失败（性能第 6 步）。可以和 --no-ui 一起用
#   macos/tools/run-tests.sh --manual-check
#                                       集中确认用的截图（第 68 步后，用户 2026-12-05 要求全自动）：只跑界面测试 testManualCheck，
#                                       App 自动操作菜单・对话框・设定画面，截图按名字放进 manual-check/（Claude 逐张查看）。
#                                       用测试模式（设置在临时目录），不改用户的设置，不需要用户点「允许」
#   macos/tools/run-tests.sh --full-retest
#                                       全面重测（第 112 步）：只跑界面测试 FullRetestUITests，全部菜单・子菜单・菜单打开的对话框・
#                                       设定的每一页和页里的按钮・窗口的显示状态・右键菜单都截图，放进 full-retest/（Claude 逐张查看）
#
# 结果放在 macos/app/build/test-results/<时间>/：
#   summary.txt     结果摘要
#   *.xcresult      Xcode 的完整结果（双击用 Xcode 打开）
#   failures/       失败的界面测试当时的截图
#   screenshots/    界面测试留下的截图（全部，manifest.json 里有每张的名字）
# 全部通过时返回 0，有失败时返回 1。
set -u -o pipefail

RUN_UI=1
MANUAL_CHECK=0
FULL_RETEST=0
RUN_PERF=0
for arg in "$@"; do
    case "$arg" in
        --no-ui) RUN_UI=0 ;;
        --perf) RUN_PERF=1 ;;
        --manual-check) MANUAL_CHECK=1 ;;
        --full-retest) MANUAL_CHECK=1; FULL_RETEST=1 ;;
        *) echo "未知的参数：$arg" >&2; exit 2 ;;
    esac
done

# 开发者目录指向 Command Line Tools 时 xcodebuild 不能用：这次运行改用 /Applications 里的 Xcode（不改系统设置）
if [ -z "${DEVELOPER_DIR:-}" ] && ! xcodebuild -version > /dev/null 2>&1; then
    XCODE=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)
    if [ -n "$XCODE" ]; then
        export DEVELOPER_DIR="$XCODE/Contents/Developer"
        echo "使用 ${XCODE}（想固定下来：sudo xcode-select -s ${DEVELOPER_DIR}）"
    fi
fi

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$ROOT/macos/app/build/test-results/$STAMP"
mkdir -p "$OUT"
SUMMARY="$OUT/summary.txt"
FAILED=0

say() { echo "$*" | tee -a "$SUMMARY"; }

# 输入法（2026-11-28 项目负责人同意）：界面测试打字时 XCUITest 会临时切到「Unicode 十六进制输入」，
# 中途被打断时可能留在这个布局（⌥→ 等的测试也会失败）。开始时记下当前的输入法，结束或被打断（Ctrl+C 等）时切回。
# 开始时已经停在「Unicode 十六进制输入」时先切回 ABC，结束时也切回 ABC。不动别的输入法的设置。
INPUT_TOOL="$ROOT/build/inputsource"
SAVED_INPUT=""
INPUT_RESTORED=0
restore_input() {
    [ -n "$SAVED_INPUT" ] && [ "$INPUT_RESTORED" = 0 ] || return 0
    INPUT_RESTORED=1
    local now
    now="$("$INPUT_TOOL" get 2>/dev/null)"
    if [ "$now" = "$SAVED_INPUT" ]; then
        say "输入法：和开始时相同（${SAVED_INPUT}）"
    elif "$INPUT_TOOL" set "$SAVED_INPUT" 2>> "$OUT/inputsource.log"; then
        say "输入法：已从 $now 切回 $SAVED_INPUT"
    else
        FAILED=1
        say "输入法：没能切回 ${SAVED_INPUT}（现在是 ${now}），请在菜单栏手动切换"
    fi
}
if [ "$RUN_UI" = 1 ]; then
    mkdir -p "$ROOT/build"
    if [ ! -x "$INPUT_TOOL" ] || [ "$ROOT/macos/tools/inputsource.swift" -nt "$INPUT_TOOL" ]; then
        xcrun swiftc -O -o "$INPUT_TOOL" "$ROOT/macos/tools/inputsource.swift" > "$OUT/inputsource.log" 2>&1
    fi
    if SAVED_INPUT="$("$INPUT_TOOL" get 2>> "$OUT/inputsource.log")"; then
        if [ "$SAVED_INPUT" = "com.apple.keylayout.UnicodeHexInput" ]; then
            SAVED_INPUT="com.apple.keylayout.ABC"
            if "$INPUT_TOOL" set "$SAVED_INPUT" 2>> "$OUT/inputsource.log"; then
                say "开始时的输入法是「Unicode 十六进制输入」：已切回 ABC"
            else
                say "开始时的输入法是「Unicode 十六进制输入」，没能切回 ABC：请在菜单栏切回平时用的输入法后再运行"
                exit 1
            fi
        fi
        say "输入法：开始时是 ${SAVED_INPUT}，结束时切回"
        trap restore_input EXIT
        trap 'say "（被打断）"; exit 130' INT TERM HUP
    else
        SAVED_INPUT=""
        say "（输入法工具不能用，结束时不会自动切回输入法：$OUT/inputsource.log）"
    fi
fi

cd "$ROOT"
git submodule update --init externals/Onigmo externals/bregonig externals/cmigemo > /dev/null

# 1. 核心库（C++）的测试
if [ "$MANUAL_CHECK" = 1 ]; then
    say "== 集中确认・全面重测的截图（只跑指定的界面测试）=="
elif say "== 核心库测试 =="; cmake -S macos/core -B build/mac-core > "$OUT/core-configure.log" 2>&1 \
    && cmake --build build/mac-core -j8 > "$OUT/core-build.log" 2>&1; then
    if ctest --test-dir build/mac-core -j8 > "$OUT/core-tests.log" 2>&1; then
        say "$(grep -E 'tests passed' "$OUT/core-tests.log")"
    else
        FAILED=1
        grep -E 'tests passed|\*\*\*Failed|Failed  ' "$OUT/core-tests.log" | tee -a "$SUMMARY"
    fi
else
    FAILED=1
    say "核心库编译失败，详细见 $OUT/core-build.log"
    tail -20 "$OUT/core-build.log" | tee -a "$SUMMARY"
fi

# 第 53 步：商店资料的检查、上传工具的测试（不连网）
if [ "$MANUAL_CHECK" = 1 ]; then
    :
elif say ""; say "== 商店资料・发布工具 =="; python3 "$ROOT/macos/tools/store/check_store.py" > "$OUT/store-check.log" 2>&1 \
    && python3 "$ROOT/macos/tools/store/test_check_store.py" > "$OUT/store-check-tests.log" 2>&1 \
    && python3 "$ROOT/macos/tools/release/test_store_upload.py" > "$OUT/store-tools.log" 2>&1 \
    && python3 "$ROOT/macos/tools/release/test_asc.py" >> "$OUT/store-tools.log" 2>&1 \
    && python3 "$ROOT/macos/tools/perf/test_summarize.py" >> "$OUT/store-tools.log" 2>&1; then
    say "商店资料的检查、上传工具・性能摘要工具的测试：通过"
else
    FAILED=1
    say "商店资料的检查或上传工具的测试失败："
    tail -20 "$OUT/store-check.log" "$OUT/store-check-tests.log" "$OUT/store-tools.log" | tee -a "$SUMMARY"
fi

# 2. App 的测试（单元测试 + 界面测试）
cd "$ROOT/macos/app"
if ! command -v xcodegen > /dev/null; then
    say "没有 xcodegen，请先运行：brew install xcodegen"
    exit 1
fi
xcodegen generate --quiet

# 沙盒外的文件重启后从历史打开的界面测试（第 31 步）用的 App。
# 为界面测试编译的 App 被 Xcode 加了「整个磁盘可以读」的例外（temporary-exception.files.absolute-path.read-only = /），
# 用它测不出沙盒的限制。所以复制一份，去掉这个例外重新签名（别的 bundle ID，用自己的容器），告诉测试它的位置。
# xcodebuild 把 TEST_RUNNER_ 开头的环境变量去掉前缀传给测试
prepare_sandbox_app() {
    local src="$ROOT/macos/app/build/Build/Products/Debug/Sakura Note.app"
    local dir="$ROOT/macos/app/build/sandbox-test"
    local app="$dir/Sakura Note.app"
    local ent="$dir/entitlements.plist"
    rm -rf "$dir" && mkdir -p "$dir"
    if [ ! -d "$src" ]; then
        say "（没有找到 App，跳过沙盒外文件的测试）"
        return
    fi
    ditto "$src" "$app"
    codesign -d --entitlements :- "$app" > "$ent" 2> /dev/null
    /usr/libexec/PlistBuddy -c "Delete :com.apple.security.temporary-exception.files.absolute-path.read-only" "$ent" > /dev/null 2>&1
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.hanagumo.texteditor.sandboxtest" "$app/Contents/Info.plist"
    if codesign --force --sign - --entitlements "$ent" "$app" > "$OUT/sandbox-app-sign.log" 2>&1; then
        export TEST_RUNNER_SAKURA_SANDBOX_APP="$app"
    else
        say "（沙盒测试用的 App 签名失败，跳过沙盒外文件的测试：$OUT/sandbox-app-sign.log）"
    fi
}

# 测完删掉测试用的 App（Debug 版、沙盒测试用的复制品。每次运行都重新生成）：留着的话 Spotlight 收录，
# 启动台・App 搜索里会多出几个「Sakura Note」（2026-12-02 shin 的 Mac）。正式版用 install-app.sh 装到 /Applications
remove_test_apps() {
    # 「Sakura Editor for Mac.app」是 2026-12-17 改名前的测试用 App（留在 build 里的话也删掉）
    rm -rf "$ROOT/macos/app/build/Build/Products/Debug/Sakura Note.app" \
           "$ROOT/macos/app/build/Build/Products/Debug/Sakura Editor for Mac.app" "$ROOT/macos/app/build/sandbox-test"
}

ONLY=(-only-testing:SakuraMacTests)
TITLE="App 单元测试"
if [ "$RUN_UI" = 1 ]; then
    ONLY+=(-only-testing:SakuraMacUITests)
    TITLE="App 单元测试 + 界面测试"
fi
if [ "$MANUAL_CHECK" = 1 ]; then
    ONLY=(-only-testing:SakuraMacUITests/SakuraMacUITests/testManualCheck)
    TITLE="集中确认的截图"
    export TEST_RUNNER_SAKURA_MANUAL_CHECK=1
fi
if [ "$FULL_RETEST" = 1 ]; then
    ONLY=(-only-testing:SakuraMacUITests/FullRetestUITests)
    TITLE="全面重测的截图"
    export TEST_RUNNER_SAKURA_FULL_RETEST=1
fi
say ""
say "== $TITLE =="
RESULT="$OUT/app.xcresult"
# 测试用的 App 和用户自己用的（/Applications 的 TestFlight 版等）用不同的 Bundle ID：设置・容器分开，
# 界面测试启动・结束 App 时也不会碰到用户开着的那一个（2026-12-22 用户要求）
TEST_APP_ID="com.hanagumo.texteditor.autotest"
export TEST_RUNNER_SAKURA_APP_ID="$TEST_APP_ID"
# 不需要开发者账号：在本机签名（ad-hoc）就能运行
XCODEBUILD=(xcodebuild
    -project SakuraMac.xcodeproj
    -scheme SakuraMac
    -configuration Debug
    -derivedDataPath build
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
    "SAKURA_APP_ID=$TEST_APP_ID")
if "${XCODEBUILD[@]}" build-for-testing > "$OUT/app-build.log" 2>&1; then
    # 只含 arm64（Mac 版只支持 Apple 芯片）：App、桥接层框架、核心库
    DEBUG_APP="$ROOT/macos/app/build/Build/Products/Debug/Sakura Note.app"
    if ! "$ROOT/macos/tools/check-arch.sh" "$DEBUG_APP/Contents/MacOS/Sakura Note" \
        "$DEBUG_APP/Contents/Frameworks/EditorBridge.framework/EditorBridge" \
        "$ROOT"/build/xcode-core/Debug/*.a "$ROOT"/build/mac-core/*.a > "$OUT/arch.log" 2>&1; then
        FAILED=1
        say "架构的检查失败（应该只含 arm64）："
        tee -a "$SUMMARY" < "$OUT/arch.log"
    else
        say "架构：只含 arm64"
    fi
    if [ "$RUN_UI" = 1 ]; then
        prepare_sandbox_app
    fi
    APP_BUILT=1
    if ! "${XCODEBUILD[@]}" -resultBundlePath "$RESULT" "${ONLY[@]}" \
        test-without-building > "$OUT/app-tests.log" 2>&1; then
        FAILED=1
        APP_FAILED=1
    fi
else
    FAILED=1
    cp "$OUT/app-build.log" "$OUT/app-tests.log"
fi

if [ -d "$RESULT" ]; then
    # 摘要（Xcode 16 以后的 xcresulttool；旧版本没有这个命令时只看日志）
    if xcrun xcresulttool get test-results summary --path "$RESULT" > "$OUT/app-summary.json" 2>/dev/null; then
        python3 - "$OUT/app-summary.json" <<'PY' | tee -a "$SUMMARY"
import json, sys
s = json.load(open(sys.argv[1]))
print(f"结果：{s.get('result')}  通过 {s.get('passedTests', 0)}，失败 {s.get('failedTests', 0)}，跳过 {s.get('skippedTests', 0)}")
for f in s.get("testFailures", []):
    print(f"  失败：{f.get('targetName', '')} {f.get('testName', '')}")
    print(f"        {f.get('failureText', '')}")
PY
    else
        grep -E 'Executed [0-9]+ tests|error:|failed \(' "$OUT/app-tests.log" | tail -30 | tee -a "$SUMMARY"
    fi
    # 失败时的截图（界面测试只在失败时附截图。截图附在 tearDown 里，不算「与失败关联」，所以不用 --only-failures）
    if [ "${APP_FAILED:-0}" = 1 ] && xcrun xcresulttool export attachments --path "$RESULT" --output-path "$OUT/failures" > /dev/null 2>&1; then
        SHOTS=$(find "$OUT/failures" -type f \( -name '*.png' -o -name '*.jpg' -o -name '*.heic' \) 2>/dev/null | wc -l | tr -d ' ')
        [ "$SHOTS" != 0 ] && say "失败时的截图：$OUT/failures（$SHOTS 张）"
    fi
    # 界面测试留下的截图（keepScreenshot。第 50 步的输入法测试的未确定文字・候选窗口等），由 Claude 逐张查看
    if [ "$RUN_UI" = 1 ] && xcrun xcresulttool export attachments --path "$RESULT" --output-path "$OUT/screenshots" > /dev/null 2>&1; then
        SHOTS=$(find "$OUT/screenshots" -type f \( -name '*.png' -o -name '*.jpg' -o -name '*.heic' \) 2>/dev/null | wc -l | tr -d ' ')
        [ "$SHOTS" != 0 ] && say "界面测试的截图：$OUT/screenshots（$SHOTS 张，manifest.json 里有名字）"
        # 集中确认：按 manifest.json 的名字（「01-about」等）复制到 manual-check/，文字的附件（notes-*）也一起
        if [ "$MANUAL_CHECK" = 1 ]; then
            DEST="$OUT/manual-check"
            [ "$FULL_RETEST" = 1 ] && DEST="$OUT/full-retest"
            python3 - "$OUT/screenshots" "$DEST" <<'PY' | tee -a "$SUMMARY"
import json, os, re, shutil, sys
src, dst = sys.argv[1], sys.argv[2]
os.makedirs(dst, exist_ok=True)
count = 0
for test in json.load(open(os.path.join(src, "manifest.json"))):
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName") or a.get("exportedFileName")
        base = re.sub(r"_\d+_[0-9A-Fa-f-]{36}", "", os.path.splitext(name)[0])
        # testManualCheck が名前を付けたもの（「01-about」「notes-…」）と失敗時の画面だけ（XCUITest が自動で付ける Screenshot・UI Snapshot は除く）
        if not (re.match(r"^\d\d[a-z]?-", base) or base.startswith("notes-") or base.startswith("fr-") or base.startswith("失败")):
            continue
        ext = os.path.splitext(a["exportedFileName"])[1]
        shutil.copy(os.path.join(src, a["exportedFileName"]), os.path.join(dst, base + ext))
        count += 1
print(f"截图・记录：{dst}（{count} 个）")
PY
        fi
        # 第 53 步：商店用的截图（testStoreScreenshots 的截图加上说明文字，2880×1800），合成时自动检查大小・文字
        if grep -q '"store-' "$OUT/screenshots/manifest.json" 2>/dev/null; then
            COMPOSE="$ROOT/build/compose_screenshots"
            if xcrun swiftc -O -o "$COMPOSE" "$ROOT/macos/tools/store/compose_screenshots.swift" > "$OUT/compose-build.log" 2>&1 \
                && "$COMPOSE" "$OUT/screenshots" "$ROOT/macos/store" "$OUT/store-screenshots" > "$OUT/compose.log" 2>&1; then
                say "商店用的截图：$OUT/store-screenshots（$(find "$OUT/store-screenshots" -name '*.png' | wc -l | tr -d ' ') 张，检查没有问题）"
            else
                FAILED=1
                say "商店用的截图的合成・检查失败："
                tail -20 "$OUT/compose-build.log" "$OUT/compose.log" 2>/dev/null | tee -a "$SUMMARY"
            fi
        fi
    fi
else
    say "App 的测试没有运行起来（多半是编译失败），日志的最后部分："
    grep -E 'error:' "$OUT/app-tests.log" | head -20 | tee -a "$SUMMARY"
    tail -15 "$OUT/app-tests.log" | tee -a "$SUMMARY"
fi

# 上面会被跳过的几组单元测试（要 App 自己的文档管理），放进 App 的外壳里跑
if [ "$MANUAL_CHECK" = 0 ] && [ "${APP_BUILT:-0}" = 1 ]; then
    ALONE="$("$ROOT/macos/tools/alone-tests.sh" "$ROOT/macos/app/build" "$OUT/alone-tests.log")" || FAILED=1
    say "$ALONE"
fi

restore_input
remove_test_apps

# 性能的回归关卡（--perf）：Release 版自己操作自己量时间，和 guard.json 的上限比
if [ "$RUN_PERF" = 1 ] && [ "$MANUAL_CHECK" = 0 ]; then
    say ""
    say "性能的回归关卡…（日志：$OUT/perf.log）"
    if "$ROOT/macos/tools/perf/run-perf.sh" --guard > "$OUT/perf.log" 2>&1; then
        say "性能：$(grep '^回归关卡：' "$OUT/perf.log" | tail -1)"
    else
        FAILED=1
        say "性能的回归关卡没有通过："
        grep -E '^回归关卡：|变慢了：|出错：|没有做完|构建失败' "$OUT/perf.log" | tail -40 | tee -a "$SUMMARY"
    fi
    say "$(grep '^结果：' "$OUT/perf.log" | tail -1)"
fi

say ""
if [ "$FAILED" = 0 ]; then
    say "全部通过"
else
    say "有失败，详细结果：$OUT"
fi
exit "$FAILED"

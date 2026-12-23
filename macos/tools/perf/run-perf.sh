#!/bin/bash
# 性能测量：构建 Release 版，让 App 自己操作自己量时间（macos/app/Sources/PerfBench.swift），只打印结果摘要。
# 在真的 Mac 上运行（GitHub CI 的机器速度不稳定，数字只能参考）。
#
#   macos/tools/perf/run-perf.sh                  全部场面（500 万行除外）
#   macos/tools/perf/run-perf.sh --5m             加上 500 万行（约 430 MB 的文件，要几分钟）
#   macos/tools/perf/run-perf.sh typing scroll    只跑指定的场面
#   macos/tools/perf/run-perf.sh --check          达不到 goals.json 的目标时返回 1
#   macos/tools/perf/run-perf.sh --guard          回归关卡：比 guard.json（现在的数字 + 余量）慢时返回 1（防止以后变慢）。
#                                                 超过的场面会自动再量一次，两次都超过才算变慢
#   macos/tools/perf/run-perf.sh --baseline 目录  和以前的结果（那次的 results.json）比较
#   macos/tools/perf/run-perf.sh --no-build       不重新构建（用上次构建的）
#   macos/tools/perf/run-perf.sh --sample typing  找慢的地方用：运行中每 10 秒用 sample 记一次调用栈（<场面>.sample-<开始后的秒数>.txt）。
#                                                 这时的数字比平时慢，不要当结果用
#   macos/tools/perf/run-perf.sh --trace-item 'typing.*.tab.first' typing
#                                                 查某个项目慢的那几次在做什么：名字对得上通配符（可以用逗号隔开写几个）的项目，
#                                                 超过 16 ms 的每一次记下主线程的调用栈。看结果：slow_frames.py 结果目录 [项目名]。
#                                                 这时的数字也比平时慢一点，不要当结果用
#
# 场面：startup startup-file startup-open typing typing-long scroll windows50 large1m large5m
#       split（分割 + ミニマップ）wrap1m（折り返し开着的 100 万行）pinch（触控板的捏合放大）tools（Grep・アウトライン解析・矩形选择・宏）
#       encodings（各种编码的打开和保存）drag（连续拖滚动条・改窗口大小・滚动中的空白）soak（长时间使用的缩短版）
#       stall（长操作进行中主线程最长多久不应答）
# 结果放在 macos/app/build/perf-results/<时间>/：summary.md（摘要）、results.json、每个场面的 .jsonl 和日志。
# 测量时 App 的窗口会自己打开、打字、滚动，请不要碰键盘和鼠标（大约 10 分钟）。
# 用测试模式（设置在临时目录），不碰用户的设置和剪贴板。测试用的文件做在 App 沙盒的临时目录，不删（下次接着用）。
set -u -o pipefail

SCENARIOS=()
CHECK=0
GUARD=0
BUILD=1
LARGE5M=0
BASELINE=""
SAMPLE=0
TRACE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --check) CHECK=1 ;;
        --guard) GUARD=1 ;;
        --no-build) BUILD=0 ;;
        --5m) LARGE5M=1 ;;
        --sample) SAMPLE=1 ;;
        --trace-item) shift; TRACE="${1:-}" ;;
        --baseline)
            shift; BASELINE="${1:-}"
            # 相对路径按运行脚本时的文件夹算（后面会 cd 到别处）
            case "$BASELINE" in /*|"") ;; *) BASELINE="$PWD/$BASELINE" ;; esac ;;
        -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
        -*) echo "未知的参数：$1" >&2; exit 2 ;;
        *) SCENARIOS+=("$1") ;;
    esac
    shift
done
if [ ${#SCENARIOS[@]} = 0 ]; then
    SCENARIOS=(startup startup-file startup-open typing typing-long scroll windows50 large1m split wrap1m pinch tools encodings drag soak stall)
    [ "$LARGE5M" = 1 ] && SCENARIOS+=(large5m)
fi
for s in "${SCENARIOS[@]}"; do [ "$s" = large5m ] && LARGE5M=1; done

if [ -z "${DEVELOPER_DIR:-}" ] && ! xcodebuild -version > /dev/null 2>&1; then
    XCODE=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)
    [ -n "$XCODE" ] && export DEVELOPER_DIR="$XCODE/Contents/Developer"
fi

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$ROOT/macos/app/build/perf-results/$STAMP"
mkdir -p "$OUT"
APP_NAME="Sakura Note.app"
# 和安装用・测试用的构建分开（build-perf），Bundle ID 也和用户自己用的 App 不同（和 run-tests.sh 相同）。量完删掉 App（留着的话启动台里会多出一个）
APP="$ROOT/macos/app/build-perf/Build/Products/Release/$APP_NAME"
BIN="$APP/Contents/MacOS/Sakura Note"

cd "$ROOT/macos/app" || exit 1
if [ "$BUILD" = 1 ] || [ ! -x "$BIN" ]; then
    command -v xcodegen > /dev/null || { echo "没有 xcodegen，请先运行：brew install xcodegen" >&2; exit 1; }
    git -C "$ROOT" submodule update --init externals/Onigmo externals/bregonig externals/cmigemo > /dev/null
    xcodegen generate --quiet || exit 1
    echo "构建 Release 版…（日志：$OUT/build.log）"
    if ! xcodebuild -project SakuraMac.xcodeproj -scheme SakuraMac -configuration Release -derivedDataPath build-perf \
        ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO \
        "SAKURA_APP_ID=com.hanagumo.texteditor.autotest" build > "$OUT/build.log" 2>&1; then
        echo "构建失败：$OUT/build.log" >&2
        grep -E 'error:' "$OUT/build.log" | head -20 >&2
        tail -5 "$OUT/build.log" >&2
        exit 1
    fi
fi
COMMIT=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)
[ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null | head -1)" ] && COMMIT="$COMMIT+"
echo "提交 ${COMMIT}，$(sysctl -n machdep.cpu.brand_string 2>/dev/null)，macOS $(sw_vers -productVersion 2>/dev/null)" | tee "$OUT/machine.txt"

# 运行一个场面：run 名字 场面 超时秒 [别的参数…]。输出里的 [PERF] 行收进 名字.jsonl
run() {
    local name="$1" scenario="$2" timeout="$3"
    shift 3
    # 直接运行可执行文件时没有 Info.plist 的 LSEnvironment（从 Finder・Dock 打开时系统会设），这里设成一样的
    local trace=()
    [ -n "$TRACE" ] && trace=(-SakuraPerfTrace "$TRACE")
    MallocSpaceEfficient=1 "$BIN" -SakuraUITesting YES -SakuraPerfBench "$scenario" -SakuraPerfTimeout "$timeout" -ApplePersistenceIgnoreState YES \
        ${trace[@]+"${trace[@]}"} ${PERF_EXTRA_ARGS:-} "$@" \
        > "$OUT/$name.log" 2>&1 &
    local pid=$! waited=0
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$SAMPLE" = 1 ] && [ "$scenario" != prepare ]; then
            # 10 秒的调用栈（[PERF] 行的 t 是开始后的毫秒，对得上是哪一步）
            sample "$pid" 10 1 -mayDie -file "$OUT/$name.sample-$(printf %04d "$waited").txt" > /dev/null 2>&1 || sleep 1
            waited=$((waited + 10))
        else
            sleep 1
            waited=$((waited + 1))
        fi
        if [ "$waited" -gt $((timeout + 30)) ]; then
            kill -9 "$pid" 2>/dev/null
            echo "[PERF] {\"error\":\"killed after ${waited}s\",\"scenario\":\"$scenario\"}" >> "$OUT/$name.log"
        fi
    done
    wait "$pid" 2>/dev/null
    grep -a '^\[PERF\] ' "$OUT/$name.log" | sed 's/^\[PERF\] //' >> "$OUT/$name.jsonl"
    # 这一次的输出里有没有做完的记号（.jsonl 是好几次的合计，启动量好几次）
    if ! grep -a '^\[PERF\] ' "$OUT/$name.log" | grep -q '"done":true'; then
        echo "  ${name}：没有做完（$OUT/${name}.log）"
        return 1
    fi
}

echo "准备测试用的文件…"
PREPARE_ARGS=()
[ "$LARGE5M" = 1 ] && PREPARE_ARGS=(-SakuraPerfLarge5m YES)
run prepare prepare 900 ${PREPARE_ARGS[@]+"${PREPARE_ARGS[@]}"} || { tail -5 "$OUT/prepare.log"; exit 1; }
FILES=$(python3 -c '
import json, sys
for line in open(sys.argv[1]):
    d = json.loads(line)
    if d.get("name") == "files": print(d["text"])
' "$OUT/prepare.jsonl")
echo "测试用的文件：$FILES"

# 运行一个场面（startup 量 6 次、startup-file 量 5 次）
run_scenario() {
    local s="$1"
    case "$s" in
        startup)
            # 第一次启动慢（系统的缓存还没有），多量几次，摘要里取中间的值
            run "startup" startup 120 || FAILED=1	# 第一次：也量放着不动的 CPU（前台・隐藏・最小化各 10 秒）
            for i in 2 3 4 5 6; do run "startup" startup 120 -SakuraPerfQuick YES || FAILED=1; done ;;
        startup-file)
            for i in 1 2 3 4 5; do
                run "startup-file" startup 120 -SakuraPerfQuick YES -SakuraPerfLabel startup_file \
                    -SakuraUITestingOpenPath "$FILES/source.cpp" || FAILED=1
            done ;;
        startup-open)
            # 用 open 命令启动（和从 Finder・Dock 打开走同一条路：LaunchServices）。从运行 open 前的时刻量到窗口画完。
            # 系统的缓存是热的（真正的冷启动要重启或清缓存，自动量不了）。第一次不算（LaunchServices 第一次登记这个 App）
            for i in 0 1 2 3 4 5; do
                local log="$OUT/startup-open-$i.log"
                local epoch
                epoch=$(perl -MTime::HiRes=time -e 'printf "%d", time * 1000')
                open -n -W --stdout "$log" --stderr "$log" "$APP" --args -SakuraUITesting YES -SakuraPerfBench startup \
                    -SakuraPerfTimeout 120 -ApplePersistenceIgnoreState YES -SakuraPerfQuick YES -SakuraPerfLabel startup_open \
                    -SakuraPerfEpochMs "$epoch" -SakuraUITestingOpenPath "$FILES/source.cpp" || FAILED=1
                if [ "$i" != 0 ]; then
                    grep -a '^\[PERF\] ' "$log" | sed 's/^\[PERF\] //' >> "$OUT/startup-open.jsonl"
                    grep -a '^\[PERF\] ' "$log" | grep -q '"done":true' || { echo "  startup-open：没有做完（${log}）"; FAILED=1; }
                fi
            done ;;
        large5m) run "$s" "$s" 3000 || FAILED=1 ;;
        *) run "$s" "$s" 1500 || FAILED=1 ;;
    esac
}

FAILED=0
for s in "${SCENARIOS[@]}"; do
    echo "场面 $s …"
    run_scenario "$s"
done

GUARD_FILE="$ROOT/macos/tools/perf/guard.json"
SUMMARY_ARGS=("$OUT" --goals "$ROOT/macos/tools/perf/goals.json" --commit "$COMMIT")
[ -n "$BASELINE" ] && SUMMARY_ARGS+=(--baseline "$BASELINE")
[ "$CHECK" = 1 ] && SUMMARY_ARGS+=(--check)
[ "$GUARD" = 1 ] && SUMMARY_ARGS+=(--guard "$GUARD_FILE")
python3 "$ROOT/macos/tools/perf/summarize.py" "${SUMMARY_ARGS[@]}"
RESULT=$?
# 回归关卡：超过上限的场面再量一次（一次偶然的慢不算变慢），只查第一次超过的项目
if [ "$GUARD" = 1 ] && [ "$FAILED" = 0 ] && [ -s "$OUT/guard-failed.txt" ]; then
    FIRST_OUT="$OUT"
    OUT="$FIRST_OUT/retry"
    mkdir -p "$OUT"
    cp "$FIRST_OUT/machine.txt" "$OUT/" 2>/dev/null
    echo "有超过上限的项目，再量一次这些场面：$(cut -d' ' -f1 "$FIRST_OUT/guard-failed.txt" | sort -u | tr '\n' ' ')"
    for s in $(cut -d' ' -f1 "$FIRST_OUT/guard-failed.txt" | sort -u); do
        case "$s" in
            startup|startup-file|startup-open|typing|typing-long|scroll|windows50|large1m|large5m|split|wrap1m|tools|encodings|drag|soak|stall)
                echo "场面 $s …"
                run_scenario "$s" ;;
        esac
    done
    python3 "$ROOT/macos/tools/perf/summarize.py" "$OUT" --goals "$ROOT/macos/tools/perf/goals.json" --commit "$COMMIT" \
        --guard "$GUARD_FILE" --guard-only "$FIRST_OUT/guard-failed.txt"
    RESULT=$?
    echo "再量一次的结果：$OUT/summary.md"
    OUT="$FIRST_OUT"
fi

rm -rf "$APP"
echo "结果：$OUT/summary.md"
[ "$FAILED" = 0 ] || { echo "有的场面没有做完"; exit 1; }
exit "$RESULT"

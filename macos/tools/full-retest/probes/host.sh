#!/bin/bash
# App の部品を、画面に何も出さずに動かす小さなプログラム（app/*.swift）を作って動かす。UI テストが動いている間でも使える（1 つずつ）。
#
#   host.sh make [asan|opt]       入れ物を作る（最初の 1 回と、App のソースを変えたとき。5〜10 分）。asan はメモリー検査版（AddressSanitizer）、
#                                 opt は正式版と同じ最適化（Release・-O）。**時間を量るときは必ず opt**（ふつうの入れ物は最適化なしで、3〜5 倍遅い）
#   host.sh build <名前> [asan|opt]   app/<名前>.swift を作る（数秒）。名前が unit なら unit/*.swift のテストを画面なしで動かすもの
#   host.sh run <名前> [引数…]    動かす（優先度は低くする）。ASAN=1 を付けるとメモリー検査版、OPT=1 を付けると最適化版。だめな所があれば戻り値は 3
#   host.sh loop <最初の種> <最後の種> <名前> [引数… {} …]   種を変えて続ける（{} のところに種が入る）。結果は 1 行ずつ、記録は loop-<名前>/
#       例：ASAN=1 host.sh loop 1 40 unit testS188_RandomMacros testS191_RandomSettings　（unit は環境変数 PROBE8_SEED で種を渡す）
#           MF_KEEP=keep host.sh loop 41 60 macrofuzz {} 400
#   host.sh clean                 作ったものを全部消す
#
# できるもの・記録は macos/app/build/probes/（git には入らない）。App のソースは変えない。
# ほかの場所に作るときは環境変数 PROBE_WORK（ホームか $TMPDIR の中だけ。/tmp だと核心ライブラリのヘッダー作りが止まる）。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
W="${PROBE_WORK:-$ROOT/macos/app/build/probes}"; APP="$ROOT/macos/app"; T=arm64-apple-macosx13.3
DEV="$(xcode-select -p)"; PL="$DEV/Platforms/MacOSX.platform/Developer"
mkdir -p "$W"

kind() {
    K=""; H="$W/P.app"; L="$W/lib"; SAN=(-Onone -DDEBUG); CONF=Debug
    case "${1:-}" in
        asan) K=-asan; H="$W/A.app"; L="$W/libA"; SAN+=(-sanitize=address) ;;
        opt) K=-opt; H="$W/O.app"; L="$W/libO"; SAN=(-O -wmo); CONF=Release ;;
        "") ;;
        *) echo "種類は asan か opt です：$1"; exit 1 ;;
    esac
}
which_kind() { if [ -n "${ASAN:-}" ]; then echo asan; elif [ -n "${OPT:-}" ]; then echo opt; fi; }

make_host() {
    kind "${1:-}"
    echo "$(date +%T) 1/3 App（${CONF}${K}）をビルド"
    local args=(-project SakuraMac.xcodeproj -scheme SakuraMac -configuration $CONF -derivedDataPath "$W/dd$K" -jobs 4 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO
        CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO
        SAKURA_APP_ID=com.hanagumo.texteditor.autotest SAKURA_CORE_BUILD_DIR="$W/host-core$K")	# core/ は core.sh の作業フォルダー（ビルドのスクリプトが中を消すので、別にする）
    # CMake は最初の設定のとき環境変数 CFLAGS・CXXFLAGS を読む（xcodebuild に渡した値はスクリプトの環境変数になる）
    if [ "$K" = -asan ]; then
        rm -rf "$W/host-core$K"
        args+=(-enableAddressSanitizer YES GCC_OPTIMIZATION_LEVEL=1 CFLAGS="-fsanitize=address -fno-omit-frame-pointer -O1" CXXFLAGS="-fsanitize=address -fno-omit-frame-pointer -O1")
    fi
    (cd "$APP" && xcodegen generate > /dev/null && taskpolicy -b xcodebuild "${args[@]}" build > "$W/build$K.log" 2>&1) || { grep -E "error:" "$W/build$K.log" | head; exit 1; }
    local app; app="$(ls -d "$W/dd$K/Build/Products/$CONF/"*.app | head -1)"
    echo "$(date +%T) 2/3 入れ物 $(basename "$H")"
    rm -rf "$H"; ditto "$app" "$H"; rm -rf "$H/Contents/PlugIns"
    # App の中の EditorBridge.framework にはヘッダーがない（埋め込むときに消える）ので、ビルドしたままのものに取りかえる
    rm -rf "$H/Contents/Frameworks/EditorBridge.framework"; ditto "$(dirname "$app")/EditorBridge.framework" "$H/Contents/Frameworks/EditorBridge.framework"
    [ "$K" != -asan ] || cp "$app/Contents/MacOS/"libclang_rt*.dylib "$H/Contents/Frameworks/" 2>/dev/null || true
    rm -f "$H/Contents/MacOS/"*
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.hanagumo.texteditor.autotest.probe" -c "Set :CFBundleExecutable P" "$H/Contents/Info.plist"
    echo "$(date +%T) 3/3 App の部品をライブラリに"
    mkdir -p "$L"
    if ! (cd "$APP" && find Sources -name '*.swift' ! -name main.swift -print0 | xargs -0 taskpolicy -b xcrun swiftc -swift-version 5 -target $T "${SAN[@]}" \
        -enable-testing -parse-as-library -emit-module -emit-library -module-name SakuraMac -j4 -F "$H/Contents/Frameworks" -framework EditorBridge \
        -Xlinker -install_name -Xlinker @rpath/libSakuraMac.dylib -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
        -emit-module-path "$L/SakuraMac.swiftmodule" -o "$L/libSakuraMac.dylib") > "$W/lib$K.log" 2>&1; then grep -E "error" "$W/lib$K.log" | head -20; exit 1; fi
    cp "$L/libSakuraMac.dylib" "$H/Contents/Frameworks/"
    for x in "$H/Contents/Frameworks/"*; do codesign -f -s - "$x" 2> /dev/null; done
    echo "$(date +%T) 完了：$H"
}

# ライブラリを作ったときと同じ SDK を使う（環境変数 SDKROOT の有無で、Xcode のものとコマンドラインツールのものに分かれる。違うと「built with SDK …」で読めない）
same_sdk() {
    local v d
    for v in $({ strings "$L/SakuraMac.swiftmodule" || true; } | grep -o 'macosx[0-9][0-9.]*' | sed 's/macosx//' | sort -u -t. -k1,1nr -k2,2nr); do	# 13.3（動かせる一番古い macOS）も入っているので、SDK があるものを選ぶ
        for d in "$PL/SDKs" /Library/Developer/CommandLineTools/SDKs; do [ ! -d "$d/MacOSX$v.sdk" ] || { export SDKROOT="$d/MacOSX$v.sdk"; return 0; }; done
    done
}

build_probe() {
    local name="$1"; kind "${2:-}"; local q="$W/src-$name$K"; rm -rf "$q"; mkdir -p "$q"
    [ -f "$H/Contents/Frameworks/libSakuraMac.dylib" ] || { echo "先に host.sh make ${2:-} を実行してください"; exit 1; }
    same_sdk
    local extra=()
    if [ "$name" = unit ]; then
        { echo "@testable import SakuraMac"; cat "$HERE/app/unit.swift"; } > "$q/main.swift"
        for f in "$HERE/../unit/"*.swift "$APP/Tests/TestCore.swift"; do { echo "@testable import SakuraMac"; cat "$f"; } > "$q/$(basename "$f")"; done
        extra=(-F "$PL/Library/Frameworks" -I "$PL/usr/lib" -L "$PL/usr/lib" -framework XCTest -lXCTestSwiftSupport
            -Xlinker -rpath -Xlinker "$PL/Library/Frameworks" -Xlinker -rpath -Xlinker "$PL/usr/lib" -Xlinker -rpath -Xlinker "$PL/Library/PrivateFrameworks")
    else
        { echo "@testable import SakuraMac"; cat "$HERE/app/$name.swift"; } > "$q/main.swift"
        { echo "@testable import SakuraMac"; cat "$HERE/app/host.swift"; } > "$q/host.swift"
        if [ -f "$HERE/app/$name.c" ]; then	# システムコールを差しかえるもの（faultfs）：dylib にしてつなぐ（起動のときに読まれるので __interpose が効く）
            nice -n 5 clang -arch arm64 -dynamiclib -O1 -Wall -Wno-deprecated-declarations -mmacosx-version-min=13.3 -install_name "@rpath/lib$name.dylib" \
                -o "$H/Contents/Frameworks/lib$name.dylib" "$HERE/app/$name.c" || exit 1
            codesign -f -s - "$H/Contents/Frameworks/lib$name.dylib" 2> /dev/null; extra=("$H/Contents/Frameworks/lib$name.dylib")
        fi
    fi
    if ! nice -n 5 xcrun swiftc -swift-version 5 -target $T "${SAN[@]}" -module-name Probe -I "$L" -L "$L" -lSakuraMac \
        -F "$H/Contents/Frameworks" -framework EditorBridge -Xlinker -rpath -Xlinker @executable_path/../Frameworks ${extra[@]+"${extra[@]}"} \
        -o "$H/Contents/MacOS/$name" "$q/"*.swift > "$q/log.txt" 2>&1; then grep -E "error" "$q/log.txt" | head -20; exit 1; fi
    codesign -f -s - "$H/Contents/MacOS/$name" 2> /dev/null
    echo "できた：$H/Contents/MacOS/$name"
}

case "${1:-}" in
    make) make_host "${2:-}" ;;
    build) build_probe "${2:?名前}" "${3:-}" ;;
    run) kind "$(which_kind)"; n="${2:?名前}"; shift 2
        cd "$W"; export PROBE_DIR="$HERE" ASAN_OPTIONS="${ASAN_OPTIONS:-detect_container_overflow=0:detect_leaks=0:malloc_context_size=14:abort_on_error=0}"
        exec nice -n 10 "$H/Contents/MacOS/$n" "$@" ;;
    loop) a="${2:?最初の種}"; b="${3:?最後の種}"; n="${4:?名前}"; shift 4; D="$W/loop-$n${ASAN:+-asan}${OPT:+-opt}"; mkdir -p "$D"; bad=0
        for s in $(seq "$a" "$b"); do
            t=$(date +%s); rc=0
            PROBE8_SEED=$((s * 1000)) "$0" run "$n" "${@//\{\}/$s}" > "$D/$s.log" 2>&1 || rc=$?; [ $rc = 0 ] || bad=$((bad + 1))
            echo "$(date +%T) 種 $s rc=$rc $(( $(date +%s) - t )) 秒 $(grep -aE 'ERROR: AddressSanitizer|^失敗|^失败|終わり' "$D/$s.log" | cut -c1-200 | tr '\n' ' ')" | tee -a "$D/all.txt"
        done
        echo "終わり：だめだった種 ${bad}（だめな行は $D/<種>.log の「NG」「★」・AddressSanitizer）"; [ $bad = 0 ] ;;
    clean) rm -rf "$W"; rm -rf "${TMPDIR:-/nonexistent}"/probe8-* ;;	# 一時フォルダーの probe8-* も、この道具が作ったもの
    *) sed -n '2,13p' "$0"; exit 1 ;;
esac

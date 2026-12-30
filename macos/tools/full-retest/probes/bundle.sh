#!/bin/bash
# App の単体テストの束（SakuraMacTests.xctest）を、画面に何も出さずに動かす。UI テストが動いている間でも使える（1 つずつ）。
# ふだんの run-tests.sh は Debug 版だけなので、「正式版の最適化でだけ出るまちがい」・メモリー・スレッドのまちがいはここで探す。
#
#   bundle.sh make <release|debug|asan|tsan|cov>                   App とテストの束を作る（10〜20 分。优先度は低くする）
#   bundle.sh run <release|debug|asan|tsan|cov> [クラス|クラス/テスト …]   動かす（全部で 15〜60 分）。記録は macos/app/build/probes/bundle-<版>.log
#       環境変数 RELRUN_DARK=1：全部を暗い外観で。MTC=1：Main Thread Checker（別スレッドで画面の部品に触っていないか）
#       RELRUN_PARTS=4：4 つに分けて同時に（速いが、UI テストの間は使わない）
#       RELRUN_EXTRA=2：最初のテストのあと、無題の窓口を 2 つ開いたまま残りを動かす。RELRUN_KEEP=1：テストが閉じ忘れた文書を閉じない（ふつうは閉じて、記録に書く）
#   cov は「どの行が一度も動いていないか」を数える版。動かしたあと uncovered.py で、テストが 1 回も通らない関数を出す
#   1 つで何分も続くテスト（RowRedrawTests・MiniMapRedrawTests・回数の多いランダムのテスト）は、UI テストの間は使わない：
#       その間イベントに答えないので、XCUITest がクリックのたびに 60 秒待つ（2026-12-25 に実際にあった）
#
# HOME・一時フォルダーは専用のもの、クリップボードも専用のもの。ユーザーの設定・クリップボードには触らない。
# TSan 版は終わるときに abort することがある（テストの失敗ではない。記録の「WARNING: ThreadSanitizer」を見る）。
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
W="${PROBE_WORK:-$ROOT/macos/app/build/probes}"; mkdir -p "$W"
DEV="$(xcode-select -p)"; PL="$DEV/Platforms/MacOSX.platform/Developer"
K="${2:-}"; case "$K" in release) C=Release ;; debug|asan|tsan|cov) C=Debug ;; *) sed -n '2,16p' "$0"; exit 1 ;; esac
DD="$W/bundle-$K"; HOST="$W/bundle-$K.app"

make_bundle() {
    args=(-project SakuraMac.xcodeproj -scheme SakuraMac -configuration $C -derivedDataPath "$DD" -jobs 4 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO
        CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO
        SAKURA_APP_ID=com.hanagumo.texteditor.autotest SAKURA_CORE_BUILD_DIR="$W/bundle-core-$K")
    case "$K" in	# 核心ライブラリの CMake は、最初の設定のとき環境変数 CFLAGS・CXXFLAGS を読む
        # 見つけても止めずに最後まで動かす（recover と halt_on_error=0。同じ場所の知らせは 1 回だけ出る）
        asan) F="-fsanitize=address -fsanitize-recover=address -fno-omit-frame-pointer -O1"
              args+=(-enableAddressSanitizer YES GCC_OPTIMIZATION_LEVEL=1 CFLAGS="$F" CXXFLAGS="$F" 'OTHER_CFLAGS=$(inherited) -fsanitize-recover=address' 'OTHER_SWIFT_FLAGS=$(inherited) -sanitize-recover=address') ;;
        cov) F="-fprofile-instr-generate -fcoverage-mapping -g -O0"; args+=(-enableCodeCoverage YES CLANG_ENABLE_CODE_COVERAGE=YES CFLAGS="$F" CXXFLAGS="$F") ;;
        tsan) F="-fsanitize=thread -g -fno-omit-frame-pointer -O1"; args+=(-enableThreadSanitizer YES GCC_OPTIMIZATION_LEVEL=1 CFLAGS="$F" CXXFLAGS="$F") ;;
    esac
    echo "$(date +%T) 1/2 ビルド（${C}・${K}）"; rm -rf "$W/bundle-core-$K"
    (cd "$ROOT/macos/app" && xcodegen generate > /dev/null && taskpolicy -b xcodebuild "${args[@]}" build-for-testing > "$W/bundle-$K-build.log" 2>&1) \
        || { grep -m8 "error:" "$W/bundle-$K-build.log"; exit 1; }
}
make_host() {
    app="$(ls -d "$DD/Build/Products/$C/"*.app | grep -v Runner | head -1)"
    echo "$(date +%T) 2/2 入れ物 $(basename "$HOST")"
    rm -rf "$HOST"; ditto "$app" "$HOST"; rm -f "$HOST/Contents/MacOS/"*; rm -rf "$HOST/Contents/PlugIns"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.hanagumo.texteditor.autotest.bundle.$K" -c "Set :CFBundleExecutable relrun" "$HOST/Contents/Info.plist"
    xcrun swiftc -swift-version 5 -target arm64-apple-macosx13.3 -O -module-name relrun -F "$PL/Library/Frameworks" -I "$PL/usr/lib" -L "$PL/usr/lib" -framework XCTest -lXCTestSwiftSupport \
        -Xlinker -rpath -Xlinker @executable_path/../Frameworks -Xlinker -rpath -Xlinker "$PL/Library/Frameworks" -Xlinker -rpath -Xlinker "$PL/usr/lib" -Xlinker -rpath -Xlinker "$PL/Library/PrivateFrameworks" \
        -o "$HOST/Contents/MacOS/relrun" "$HERE/bundle/main.swift" 2>&1 | grep "error"
    codesign -f -s - "$HOST" 2> /dev/null; ls "$HOST/Contents/MacOS"
}
case "$1" in
    make) make_bundle; make_host ;;
    host) make_host ;;	# テストの束は作り直さない
    run) shift 2; [ "$K" != cov ] || mkdir -p "$W/cov"
        n="${RELRUN_PARTS:-1}"; pids=(); rm -f "$W/bundle-$K.log" "$W/bundle-$K"-[0-9]*.log	# 前の記録を数えないように
        for i in $(seq 0 $((n - 1))); do
            h="$W/bundle-home-$K-$i"; rm -rf "$h"; mkdir -p "$h/t"; log="$W/bundle-$K$([ "$n" = 1 ] || echo "-$i").log"
            app="$HOST"
            # 番号（Bundle ID）が同じだと、フォントの設定（UserDefaults）を同時に動くものどうしで変え合ってしまう：
            # 版（${K}）と何番目かで別の番号にする（12/26：メモリー検査版とスレッド検査版を同時に動かしたら、行の高さが途中で変わって分割のテストが落ちた）
            if [ "$n" -gt 1 ]; then
                app="$h/$(basename "$HOST")"; cp -Rc "$HOST" "$app"
                /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.hanagumo.texteditor.autotest.bundle.$K$i" "$app/Contents/Info.plist"
                codesign -f -s - "$app" 2> /dev/null; defaults delete "com.hanagumo.texteditor.autotest.bundle.$K$i" 2> /dev/null
            fi
            ( export TMPDIR="$h/t/" CFFIXED_USER_HOME="$h" HOME="$h" ASAN_OPTIONS=detect_leaks=0:detect_container_overflow=0:halt_on_error=0 TSAN_OPTIONS=halt_on_error=0
              [ "$K" != cov ] || export LLVM_PROFILE_FILE="$W/cov/$i-%p%c.profraw"	# %c：途中で止まっても、そこまでの数が残る
              export INSERT_LIB="${MTC:+$DEV/usr/lib/libMainThreadChecker.dylib}" MTC_CRASH_ON_REPORT=0 MTC_VERBOSE=1
              # メモリー・スレッドの検査版：検査の部品は、テストの束を読み込むより前に入っていないと止まる（「Interceptors are not working」）
              case "$K" in asan|tsan) INSERT_LIB="$app/Contents/Frameworks/libclang_rt.${K}_osx_dynamic.dylib" ;; esac
              # DYLD_* は nice・taskpolicy（システムのプログラム）を通ると消えるので、いちばん内側で付ける
              exec nice -n 10 /bin/bash -c '[ -z "$INSERT_LIB" ] || export DYLD_INSERT_LIBRARIES="$INSERT_LIB"; exec "$@"' _ \
                  "$app/Contents/MacOS/relrun" "$DD/Build/Products/$C/SakuraMacTests.xctest" "$i" "$n" "$@" ) > "$log" 2>&1 &
            pids+=($!)
        done
        for p in "${pids[@]}"; do wait "$p" || echo "rc=$?"; done
        [ "$n" = 1 ] || for i in $(seq 0 $((n - 1))); do defaults delete "com.hanagumo.texteditor.autotest.bundle.$K$i" 2> /dev/null; done
        grep -ah "終わり：\|WARNING: ThreadSanitizer\|ERROR: AddressSanitizer\|Main Thread Checker:" "$W/bundle-$K"*.log | sort | uniq -c
        grep -ah "error:" "$W/bundle-$K"*.log | cut -c1-220 | head -40 ;;
esac

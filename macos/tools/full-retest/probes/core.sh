#!/bin/bash
# 核心ライブラリ（macos/core）だけを使う小さなプログラム（core/*.cpp）：でたらめな入力で落ちないか・結果が正しいかを調べる。
#
#   core.sh lib                        核心ライブラリを作る（最初の 1 回と、核心のソースを変えたとき）：rel＝正式版と同じ最適化、asan＝メモリー検査版
#   core.sh build <名前>               core/<名前>.cpp を作る（<名前>-rel・<名前>-asan）
#   core.sh run <名前>-<rel|asan> …    動かす（引数は各 .cpp の先頭の説明）。outfuzz.py もここから
#   core.sh loop <名前>-asan <最初の種> <件数> <秒>   種を変えて続ける。落ちたら種を書いて次の種から（作業フォルダー・種・件数・秒を取るもの用）
#   core.sh tests <asan|tsan>          核心の単体テスト全部を、メモリー検査版・スレッド検査版で動かす（20〜40 分）
#   core.sh analyze                    clang の静的解析（10 分ほど）
#
# できるもの・記録は macos/app/build/probes/core/（git には入らない。PROBE_WORK は host.sh と同じ）。优先度は低くするので、UI テストの間も使える（1 つずつ）。
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
W="${PROBE_WORK:-$ROOT/macos/app/build/probes}/core"; mkdir -p "$W/work"; cd "$W" || exit 1
C=(-std=c++20 -g -arch arm64 -mmacosx-version-min=13.3 -I "$ROOT/macos/core/include")
ASAN="-fsanitize=address -fno-omit-frame-pointer -O1"
libs() { echo "$1/libsakura_core_api.a $1/libsakura_core.a $1/libbregonig.a $1/libcmigemo.a $1/libonigmo.a -framework CoreFoundation -liconv"; }
configure() {	# $1 = フォルダー、$2 = Release・Debug、$3 = 単体テスト ON・OFF、$4 = コンパイラーの追加の指定
    taskpolicy -b cmake -S "$ROOT/macos/core" -B "$1" -DCMAKE_BUILD_TYPE="$2" -DSAKURA_BUILD_TESTS="$3" -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
        -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=13.3 -DCMAKE_CXX_FLAGS="$4" -DCMAKE_C_FLAGS="$4" > "$1.log" 2>&1 || { echo "設定に失敗：$W/$1.log"; exit 1; }
}
compile() { taskpolicy -b cmake --build "$1" -j4 ${2:+--target "$2"} >> "$1.log" 2>&1 || { echo "ビルドに失敗：$W/$1.log"; grep -m5 "error:" "$1.log"; exit 1; }; }
export ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=0:halt_on_error=1}" UBSAN_OPTIONS=print_stacktrace=1

case "${1:-}" in
    lib) configure rel Release OFF ""; compile rel sakura_core_api; configure asan Release OFF "$ASAN"; compile asan sakura_core_api; ls -la rel/*.a asan/*.a ;;
    build) n="${2:?名前}"; src="$HERE/core/$n.cpp"; ok=0
        # shellcheck disable=SC2046
        nice -n 5 clang++ "${C[@]}" -O2 "$src" $(libs rel) -o "$n-rel" 2>&1 | grep "error" ; [ "${PIPESTATUS[0]}" = 0 ] || ok=1
        # shellcheck disable=SC2046
        nice -n 5 clang++ "${C[@]}" -O1 -fsanitize=address -fno-omit-frame-pointer "$src" $(libs asan) -o "$n-asan" 2>&1 | grep "error"; [ "${PIPESTATUS[0]}" = 0 ] || ok=1
        [ $ok = 0 ] && ls -la "$n-rel" "$n-asan"; exit $ok ;;
    run) n="${2:?名前}"; shift 2; case "$n" in *.py) exec nice -n 10 python3 "$HERE/core/$n" "$@" ;; *) exec nice -n 10 "./$n" "$@" ;; esac ;;
    loop) P="./${2:?名前}"; s=$3; e=$(( $3 + $4 )); t=$(( $(date +%s) + $5 )); D="work/$2-$3"; mkdir -p "$D"
        while [ $s -lt $e ]; do left=$(( t - $(date +%s) )); [ $left -le 0 ] && break
            nice -n 10 "$P" "$D" $s $(( e - s )) $left; rc=$?; { [ $rc = 0 ] || [ $rc = 3 ]; } && break
            c=$(cat "$D/cur$s" 2> /dev/null); [ -n "$c" ] || { echo "CRASH rc=${rc}：どの種か分からない（$D/cur$s がない）"; exit 1; }
            echo "CRASH seed=$c rc=$rc"; s=$(( c + 1 )); done ;;
    tests) k="${2:?asan か tsan}"
        if [ "$k" = tsan ]; then F="-fsanitize=thread -fno-omit-frame-pointer -g -O1"; export TSAN_OPTIONS="halt_on_error=0:exitcode=66:history_size=5:second_deadlock_stack=1"
        else F="-fsanitize=address,undefined -fno-omit-frame-pointer -O1"; export ASAN_OPTIONS=detect_leaks=0:halt_on_error=0:abort_on_error=0:exitcode=99; fi
        configure "tests-$k" Debug ON "$F"; compile "tests-$k"; echo "$(date +%T) 作った。動かす"
        taskpolicy -b ctest --test-dir "tests-$k" -j3 --timeout 1500 --output-on-failure > "tests-$k-run.log" 2>&1; rc=$?; echo "$(date +%T) rc=$rc"; tail -12 "tests-$k-run.log" | cut -c1-200
        grep -h "WARNING: ThreadSanitizer\|ERROR: AddressSanitizer\|runtime error" "tests-$k-run.log" | sort | uniq -c | sort -rn | head; exit $rc ;;
    analyze) configure analyze Release OFF ""; compile analyze sakura_funccode; mkdir -p analyze-out; rm -f analyze-out/*.txt
        python3 - analyze/compile_commands.json analyze-out <<'P'
import json, os, shlex, sys
db, out = json.load(open(sys.argv[1])), os.path.abspath(sys.argv[2]); n = 0
with open(out + '/jobs', 'w') as f:
    for e in db:
        p = e['file']
        if '/externals/' in p or '_deps' in p or '/test' in p.lower(): continue
        a = shlex.split(e['command']); r = []; i = 0
        while i < len(a):
            if a[i] == '-o': i += 2; continue
            if a[i] == '-c': i += 1; continue
            r.append(a[i]); i += 1
        r[1:1] = ['--analyze', '-Xclang', '-analyzer-output=text', '-o', '/dev/null', '-Xclang', '-analyzer-checker=core,cplusplus,deadcode.DeadStores,unix,nullability,security.insecureAPI.UncheckedReturn,osx']
        n += 1
        f.write('cd %s && %s > %s 2>&1\0' % (shlex.quote(e['directory']), ' '.join(map(shlex.quote, r)), shlex.quote('%s/%03d-%s.txt' % (out, n, os.path.basename(p)))))
print(n, 'ファイル')
P
        taskpolicy -b xargs -0 -n 1 -P 3 bash -c < analyze-out/jobs; cat analyze-out/*.txt | grep "warning:" | sort | uniq -c | sort -rn | cut -c1-220 ;;
    *) sed -n '2,12p' "$0"; exit 1 ;;
esac

#!/bin/bash
# 対照のマクロを Mac 版で、画面に何も出さずに動かす（マウスもキーボードも使わない）。先にテストの束を作っておく：macos/tools/full-retest/probes/bundle.sh make debug
#   run_mac.sh <マクロのフォルダー> <マクロの名前の頭> <出力フォルダー> [同時に動かす数（ふつうは 4）]
# 結果は <出力フォルダー>/macros/<マクロの名前>/。環境変数 PROBE_WORK：テストの束のあるフォルダー（直す前の版と比べるときに、その版の束のフォルダーを書く）、COMPARE_ID：2 つの版を同時に動かすときの区別（base・after など）
set -uo pipefail
[ $# -ge 3 ] || { sed -n '2,4p' "$0"; exit 1; }
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"; W="${PROBE_WORK:-$ROOT/macos/app/build/probes}"
mkdir -p "$3/macros"; IN="$(cd "$1" && pwd)"; PREFIX="$2"; OUT="$(cd "$3" && pwd)"; N="${4:-4}"
T="$(mktemp -d "$W/compare-XXXXXX")" || exit 1
P="Build/Products/Debug"; pids=()
i=0; for f in "$IN/$PREFIX"*.js; do mkdir -p "$T/$((i % N))"; cp "$f" "$T/$((i % N))/"; i=$((i + 1)); done
for p in $(seq 0 $((N - 1))); do
    H="$T/host$p"; id="com.hanagumo.texteditor.autotest.compare${COMPARE_ID:-}$p"	# 番号（Bundle ID）が同じだと、フォントの設定を変え合ってしまう
    mkdir -p "$H/bundle-debug/Build/Products" "$T/$p"; cp -Rc "$W/bundle-debug.app" "$H/"; cp -Rc "$W/bundle-debug/$P" "$H/bundle-debug/Build/Products/"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $id" "$H/bundle-debug.app/Contents/Info.plist"; codesign -f -s - "$H/bundle-debug.app" 2> /dev/null
    cp "$T/$p/"*.js "$H/bundle-debug/$P/SakuraMacTests.xctest/Contents/Resources/MacroSamples/" 2> /dev/null
    ( defaults delete "$id" 2> /dev/null
      PROBE_WORK="$H" SAKURA_STEP64_DUMP=1 SAKURA_STEP64_MACROS="$PREFIX" SAKURA_STEP64_OUT="$T/out$p" \
          "$ROOT/macos/tools/full-retest/probes/bundle.sh" run debug Step64DumpTests/testMacros > "$OUT/run$p.log" 2>&1
      defaults delete "$id" 2> /dev/null; rm -f "$HOME/Library/Preferences/$id.plist"	# defaults delete は空のファイルを残す
      [ -d "$T/out$p/macros" ] && cp -R "$T/out$p/macros/." "$OUT/macros/" ) &
    pids+=($!)
done
wait "${pids[@]}"
rm -rf "$T"
echo "マクロ $i 個、結果 $(ls "$OUT/macros" | wc -l | tr -d ' ') 個：$OUT/macros"

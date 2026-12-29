#!/bin/bash
# 使い捨ての Mac（GitHub）だけで動かす試し：ci-only/run.sh <dragtest|envtest|mousetest> <App のパス> <結果のフォルダー> [場面の名前の一部]
# common.swift と場面のファイルをつないで編み、動かす。ふだん使う Mac では動かない（システムの設定・画面・Dock を変えるため）
set -e
[ "$GITHUB_ACTIONS" = true ] || { echo "使い捨ての Mac（GitHub）だけで動かします"; exit 2; }
here=$(cd "$(dirname "$0")" && pwd); name=$1; shift; work=$(mktemp -d); mkdir -p "$2"
cat "$here/common.swift" "$here/$name.swift" > "$work/main.swift"
xcrun swiftc -o "$work/$name" "$work/main.swift"
[ "$name" = envtest ] && xcrun clang -fobjc-arc -framework AppKit -o "$work/vdisplay" "$here/vdisplay.m"
CI_TOOLS="$work" "$work/$name" "$@"

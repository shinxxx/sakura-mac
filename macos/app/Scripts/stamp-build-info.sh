#!/bin/bash
# Copyright (C) 2026, Sakura Editor Organization
# SPDX-License-Identifier: Zlib
#
# 第 66 步（用户 2026-12-04 要求）：构建的时刻和提交编号写进 App 的 Info.plist（バージョン情報に表示する。AboutPanel.swift）。
#   SakuraBuildDate：构建的时刻（ISO 8601、UTC。表示はその Mac の時刻）
#   SakuraCommit   ：提交编号（短哈希。仓库に未提交的改动があれば末尾に「+」）
# Xcode の SakuraMac ターゲットの最後の Run Script（コード署名の前）から毎回実行される。
set -euo pipefail

plist="${TARGET_BUILD_DIR:?}/${INFOPLIST_PATH:?}"
date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
repo="${SRCROOT:-$(dirname "$0")/..}/../.."
commit=$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo unknown)
if [ "$commit" != unknown ] && [ -n "$(git -C "$repo" status --porcelain --untracked-files=no 2>/dev/null)" ]; then
    commit="$commit+"
fi

set_key() {
    /usr/libexec/PlistBuddy -c "Set :$1 $2" "$plist" 2>/dev/null \
        || /usr/libexec/PlistBuddy -c "Add :$1 string $2" "$plist"
}
set_key SakuraBuildDate "$date_utc"
set_key SakuraCommit "$commit"
echo "stamp-build-info: $date_utc $commit → $plist"

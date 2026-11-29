#!/bin/bash
# 第 53 步：把商店资料（macos/store 的说明・关键词・截图等）放到 App Store Connect。
#
#   macos/tools/release/store.sh status  [截图的文件夹]   只读：和仓库比较，打印不同的地方（相同时返回 0）
#   macos/tools/release/store.sh dry-run [截图的文件夹]   打印要改的地方，不改
#   macos/tools/release/store.sh upload  [截图的文件夹]   改成仓库里的资料，上传截图，之后再 status 确认
#
# 截图的文件夹不指定时，用最近一次 run-tests.sh 合成的（macos/app/build/test-results/<时间>/store-screenshots）。
# 设置：~/.config/sakura-mac/signing.env（与 release.sh 相同，API 密钥。不用 Apple ID 的密码）。
# App 隐私标签（「不收集数据」）、审核信息的联系人没有放进来，在网页上填（macos/docs/phase4-store.md）。
set -u -o pipefail

CMD="${1:-}"
case "$CMD" in
    status|dry-run|upload) ;;
    *) sed -n '2,11p' "$0"; exit 2 ;;
esac

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
ENV_FILE="${SIGNING_ENV:-$HOME/.config/sakura-mac/signing.env}"
if [ ! -f "$ENV_FILE" ]; then
    echo "没有设置文件 ${ENV_FILE}（参考 $HERE/signing.env.example）" >&2
    exit 1
fi
# shellcheck disable=SC1090
set -a; . "$ENV_FILE"; set +a
ASC_KEY_PATH="${ASC_KEY_PATH/#\~/$HOME}"
export ASC_KEY_PATH
BUNDLE_ID="$(sed -n 's/^PRODUCT_BUNDLE_IDENTIFIER *= *//p' "$ROOT/macos/app/Config/App.xcconfig" | tr -d ' ')"
export BUNDLE_ID

SHOTS="${2:-}"
if [ -z "$SHOTS" ]; then
    SHOTS="$(ls -d "$ROOT"/macos/app/build/test-results/*/store-screenshots 2>/dev/null | sort | tail -1)"
fi
if [ -n "$SHOTS" ]; then
    echo "截图：$SHOTS"
else
    echo "（没有合成好的截图：先运行 macos/tools/run-tests.sh。这次不比较截图）"
fi

python3 "$ROOT/macos/tools/store/check_store.py" || exit 1
python3 "$HERE/store_upload.py" "$CMD" ${SHOTS:+"$SHOTS"}
STATUS=$?
if [ "$CMD" = upload ] && [ "$STATUS" = 0 ]; then
    echo ""
    echo "== 上传后的确认 =="
    python3 "$HERE/store_upload.py" status ${SHOTS:+"$SHOTS"}
    STATUS=$?
fi
exit "$STATUS"

#!/bin/bash
# 每步合并之后：构建 Release 版，装到 /Applications（2026-12-02 shin 同意）。只编 arm64，本机签名（ad-hoc），不需要开发者账号和密码。
#
#   macos/tools/install-app.sh            构建 → 检查（只含 arm64、同梱字体、签名、能启动）→ 旧版移到废纸篓 → 装新版
#   macos/tools/install-app.sh --dry-run  只构建和检查，不装
#
# App 正在运行时不装（免得丢掉没保存的内容），请先退出再运行。
# 旧版不直接删除，移到废纸篓。设置（~/Library/Containers/com.hanagumo.texteditor）不动。
# 不要密码：旧版是别的用户（root 等）的、移不动时不装，告诉你先自己把它拖到废纸篓（只需一次，以后装的是你自己的）。
# 构建号是「年月日.时分」（与 release.sh 相同，比以前装的大），可用环境变量 BUILD_NUMBER 指定。
set -u -o pipefail

DRY_RUN=0
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
        *) echo "未知的参数：$arg" >&2; exit 2 ;;
    esac
done

BUNDLE_ID="com.hanagumo.texteditor"
APP_NAME="Sakura Note.app"
OLD_APP_NAME="Sakura Editor for Mac.app"   # 2026-12-17 改名前的名字（装新版时把它也移到废纸篓）
DEST="${INSTALL_DIR:-/Applications}/$APP_NAME"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# 开发者目录指向 Command Line Tools 时 xcodebuild 不能用：这次运行改用 /Applications 里的 Xcode（不改系统设置）
if [ -z "${DEVELOPER_DIR:-}" ] && ! xcodebuild -version > /dev/null 2>&1; then
    XCODE=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)
    [ -n "$XCODE" ] && export DEVELOPER_DIR="$XCODE/Contents/Developer"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d.%H%M)}"
LOG_DIR="$ROOT/macos/app/build/install/$STAMP"
mkdir -p "$LOG_DIR"

cd "$ROOT/macos/app" || exit 1
command -v xcodegen > /dev/null || { echo "没有 xcodegen，请先运行：brew install xcodegen" >&2; exit 1; }
xcodegen generate --quiet || exit 1
echo "构建 Release 版…（日志：$LOG_DIR/build.log）"
if ! xcodebuild -project SakuraMac.xcodeproj -scheme SakuraMac -configuration Release -derivedDataPath build \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    build > "$LOG_DIR/build.log" 2>&1; then
    echo "构建失败：$LOG_DIR/build.log" >&2
    tail -20 "$LOG_DIR/build.log" >&2
    exit 1
fi
APP="$ROOT/macos/app/build/Build/Products/Release/$APP_NAME"

# 检查
NG=0
if "$ROOT/macos/tools/check-arch.sh" "$APP/Contents/MacOS/Sakura Note" \
    "$APP/Contents/Frameworks/EditorBridge.framework/EditorBridge" > "$LOG_DIR/arch.log" 2>&1; then
    echo "OK  只含 arm64"
else
    echo "NG  架构（应该只含 arm64）：$LOG_DIR/arch.log"; NG=1
fi
# 第 67 步：バージョン情報の構建日期・提交编号（stamp-build-info.sh）が Info.plist に入っている
BUILT=$(/usr/libexec/PlistBuddy -c "Print :SakuraBuildDate" "$APP/Contents/Info.plist" 2>/dev/null)
COMMIT=$(/usr/libexec/PlistBuddy -c "Print :SakuraCommit" "$APP/Contents/Info.plist" 2>/dev/null)
if [[ "$BUILT" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] && [[ "$COMMIT" =~ ^[0-9a-f]{7,}\+?$ ]]; then
    LOCAL=$(date -r "$(TZ=UTC date -jf %Y-%m-%dT%H:%M:%SZ "$BUILT" +%s)" "+%Y-%m-%d %H:%M" 2>/dev/null || echo "$BUILT")
    echo "OK  构建日期 ${LOCAL}、提交 ${COMMIT}"
else
    echo "NG  Info.plist に構建日期・提交编号がない（SakuraBuildDate=${BUILT} SakuraCommit=${COMMIT}）"; NG=1
fi
FONTS=$(ls "$APP/Contents/Resources/Fonts/"Sarasa*.ttf 2>/dev/null | wc -l | tr -d ' ')
if [ "$FONTS" = 6 ]; then echo "OK  同梱字体 6 个"; else echo "NG  同梱字体 ${FONTS} 个（应该是 6 个）"; NG=1; fi
if codesign --verify --deep --strict "$APP" > "$LOG_DIR/codesign.log" 2>&1; then
    echo "OK  签名"
else
    echo "NG  签名：$LOG_DIR/codesign.log"; NG=1
fi
# 本机签名（ad-hoc）没有 Team ID：开着 Hardened Runtime 时系统不让主程序加载 EditorBridge.framework，一启动就崩溃（2026-12-02 shin 的 Mac）
if codesign -dv "$APP" 2>&1 | grep -q "flags=.*runtime"; then
    echo "NG  开着 Hardened Runtime（本机签名时框架加载不了，启动就崩溃）"; NG=1
else
    echo "OK  没有 Hardened Runtime（本机签名）"
fi
# 真的能启动：直接运行主程序 5 秒，没有退出就算能启动（dyld 加载不了框架时马上退出）
"$APP/Contents/MacOS/Sakura Note" > "$LOG_DIR/launch.log" 2>&1 &
PID=$!
sleep 5
if kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
    echo "OK  能启动"
else
    echo "NG  启动就退出了：$LOG_DIR/launch.log"; NG=1
fi
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null)
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist" 2>/dev/null)
COMMIT=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)
echo "    版本 ${VERSION} (${BUILD})，提交 ${COMMIT}，大小 $(du -sh "$APP" | cut -f1)"
[ "$NG" = 0 ] || exit 1
[ "$DRY_RUN" = 0 ] || { echo "（--dry-run：不装）"; exit 0; }

if pgrep -f "/$APP_NAME/Contents/MacOS/" > /dev/null || pgrep -f "/$OLD_APP_NAME/Contents/MacOS/" > /dev/null; then
    echo "Sakura Note 正在运行。请先退出（保存需要的内容），再运行这个脚本。" >&2
    exit 1
fi
# 2026-12-17 改名前的旧版（Sakura Editor for Mac.app）：同一个 Bundle ID 留两份的话，Finder 的「打开方式」和 LaunchServices 会选错。
# 也移到废纸篓（设置按 Bundle ID 存，不受影响）
OLD_DEST="$(dirname "$DEST")/$OLD_APP_NAME"
if [ -e "$OLD_DEST" ]; then
    if [ ! -O "$OLD_DEST" ] || [ -n "$(find "$OLD_DEST" ! -user "$(id -un)" -print -quit 2>/dev/null)" ]; then
        echo "$OLD_DEST 是别的用户（$(stat -f %Su "$OLD_DEST")）的，移动它需要管理员密码，所以没有装。" >&2
        echo "请在 Finder 里把它拖到废纸篓（需要时自己输入一次密码），然后再运行这个脚本。" >&2
        exit 1
    fi
    if ! osascript -e "tell application \"Finder\" to delete (POSIX file \"$OLD_DEST\" as alias)" > "$LOG_DIR/trash-old-name.log" 2>&1; then
        echo "没能把改名前的旧版移到废纸篓：$LOG_DIR/trash-old-name.log" >&2
        exit 1
    fi
    echo "改名前的旧版（${OLD_APP_NAME}）已移到废纸篓"
fi
if [ -e "$DEST" ]; then
    # 别的用户（root 等）的旧版：移到废纸篓要管理员密码。不弹密码框，请用户自己处理一次
    if [ ! -O "$DEST" ] || [ -n "$(find "$DEST" ! -user "$(id -un)" -print -quit 2>/dev/null)" ]; then
        echo "$DEST 是别的用户（$(stat -f %Su "$DEST")）的，移动它需要管理员密码，所以没有装。" >&2
        echo "请在 Finder 里把它拖到废纸篓（需要时自己输入一次密码），然后再运行这个脚本。" >&2
        exit 1
    fi
    # 旧版移到废纸篓（可以从废纸篓拿回来）
    if ! osascript -e "tell application \"Finder\" to delete (POSIX file \"$DEST\" as alias)" > "$LOG_DIR/trash.log" 2>&1; then
        echo "没能把旧版移到废纸篓：$LOG_DIR/trash.log" >&2
        exit 1
    fi
    echo "旧版已移到废纸篓"
fi
ditto "$APP" "$DEST" || exit 1
# 构建的那一份删掉：构建号相同，按 bundle ID 打开时 LaunchServices 有时选它（2026-12-02）
rm -rf "$APP"
# LaunchServices 记住新的位置（同一个 bundle ID 有好几个构建时，按 bundle ID 打开的是这个）
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" > /dev/null 2>&1
echo "已装到 ${DEST}（版本 ${VERSION} (${BUILD})，提交 ${COMMIT}）"
